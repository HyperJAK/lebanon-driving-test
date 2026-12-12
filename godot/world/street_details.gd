class_name StreetDetails
extends Node3D
## The clutter that makes a Lebanese street look lived in, generated from the map:
##  - cars parked half up on the kerb along residential streets (merged car models, MultiMesh, solid)
##  - the tangle of overhead electricity / generator cables across and along streets, with poles
##  - bushes, olive and pine trees scattered over the open ground between buildings
## Built after TrafficSystem so nothing is placed on stop lines, zebras or junctions.

const PARKED_CARS := ["taxi", "sedan", "picanto_mk1", "hatch", "sclass", "picanto"]
const CHUNK := 120.0

var world: OsmWorld
var traffic: TrafficSystem
var _rng := RandomNumberGenerator.new()
var _bld_grid := {}
var _no_parking := -1

## no_parking: a road to keep free of parked cars, where a scenario needs the space (-1 = none).
func build(w: OsmWorld, t: TrafficSystem, level: int, no_parking := -1) -> void:
	world = w; traffic = t
	_no_parking = no_parking
	_rng.seed = 5
	_index_buildings()
	_parked_cars(0.33 if level >= 2 else 0.18)
	_cables()
	if level >= 1: _scatter(9.0 if level >= 2 else 13.0)

# ---------------------------------------------------------------- helpers
func _index_buildings() -> void:
	for b in world.data.buildings:
		var poly := PackedVector2Array()
		for p in b.poly: poly.append(Vector2(p[0], p[1]))
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly: box = box.expand(p)
		for gx in range(floori(box.position.x / 20.0), floori(box.end.x / 20.0) + 1):
			for gz in range(floori(box.position.y / 20.0), floori(box.end.y / 20.0) + 1):
				var k := Vector2i(gx, gz)
				if not _bld_grid.has(k): _bld_grid[k] = []
				_bld_grid[k].append(poly)

func in_building(x: float, z: float, pad := 0.0) -> bool:
	var q := Vector2(x, z)
	for poly in _bld_grid.get(Vector2i(floori(x / 20.0), floori(z / 20.0)), []):
		if Geometry2D.is_point_in_polygon(q, poly): return true
		if pad > 0.0:
			for i in poly.size():
				if Geometry2D.get_closest_point_to_segment(q, poly[i], poly[(i + 1) % poly.size()]).distance_to(q) < pad: return true
	return false

func _near_line(p: Vector3, r: float) -> bool:
	for ln in traffic.lines:
		if Vector2(ln.x - p.x, ln.z - p.z).length() < r: return true
	return false

## The light version of a car (tools/cars/build_lite.gd) as one mesh, wheels included, for parked cars.
static func merged_car(id: String) -> ArrayMesh:
	var root: Node3D = (load("res://assets/cars/lite/%s.scn" % id) as PackedScene).instantiate()
	var surfaces := []
	for mi in root.get_children():
		var arr: Array = mi.mesh.surface_get_arrays(0)
		arr[Mesh.ARRAY_VERTEX] = mi.transform * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		arr[Mesh.ARRAY_NORMAL] = Transform3D(mi.transform.basis.orthonormalized()) * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array)
		surfaces.append(arr)
	root.free()
	return MeshUtil.join(surfaces, [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2])

# ---------------------------------------------------------------- parked cars
## Nobody parks in a bend: the car would stand across the lane.
func _in_bend(ri: int, d: float) -> bool:
	return traffic.dir_at(ri, d - 8.0).angle_to(traffic.dir_at(ri, d + 8.0)) > 0.22

## Would a car here reach more than a hand's width into the lane, of this or any other road?
func _juts_out(p: Vector3, f: Vector3, left: Vector3, s: Dictionary) -> bool:
	for z in [-0.5, -0.25, 0.0, 0.25, 0.5]:
		for x in [-0.5, 0.5]:
			if world.on_road(p + f * s.L * z + left * s.W * x, -1, -0.4): return true
	return false

## Corners stay free, so there is room to turn and to see.
func _near_corner(r: Dictionary, d: float, half: float) -> bool:
	for jk in r.jk:
		var j: Dictionary = traffic.junctions[jk[1]]
		if j.deg >= 3 and absf(r.cum[jk[0]] - d) < j.r + half + 9.0: return true
	return false

func _parked_cars(chance: float) -> void:
	var specs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var per_type := {}
	var paints := {}
	var body := StaticBody3D.new(); body.add_to_group("obstacle"); add_child(body)
	for ri in world.data.roads.size():
		var r: Dictionary = world.data.roads[ri]
		if ri == _no_parking or not r.walk or float(r.w) < 6.5 or not (r["class"] in ["residential", "tertiary", "unclassified", "secondary", "living_street"]): continue
		var tr: Dictionary = traffic.roads[ri]
		var w: float = r.w
		for side in [-1.0, 1.0]:
			var d := 6.0
			while d < tr.len - 6.0:
				var id: String = PARKED_CARS[_rng.randi() % PARKED_CARS.size()]
				var s: Dictionary = specs[id]
				var step: float = s.L + _rng.randf_range(0.8, 2.5)
				if _rng.randf() < chance:
					var c: Vector3 = traffic.point_at(ri, d)
					var f: Vector3 = traffic.dir_at(ri, d)
					var left := Vector3(f.z, 0, -f.x)
					var p: Vector3 = c + left * side * (w / 2.0 + 0.8)       # mostly up on the kerb, Lebanese style
					var ends_ok := not world.on_road(p + f * s.L * 0.5, ri, 2.5) and not world.on_road(p - f * s.L * 0.5, ri, 2.5)
					if ends_ok and not _in_bend(ri, d) and not _juts_out(p, f, left, s) and not _near_corner(tr, d, s.L * 0.5) and not _near_line(p, 16.0) and not in_building(p.x, p.z, 0.6):
						var flip := 0.0 if _rng.randf() < 0.75 else PI     # most park facing the traffic flow of their side
						var yaw := atan2(f.x, f.z) + (PI if side > 0 else 0.0) + flip
						var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, side * 0.05)
						var xf := Transform3D(basis, Vector3(p.x, world.height_at(p.x, p.z) + 0.07, p.z))
						if not per_type.has(id): per_type[id] = []; paints[id] = []
						per_type[id].append(xf)
						paints[id].append(Vehicle.street_paint(id, _rng))
						var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
						bs.size = Vector3(s.W * 0.95, s.H * 0.7, s.L * 0.95); cs.shape = bs
						cs.transform = xf.translated_local(Vector3(0, s.H * 0.4, 0)); body.add_child(cs)
				d += step
	# a two-box body + cabin casts the shadow: cheaper than drawing the car again for every shadow cascade
	for id in per_type:
		MeshUtil.chunked(self, merged_car(id), per_type[id], paints[id], 260.0, false, 60.0, false, 0.0, true, Vehicle.parked_mat())
		MeshUtil.chunked(self, _shadow_proxy(specs[id]), per_type[id], [], 160.0, true, CHUNK, true)

## Shadow caster for a parked car: lower body box plus a narrower cabin box, sized from the car spec.
static func _shadow_proxy(s: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	for b in [[Vector3(s.W * 0.94, s.H * 0.5, s.L * 0.94), s.H * 0.3], [Vector3(s.W * 0.8, s.H * 0.42, s.L * 0.5), s.H * 0.74]]:
		var bm := BoxMesh.new(); bm.size = b[0]
		st.append_from(bm, 0, Transform3D(Basis(), Vector3(0, b[1], -s.L * 0.04)))
	return st.commit()

# ---------------------------------------------------------------- overhead cables
func _cables() -> void:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var poles: Array = []
	for ri in world.data.roads.size():
		var r: Dictionary = world.data.roads[ri]
		if not r.walk: continue
		var tr: Dictionary = traffic.roads[ri]
		var w: float = r.w
		var prev_top := Vector3.INF
		var d := _rng.randf_range(5.0, 20.0)
		while d < tr.len - 5.0:
			var c: Vector3 = traffic.point_at(ri, d)
			var f: Vector3 = traffic.dir_at(ri, d)
			var left := Vector3(f.z, 0, -f.x)
			var pp: Vector3 = c + left * (w / 2.0 + 2.6)
			if not world.on_road(pp, -1, 0.5) and not in_building(pp.x, pp.z, 0.3):
				var g := world.height_at(pp.x, pp.z)
				var top := Vector3(pp.x, g + 8.2, pp.z)
				poles.append(Transform3D(Basis(), Vector3(pp.x, g, pp.z)))
				# bundle across the street to the facades on the other side
				var far: Vector3 = c - left * (w / 2.0 + 4.0 + _rng.randf_range(0.0, 2.0))
				var fg := world.height_at(far.x, far.z)
				for i in _rng.randi_range(2, 5):
					var a := top + Vector3(0, -0.25 * i, 0) + f * _rng.randf_range(-0.3, 0.3)
					var b := Vector3(far.x, fg + _rng.randf_range(5.5, 8.0), far.z) + f * _rng.randf_range(-1.5, 1.5)
					_wire(st, a, b, _rng.randf_range(0.3, 1.1))
				# along the street from the previous pole
				if prev_top != Vector3.INF and prev_top.distance_to(top) < 45.0:
					for i in _rng.randi_range(2, 4):
						_wire(st, prev_top + Vector3(0, -0.2 * i, 0), top + Vector3(0, -0.2 * i, 0), _rng.randf_range(0.4, 1.0))
				prev_top = top
			d += _rng.randf_range(24.0, 34.0)
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.04, 0.04, 0.04); m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.index()
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var pm := CylinderMesh.new(); pm.top_radius = 0.09; pm.bottom_radius = 0.14; pm.height = 8.4; pm.radial_segments = 6
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color(0.55, 0.54, 0.5); pmat.roughness = 0.9; pm.material = pmat
	var xs: Array = []
	var body := StaticBody3D.new(); body.add_to_group("obstacle"); add_child(body)
	for p in poles:
		xs.append(p.translated(Vector3(0, 4.2, 0)))
		var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = 0.14; sh.height = 8.4
		cs.shape = sh; cs.transform = p.translated(Vector3(0, 4.2, 0)); body.add_child(cs)
	MeshUtil.chunked(self, pm, xs)

## A sagging cable from a to b (catenary-like parabola), as two crossed thin strips.
func _wire(st: SurfaceTool, a: Vector3, b: Vector3, sag: float) -> void:
	const N := 10
	const T := 0.022
	var side := (b - a).cross(Vector3.UP).normalized() * T
	var pts: Array = []
	for i in N + 1:
		var t := float(i) / N
		pts.append(a.lerp(b, t) - Vector3.UP * sag * 4.0 * t * (1.0 - t))
	for i in N:
		var p0: Vector3 = pts[i]; var p1: Vector3 = pts[i + 1]
		for o in [side, Vector3.UP * T]:
			st.set_normal(Vector3.UP)
			for v in [p0 - o, p0 + o, p1 + o, p0 - o, p1 + o, p1 - o]: st.add_vertex(v)

# ---------------------------------------------------------------- vegetation on open ground
func _scatter(spacing: float) -> void:
	var t: Dictionary = world.terrain
	var x0: float = t.x0; var z0: float = t.z0
	var x1: float = x0 + (t.nx - 1) * t.cell; var z1: float = z0 + (t.nz - 1) * t.cell
	var bushes: Array = []; var bush_cols: Array = []
	var olives: Array = []; var pines: Array = []; var cypresses: Array = []
	var z := z0 + 4.0
	while z < z1 - 4.0:
		var x := x0 + 4.0
		while x < x1 - 4.0:
			var px := x + _rng.randf_range(-spacing, spacing) * 0.45
			var pz := z + _rng.randf_range(-spacing, spacing) * 0.45
			var dense := vnoise(px * 0.012, pz * 0.012)
			var roll := _rng.randf()
			if roll < 0.15 + dense * 0.5 and not world.on_road(Vector3(px, 0, pz), -1, 3.4) and not in_building(px, pz, 1.5):
				var y := world.height_at(px, pz)
				var b := Basis(Vector3.UP, _rng.randf() * TAU)
				var kind := _rng.randf()
				if kind < 0.62:
					var s := _rng.randf_range(0.5, 1.3)
					bushes.append(Transform3D(b.scaled(Vector3(s, s * _rng.randf_range(0.6, 0.9), s)), Vector3(px, y + 0.2 * s, pz)))
					bush_cols.append(Color.from_hsv(_rng.randf_range(0.16, 0.27), _rng.randf_range(0.35, 0.65), _rng.randf_range(0.5, 0.85)))
				elif kind < 0.84:
					olives.append(Transform3D(b.scaled(Vector3.ONE * _rng.randf_range(0.6, 1.0)), Vector3(px, y, pz)))
				elif kind < 0.9:
					cypresses.append(Transform3D(b.scaled(Vector3.ONE * _rng.randf_range(0.8, 1.4)), Vector3(px, y, pz)))
				else:
					pines.append(Transform3D(b.scaled(Vector3.ONE * _rng.randf_range(0.8, 1.3)), Vector3(px, y, pz)))
			x += spacing
		z += spacing
	MeshUtil.chunked(self, Foliage.mesh("bush"), bushes, bush_cols, 260.0, false, 60.0)
	MeshUtil.chunked(self, Foliage.mesh("olive"), olives, [], 420.0, true, 60.0)
	MeshUtil.chunked(self, Foliage.mesh("pine"), pines, [], 480.0, true, 60.0)
	MeshUtil.chunked(self, Foliage.mesh("cypress"), cypresses, [], 420.0, true, 60.0)

func vnoise(x: float, z: float) -> float:
	var i := Vector2(floorf(x), floorf(z)); var f := Vector2(x - i.x, z - i.y)
	var h := func(p: Vector2) -> float: return fposmod(sin(p.dot(Vector2(127.1, 311.7))) * 43758.5453, 1.0)
	var u := f * f * (Vector2(3, 3) - 2.0 * f)
	return lerpf(lerpf(h.call(i), h.call(i + Vector2(1, 0)), u.x), lerpf(h.call(i + Vector2(0, 1)), h.call(i + Vector2(1, 1)), u.x), u.y)
