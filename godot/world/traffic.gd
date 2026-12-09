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
var lights: Array = []
var zebras: Array = []
var cars: Array = []           # AICar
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
		roads.append({"pts": pts, "cum": cum, "len": cum[-1], "w": float(r.w), "cls": r["class"], "oneway": r.oneway, "jk": []})
	for j in world.data.junctions:
		var legs: Array = j.legs
		var maxw = 0.0
		for l in legs: maxw = maxf(maxw, roads[l[0]].w)
		var ji = junctions.size()
		junctions.append({"pos": Vector3(j.x, world.height_at(j.x, j.z), j.z), "r": maxw / 2.0 + 3.0, "legs": legs, "kind": "", "signals": j.signals})
		for l in legs: roads[l[0]].jk.append([int(l[1]), ji])
	for r in roads: r.jk.sort_custom(func(a, b): return a[0] < b[0])
	_place_controls()
	for i in car_count: _spawn_ai()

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
	var p = point_at(ri, d) - left * (0.0 if r.oneway else r.w / 4.0)
	p.y = world.height_at(p.x, p.z)
	return Transform3D(Basis(Vector3.UP, atan2(f.x, f.z)), p)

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

func speed_limit_at(p: Vector3) -> float:
	var n = nearest_road(p)
	if n.is_empty() or n.dist > 12.0: return 50.0
	return LIMIT.get(roads[n.road].cls, 50.0)

func nearest_road(p: Vector3) -> Dictionary:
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
	for i in junctions.size():
		var j: Dictionary = junctions[i]
		if (any or j.legs.size() >= 3 or _degree(i) >= 3) and Vector2(p.x - j.pos.x, p.z - j.pos.z).length() < j.r: return i
	return -1

func yield_zone_at(p: Vector3) -> int:
	for i in junctions.size():
		var j: Dictionary = junctions[i]
		if j.kind == "stop" and Vector2(p.x - j.pos.x, p.z - j.pos.z).length() < j.r: return i
	return -1

## number of road arms meeting at a junction (a road passing through counts twice)
func _degree(ji: int) -> int:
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
	for i in junctions.size():
		if junctions[i].kind != "" or _degree(i) < 3: continue
		var top = 0
		for l in junctions[i].legs: top = maxi(top, rank(l[0]))
		for a in approaches(i):
			if rank(a.road) < top:
				_make_stop(i, a)

func _line_for(ji: int, a: Dictionary, back: float) -> Dictionary:
	var r: Dictionary = roads[a.road]
	var d: float = a.d - a.dir * (junctions[ji].r + back)
	var f = dir_at(a.road, d) * a.dir
	var left = Vector3(f.z, 0, -f.x)
	var c = point_at(a.road, d)
	var half_lane: float = r.w / 2.0 if r.oneway else r.w / 4.0
	var p = c - left * (0.0 if r.oneway else half_lane)
	p.y = world.height_at(p.x, p.z)
	return {"x": p.x, "z": p.z, "y": p.y, "h": atan2(f.x, f.z), "hw": half_lane + 0.3, "road": a.road, "dir": a.dir, "d": d, "f": f, "left": left, "lane_w": half_lane * 2.0}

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
			var zb = Zebra.new(z, roads[a.road].w, self)
			z.ref = zb
			zebras.append(zb); lines.append(z)

func _make_stop(ji: int, a: Dictionary) -> void:
	junctions[ji].kind = "stop"
	var ln = _line_for(ji, a, 1.0)
	ln.kind = "stop"; ln.ref = null
	lines.append(ln)
	_stop_bar(ln)
	var post: Vector3 = Vector3(ln.x, ln.y, ln.z) - ln.left * (ln.hw + 1.4)
	_sign(post, ln.h, "stop")

func _stop_bar(ln: Dictionary) -> void:
	RoadPaint.stop_bar(self, ln)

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
	var pos: Vector3 = Vector3(ln.x, ln.y, ln.z) - ln.left * (ln.hw + 1.2)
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

func _physics_process(dt: float) -> void:
	_t += dt
	const GREEN := 16.0
	const AMBER := 3.0
	const ALLRED := 1.5
	var cycle = 2.0 * (GREEN + AMBER + ALLRED)
	for l in lights:
		var u = fmod(_t + l.offset - (0.0 if l.group == 0 else GREEN + AMBER + ALLRED) + cycle, cycle)
		l.state = "G" if u < GREEN else ("A" if u < GREEN + AMBER else "R")
		for i in 3:
			l.mats[i].emission_energy_multiplier = 4.0 if "RAG"[i] == l.state else 0.0
	for z in zebras: z.update(dt, player)
	for c in cars: c.update(dt)
	# every second: bring far-away traffic back near the player (out of sight)
	if player and int(_t) != int(_t - dt):
		for c in cars:
			if c.recycle and c.car.global_position.distance_to(player.global_position) > 300.0 and not seen(c.car.global_position):
				relocate(c)

# ---------------------------------------------------------------- AI traffic
func _spawn_ai(near := Vector3.INF) -> void:
	var candidates = []
	for i in roads.size():
		if RANK.get(roads[i].cls, 0) >= 1 and roads[i].len > 40.0 and CRUISE.has(roads[i].cls): candidates.append(i)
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
			c.car.global_transform = lane_xform(c.road, c.d, c.dir)

## Ambulance, lead car, etc.: spawn an AI car at a chosen place
func spawn_car(ri: int, d: float, dir: int, id: String, opts := {}) -> AICar:
	var ai = AICar.new(self, ri, dir, d, id)
	for k in opts: ai.set(k, opts[k])
	cars.append(ai)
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
		out.append({"pos": junctions[next.ji].pos, "say": label, "kind": "junction", "ji": next.ji})
		ri = pick.road
		dir = pick.dir
		d = pick.d + dir * (junctions[next.ji].r + 2.0)
	return out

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
	var f_in = dir_at(ri, roads[ri].cum[_k_on(ji, ri)]) * dir
	var opts = {}
	for l in junctions[ji].legs:
		var r2: int = l[0]; var k2: int = l[1]
		var d2: float = roads[r2].cum[k2]
		for dir2 in [1, -1]:
			if r2 == ri and dir2 == -dir: continue
			if roads[r2].oneway and dir2 < 0: continue
			if (dir2 > 0 and roads[r2].len - d2 < 8.0) or (dir2 < 0 and d2 < 8.0): continue
			var f_out = dir_at(r2, d2 + dir2 * 6.0) * dir2
			var ang = atan2(f_in.cross(f_out).y, f_in.dot(f_out))     # + = left
			var turn = "straight" if absf(ang) < 0.6 else ("left" if ang > 0 else "right")
			if not opts.has(turn): opts[turn] = {"road": r2, "dir": dir2, "d": d2, "turn": turn}
	return opts

func _k_on(ji: int, ri: int) -> int:
	for l in junctions[ji].legs:
		if l[0] == ri: return l[1]
	return 0

func random_exit(ji: int, ri: int, dir: int) -> Dictionary:
	var opts = _turn_options(ji, ri, dir)
	if opts.is_empty(): return {}
	# prefer exits that lead on to another junction (no dead ends / map edges where a car would vanish)
	var good = opts.values().filter(func(e): return _next_junction(e.road, e.d, e.dir).ji >= 0)
	var pool: Array = good if not good.is_empty() else opts.values()
	return pool[_rng.randi() % pool.size()]

# ---------------------------------------------------------------- keeping traffic around the player
## True when the player could see point p (inside the camera view and not far away). Cars are only ever
## moved, created or turned around where this is false, so nothing pops in or out in front of the player.
func seen(p: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	var c := _centre()
	if c.distance_to(p) < 30.0: return true            # right next to the player: mirrors / side windows
	if cam and cam.global_position.distance_to(c) < 40.0:
		return cam.global_position.distance_to(p) < 260.0 and cam.is_position_in_frustum(p)
	if player == null: return false
	var to := p - c                                     # camera not placed yet: use the car's view cone
	return to.length() < 260.0 and to.normalized().dot(player.global_transform.basis.z) > 0.3

func _centre() -> Vector3:
	return player.global_position if player else Vector3.ZERO

## Put an AI car somewhere 70..230 m from the player that the player can't see, on a road it can drive.
func relocate(c) -> bool:
	var centre := _centre()
	for attempt in 60:
		var ri: int = _rng.randi() % roads.size()
		var r: Dictionary = roads[ri]
		if RANK.get(r.cls, 0) < 1 or r.len < 30.0 or not CRUISE.has(r.cls): continue
		var d := _rng.randf_range(8.0, r.len - 8.0)
		var p := point_at(ri, d)
		var dist := p.distance_to(centre)
		if dist < 70.0 or dist > 230.0 or seen(p): continue
		var crowded := false
		for o in cars:
			if o != c and o.car.global_position.distance_to(p) < 14.0: crowded = true
		if crowded: continue
		c.road = ri; c.d = d; c.v = 0.0
		c.dir = 1 if r.oneway or _rng.randf() < 0.5 else -1
		c._stop_done.clear()
		c.cruise = CRUISE.get(r.cls, 9.0) * _rng.randf_range(0.85, 1.1)
		c.car.global_transform = lane_xform(ri, d, c.dir)
		return true
	return false

# ---------------------------------------------------------------- zebra crossing with pedestrians
class Zebra:
	var line: Dictionary
	var width: float
	var peds: Array = []
	var sys: TrafficSystem
	func _init(ln: Dictionary, road_w: float, s: TrafficSystem) -> void:
		line = ln; width = road_w; sys = s
		RoadPaint.zebra(s, ln, road_w)
		for i in 2: peds.append(_ped(i))
	func _ped(i: int) -> Dictionary:
		var f = Pedestrians.figure(sys._rng)
		sys.add_child(f.node)
		var side = 1.0 if i == 0 else -1.0
		return {"body": f.node, "parts": f.parts, "s": side * (width / 2.0 + 1.5), "dir": -side, "wait": 2.0 + i * 7.0, "phase": 0.0}
	func busy() -> bool:
		for p in peds:
			if absf(p.s) < width / 2.0 + 0.4: return true
		return false
	func update(dt: float, _player: Vehicle) -> void:
		var half = width / 2.0 + 1.5
		var centre = sys.point_at(line.road, line.d)
		for p in peds:
			Pedestrians.animate(p.parts, p.phase, 0.0 if p.wait > 0.0 else 0.45)
			if p.wait > 0.0:
				p.wait -= dt
			else:
				p.phase += dt * 5.5
				p.s += p.dir * 1.3 * dt
				if absf(p.s) >= half and signf(p.s) == p.dir:
					p.s = p.dir * half
					p.dir *= -1.0
					p.wait = randf_range(5.0, 14.0)
			var pos: Vector3 = centre + line.left * p.s
			pos.y = sys.world.height_at(pos.x, pos.z) + 0.15
			p.body.global_transform = Transform3D(Basis(Vector3.UP, line.h + (PI / 2.0 if p.dir > 0 else -PI / 2.0)), pos)

# ---------------------------------------------------------------- AI car
class AICar:
	var sys: TrafficSystem
	var car: Vehicle
	var road: int
	var dir: int
	var d: float
	var v = 0.0
	var cruise = 10.0
	var wait = 0.0
	var ignore_lights = false
	var hold = false              # scenario can stop it
	var lane_offset = 0.0         # extra sideways offset (ambulance drives near the centre line)
	var on_done = Callable()
	var recycle = false            # ordinary traffic: may be moved out of sight to stay near the player
	var _stop_done = {}
	func _init(s: TrafficSystem, ri: int, dir_: int, d_: float, id: String) -> void:
		sys = s; road = ri; dir = dir_; d = d_
		var specs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
		car = Vehicle.new()
		car.ai = true
		car.setup(id, specs.get(id, specs["sedan"]))
		car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		car.freeze = true
		car.engine_on = true; car.gear_mode = "D"; car.handbrake = false; car.lights = 1 if s.night else 0
		s.add_child(car)
		car.global_transform = s.lane_xform(road, d, dir)
		cruise = TrafficSystem.CRUISE.get(s.roads[road].cls, 9.0) * randf_range(0.85, 1.1)
	func update(dt: float) -> void:
		var r: Dictionary = sys.roads[road]
		var target = cruise if not hold else 0.0
		var xf = car.global_transform
		var fwd = xf.basis.z
		var stop_at = func(dist: float) -> void:
			target = minf(target, sqrt(maxf(0.0, 2.0 * 4.0 * (dist - 1.5))))
		# lights / stop signs / zebras on this road ahead
		for ln in sys.lines:
			if ln.road != road or ln.dir != dir: continue
			var ahead: float = (ln.d - d) * dir - car.spec.L / 2.0
			if ahead < -0.5 or ahead > 45.0: continue
			match ln.kind:
				"light":
					if not ignore_lights and ln.ref.state != "G" and not (ln.ref.state == "A" and ahead < 6.0): stop_at.call(ahead)
				"stop":
					var key = str(ln.d)
					if not _stop_done.has(key):
						stop_at.call(ahead)
						if ahead < 2.5 and v < 0.3:
							wait += dt
							if wait > 1.2:
								_stop_done[key] = true
								wait = 0.0
				"zebra":
					if ln.ref.busy(): stop_at.call(ahead)
		# vehicles ahead (other AI + player)
		for other in sys.cars:
			if other == self: continue
			_check_ahead(other.car, fwd, stop_at)
		if sys.player: _check_ahead(sys.player, fwd, stop_at)
		# slow down for junction turns
		var nj = sys._next_junction(road, d, dir)
		if nj.ji >= 0 and absf(nj.d - d) < 18.0: target = minf(target, 7.0)
		v = move_toward(v, target, dt * (2.5 if target > v else 7.0))
		var nd = d + v * dt * dir
		# reached a junction: maybe turn
		if nj.ji >= 0 and (nj.d - nd) * dir <= 0.0:
			var ex = sys.random_exit(nj.ji, road, dir)
			if not ex.is_empty() and (ex.road != road or randf() < 0.5):
				road = ex.road
				dir = ex.dir
				nd = ex.d + dir * 1.0
				_stop_done.clear()
				cruise = TrafficSystem.CRUISE.get(sys.roads[road].cls, 9.0) * randf_range(0.85, 1.1)
		# end of road (dead end or map edge): wait there until the player isn't looking, then carry on
		# somewhere else out of sight; never teleport or spin round in view
		if nd < 2.0 or nd > sys.roads[road].len - 2.0:
			if on_done.is_valid():
				on_done.call(); return
			nd = clampf(nd, 2.0, sys.roads[road].len - 2.0)
			v = 0.0
			if not sys.seen(car.global_position) and (not recycle or not sys.relocate(self)):
				if not sys.roads[road].oneway: dir = -dir
			if recycle: return
		d = nd
		var t = sys.lane_xform(road, d, dir)
		if lane_offset != 0.0: t.origin += t.basis.x * lane_offset
		car.global_transform = t
		car.speed = v
		for w in car.wheels: w.spin = v / w.r
	func _check_ahead(other: Vehicle, fwd: Vector3, stop_at: Callable) -> void:
		var rel = other.global_position - car.global_position
		var along = rel.dot(fwd)
		var lat = rel.dot(car.global_transform.basis.x)
		if along > 0.0 and along < 40.0 and absf(lat) < 2.2:
			stop_at.call(along - (car.spec.L + other.spec.L) / 2.0 - 1.0)
