class_name CircuitWorld
extends Node3D
## The Lebanese practical-exam circuit (layout from the YallaDrive procedure image).
## x = east, z = south, heading 180 = north. Route: start -> crossing 1 -> angled parking -> crossing 2 ->
## U-turn box -> zigzag -> parallel parking -> finish. All numbers in C are editable.

const C := {
	"start": {"x": 0.0, "z": 6.0, "h": 180.0},
	"stop1": {"x": 0.0, "z": -25.0, "h": PI, "hw": 3.5},
	"angled": {"open": [[25.0, -52.0], [29.0, -52.0]], "depth": 6.0, "dir": [-0.7071, 0.7071]},
	"stop2": {"x": 34.0, "z": -55.5, "h": PI / 2, "hw": 3.5},
	"uturn": {"x0": 52.0, "x1": 64.0, "z0": -62.0, "z1": -49.0},
	"uturn_exit": {"x": 48.5, "z": -46.0, "h": 0.0, "hw": 3.5},
	"zigzag": {"cones": [[48.5, -38.0], [48.5, -30.0], [48.5, -22.0]], "start_z": -42.0, "end_z": -17.0},
	"parallel": {"x0": 42.2, "x1": 45.0, "z0": -11.6, "z1": -3.9},
	"finish_line": {"x": 48.5, "z": 0.0, "h": 0.0, "hw": 3.5},
	"exit_z": 12.0,
}
var boundaries: Array = []   # [Vector2 a, Vector2 b]
var cones: Array = []        # RigidBody3D
var stop_lines = {"stop1": C.stop1, "stop2": C.stop2, "finish": C.finish_line}
var _paint: SurfaceTool
var _asphalt: SurfaceTool

func height_at(_x: float, _z: float) -> float: return 0.0
func speed_limit_at(_p: Vector3) -> float: return 20.0

func build() -> void:
	_paint = SurfaceTool.new(); _paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	_asphalt = SurfaceTool.new(); _asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var A: Dictionary = C.angled
	var U: Dictionary = C.uturn
	var P: Dictionary = C.parallel
	var far = func(p: Array) -> Array: return [p[0] + A.dir[0] * A.depth, p[1] + A.dir[1] * A.depth]
	var bay_far = [far.call(A.open[0]), far.call(A.open[1])]
	# ground: grass all around, light asphalt yard, darker lanes
	var ground = StaticBody3D.new()
	var plane = CollisionShape3D.new(); plane.shape = WorldBoundaryShape3D.new(); ground.add_child(plane); add_child(ground)
	_plane(Vector2(400, 400), Vector2(30, -25), _mat("sparse_grass", 6.0, Color(0.8, 0.85, 0.68)), -0.02)
	_plane(Vector2(86, 92), Vector2(31, -24), _mat("aerial_asphalt_01", 7.0, Color(0.5, 0.5, 0.52)), 0.0)
	_ribbon(_asphalt, [[0, 14], [0, -45]], 7.0, 0.005)
	_ribbon(_asphalt, Geo.arc(10.5, -45, 10.5, 180, 270, 10), 7.0, 0.005)
	_ribbon(_asphalt, [[10.5, -55.5], [52, -55.5]], 7.0, 0.005)
	_ribbon(_asphalt, [[48.5, -59], [48.5, 18]], 7.0, 0.005)
	_poly(_asphalt, [[U.x0, U.z0], [U.x1, U.z0], [U.x1, U.z1], [U.x0, U.z1]], 0.005)
	_poly(_asphalt, [A.open[0], A.open[1], bay_far[1], bay_far[0]], 0.005)
	_poly(_asphalt, [[P.x0, P.z0], [P.x1, P.z0], [P.x1, P.z1], [P.x0, P.z1]], 0.005)
	# boundary lines (touch = -6, cross = eliminated)
	var outer = [[-3.5, 14], [-3.5, -45]] + Geo.arc(10.5, -45, 14, 180, 270, 14) + [[U.x0, -59], [U.x0, U.z0], [U.x1, U.z0], [U.x1, U.z1], [52, U.z1], [52, 18]]
	_boundary(outer)
	_boundary([[3.5, 14], [3.5, -45]] + Geo.arc(10.5, -45, 7, 180, 270, 10) + [[A.open[0][0], -52]])
	_boundary([A.open[0], bay_far[0], bay_far[1], A.open[1]])
	_boundary([[A.open[1][0], -52], [45, -52], [45, P.z0]])
	_boundary([[45, P.z0], [P.x0, P.z0], [P.x0, P.z1], [45, P.z1]])
	_boundary([[45, P.z1], [45, 18]])
	_boundary([[-3.5, 14], [3.5, 14]])
	# markings
	_ribbon(_paint, [[-1.6, 10], [-1.6, 2]], 0.15, 0.02); _ribbon(_paint, [[1.6, 10], [1.6, 2]], 0.15, 0.02)
	_text("START", 0, 11.5, 180)
	_ribbon(_paint, [[-3.5, -25], [3.5, -25]], 0.4, 0.02); _zebra(0, -28.5, 180, 7.0); _text("STOP", 0, -21.5, 180)
	_ribbon(_paint, [[34, -59], [34, -52]], 0.4, 0.02); _zebra(37, -55.5, 90, 7.0)
	_ribbon(_paint, [[45, 0], [52, 0]], 0.4, 0.02)
	_text("FINISH", 48.5, 14, 0)
	for x in range(45, 52): _ribbon(_paint, [[x + 0.1, -46], [x + 0.5, -46]], 0.08, 0.02)
	# cones
	for p in A.open: _cone(p[0], p[1] + 0.25)
	_cone(45.4, -46.5); _cone(51.6, -46.5)
	for p in C.zigzag.cones: _cone(p[0], p[1])
	_cone(45.35, P.z0); _cone(45.35, P.z1); _cone(P.x0 - 0.3, P.z0 - 0.3)
	_commit(_asphalt, _mat("aerial_asphalt_01", 7.0, Color(0.33, 0.33, 0.35)))
	_commit(_paint, _flat(Color(0.93, 0.93, 0.9)))
	# scenery: examiner booth, trees, fence
	_box(Vector3(8, 3.2, 6), Vector3(20, 1.6, -20), Color(0.91, 0.88, 0.81))
	_box(Vector3(6, 4, 10), Vector3(-18, 2, 2), Color(0.85, 0.82, 0.77))
	var trees: Array = []
	for x in range(-20, 85, 9): trees.append(Vector3(x, 0, -80)); trees.append(Vector3(x, 0, 32))
	for z in range(-70, 26, 10): trees.append(Vector3(-25, 0, z)); trees.append(Vector3(85, 0, z))
	for t in trees: _tree(t)

func _mat(tex: String, scale: float, tint: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	var base = "res://assets/textures/" + tex
	m.albedo_texture = load(base + "_diff.jpg"); m.albedo_color = tint
	m.normal_enabled = true; m.normal_texture = load(base + "_nor.jpg")
	m.roughness_texture = load(base + "_arm.jpg"); m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.uv1_triplanar = true; m.uv1_world_triplanar = true; m.uv1_scale = Vector3.ONE / scale
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _flat(c: Color) -> StandardMaterial3D:
	var m = StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.7; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _plane(size: Vector2, center: Vector2, m: Material, y: float) -> void:
	var mi = MeshInstance3D.new(); var pm = PlaneMesh.new(); pm.size = size; mi.mesh = pm
	mi.material_override = m; mi.position = Vector3(center.x, y, center.y); add_child(mi)

func _ribbon(st: SurfaceTool, pts: Array, width: float, y: float) -> void:
	for k in pts.size() - 1:
		var a = Vector3(pts[k][0], y, pts[k][1]); var b = Vector3(pts[k + 1][0], y, pts[k + 1][1])
		var d = (b - a).normalized(); var side = Vector3(d.z, 0, -d.x) * width * 0.5
		st.set_normal(Vector3.UP)
		for v in [a + side, b + side, a - side, b + side, b - side, a - side]: st.add_vertex(v)

func _poly(st: SurfaceTool, poly: Array, y: float) -> void:
	var p2 = PackedVector2Array()
	for p in poly: p2.append(Vector2(p[0], p[1]))
	for i in Geometry2D.triangulate_polygon(p2):
		st.set_normal(Vector3.UP); st.add_vertex(Vector3(p2[i].x, y, p2[i].y))

func _boundary(pts: Array) -> void:
	_ribbon(_paint, pts, 0.15, 0.02)
	for k in pts.size() - 1:
		boundaries.append([Vector2(pts[k][0], pts[k][1]), Vector2(pts[k + 1][0], pts[k + 1][1])])

func _zebra(x: float, z: float, h_deg: float, road_w: float) -> void:
	var h = deg_to_rad(h_deg)
	var f = Vector2(sin(h), cos(h)); var r = Vector2(f.y, -f.x)
	var o = -road_w / 2.0 + 0.5
	while o <= road_w / 2.0 - 0.4:
		var c = Vector2(x, z) + r * o
		_ribbon(_paint, [[c.x - f.x * 2, c.y - f.y * 2], [c.x + f.x * 2, c.y + f.y * 2]], 0.5, 0.02)
		o += 1.0

func _text(t: String, x: float, z: float, h_deg: float) -> void:
	var l = Label3D.new()
	l.text = t; l.font_size = 220; l.pixel_size = 0.01; l.outline_size = 0
	l.modulate = Color(0.95, 0.95, 0.93); l.shaded = true
	l.rotation_degrees = Vector3(-90, h_deg - 180, 0)
	l.position = Vector3(x, 0.03, z)
	add_child(l)

func _cone(x: float, z: float) -> void:
	var b = RigidBody3D.new(); b.mass = 2.5
	var cs = CollisionShape3D.new(); var sh = CylinderShape3D.new(); sh.radius = 0.17; sh.height = 0.72
	cs.shape = sh; cs.position.y = 0.36
	var mi = MeshInstance3D.new(); var cm = CylinderMesh.new()
	cm.top_radius = 0.025; cm.bottom_radius = 0.19; cm.height = 0.7; cm.radial_segments = 14
	mi.mesh = cm; mi.position.y = 0.37
	var m = StandardMaterial3D.new(); m.albedo_color = Color(1.0, 0.28, 0.05); m.roughness = 0.5; mi.material_override = m
	var band = MeshInstance3D.new(); var bm = CylinderMesh.new(); bm.top_radius = 0.1; bm.bottom_radius = 0.12; bm.height = 0.12
	band.mesh = bm; band.position.y = 0.42; band.material_override = _flat(Color.WHITE)
	var base = MeshInstance3D.new(); var bb = BoxMesh.new(); bb.size = Vector3(0.4, 0.04, 0.4); base.mesh = bb; base.position.y = 0.02
	base.material_override = _flat(Color(0.12, 0.12, 0.12))
	b.add_child(cs); b.add_child(mi); b.add_child(band); b.add_child(base)
	b.position = Vector3(x, 0.0, z)
	b.set_meta("home", b.position)
	add_child(b); cones.append(b)

func _box(size: Vector3, pos: Vector3, c: Color) -> void:
	var b = StaticBody3D.new(); b.add_to_group("obstacle")
	var cs = CollisionShape3D.new(); var sh = BoxShape3D.new(); sh.size = size; cs.shape = sh
	var mi = MeshInstance3D.new(); var bm = BoxMesh.new(); bm.size = size; mi.mesh = bm; mi.material_override = _flat(c)
	b.add_child(cs); b.add_child(mi); b.position = pos; add_child(b)

func _tree(p: Vector3) -> void:
	var mi = MeshInstance3D.new(); var sm = SphereMesh.new(); sm.radius = 1.8; sm.height = 3.2; mi.mesh = sm
	mi.material_override = _flat(Color(0.2, 0.32, 0.15)); mi.position = p + Vector3.UP * 3.6; add_child(mi)
	var tr = MeshInstance3D.new(); var cm = CylinderMesh.new(); cm.top_radius = 0.15; cm.bottom_radius = 0.22; cm.height = 2.4
	tr.mesh = cm; tr.material_override = _flat(Color(0.3, 0.22, 0.15)); tr.position = p + Vector3.UP * 1.2; add_child(tr)

func _commit(st: SurfaceTool, m: Material) -> void:
	var mi = MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
