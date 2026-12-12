class_name TrafficSystem
extends Node3D
## Traffic control + AI traffic on an OsmWorld, derived only from map data (works for any area):
##  - traffic lights at tagged signals and at the most important main-road junctions
##  - STOP signs where a minor road meets a bigger one, zebra crossings near the light junctions
##  - AI cars driving the real network on the right-hand lane, obeying lights/STOP/zebras/cars ahead
##  - lines[] (stop lines) for the road rules, routes for scenario navigation

const RANK := {"motorway": 6, "trunk": 5, "primary": 4, "secondary": 3, "tertiary": 2, "trunk_link": 2, "primary_link": 2,
	"secondary_link": 2, "tertiary_link": 1, "unclassified": 1, "residential": 1, "living_street": 0, "service": 0, "pedestrian": 0}
const CRUISE := {"motorway": 25.0, "trunk": 21.0, "primary": 14.0, "secondary": 13.0, "tertiary": 12.0, "unclassified": 10.0,
	"residential": 9.0, "living_street": 5.0, "service": 6.0}
const LIMIT := {"motorway": 100.0, "trunk": 80.0, "trunk_link": 50.0, "living_street": 20.0}   # others: 50 km/h (urban)
const TRAFFIC_CARS := ["taxi", "sedan", "picanto_mk1", "pickup", "sclass"]

var world: OsmWorld
var roads: Array = []          # {pts: PackedVector3Array, cum: PackedFloat32Array, len, w, cls, oneway, jk: [[k, j]]}
var junctions: Array = []      # {pos, r, legs, kind: "", "light", "stop", deg}
var lines: Array = []          # stop lines {kind: light|stop|zebra, x, z, h, hw, ref, road, dir, k}
var _lines_by_road := {}       # road index -> its lines (cache for AI cars, rebuilt if lines changes size)
var _lines_indexed := -1

## The stop lines on one road. AI cars ask every tick, so this is indexed instead of scanning all lines.
func lines_on(ri: int) -> Array:
	if _lines_indexed != lines.size():
		_lines_by_road.clear()
		for ln in lines:
			var k := int(ln.road)        # int keys: road indices may arrive as floats from the map JSON
			if not _lines_by_road.has(k): _lines_by_road[k] = []
			_lines_by_road[k].append(ln)
		_lines_indexed = lines.size()
	return _lines_by_road.get(int(ri), [])

const CELL := 20.0
var _line_cells := {}          # Vector2i -> lines in this and the 8 cells around it, filled when first asked for
var _line_count := -1
## Stop lines near p (at least everything within 20 m). The same array comes back until p enters another cell.
func lines_near(p: Vector3) -> Array:
	if _line_count != lines.size():
		_line_cells.clear()
		_line_count = lines.size()
		for i in lines.size(): lines[i].i = i
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not _line_cells.has(c):
		_line_cells[c] = lines.filter(func(ln): return absi(floori(ln.x / CELL) - c.x) <= 1 and absi(floori(ln.z / CELL) - c.y) <= 1)
	return _line_cells[c]
var _junction_cells := {}      # Vector2i -> junctions whose circle touches the cell
var lights: Array = []
var zebras: Array = []
var cars: Array = []           # AICar
var claims := {}               # junction -> [{car, pts, road, dir}]: cars allowed to cross it right now
var player: Vehicle
var night = false
var _t = 0.0
var _rng = RandomNumberGenerator.new()

func build(w: OsmWorld, car_count: int) -> void:
	world = w
	_rng.seed = 7
	for r in world.data.roads:
		var pts: PackedVector3Array = r._p
		var cum = PackedFloat32Array([0.0])
		for k in range(1, pts.size()): cum.append(cum[k - 1] + pts[k].distance_to(pts[k - 1]))
		roads.append({"pts": pts, "cum": cum, "len": cum[-1], "w": float(r.w), "cls": r["class"], "oneway": r.oneway, "jk": [], "fly": false})
	for j in world.data.junctions:
		var legs: Array = j.legs
		var maxw = 0.0
		for l in legs: maxw = maxf(maxw, roads[l[0]].w)
		var ji = junctions.size()
		junctions.append({"pos": Vector3(j.x, world.height_at(j.x, j.z), j.z), "r": maxw / 2.0 + 3.0, "legs": legs, "kind": "", "signals": j.signals})
		for l in legs: roads[l[0]].jk.append([int(l[1]), ji])
	for r in roads: r.jk.sort_custom(func(a, b): return a[0] < b[0])
	for i in junctions.size():
		var j: Dictionary = junctions[i]
		j.deg = _count_arms(i)
		j.near = []                     # itself and junctions so close that paths through them can touch
		for k in junctions.size():
			if Vector2(junctions[k].pos.x - j.pos.x, junctions[k].pos.z - j.pos.z).length() < junctions[k].r + j.r + 3.0: j.near.append(k)
		for cx in range(floori((j.pos.x - j.r) / CELL), floori((j.pos.x + j.r) / CELL) + 1):
			for cz in range(floori((j.pos.z - j.r) / CELL), floori((j.pos.z + j.r) / CELL) + 1):
				var c := Vector2i(cx, cz)
				if not _junction_cells.has(c): _junction_cells[c] = []
				_junction_cells[c].append(i)
	_place_controls()
	_find_flyovers()
	for i in car_count: _spawn_ai()

## The map is flat, so a flyover crosses other roads without a junction. Nobody can give way there: the roads
## that do this are left to the player ("fly"), other cars take them only when there is no other way on.
func _find_flyovers() -> void:
	var box := []
	for r in roads:
		var b := Rect2(r.pts[0].x, r.pts[0].z, 0.0, 0.0)
		for p in r.pts: b = b.expand(Vector2(p.x, p.z))
		box.append(b)
	var over := {}                  # road -> roads it crosses
	for a in roads.size():
		if not CRUISE.has(roads[a].cls): continue
		for b in range(a + 1, roads.size()):
			if not CRUISE.has(roads[b].cls) or not box[a].intersects(box[b], true) or not _crosses(a, b): continue
			for e in [[a, b], [b, a]]:
				if not over.has(e[0]): over[e[0]] = []
				over[e[0]].append(e[1])
	while not over.is_empty():
		var top: int = over.keys().reduce(func(m, k): return k if over[k].size() > over[m].size() else m)
		roads[top].fly = true
		for o in over[top]:
			over[o].erase(top)
			if over[o].is_empty(): over.erase(o)
		over.erase(top)

func _crosses(a: int, b: int) -> bool:
	var pa: PackedVector3Array = roads[a].pts; var pb: PackedVector3Array = roads[b].pts
	for i in pa.size() - 1:
		for k in pb.size() - 1:
			var x = Geometry2D.segment_intersects_segment(Vector2(pa[i].x, pa[i].z), Vector2(pa[i + 1].x, pa[i + 1].z), Vector2(pb[k].x, pb[k].z), Vector2(pb[k + 1].x, pb[k + 1].z))
			if x == null: continue
			var at := Vector3(x.x, 0, x.y)
			if not roads[a].jk.any(func(j): return Vector2(junctions[j[1]].pos.x - at.x, junctions[j[1]].pos.z - at.z).length() < 3.0): return true
	return false

# ---------------------------------------------------------------- road geometry helpers
func point_at(ri: int, d: float) -> Vector3:
	var r: Dictionary = roads[ri]
	d = clampf(d, 0.0, r.len)
	var cum: PackedFloat32Array = r.cum
	var k = cum.bsearch(d) - 1
	k = clampi(k, 0, cum.size() - 2)
	var t = (d - cum[k]) / maxf(cum[k + 1] - cum[k], 0.001)
	return r.pts[k].lerp(r.pts[k + 1], t)

func dir_at(ri: int, d: float) -> Vector3:
	var a = point_at(ri, d - 2.0); var b = point_at(ri, d + 2.0)
	return Vector3(b.x - a.x, 0, b.z - a.z).normalized()

## Transform on the right-hand lane of road ri at distance d, driving in direction dir (+1 along the points, -1 against)
func lane_xform(ri: int, d: float, dir: int) -> Transform3D:
	var r: Dictionary = roads[ri]
	var f = dir_at(ri, d) * dir
	var left = Vector3(f.z, 0, -f.x)
	var p = point_at(ri, d) - left * right_lane(ri)
	p.y = world.height_at(p.x, p.z)
	return Transform3D(Basis(Vector3.UP, atan2(f.x, f.z)), p)

## metres from the middle of the road to the middle of its right-hand lane
func right_lane(ri: int) -> float:
	var r: Dictionary = roads[ri]
	if not r.oneway: return r.w / 4.0
	var n := maxi(1, int(r.w / 3.4))
	return r.w * 0.5 - r.w / n * 0.5

func rank(ri: int) -> int: return RANK.get(roads[ri].cls, 1)

## distance along road ri of the point closest to p
func dist_along(ri: int, p: Vector3) -> float:
	var r: Dictionary = roads[ri]
	var best = 0.0
	var bd = 1e9
	for k in r.pts.size() - 1:
		var a: Vector3 = r.pts[k]; var b: Vector3 = r.pts[k + 1]
		var ab = Vector2(b.x - a.x, b.z - a.z); var ap = Vector2(p.x - a.x, p.z - a.z)
		var t = clampf(ap.dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d = (ap - ab * t).length()
		if d < bd:
			bd = d
			best = r.cum[k] + t * (r.cum[k + 1] - r.cum[k])
	return best

## Is p on road ri rather than on another one beside it? (Parallel roads can lie only a few metres apart.)
func is_on(ri: int, p: Vector3, slack := 1.0) -> bool:
	var n := _find_road(p)
	if n.is_empty() or n.road == ri: return true
	var q := point_at(ri, dist_along(ri, p))
	return Vector2(q.x - p.x, q.z - p.z).length() < n.dist + slack

func speed_limit_at(p: Vector3) -> float:
	var n = nearest_road(p)
	if n.is_empty() or n.dist > 12.0: return 50.0
	return LIMIT.get(roads[n.road].cls, 50.0)

var _nr_at := Vector3.INF
var _nr := {}
## The last answer is kept: the rules, the HUD and the speed limit all ask about the same spot.
func nearest_road(p: Vector3) -> Dictionary:
	if p.distance_squared_to(_nr_at) > 0.0004:
		_nr = _find_road(p)
		_nr_at = p
	return _nr

func _find_road(p: Vector3) -> Dictionary:
	var best = {}
	var bd = 1e9
	var c = Vector2i(floori(p.x / OsmWorld.GRID), floori(p.z / OsmWorld.GRID))
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for seg in world._grid.get(c + Vector2i(dx, dz), []):
				var a: Vector3 = seg[1]; var b: Vector3 = seg[2]
				var ab = Vector2(b.x - a.x, b.z - a.z); var ap = Vector2(p.x - a.x, p.z - a.z)
				var t = clampf(ap.dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
				var d = (ap - ab * t).length()
				if d < bd:
					bd = d
					var lat = ab.normalized().cross(ap)   # > 0: point is to the right of the road direction
					best = {"road": seg[0], "dist": d, "lat": -lat, "dir": Vector3(ab.x, 0, ab.y).normalized()}
	return best

## > 0 when the car is left of the centre line of a two-way road (metres), relative to its own heading
func lane_side(car: Vehicle) -> float:
	var p = car.global_position
	if junction_at(p, true) >= 0: return 0.0
	var n = nearest_road(p)
	if n.is_empty() or n.dist > roads[n.road].w / 2.0 + 1.0 or roads[n.road].oneway: return 0.0
	var f = car.global_transform.basis.z
	var same = f.dot(n.dir) > 0.0
	return n.lat if same else -n.lat

func junction_at(p: Vector3, any := false) -> int:
	for i in _junction_cells.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
		var j: Dictionary = junctions[i]
		if (any or j.legs.size() >= 3 or j.deg >= 3) and Vector2(p.x - j.pos.x, p.z - j.pos.z).length() < j.r: return i
	return -1

## number of road arms meeting at a junction (a road passing through counts twice)
func _degree(ji: int) -> int: return junctions[ji].deg
func _count_arms(ji: int) -> int:
	var n = 0
	for l in junctions[ji].legs:
		var r: Dictionary = roads[l[0]]
		var k: int = l[1]
		if k > 0: n += 1
		if k < r.pts.size() - 1: n += 1
	return n

## approaches into a junction: [{road, dir, d (distance of the junction along the road)}]
func approaches(ji: int) -> Array:
	var out = []
	for l in junctions[ji].legs:
		var ri: int = l[0]; var k: int = l[1]
		var r: Dictionary = roads[ri]
		var d: float = r.cum[k]
		if k > 0 and d > 10.0: out.append({"road": ri, "dir": 1, "d": d})
		if k < r.pts.size() - 1 and not r.oneway and r.len - d > 10.0: out.append({"road": ri, "dir": -1, "d": d})
	return out

## A zebra and its line point at each other: let go, or neither is ever freed.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for z in zebras: z.line = {}

# ---------------------------------------------------------------- lights, STOP signs, zebras
func _place_controls() -> void:
	var cand = []
	for i in junctions.size():
		if _degree(i) < 3: continue
		var ranks = []
		for l in junctions[i].legs: ranks.append(rank(l[0]))
		ranks.sort()
		var main = ranks.filter(func(x): return x >= 2).size()
		var has_trunk = ranks.has(5)
		if junctions[i].signals or (main >= 2 and not has_trunk): cand.append([ranks.reduce(func(a, b): return a + b, 0) + (10 if junctions[i].signals else 0), i])
	cand.sort_custom(func(a, b): return a[0] > b[0])
	var chosen = []
	for c in cand:
		var ok = true
		for o in chosen:
			if junctions[o].pos.distance_to(junctions[c[1]].pos) < 120.0: ok = false
		if ok: chosen.append(c[1])
		if chosen.size() >= 5: break
	for ji in chosen: _make_lights(ji)
	_make_crossings()
	for i in junctions.size():
		if junctions[i].kind != "" or _degree(i) < 3: continue
		var top = 0
		for l in junctions[i].legs: top = maxi(top, rank(l[0]))
		for a in approaches(i):
			if rank(a.road) >= top: continue
			if roads[a.road].cls.ends_with("_link") and _merges(i, a):
				var ln := _line_for(i, a, 4.0)
				_sign(_post_spot(ln, 1.4), ln.h, "yield")
			else: _make_stop(i, a)

## True when every way on from this approach runs in much the same direction (a slip road joining a highway).
func _merges(ji: int, a: Dictionary) -> bool:
	var ways := _turn_options(ji, a.road, a.dir).values()
	return not ways.is_empty() and ways.all(func(w): return w.turn == "straight")


func _line_for(ji: int, a: Dictionary, back: float) -> Dictionary:
	return _line_at(a.road, a.d - a.dir * (junctions[ji].r + back), a.dir)

func _line_at(ri: int, d: float, dir: int) -> Dictionary:
	var r: Dictionary = roads[ri]
	var f = dir_at(ri, d) * dir
	var left = Vector3(f.z, 0, -f.x)
	var c = point_at(ri, d)
	var half_lane: float = r.w / 2.0 if r.oneway else r.w / 4.0
	var p = c - left * (0.0 if r.oneway else half_lane)
	p.y = world.height_at(p.x, p.z)
	return {"x": p.x, "z": p.z, "y": p.y, "h": atan2(f.x, f.z), "hw": half_lane + 0.3, "road": ri, "dir": dir, "d": d, "f": f, "left": left, "lane_w": half_lane * 2.0}

func _make_lights(ji: int) -> void:
	var j: Dictionary = junctions[ji]
	j.kind = "light"
	var apps = approaches(ji)
	# two phases: approaches roughly parallel to the first one share a phase
	var f0 = dir_at(apps[0].road, apps[0].d) * apps[0].dir if apps.size() > 0 else Vector3.FORWARD
	var offset = _rng.randf() * 40.0
	for a in apps:
		var ln = _line_for(ji, a, 1.0)
		var f: Vector3 = ln.f
		var group = 0 if absf(f.dot(f0)) > 0.7 else 1
		var light = {"state": "R", "group": group, "offset": offset, "mats": []}
		ln.kind = "light"; ln.ref = light
		lines.append(ln); lights.append(light)
		_stop_bar(ln)
		_light_pole(ln, light)
		# zebra just before the stop line on main roads
		if rank(a.road) >= 2:
			var z = _line_for(ji, a, -2.5)
			z.kind = "zebra"
			if not _kerbs_free(z, roads[a.road].w): continue
			var zb = Zebra.new(z, roads[a.road].w, self, light)
			z.ref = zb
			zebras.append(zb); lines.append(z)

## People wait at both ends of a crossing, so neither end may be on another road.
func _kerbs_free(ln: Dictionary, w: float) -> bool:
	var mid := point_at(ln.road, ln.d)
	for side in [-1.0, 1.0]:
		for x in [-0.6, 0.6]:
			if world.on_road(mid + ln.left * side * (w / 2.0 + 1.5) + ln.f * x, -1, 0.4): return false
	return true

## Zebras without lights: halfway along the longer shopping streets, where cars have to give way.
func _make_crossings() -> void:
	var n := 0
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		if n >= 6 or not world.data.roads[ri].walk or rank(ri) < 2 or rank(ri) > 4 or r.len < 110.0: continue
		var best := -1.0
		var room := 28.0
		var d := 40.0
		while d < r.len - 40.0:                  # the spot furthest from any junction
			var free := 1e9
			for jk in r.jk: free = minf(free, absf(r.cum[jk[0]] - d))
			if free > room:
				room = free
				best = d
			d += 4.0
		if best < 0.0: continue
		var c := point_at(ri, best)
		if zebras.any(func(z): return Vector2(z.line.x - c.x, z.line.z - c.z).length() < 60.0): continue
		n += 1
		var zb: Zebra = null
		for dir in ([1] if r.oneway else [1, -1]):
			var ln := _line_at(ri, best, dir)
			ln.kind = "zebra"
			if zb == null:
				zb = Zebra.new(ln, r.w, self, {})
				zebras.append(zb)
			ln.ref = zb
			lines.append(ln)
			_sign(_post_spot(ln, 1.2, 3.0), ln.h, "pedestrian")

func _make_stop(ji: int, a: Dictionary) -> void:
	junctions[ji].kind = "stop"
	var ln = _line_for(ji, a, 1.0)
	ln.kind = "stop"; ln.ref = null
	lines.append(ln)
	_stop_bar(ln)
	_sign(_post_spot(ln, 1.4), ln.h, "stop")

func _stop_bar(ln: Dictionary) -> void:
	# only as wide as this road's own asphalt, not over a road that runs beside it
	var half: float = ln.lane_w * 0.5
	var ends := [0.0, 0.0]
	for k in 2:
		while ends[k] < half and is_on(ln.road, Vector3(ln.x, ln.y, ln.z) + ln.left * (ends[k] + 0.25) * (1.0 if k == 0 else -1.0), 0.0): ends[k] += 0.25
	if ends[0] + ends[1] < 1.5: ends = [half, half]
	var bar := ln.duplicate()
	bar.lane_w = minf(ends[0], half) + minf(ends[1], half)
	var p: Vector3 = Vector3(ln.x, ln.y, ln.z) + ln.left * (minf(ends[0], half) - minf(ends[1], half)) * 0.5
	bar.x = p.x; bar.z = p.z
	RoadPaint.stop_bar(self, bar)

## Where a post for line `ln` can stand: right of the lane, `out` metres from its edge and `back` metres before the line.
## Where another road runs there, the nearest free spot further back or out, or else on the left of the road.
func _post_spot(ln: Dictionary, out: float, back := 0.0) -> Vector3:
	var at := Vector3(ln.x, ln.y, ln.z)
	var road: Dictionary = roads[ln.road]
	var best: Vector3 = at - ln.f * back - ln.left * (ln.hw + out)
	var cost := 1e9
	for side in [-1.0, 1.0]:
		var edge: float = ln.hw if side < 0.0 or road.oneway else ln.hw + road.w / 2.0
		for b in 16:
			for o in 12:
				var c: float = b * 1.0 + o * 1.0 + (6.0 if side > 0.0 else 0.0)
				var p: Vector3 = at - ln.f * (back + b) + ln.left * side * (edge + out + o * 0.5)
				if c < cost and not world.on_road(p, -1, 0.35):
					cost = c
					best = p
	best.y = world.height_at(best.x, best.z)
	return best

func _sign(pos: Vector3, h: float, type: String) -> void:
	var pole = MeshInstance3D.new(); var cm = CylinderMesh.new(); cm.top_radius = 0.04; cm.bottom_radius = 0.04; cm.height = 2.4
	pole.mesh = cm; pole.position = pos + Vector3.UP * 1.2; add_child(pole)
	var sp = Sprite3D.new(); sp.texture = SignArt.texture(type, self); sp.pixel_size = 0.8 / 256.0
	sp.position = pos + Vector3.UP * 2.55; sp.rotation.y = h + PI; sp.shaded = true; sp.double_sided = true
	add_child(sp)
	var body = StaticBody3D.new(); body.add_to_group("obstacle")
	var cs = CollisionShape3D.new(); var sh = CylinderShape3D.new(); sh.radius = 0.08; sh.height = 2.4; cs.shape = sh
	cs.position = pos + Vector3.UP * 1.2; body.add_child(cs); add_child(body)

func _light_pole(ln: Dictionary, light: Dictionary) -> void:
	var pos := _post_spot(ln, 1.2)
	var g = Node3D.new(); g.position = pos; g.rotation.y = ln.h + PI
	var dark = StandardMaterial3D.new(); dark.albedo_color = Color(0.12, 0.12, 0.12)
	var pole = MeshInstance3D.new(); var cm = CylinderMesh.new(); cm.top_radius = 0.07; cm.bottom_radius = 0.08; cm.height = 3.4
	pole.mesh = cm; pole.position.y = 1.7; pole.material_override = dark; g.add_child(pole)
	var head = MeshInstance3D.new(); var bm = BoxMesh.new(); bm.size = Vector3(0.36, 1.0, 0.28); head.mesh = bm
	head.position.y = 3.7; head.material_override = dark; g.add_child(head)
	for i in 3:
		var lamp = MeshInstance3D.new(); var sm = SphereMesh.new(); sm.radius = 0.12; sm.height = 0.24; lamp.mesh = sm
		var m = StandardMaterial3D.new(); m.albedo_color = Color(0.15, 0.15, 0.15); m.emission_enabled = true
		m.emission = [Color(1, 0.1, 0.05), Color(1, 0.65, 0.05), Color(0.1, 1, 0.3)][i]; m.emission_energy_multiplier = 0.0
		lamp.material_override = m; lamp.position = Vector3(0, 4.02 - i * 0.32, 0.15); g.add_child(lamp)
		light.mats.append(m)
	add_child(g)
	var body = StaticBody3D.new(); body.add_to_group("obstacle")
	var cs = CollisionShape3D.new(); var sh = CylinderShape3D.new(); sh.radius = 0.1; sh.height = 3.4; cs.shape = sh
	cs.position = pos + Vector3.UP * 1.7; body.add_child(cs); add_child(body)

const GREEN := 16.0
const AMBER := 3.0
const ALLRED := 1.5
const CYCLE := 2.0 * (GREEN + AMBER + ALLRED)
func _light_clock(l: Dictionary) -> float:
	return fmod(_t + l.offset - (0.0 if l.group == 0 else GREEN + AMBER + ALLRED) + CYCLE, CYCLE)
## seconds of red left (0 when it isn't red)
func red_left(l: Dictionary) -> float:
	return CYCLE - _light_clock(l) if l.state == "R" else 0.0

var _frame := 0

## Once per drawn frame, so the motion is as smooth as the picture and costs the same at any physics rate.
## Cars and crossings far from the player take bigger steps less often.
func _process(delta: float) -> void:
	var dt := minf(delta, 0.1)
	_t += dt
	_frame += 1
	for l in lights:
		var u := _light_clock(l)
		var state := "G" if u < GREEN else ("A" if u < GREEN + AMBER else "R")
		if state != l.state or l.get("lit", "") == "":
			l.state = state
			l.lit = state
			for i in 3: l.mats[i].emission_energy_multiplier = 4.0 if "RAG"[i] == state else 0.0
	var centre := _centre()
	for i in zebras.size():
		var z: Zebra = zebras[i]
		z.lag += dt
		if z._centre.distance_squared_to(centre) > 6400.0 and (i + _frame) % 6: continue
		z.update(z.lag, player)
		z.lag = 0.0
	for i in cars.size():
		var c = cars[i]
		c.lag += dt
		var away: float = c.car.global_position.distance_squared_to(centre)
		if (i + _frame) % (1 if away < 10000.0 else (2 if away < 32400.0 else 4)): continue
		c.update(c.lag)
		c.lag = 0.0
	# every second: bring far-away traffic back near the player (out of sight)
	if player and int(_t) != int(_t - dt):
		for c in cars:
			if c.recycle and c.car.global_position.distance_to(player.global_position) > 300.0 and not seen(c.car.global_position):
				relocate(c)

# ---------------------------------------------------------------- AI traffic
func _spawn_ai(near := Vector3.INF) -> void:
	var candidates = []
	for i in roads.size():
		if RANK.get(roads[i].cls, 0) >= 1 and roads[i].len > 40.0 and CRUISE.has(roads[i].cls) and not roads[i].fly: candidates.append(i)
	if candidates.is_empty(): return
	var ri: int = candidates[_rng.randi() % candidates.size()]
	var dir = 1 if roads[ri].oneway or _rng.randf() < 0.5 else -1
	var ai = AICar.new(self, ri, dir, _rng.randf_range(10.0, roads[ri].len - 10.0), TRAFFIC_CARS[_rng.randi() % TRAFFIC_CARS.size()])
	cars.append(ai)
	ai.recycle = true

## move AI cars away from a spot (the player's spawn) and spread the rest around it, out of sight
func clear_near(p: Vector3, r: float) -> void:
	for c in cars:
		if c.recycle and relocate(c): continue
		if c.car.global_position.distance_to(p) < r:
			c.road = _rng.randi() % roads.size()
			while not CRUISE.has(roads[c.road].cls) or roads[c.road].len < 40.0 or point_at(c.road, roads[c.road].len / 2.0).distance_to(p) < r * 2.0:
				c.road = _rng.randi() % roads.size()
			c.dir = 1 if roads[c.road].oneway else (1 if _rng.randf() < 0.5 else -1)
			c.d = roads[c.road].len / 2.0
			c.reset()

## Ambulance, lead car, etc.: spawn an AI car at a chosen place
var siren: AICar = null          # an ambulance on its way: the others make room for it
func spawn_car(ri: int, d: float, dir: int, id: String, opts := {}) -> AICar:
	var ai = AICar.new(self, ri, dir, d, id)
	for k in opts: ai.set(k, opts[k])
	cars.append(ai)
	if ai.ignore_lights: siren = ai
	return ai

## Turn-by-turn route from (road, d, dir) for about `length` metres. Returns [{pos, say, kind}] waypoints.
func route(ri: int, d: float, dir: int, length: float, turns: Array) -> Array:
	var out = []
	var travelled = 0.0
	var ti = 0
	var guard = 0
	while travelled < length and guard < 40:
		guard += 1
		var r: Dictionary = roads[ri]
		var next = _next_junction(ri, d, dir)
		var end_d: float = next.d if next.ji >= 0 else (r.len if dir > 0 else 0.0)
		var step = 40.0
		var x = d
		while (end_d - x) * dir > step:
			x += step * dir
			out.append({"pos": point_at(ri, x), "say": "", "kind": "go"})
			travelled += step
		if next.ji < 0: break
		var want: String = turns[ti] if ti < turns.size() else "straight"
		var opt = _turn_options(next.ji, ri, dir)
		var pick: Dictionary = opt.get(want, opt.get("straight", opt.values()[0] if opt.size() > 0 else {}))
		if pick.is_empty(): break
		if want != "straight" and opt.has(want): ti += 1
		var label: String = "Turn %s at the junction" % pick.turn if pick.turn != "straight" else "Go straight across the junction"
		if out.size() > 0: out[-1].say = label
		out.append({"pos": junctions[next.ji].pos, "say": label, "kind": "junction", "ji": next.ji,
			"from": {"road": ri, "dir": dir, "d": next.d}, "to": {"road": pick.road, "dir": pick.dir, "d": pick.d, "turn": pick.turn}})
		ri = pick.road
		dir = pick.dir
		d = pick.d + dir * (junctions[next.ji].r + 2.0)
	return out

## How far from the middle of junction ji a car on road ri has to wait so that it stands clear of the lanes of the
## other roads. More than the junction's radius where two roads run together at a shallow angle.
var _setbacks := {}
func setback(ji: int, ri: int, dr: int) -> float:
	var key := Vector3i(ji, ri, dr)
	if _setbacks.has(key): return _setbacks[key]
	var far: float = junctions[ji].r
	var others := PackedVector2Array()
	var at := 0.0
	for r2 in roads.size():
		for jk in roads[r2].jk:
			if jk[1] != ji: continue
			var d2: float = roads[r2].cum[jk[0]]
			if r2 == ri:
				at = d2
				continue
			for s in range(-40, 41, 1):
				if d2 + s >= 0.0 and d2 + s <= roads[r2].len: others.append_array(_lanes_at(r2, d2 + s))
	var best := far
	for k in 28:
		var d1 := at - dr * (far + k)
		if d1 < 0.0 or d1 > roads[ri].len: break
		var clear := true
		for q in _lanes_at(ri, d1, dr):
			for o in others:
				if q.distance_squared_to(o) < 2.2 * 2.2: clear = false
		if clear:
			best = far + k
			break
	_setbacks[key] = best
	return best
func _lanes_at(ri: int, d: float, dr := 0) -> PackedVector2Array:
	var r: Dictionary = roads[ri]
	var f := dir_at(ri, d)
	var p := point_at(ri, d)
	var lats := []
	if r.oneway:
		var n := maxi(1, int(r.w / 3.4))
		for k in n: lats.append((k + 0.5) * r.w / n - r.w * 0.5)
	else:
		if dr >= 0: lats.append(-r.w / 4.0)
		if dr <= 0: lats.append(r.w / 4.0)
	var out := PackedVector2Array()
	for l in lats: out.append(Vector2(p.x + f.z * l, p.z - f.x * l))
	return out

## Where the player is heading, a point every 1.5 m: along their road, up to a red light or STOP.
var _pp := PackedVector2Array()
var _pp_at := -1
func player_path() -> PackedVector2Array:
	if _pp_at == Engine.get_process_frames(): return _pp
	_pp_at = Engine.get_process_frames()
	_pp = PackedVector2Array()
	var here: Vector3 = player.global_position
	var f: Vector3 = player.global_transform.basis.z * signf(player.speed)
	var n := nearest_road(here)
	var along := 0.0
	if not n.is_empty() and n.dist < roads[n.road].w * 0.5 + 1.0: along = dir_at(n.road, dist_along(n.road, here)).dot(f)
	if absf(along) < 0.8:                  # turning, or off the road: straight on, not for long
		for k in 14: _pp.append(Vector2(here.x, here.z) + Vector2(f.x, f.z) * 1.5 * k)
		return _pp
	var dr := 1 if along > 0.0 else -1
	var d0 := dist_along(n.road, here)
	var g := dir_at(n.road, d0)
	var side := (here - point_at(n.road, d0)).dot(Vector3(g.z, 0, -g.x))
	var reach := 100.0
	for ln in lines_on(n.road):
		var ahead: float = (ln.d - d0) * dr
		if ln.dir == dr and ahead > player.spec.L * 0.5 and (ln.kind == "stop" or (ln.kind == "light" and ln.ref.state == "R")): reach = minf(reach, ahead)
	var s := 0.0
	while s <= reach:
		var at := d0 + s * dr
		var on := clampf(at, 0.0, roads[n.road].len)
		var h := dir_at(n.road, on)
		var q := point_at(n.road, on) + h * (at - on) + Vector3(h.z, 0, -h.x) * side
		_pp.append(Vector2(q.x, q.z))
		if absf(at - on) > 20.0: break
		s += 1.5
	return _pp

func _next_junction(ri: int, d: float, dir: int) -> Dictionary:
	var best = {"ji": -1, "d": 0.0}
	var bd = 1e9
	for jk in roads[ri].jk:
		var jd: float = roads[ri].cum[jk[0]]
		var ahead = (jd - d) * dir
		if ahead > 1.0 and ahead < bd and _degree(jk[1]) >= 2 and (junctions[jk[1]].legs.size() >= 2):
			bd = ahead; best = {"ji": jk[1], "d": jd}
	return best

## exits from junction ji when arriving on road ri in direction dir: {left|right|straight: {road, dir, d, turn}}
func _turn_options(ji: int, ri: int, dir: int) -> Dictionary:
	var opts = {}
	for l in junctions[ji].legs:
		var r2: int = l[0]; var k2: int = l[1]
		var d2: float = roads[r2].cum[k2]
		for dir2 in [1, -1]:
			if r2 == ri and dir2 == -dir: continue
			if roads[r2].oneway and dir2 < 0: continue
			if (dir2 > 0 and roads[r2].len - d2 < 8.0) or (dir2 < 0 and d2 < 8.0): continue
			var ang = turn_angle(ji, ri, dir, r2, dir2)
			var turn = "straight" if absf(ang) < 0.6 else ("left" if ang > 0 else "right")
			if not opts.has(turn) or (turn == "straight" and absf(ang) < absf(opts[turn].angle)): opts[turn] = {"road": r2, "dir": dir2, "d": d2, "turn": turn, "angle": ang}
	return opts

## How far the way through junction ji turns (radians, + = left), from the road just before it to the road just after.
func turn_angle(ji: int, ri: int, dir: int, r2: int, dir2: int) -> float:
	var f_in := dir_at(ri, roads[ri].cum[_k_on(ji, ri)] - dir * 8.0) * dir
	var f_out := dir_at(r2, roads[r2].cum[_k_on(ji, r2)] + dir2 * 8.0) * dir2
	return atan2(f_in.cross(f_out).y, f_in.dot(f_out))

func _k_on(ji: int, ri: int) -> int:
	for l in junctions[ji].legs:
		if l[0] == ri: return l[1]
	return 0

## too_fast: no time left to brake for a turn, so go straight on if there is such a way.
func random_exit(ji: int, ri: int, dir: int, too_fast := false) -> Dictionary:
	var opts = _turn_options(ji, ri, dir)
	if opts.is_empty(): return {}
	if too_fast and opts.has("straight"): return opts.straight
	for k in opts.keys():          # service lanes and alleys only when there is nothing else
		if opts.size() > 1 and (roads[opts[k].road].cls in ["service", "pedestrian"] or roads[opts[k].road].fly): opts.erase(k)
	# prefer exits that lead on to another junction (no dead ends / map edges where a car would vanish)
	var good = opts.values().filter(func(e): return _next_junction(e.road, e.d, e.dir).ji >= 0)
	var pool: Array = good if not good.is_empty() else opts.values()
	return pool[_rng.randi() % pool.size()]

# ---------------------------------------------------------------- keeping traffic around the player
## True when the player could see point p (inside the camera view and not far away). Cars are only ever
## moved, created or turned around where this is false, so nothing pops in or out in front of the player.
func seen(p: Vector3, margin := 4.0) -> bool:
	var cam := get_viewport().get_camera_3d()
	var c := _centre()
	if c.distance_to(p) < 30.0: return true            # right next to the player: mirrors / side windows
	if cam and cam.global_position.distance_to(c) < 40.0:
		if cam.global_position.distance_to(p) < 260.0:
			var w: Vector3 = cam.global_transform.basis.x * margin      # the whole car, with some room to move
			for q in [p, p + w, p - w]:
				if cam.is_position_in_frustum(q): return true
		if player == null: return false
		var back := p - c                              # in the mirrors
		return back.length() < 106.0 + margin and back.normalized().dot(player.global_transform.basis.z) < -0.75 + margin * 0.005
	if player == null: return false
	var to := p - c                                     # camera not placed yet: use the car's view cone
	return to.length() < 260.0 and to.normalized().dot(player.global_transform.basis.z) > 0.3

var _vehicles: Array = []
## every car on the road, the player's too
func vehicles() -> Array:
	if _vehicles.size() != cars.size() + (1 if player else 0):
		_vehicles = cars.map(func(c): return c.car)
		if player: _vehicles.append(player)
	return _vehicles

func _centre() -> Vector3:
	return player.global_position if player else Vector3.ZERO

## Put an AI car somewhere 70..230 m from the player that the player can't see, on a road it can drive.
func relocate(c) -> bool:
	var centre := _centre()
	for attempt in 60:
		var ri: int = _rng.randi() % roads.size()
		var r: Dictionary = roads[ri]
		if RANK.get(r.cls, 0) < 1 or r.len < 30.0 or not CRUISE.has(r.cls) or r.fly: continue
		var d := _rng.randf_range(8.0, r.len - 8.0)
		var p := point_at(ri, d)
		var dist := p.distance_to(centre)
		if dist < 70.0 or dist > 230.0 or seen(p, 12.0): continue
		# not where others turn in or out: a car that appears there has no right of way and nobody expects it
		var crowded := false
		for jk in r.jk:
			if absf(r.cum[jk[0]] - d) < junctions[jk[1]].r + 6.0: crowded = true
		for o in cars:
			if o != c and o.car.global_position.distance_to(p) < 16.0 + o.v * o.v / 5.0: crowded = true      # they must be able to brake
		if crowded: continue
		c.road = ri; c.d = d
		c.dir = 1 if r.oneway or _rng.randf() < 0.5 else -1
		c.reset()
		return true
	return false

# ---------------------------------------------------------------- zebra crossing with pedestrians
## People step out when it is safe: while the cars have red, or (no lights) when every car near could still stop.
class Zebra:
	const WALK := 1.3
	var line: Dictionary
	var width: float
	var light: Dictionary
	var peds: Array = []
	var sys: TrafficSystem
	var eager := false            # someone sets off as soon as the player comes near (zebra scenario)
	var _centre: Vector3
	var lag := 0.0                # time since the last update
	func _init(ln: Dictionary, road_w: float, s: TrafficSystem, light_: Dictionary) -> void:
		line = ln; width = road_w; sys = s; light = light_
		_centre = s.point_at(ln.road, ln.d)
		RoadPaint.zebra(s, ln, road_w)
		for i in 2: peds.append(_ped(i))
	func _ped(i: int) -> Dictionary:
		var f = Pedestrians.figure(sys._rng)
		sys.add_child(f.node)
		var side = 1.0 if i == 0 else -1.0
		return {"body": f.node, "parts": f.parts, "s": side * _side(), "dir": -side, "wait": 2.0 + i * 7.0, "phase": 0.0, "held": false, "x": (i - 0.5) * 1.1}
	func _side() -> float: return width / 2.0 + 1.5
	func busy() -> bool:
		for p in peds:
			if absf(p.s) < width / 2.0 + 0.4: return true
		return false
	## on the road, or about to step onto it
	func walkers() -> Array:
		return peds.filter(func(p): return absf(p.s) < width / 2.0 + 0.3)
	func _safe() -> bool:
		if not light.is_empty() and sys.red_left(light) < width / WALK + 2.0: return false
		for o in sys.vehicles():
			var rel: Vector3 = _centre - o.global_position
			if absf(rel.x) > 45.0 or absf(rel.z) > 45.0 or absf(rel.y) > 4.0: continue
			var half: float = o.spec.L * 0.5
			var dist := Vector2(rel.x, rel.z).length()
			if dist < half + 2.5: return false                       # standing on it
			if absf(o.speed) > 0.8 and rel.dot(o.global_transform.basis.z * signf(o.speed)) > -0.4 * dist \
				and dist < half + 5.0 + absf(o.speed) + o.speed * o.speed / 5.0: return false
		return true
	func update(dt: float, player: Vehicle) -> void:
		var half := _side()
		var show := player == null or player.global_position.distance_squared_to(_centre) < 40000.0
		for p in peds:
			var going: bool = p.wait <= 0.0
			if going and absf(p.s) >= half - 0.01 and not _safe():
				p.wait = 0.4                                         # look again in a moment
				going = false
			if not going:
				p.wait -= dt
				if eager and player and player.global_position.distance_to(_centre) < 42.0 and player.speed > 2.0: p.wait = minf(p.wait, 0.0)
			else:
				p.held = _car_in_the_way(p)
				if not p.held:
					p.phase += dt * 5.5
					p.s += p.dir * WALK * dt
				if absf(p.s) >= half and signf(p.s) == p.dir:
					p.s = p.dir * half
					p.dir *= -1.0
					p.wait = randf_range(5.0, 14.0)
			if not show: continue
			Pedestrians.animate(p.parts, p.phase, 0.45 if going and not p.held else 0.0, 1.3, dt)
			var pos: Vector3 = _centre + line.left * p.s + line.f * p.x
			pos.y = sys.world.height_at(pos.x, pos.z) + lerpf(OsmWorld.ROAD_LIFT, 0.16, clampf((absf(p.s) - width * 0.5) * 6.0, 0.0, 1.0))
			p.body.global_transform = Transform3D(Basis(Vector3.UP, line.h + (PI / 2.0 if p.dir > 0 else -PI / 2.0)), pos)
	func _car_in_the_way(p: Dictionary) -> bool:
		var at: Vector3 = _centre + line.left * (p.s + p.dir * 0.75) + line.f * p.x
		for o in sys.vehicles():
			if absf(o.global_position.x - at.x) > 6.0 or absf(o.global_position.z - at.z) > 6.0: continue
			var l: Vector3 = o.global_transform.affine_inverse() * at
			if absf(l.x) < o.spec.W * 0.5 + 0.15 and absf(l.z) < o.spec.L * 0.5 + 0.2 and absf(l.y) < 2.5: return true
		return false

# ---------------------------------------------------------------- AI car
## Drives a lane, looks along its own path and brakes for whatever is on it: red lights, STOP lines, people on
## a zebra, other cars. Junctions are taken on a smooth curve from the entry lane to the exit lane, with the
## indicator on. It thinks 20 times a second and moves on every drawn frame.
class AICar:
	const THINK := 0.05           # seconds between decisions
	const DECEL := 3.2
	static var _specs := {}
	var sys: TrafficSystem
	var car: Vehicle
	var road: int
	var dir: int
	var d: float
	var v = 0.0
	var cruise = 10.0
	var ignore_lights = false
	var hold = false              # scenario can stop it
	var lane_offset = 0.0         # extra sideways offset (+ = left; the ambulance drives near the centre line)
	var on_done = Callable()
	var recycle = false           # ordinary traffic: may be moved out of sight to stay near the player
	var blocker = null            # the Vehicle this car is waiting for
	var stuck = 0.0
	var _lat := 0.0               # lane choice on wide one-way roads
	var _off := 0.0               # lane_offset, eased
	var _target := 0.0
	var lag := 0.0                # time since the last update
	var _think := 0.0             # time since the last decision
	var _wait := 0.0
	var _may_pass := {}           # lines it need not stop at any more: STOP served, or too close when the light changed
	var _nj := {}                 # the junction ahead, kept until it is passed
	var _exit := {}               # where to leave it
	var _nx := {}                 # the junction that follows it, see _after()
	var _way2 := {}               # the way through that one, see _find_way()
	var _curve := PackedVector3Array()
	var _ccum := PackedFloat32Array()
	var _entry_d := 0.0
	var _exit_d := 0.0
	var _exit_lat := 0.0
	var _on_curve := false
	var _cs := 0.0                # metres along the curve
	var _turn_v := 99.0
	var _ghost := 0.0
	var _last_h := 0.0
	var _asked := 0.0             # how long it has been standing at a junction without getting its turn
	var _asked_path := PackedVector2Array()
	var _held := {}               # junctions this car has the right to cross now: index -> true, false = it must ask again
	var _front := Vector3.ZERO    # the front axle follows the lane, the rear axle trails behind it
	var _rear := Vector3.ZERO
	var _wb := 2.6
	func _init(s: TrafficSystem, ri: int, dir_: int, d_: float, id: String) -> void:
		sys = s; road = ri; dir = dir_; d = d_
		if _specs.is_empty(): _specs = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
		car = Vehicle.new()
		car.ai = true
		car.setup(id, _specs.get(id, _specs["sedan"]).duplicate())
		_wb = car.spec.get("wheelbase_real", 2.6)
		car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		car.freeze = true
		car.engine_on = true; car.gear_mode = "D"; car.handbrake = false; car.lights = 1 if s.night else 0
		s.add_child(car)
		var coat := Vehicle.street_paint(id, s._rng)
		if coat.a > 0.0: car.set_paint(coat)
		_think = s.cars.size() % 6 * THINK / 6.0
		reset()
	## after road / dir / d were changed from outside
	func reset() -> void:
		_release_all()
		_nj = {}; _nx = {}; _way2 = {}; _exit = {}; _on_curve = false; _curve = PackedVector3Array(); _may_pass.clear()
		_wait = 0.0; _asked = 0.0; stuck = 0.0; _ghost = 0.0; blocker = null; v = 0.0; _target = 0.0
		cruise = TrafficSystem.CRUISE.get(sys.roads[road].cls, 9.0) * sys._rng.randf_range(0.85, 1.1)
		_lat = _pick_lane(road)
		car.indicator = ""
		_place(0.0)
	func _pick_lane(ri: int) -> float:
		var r: Dictionary = sys.roads[ri]
		var n := int(r.w / 3.4)
		if not r.oneway or n < 2: return 0.0
		return (sys._rng.randi() % n + 0.5) * r.w / n - r.w * 0.5
	## Which lane to turn into: the near one, or straight on the one that lies ahead.
	func _exit_lane(ex: Dictionary, from: Vector3, f: Vector3, exit_d: float) -> float:
		var r: Dictionary = sys.roads[ex.road]
		var n := int(r.w / 3.4)
		if not r.oneway or n < 2: return 0.0
		var best := 0.0
		var bd := 1e9
		for k in n:
			var lat: float = (k + 0.5) * r.w / n - r.w * 0.5
			var to := _lane(ex.road, exit_d, ex.dir, lat) - from
			var off := absf(f.x * to.z - f.z * to.x) if ex.turn == "straight" else Vector2(to.x, to.z).length()
			if off < bd:
				bd = off
				best = lat
		return best
	func _lane(ri: int, at: float, dr: int, lat: float) -> Vector3:
		var r: Dictionary = sys.roads[ri]
		var f: Vector3 = sys.dir_at(ri, at) * dr
		return sys.point_at(ri, at) + Vector3(f.z, 0, -f.x) * (lat - (0.0 if r.oneway else r.w / 4.0))
	func _on_path(s: float) -> Vector3:      # the point s metres ahead of the middle of the car
		var off := move_toward(_off, lane_offset, maxf(s, 0.0) * 0.25)
		if not _on_curve:
			var left: float = (_entry_d - d) * dir if _curve.size() > 0 else INF
			if s < left: return _lane(road, d + s * dir, dir, _lat + off)
			s -= left
		else: s += _cs
		var clen := _ccum[-1]
		if s >= clen: return _lane(_exit.road, _exit_d + (s - clen) * _exit.dir, _exit.dir, _exit_lat + off)
		var p := _curve_at(s)
		if absf(off) > 0.01:
			var f := _curve_at(minf(s + 0.6, clen)) - _curve_at(maxf(s - 0.6, 0.0))
			p += Vector3(f.z, 0, -f.x).normalized() * off
		return p
	func _curve_at(s: float) -> Vector3:
		var k := clampi(_ccum.bsearch(s) - 1, 0, _ccum.size() - 2)
		return _curve[k].lerp(_curve[k + 1], clampf((s - _ccum[k]) / maxf(_ccum[k + 1] - _ccum[k], 0.001), 0.0, 1.0))

	# ---- decisions
	func _slow(dist: float, v_then := 0.0) -> void:
		_target = minf(_target, sqrt(v_then * v_then + 2.0 * DECEL * maxf(0.0, dist)))
	func _plan(dt: float) -> void:
		_target = cruise if not hold else 0.0
		var far := maxf(45.0, v * v / (2.0 * DECEL) + 12.0)
		if _nj.is_empty() or (not _on_curve and _nj.ji >= 0 and (_nj.d - d) * dir <= 0.0):
			_nj = sys._next_junction(road, d, dir); _exit = {}; _curve = PackedVector3Array()
		if _exit.is_empty() and not _on_curve and _nj.ji >= 0 and absf(_nj.d - d) < far + 10.0: _choose_exit()
		if _curve.size() > 0: _slow(0.0 if _on_curve else (_entry_d - d) * dir, _turn_v)
		if not _on_curve:
			_slow_for_bends()
			var left: float = (sys.roads[road].len - d) if dir > 0 else d       # dead end or edge of the map: come to a normal stop
			if left < far and _curve.is_empty() and (_nj.ji < 0 or (_exit.get("road", -1) == road and (_nj.d - d) * dir > left - 3.0)): _slow(left - 1.5)
		var half: float = car.spec.L / 2.0
		_nx = _after()
		if not _nx.is_empty() and _way2.has("curve"): _slow(_nx.rest + _nx.gap, _way2.turn_v)
		_release_passed(half)
		if _curve.size() > 0:                 # the road it turns into: a line there can follow right after the bend
			var rest: float = ((_ccum[-1] - _cs) if _on_curve else (_entry_d - d) * dir + _ccum[-1]) - half
			for ln in sys.lines_on(_exit.road):
				var past: float = (ln.d - _exit_d) * _exit.dir
				if ln.dir == _exit.dir and past > 0.0 and past < far: _heed(ln, rest + past, _nx.get("ji", -1), dt)
		if not _on_curve:
			var entry: float = INF            # metres from the bumper to the junction
			if _nj.ji >= 0: entry = ((_entry_d - d) * dir if _curve.size() > 0 else absf(_nj.d - d) - sys.junctions[_nj.ji].r) - half
			var held := false                 # a red light or STOP comes first
			for ln in sys.lines_on(road):
				if ln.dir != dir: continue
				var ahead: float = (ln.d - d) * dir - half
				if ahead < -0.5 or ahead > far: continue
				_heed(ln, ahead, _nj.ji, dt)
				if ln.kind != "zebra" and ahead < entry + 1.0 and not _may_pass.has(Vector2(road, ln.d)):
					held = held or ln.kind == "stop" or ln.ref.state != "G"
			if _nj.ji >= 0 and not ignore_lights:
				if sys._degree(_nj.ji) >= 3:
					if _nx.get("full", false) and entry > 0.0:      # red light right behind this junction: don't wait on it
						held = true
						_slow(entry - 0.3)
					_gate(false, entry, held, dt)
				if not _nx.is_empty() and (sys._degree(_nj.ji) < 3 or _held.has(_nj.ji)): _gate_after(half, entry, dt)
		elif not _nx.is_empty() and not ignore_lights: _gate_after(half, -1.0, dt)
		if sys.siren and sys.siren != self:
			var close: bool = is_instance_valid(sys.siren.car) and sys.siren.road == road and absf(sys.siren.d - d) < 60.0
			lane_offset = -0.8 if close else 0.0
			if close: _target = minf(_target, 3.0)
		_look_ahead(dt, half)
		# signal before and during a turn
		var turning: String = _exit.get("turn", "straight")
		var near: bool = _on_curve or (_curve.size() > 0 and absf(_entry_d - d) < 32.0)
		car.indicator = {"left": "L", "right": "R"}.get(turning, "") if near else ""
	## Brakes for a light, STOP line or zebra `ahead` metres in front of the bumper; ji = the junction behind it.
	func _heed(ln: Dictionary, ahead: float, ji: int, dt: float) -> void:
		var key := Vector2(ln.road, ln.d)
		if ln.kind != "zebra" and ji >= 0:            # some lines are too close to where two roads run together
			ahead -= maxf(0.0, sys.setback(ji, ln.road, ln.dir) - absf(sys.roads[ln.road].cum[sys._k_on(ji, ln.road)] - ln.d))
		match ln.kind:
			"light":
				if ln.ref.state == "G": _may_pass.erase(key)
				elif ln.ref.state == "A" and v * v / 9.0 > ahead: _may_pass[key] = true       # and keeps going if it turns red now
				if ln.ref.state != "G" and not _may_pass.has(key) and not ignore_lights: _slow(ahead - 0.5)
			"stop":
				if not _may_pass.has(key) and not ignore_lights:
					_slow(ahead - 0.4)
					if ahead < 1.0: _target = 0.0
					if ahead < 2.5 and v < 0.05:
						_wait += dt
						if _wait > 1.0 and (_wait > 9.0 or _way_clear(ji)):
							_may_pass[key] = true
							_wait = 0.0
			"zebra":
				if ln.ref.busy() and ahead > 0.0: _slow(ahead - 2.4)
	func _slow_for_bends() -> void:
		for s in [0.0, 5.0, 13.0, 22.0]:
			var at: float = d + s * dir
			if at < 0.0 or at > sys.roads[road].len or (_curve.size() > 0 and (at - _entry_d) * dir > 0.0): return
			var bend: float = sys.dir_at(road, at - 4.0).angle_to(sys.dir_at(road, at + 4.0))
			if bend > 0.15: _slow(s - 5.0, sqrt(1.7 * 8.0 / bend))

	## The junction that follows the one ahead: rest = metres to the end of this one, gap = open road between the
	## two, line = a red light or STOP comes before it.
	func _after() -> Dictionary:
		if _exit.is_empty() or _nj.get("ji", -1) < 0: return {}
		var turns := _curve.size() > 0
		var at: float = _exit_d if turns else _nj.d + dir * sys.junctions[_nj.ji].r
		var on: int = _exit.road if turns else road
		var dr: int = _exit.dir if turns else dir
		var nx := sys._next_junction(on, at, dr)
		if nx.ji < 0 or sys._degree(nx.ji) < 3: return {}
		nx["rest"] = ((_ccum[-1] - _cs) if _on_curve else (_entry_d - d) * dir + _ccum[-1]) if turns else absf(at - d)
		if nx.rest + absf(nx.d - at) - sys.junctions[nx.ji].r > 60.0: return {}
		if _way2.get("ji", -1) != nx.ji or _way2.road != on or _way2.dir != dr: _way2 = _find_way(nx, on, at, dr, _exit_lat if turns else _lat)
		nx["gap"] = maxf(0.0, (_way2.entry_d - at) * dr if _way2.has("curve") else absf(nx.d - at) - sys.junctions[nx.ji].r)
		nx["line"] = false
		for ln in sys.lines_on(on):
			var past: float = (ln.d - at) * dr
			if ln.dir == dr and past > 0.0 and past < nx.gap + 1.0 and not _may_pass.has(Vector2(on, ln.d)):
				if ln.kind == "stop" or (ln.kind == "light" and ln.ref.state != "G"): nx.line = true
				if ln.kind == "light" and ln.ref.state != "G" and past < car.spec.L + 1.0: nx["full"] = true
		return nx

	## Ask for the right to cross the next junction (second: the one after it), or stop before it. entry = metres
	## from the bumper to it, line = a red light or STOP comes first.
	func _gate(second: bool, entry: float, line: bool, dt: float) -> void:
		var ji: int = _nx.ji if second else _nj.ji
		var back: float = sys.setback(ji, _way2.road if second else road, _way2.dir if second else dir) - sys.junctions[ji].r
		var stop := entry - back - 0.3
		if line and v < 0.3 and entry > 0.0: _release(ji)
		elif stop < v * v / (2.0 * DECEL) + 9.0 and not _held.get(ji, false):
			if not line and _claim(ji, _points(second)): _asked = 0.0
			else:
				_slow(stop)
				_asked = _asked + dt if not line and v < 0.3 else 0.0
		elif _held.get(ji, false) and entry > v * v / (2.0 * DECEL) + 0.5 and _others_first(_points(second)):      # somebody turned up after all
			_release(ji)
			_slow(stop)
	func _gate_after(half: float, entry: float, dt: float) -> void:
		if _nx.gap - sys.setback(_nx.ji, _way2.road, _way2.dir) + sys.junctions[_nx.ji].r < car.spec.L + 1.0 and not _nx.line and entry > 0.0:      # no room to wait between the two: both or none
			if entry < v * v / (2.0 * DECEL) + 9.0 and not _held.get(_nx.ji, false) and not _claim(_nx.ji, _points(true)):
				_slow(entry - 0.3)
				if v < 0.3: _release(_nj.ji)
		else: _gate(true, _nx.rest + _nx.gap - half, _nx.line, dt)

	# ---- who goes first: a car may only enter a junction when its path through is free of other cars' paths
	func _claim(ji: int, pts: PackedVector2Array) -> bool:
		for k in sys.junctions[ji].near:
			for c in sys.claims.get(k, []):
				if c.car == self or (c.road == road and c.dir == dir and absf(c.lat - _lat) < 1.0): continue      # in line behind each other
				if not c.car._held.get(k, false) and c.car.v < 0.3 and not c.car._on_curve: continue      # out of date and standing: it has to ask again itself
				if k != ji and c.car._held.get(ji, false) and _held.get(k, false): continue         # already sorted out at the last junction
				if _cross(pts, c.pts, (car.spec.W + c.car.car.spec.W) * 0.5 + 0.3): return false
		_asked_path = pts
		for o in sys.cars:                   # somebody has been waiting long enough: let them go first
			if o != self and fmod(o._asked, 35.0) > 10.0 and o._asked > _asked and o.car.global_position.distance_to(car.global_position) < 60.0 \
				and _cross(pts, o._asked_path, (car.spec.W + o.car.spec.W) * 0.5 + 0.3): return false
		if _others_first(pts): return false
		_release(ji)
		if not sys.claims.has(ji): sys.claims[ji] = []
		sys.claims[ji].append({"car": self, "pts": pts, "road": road, "dir": dir, "lat": _lat})
		_held[ji] = true
		return true
	## The way through the next junction, or (second) the one after it.
	func _points(second := false) -> PackedVector2Array:
		if second and _way2.has("curve"):
			var out := PackedVector2Array()
			for q in _way2.curve: out.append(Vector2(q.x, q.z))
			var e := _lane(_way2.exit.road, _way2.exit_d + _way2.exit.dir * 1.5, _way2.exit.dir, _way2.exit_lat)
			out.append(Vector2(e.x, e.z))
			return out
		var r2: float = sys.junctions[_nx.ji if second else _nj.ji].r * 2.0
		if second: return _ahead_points(_nx.rest + _nx.gap, r2)
		if _curve.size() > 0: return _ahead_points(0.0 if _on_curve else (_entry_d - d) * dir, _ccum[-1])
		return _ahead_points(absf(_nj.d - d) - r2 * 0.5, r2)
	func _ahead_points(from: float, length: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var s := maxf(from, 0.0)
		while s <= from + length + 1.0:
			var q := _on_path(s)
			pts.append(Vector2(q.x, q.z))
			s += 1.5
		return pts
	## The player, or an ambulance, is about to drive across these points.
	func _others_first(pts: PackedVector2Array) -> bool:
		var need: float = pts.size() * 1.5 / clampf(v, 3.0, 8.0) + 1.0         # seconds until this car is through
		var o: Vehicle = sys.player
		if o and absf(o.speed) > 1.0 and o.global_transform.basis.z.dot(car.global_transform.basis.z) < 0.8:
			need = clampf(need, 3.0, 6.5)
			var far: float = absf(o.speed) * need + 5.0 + (0.7 * need * need if o.throttle > 0.05 else 0.0)      # they may be speeding up
			if _cross(pts, sys.player_path().slice(0, int(far / 1.5) + 1), (car.spec.W + o.spec.W) * 0.5 + 0.5): return true
		var amb: AICar = sys.siren
		if amb and amb != self and is_instance_valid(amb.car) and amb.car.global_position.distance_to(car.global_position) < 90.0 \
			and not (amb.road == road and amb.dir == dir) and _cross(pts, amb._ahead_points(0.0, amb.v * 5.0 + 5.0), (car.spec.W + amb.car.spec.W) * 0.5 + 0.5): return true
		return false
	static func _cross(a: PackedVector2Array, b: PackedVector2Array, room: float) -> bool:
		for p in a:
			for q in b:
				if p.distance_squared_to(q) < room * room: return true
		return false
	func _release(ji: int) -> void:
		if not _held.has(ji): return
		_held.erase(ji)
		sys.claims[ji] = sys.claims[ji].filter(func(c): return c.car != self)
	func _release_all() -> void:
		for ji in _held.keys(): _release(ji)
	func _release_passed(half: float) -> void:
		for ji in _held.keys():
			if (_on_curve and _nj.get("ji", -1) == ji) or _nx.get("ji", -1) == ji: continue
			var to: Vector3 = car.global_position - sys.junctions[ji].pos
			if Vector2(to.x, to.z).length() > sys.junctions[ji].r + half and to.dot(car.global_transform.basis.z) > 0.0: _release(ji)

	func _choose_exit() -> void:
		var way := _way2
		if way.get("ji", -1) != _nj.ji or way.road != road or way.dir != dir:
			way = _find_way(_nj, road, d, dir, _lat)
			if _held.has(_nj.ji): _held[_nj.ji] = false       # claimed for another way through: ask again
		_way2 = {}
		_exit = way.exit
		if not way.has("curve"): return
		_entry_d = way.entry_d; _exit_d = way.exit_d; _exit_lat = way.exit_lat; _turn_v = way.turn_v
		_curve = way.curve; _ccum = way.ccum
	## Picks a way out of junction nj for a car that comes along road ri from `at` in lane lat, with the curve to drive.
	func _find_way(nj: Dictionary, ri: int, at: float, dr: int, lat: float) -> Dictionary:
		var way := {"ji": nj.ji, "road": ri, "dir": dr, "exit": {"road": ri, "turn": "straight"}}
		var r: float = sys.junctions[nj.ji].r
		var ex: Dictionary = sys.random_exit(nj.ji, ri, dr, ri == road and v * v - 20.0 > 7.0 * ((nj.d - d) * dr - r))      # no time left to brake: straight on
		if ignore_lights and sys.player:       # an ambulance stays on the player's road
			var opts := sys._turn_options(nj.ji, ri, dr)
			var on: int = sys.nearest_road(sys.player.global_position).get("road", -1)
			var same := opts.values().filter(func(o): return o.road == on)
			ex = same[0] if not same.is_empty() else opts.get("straight", ex)
		if ex.is_empty() or ex.road == ri: return way
		var entry_d: float = nj.d - dr * clampf(r, 1.0, maxf(1.0, (nj.d - at) * dr - 0.5))
		var room: float = (sys.roads[ex.road].len - ex.d) if ex.dir > 0 else ex.d
		var exit_d: float = ex.d + ex.dir * minf(r, room * 0.5)
		var a := _lane(ri, entry_d, dr, lat)
		var fa: Vector3 = sys.dir_at(ri, entry_d) * dr
		var exit_lat := _exit_lane(ex, a, fa, exit_d)
		var b := _lane(ex.road, exit_d, ex.dir, exit_lat)
		var fb: Vector3 = sys.dir_at(ex.road, exit_d) * ex.dir
		var h := a.distance_to(b) * 0.39
		var curve := PackedVector3Array(); var cum := PackedFloat32Array()
		for k in 15:
			curve.append(a.bezier_interpolate(a + fa * h, b - fb * h, b, k / 14.0))
			cum.append(0.0 if k == 0 else cum[k - 1] + maxf(curve[k].distance_to(curve[k - 1]), 0.001))
		var ang := absf(atan2(fa.cross(fb).y, fa.dot(fb)))
		way.merge({"exit": ex, "entry_d": entry_d, "exit_d": exit_d, "exit_lat": exit_lat, "curve": curve, "ccum": cum,
			"turn_v": clampf(sqrt(2.2 * cum[-1] / maxf(ang, 0.05)), 2.5, 14.0)}, true)
		return way
	## Nothing close is driving towards the junction (STOP signs).
	func _way_clear(ji: int) -> bool:
		if ji < 0: return true
		var c: Vector3 = sys.junctions[ji].pos
		for o in sys.vehicles():
			if o == car or absf(o.speed) < 1.5: continue
			var to: Vector3 = c - o.global_position
			if to.length() < 26.0 and to.length() > 2.0 and to.normalized().dot(o.global_transform.basis.z * signf(o.speed)) > 0.5 \
				and o.global_transform.basis.z.dot(car.global_transform.basis.z) < 0.8: return false
		return true
	## Walks along the path and brakes for the first car or person on it.
	func _look_ahead(dt: float, half: float) -> void:
		var here: Vector3 = car.global_position
		var fwd: Vector3 = car.global_transform.basis.z
		var reach: float = clampf(v * v / (2.0 * DECEL) + 7.0 + v, 8.0, 85.0)
		var near := []
		for o in sys.cars:
			if o != self and absf(o.car.global_position.x - here.x) < reach + 8.0 and absf(o.car.global_position.z - here.z) < reach + 8.0: near.append([o.car, o])
		if sys.player and sys.player.global_position.distance_to(here) < reach + 8.0: near.append([sys.player, null])
		var walkers := []
		for z in sys.zebras:
			if absf(z.line.x - here.x) < reach + 12.0 and absf(z.line.z - here.z) < reach + 12.0:
				for p in z.walkers(): walkers.append([z._centre + z.line.left * p.s + z.line.f * p.x, 1.2 if p.held else 1.9, Vector3.ZERO if p.held else z.line.left * p.dir * Zebra.WALK])
		_ghost = maxf(0.0, _ghost - dt)
		blocker = null
		if not near.is_empty() or not walkers.is_empty():
			var s := half + 0.4
			while s < half + reach and blocker == null:
				var q := _on_path(s)
				for w in walkers:
					# where they are now, and where they will be by the time the car is there
					var gone: Vector3 = w[0] + w[2] * clampf((s - half) / maxf(v, 2.0), 0.0, 5.0)
					var here2 := Vector2(q.x, q.z)
					if Geometry2D.get_closest_point_to_segment(here2, Vector2(w[0].x, w[0].z), Vector2(gone.x, gone.z)).distance_to(here2) < w[1]:
						_slow(s - half - 1.6)
						return
				for e in near:
					var o: Vehicle = e[0]
					var of: Vector3 = o.global_transform.basis.z
					var hl: float = maxf(0.0, (o.spec.L - o.spec.W) * 0.5)
					var rel: Vector3 = q - o.global_position
					if absf(rel.y) > 4.0: continue                     # on a bridge above or below
					var side := rel - of * clampf(rel.dot(of), -hl, hl)
					var same := of.dot(fwd)
					var room: float = (car.spec.W + o.spec.W) * 0.5 + (0.25 if same > 0.85 else (0.45 if same > -0.5 else -0.15))
					if e[1] != null:
						if _ghost > 0.0: room = 0.6
						elif stuck > 4.0 and e[1].blocker == car and sys.cars.find(self) < sys.cars.find(e[1]): room = 1.0      # both waiting: one goes first
					elif ignore_lights: room -= 0.2
					if Vector2(side.x, side.z).length() < room:
						var vo: float = maxf(0.0, o.speed * same)
						_slow(s - half - 1.0 - v * 0.7, vo)
						blocker = o
						break
				s += 1.6
		if blocker and v < 0.3:
			stuck += dt
			if stuck > 20.0 and blocker != sys.player:         # knotted up: move away, or squeeze past if the player is watching
				stuck = 0.0
				if not (recycle and not sys.seen(here) and sys.relocate(self)): _ghost = 4.0
		else: stuck = 0.0
		if ignore_lights and sys.player: _pass_player(here, fwd, dt)
	## Emergency vehicle: moves over the centre line as far as it needs to get past the player.
	func _pass_player(here: Vector3, fwd: Vector3, _dt: float) -> void:
		var rel: Vector3 = sys.player.global_position - here
		var along := rel.dot(fwd)
		if along < -8.0 or along > 30.0: return
		var mid := _lane(road, sys.dist_along(road, sys.player.global_position), dir, 0.0)
		var left := Vector3(fwd.z, 0, -fwd.x)
		var lat: float = (sys.player.global_position - mid).dot(left)            # - = the player moved right
		if lat < -0.35 or sys.player.speed < 2.5:
			lane_offset = clampf(lat + (car.spec.W + sys.player.spec.W) * 0.5 + 0.35, 1.0, sys.roads[road].w * 0.25 + 1.2)

	# ---- movement
	func update(dt: float) -> void:
		_think += dt
		if _think >= THINK - 0.001:
			_plan(_think)
			_think = 0.0
		var rate := 2.2 if _target > v else (5.0 if _target > 0.5 else 7.0)
		v = move_toward(v, _target, dt * rate)
		_off = move_toward(_off, lane_offset, dt * minf(0.9, v * 0.25))
		var step: float = v * dt
		if _on_curve:
			_cs += step
			if _cs >= _ccum[-1]:
				d = _exit_d + (_cs - _ccum[-1]) * _exit.dir
				road = _exit.road; dir = _exit.dir; _lat = _exit_lat
				_on_curve = false; _curve = PackedVector3Array(); _exit = {}; _nj = {}
				for k in _may_pass.keys():
					if int(k.x) != road: _may_pass.erase(k)
				cruise = TrafficSystem.CRUISE.get(sys.roads[road].cls, 9.0) * sys._rng.randf_range(0.85, 1.1)
		else:
			d += step * dir
			if _curve.size() > 0 and (d - _entry_d) * dir >= 0.0:
				_cs = (d - _entry_d) * dir
				_on_curve = true
			elif d < 2.0 or d > sys.roads[road].len - 2.0:
				if not _road_end(): return
		_place(dt)
	## Dead end or map edge: wait there until the player isn't looking, then carry on somewhere else out of
	## sight; never teleport or spin round in view.
	func _road_end() -> bool:
		if on_done.is_valid():
			on_done.call()
			return false
		d = clampf(d, 2.0, sys.roads[road].len - 2.0)
		v = 0.0; _target = 0.0
		if sys.seen(car.global_position, 12.0): return true
		if recycle and sys.relocate(self): return false
		if not sys.roads[road].oneway:
			var there := _lane(road, d, -dir, 0.0)
			for o in sys.cars:                       # somebody just turned round there
				if o != self and Vector2(o.car.global_position.x - there.x, o.car.global_position.z - there.z).length() < 8.0: return true
			dir = -dir
			reset()
		return true
	func _place(dt: float) -> void:
		var lead := _on_path(_wb * 0.5)
		lead.y = 0.0
		if dt <= 0.0:
			_front = lead
			_rear = lead - sys.dir_at(road, d) * dir * _wb
		else: _front = _front.move_toward(lead, v * dt * 1.5)
		var f := (_front - _rear).normalized()
		_rear = _front - f * _wb
		var p := (_front + _rear) * 0.5
		var l := Vector3(f.z, 0, -f.x)
		# stand on the slope: height under the front, back, left and right of the car
		var w := sys.world
		var hf := w.height_at(p.x + f.x * 1.3, p.z + f.z * 1.3); var hb := w.height_at(p.x - f.x * 1.3, p.z - f.z * 1.3)
		var hl := w.height_at(p.x + l.x * 0.7, p.z + l.z * 0.7); var hr := w.height_at(p.x - l.x * 0.7, p.z - l.z * 0.7)
		p.y = (hf + hb) * 0.5 + OsmWorld.ROAD_LIFT
		var z := Vector3(f.x * 2.6, hf - hb, f.z * 2.6).normalized()
		var x := Vector3(l.x * 1.4, hl - hr, l.z * 1.4).normalized()
		var y := z.cross(x).normalized()
		x = y.cross(z).normalized()
		car.global_transform = Transform3D(Basis(x, y, z), p)
		car.speed = v
		var h := atan2(f.x, f.z)
		if dt > 0.0 and v > 0.5:
			var bend: float = wrapf(h - _last_h, -PI, PI) / (v * dt)
			car.steer = lerpf(car.steer, clampf(atan(bend * 2.6), -0.6, 0.6), 1.0 - exp(-dt * 8.0))
		_last_h = h
		car.brake = 1.0 if _target < v - 0.4 or v < 0.15 else 0.0
		car.ai_visuals(dt, sys.player == null or sys.player.global_position.distance_squared_to(p) < 4900.0)
