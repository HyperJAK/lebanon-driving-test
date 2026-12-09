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

func build(w: OsmWorld, t: TrafficSystem, level: int) -> void:
	world = w; traffic = t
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

## Instances split into map chunks so far-away ones are culled (visibility range per chunk).
func _chunked(mesh: Mesh, xforms: Array, colors: Array = [], range_end := 380.0, shadows := true) -> void:
	var groups := {}
	for i in xforms.size():
		var o: Vector3 = xforms[i].origin
		var k := Vector2i(floori(o.x / CHUNK), floori(o.z / CHUNK))
		if not groups.has(k): groups[k] = [[], []]
		groups[k][0].append(xforms[i])
		if colors.size(): groups[k][1].append(colors[i])
	for k in groups:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = colors.size() > 0
		mm.mesh = mesh
		mm.instance_count = groups[k][0].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, groups[k][0][i])
			if mm.use_colors: mm.set_instance_color(i, groups[k][1][i])
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
		mmi.visibility_range_end = range_end
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)

## One mesh holding every surface of a car model (body + wheels), for cheap MultiMesh parked cars.
static func merged_car(path: String) -> ArrayMesh:
	var root: Node3D = (load(path) as PackedScene).instantiate()
	var out := ArrayMesh.new()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != root:
			if n is Node3D: xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(i)
			for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3, Mesh.ARRAY_TANGENT]: arr[ci] = null
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for k in v.size(): v[k] = xf * v[k]
			arr[Mesh.ARRAY_VERTEX] = v
			if arr[Mesh.ARRAY_NORMAL] != null:
				var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				for k in nn.size(): nn[k] = (xf.basis * nn[k]).normalized()
				arr[Mesh.ARRAY_NORMAL] = nn
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var m := mesh.surface_get_material(i)
			if m and m.resource_name.begins_with("GLASS"): m = Vehicle._glass_mat()
			out.surface_set_material(out.get_surface_count() - 1, m)
	root.free()
	return out

# ---------------------------------------------------------------- parked cars
func _parked_cars(chance: float) -> void:
	var specs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var per_type := {}
	var body := StaticBody3D.new(); body.add_to_group("obstacle"); add_child(body)
	for ri in world.data.roads.size():
		var r: Dictionary = world.data.roads[ri]
		if not r.walk or float(r.w) < 6.5 or not (r["class"] in ["residential", "tertiary", "unclassified", "secondary", "living_street"]): continue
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
					var p: Vector3 = c + left * side * (w / 2.0 + 0.6)       # mostly up on the kerb, Lebanese style
					var ends_ok := not world.on_road(p + f * s.L * 0.5, ri, 2.5) and not world.on_road(p - f * s.L * 0.5, ri, 2.5)
					if ends_ok and not _near_line(p, 16.0) and not in_building(p.x, p.z, 0.6):
						var flip := 0.0 if _rng.randf() < 0.75 else PI     # most park facing the traffic flow of their side
						var yaw := atan2(f.x, f.z) + (PI if side > 0 else 0.0) + flip
						var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, side * 0.05)
						var xf := Transform3D(basis, Vector3(p.x, world.height_at(p.x, p.z) + 0.07, p.z))
						if not per_type.has(id): per_type[id] = []
						per_type[id].append(xf)
						var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
						bs.size = Vector3(s.W * 0.95, s.H * 0.7, s.L * 0.95); cs.shape = bs
						cs.transform = xf.translated_local(Vector3(0, s.H * 0.4, 0)); body.add_child(cs)
				d += step
	for id in per_type:
		_chunked(merged_car(specs[id].model), per_type[id], [], 260.0)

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
	_chunked(pm, xs)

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
	var olives: Array = []; var pines: Array = []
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
					bush_cols.append(Color.from_hsv(_rng.randf_range(0.17, 0.27), _rng.randf_range(0.35, 0.6), _rng.randf_range(0.22, 0.4)))
				elif kind < 0.84:
					olives.append(Transform3D(b.scaled(Vector3.ONE * _rng.randf_range(0.6, 1.0)), Vector3(px, y, pz)))
				else:
					pines.append(Transform3D(b.scaled(Vector3.ONE * _rng.randf_range(0.8, 1.3)), Vector3(px, y, pz)))
			x += spacing
		z += spacing
	var bm := SphereMesh.new(); bm.radius = 0.9; bm.height = 1.6; bm.radial_segments = 8; bm.rings = 4
	var bmat := StandardMaterial3D.new(); bmat.vertex_color_use_as_albedo = true; bmat.roughness = 1.0; bm.material = bmat
	_chunked(bm, bushes, bush_cols, 300.0, false)
	_chunked(_olive(), olives, [], 420.0)
	_chunked(_pine(), pines, [], 480.0)

func vnoise(x: float, z: float) -> float:
	var i := Vector2(floorf(x), floorf(z)); var f := Vector2(x - i.x, z - i.y)
	var h := func(p: Vector2) -> float: return fposmod(sin(p.dot(Vector2(127.1, 311.7))) * 43758.5453, 1.0)
	var u := f * f * (Vector2(3, 3) - 2.0 * f)
	return lerpf(lerpf(h.call(i), h.call(i + Vector2(1, 0)), u.x), lerpf(h.call(i + Vector2(0, 1)), h.call(i + Vector2(1, 1)), u.x), u.y)

func _olive() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := StandardMaterial3D.new(); bark.albedo_color = Color(0.33, 0.29, 0.24); bark.roughness = 1.0
	var trunk := CylinderMesh.new(); trunk.top_radius = 0.12; trunk.bottom_radius = 0.24; trunk.height = 1.8; trunk.radial_segments = 6
	st.set_material(bark); st.append_from(trunk, 0, Transform3D(Basis(Vector3.FORWARD, 0.12), Vector3(0, 0.9, 0)))
	var mesh := st.commit()
	var st2 := SurfaceTool.new(); st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaf := StandardMaterial3D.new(); leaf.albedo_color = Color(0.36, 0.42, 0.3); leaf.roughness = 0.95
	st2.set_material(leaf)
	for blob in [[Vector3(0.1, 2.3, 0), 1.5], [Vector3(-0.8, 2.0, 0.4), 1.0], [Vector3(0.7, 2.1, -0.5), 1.1]]:
		var sm := SphereMesh.new(); sm.radius = blob[1]; sm.height = blob[1] * 1.3; sm.radial_segments = 8; sm.rings = 4
		st2.append_from(sm, 0, Transform3D(Basis(), blob[0]))
	return st2.commit(mesh)

func _pine() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := StandardMaterial3D.new(); bark.albedo_color = Color(0.3, 0.2, 0.13); bark.roughness = 1.0
	var trunk := CylinderMesh.new(); trunk.top_radius = 0.1; trunk.bottom_radius = 0.22; trunk.height = 7.0; trunk.radial_segments = 6
	st.set_material(bark); st.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, 3.5, 0)))
	var mesh := st.commit()
	var st2 := SurfaceTool.new(); st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaf := StandardMaterial3D.new(); leaf.albedo_color = Color(0.13, 0.25, 0.13); leaf.roughness = 0.95
	st2.set_material(leaf)
	# Mediterranean stone pine: umbrella-shaped crown on a tall trunk
	for blob in [[Vector3(0, 7.2, 0), 2.6, 1.6], [Vector3(1.0, 6.8, 0.6), 1.6, 1.1], [Vector3(-1.1, 6.9, -0.4), 1.7, 1.1]]:
		var sm := SphereMesh.new(); sm.radius = blob[1]; sm.height = blob[2]; sm.radial_segments = 10; sm.rings = 4
		st2.append_from(sm, 0, Transform3D(Basis(), blob[0]))
	return st2.commit(mesh)
