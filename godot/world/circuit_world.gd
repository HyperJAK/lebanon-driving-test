class_name CircuitWorld
extends Node3D
## The Lebanese practical-exam circuit (layout from the YallaDrive procedure image).
## x = east, z = south, heading 180 = north. Route: start -> crossing 1 -> angled parking -> crossing 2 ->
## U-turn box -> zigzag -> parallel parking -> finish. The bays, the cone gaps and the U-turn box are sized for the
## car that takes the exam (call fit() before build()), so every car can do every exercise.

static var C := layout({})

static func fit(spec: Dictionary) -> void: C = layout(spec)

## All positions and sizes of the circuit for a car (spec = its entry in cars.json).
static func layout(spec: Dictionary) -> Dictionary:
	var L: float = spec.get("L", 3.6)
	var W: float = spec.get("W", 1.6)
	var more := maxf(L - 3.6, 0.0)                     # how much longer than a small hatchback
	var turn: float = float(spec.get("wheelbase", 2.4)) / tan(deg_to_rad(spec.get("steerMax", 36.0)))    # tightest radius
	var open := maxf(4.0, (W + 1.25) * sqrt(2.0))      # the 45 degree bay: its mouth along the lane...
	var depth := maxf(6.0, L + W + 0.9)                # ...and how deep it goes
	var gap := maxf(8.0, PI * sqrt((W * 0.5 + 0.52) * 1.75 * turn))     # between zigzag cones
	var first := -38.0 + more * 2.2                    # room to straighten up after the U-turn exit
	var last := first + gap * 2.0
	var pz := last + 10.4 + more * 0.5                 # parallel bay: from pz to pz + plen
	var plen := maxf(7.7, L + 4.1)
	var fin := pz + plen + 3.9 + more * 1.5
	return {
		"start": {"x": 0.0, "z": 6.0, "h": 180.0},
		"stop1": {"x": 0.0, "z": -25.0, "h": PI, "hw": 3.5},
		"angled": {"open": [[20.0, -52.0], [20.0 + open, -52.0]], "depth": depth, "dir": [-0.7071, 0.7071]},
		"stop2": {"x": 34.0, "z": -55.5, "h": PI / 2, "hw": 3.5},
		"uturn": {"x0": 52.0, "x1": 64.0 + more, "z0": -62.0 - more * 0.5, "z1": -49.0},
		"uturn_exit": {"x": 48.5, "z": -46.0, "h": 0.0, "hw": 3.5},
		"zigzag": {"cones": [[48.5, first], [48.5, first + gap], [48.5, last]], "start_z": first - 4.0, "end_z": last + 5.0},
		"parallel": {"x0": 45.0 - (W + 1.2), "x1": 45.0, "z0": pz, "z1": pz + plen},
		"finish_line": {"x": 48.5, "z": fin, "h": 0.0, "hw": 3.5},
		"exit_z": fin + 12.0,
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
	var fin: float = C.finish_line.z
	var south := fin + 18.0                            # where the last lane ends
	_plane(Vector2(88, 76 + south), Vector2(32, (south - 68.0) * 0.5), _road(Color(0.62, 0.62, 0.63)), 0.0)
	_ribbon(_asphalt, [[0, 14], [0, -45]], 7.0, 0.005)
	_ribbon(_asphalt, Geo.arc(10.5, -45, 10.5, 180, 270, 10), 7.0, 0.005)
	_ribbon(_asphalt, [[10.5, -55.5], [52, -55.5]], 7.0, 0.005)
	_ribbon(_asphalt, [[48.5, -59], [48.5, south]], 7.0, 0.005)
	_poly(_asphalt, [[U.x0, U.z0], [U.x1, U.z0], [U.x1, U.z1], [U.x0, U.z1]], 0.005)
	_poly(_asphalt, [A.open[0], A.open[1], bay_far[1], bay_far[0]], 0.005)
	_poly(_asphalt, [[P.x0, P.z0], [P.x1, P.z0], [P.x1, P.z1], [P.x0, P.z1]], 0.005)
	# boundary lines (touch = -6, cross = eliminated)
	var outer = [[-3.5, 14], [-3.5, -45]] + Geo.arc(10.5, -45, 14, 180, 270, 14) + [[U.x0, -59], [U.x0, U.z0], [U.x1, U.z0], [U.x1, U.z1], [52, U.z1], [52, south]]
	_boundary(outer)
	_boundary([[3.5, 14], [3.5, -45]] + Geo.arc(10.5, -45, 7, 180, 270, 10) + [[A.open[0][0], -52]])
	_boundary([A.open[0], bay_far[0], bay_far[1], A.open[1]])
	_boundary([[A.open[1][0], -52], [45, -52], [45, P.z0]])
	_boundary([[45, P.z0], [P.x0, P.z0], [P.x0, P.z1], [45, P.z1]])
	_boundary([[45, P.z1], [45, south]])
	_boundary([[-3.5, 14], [3.5, 14]])
	# markings
	_ribbon(_paint, [[-1.6, 10], [-1.6, 2]], 0.15, 0.02); _ribbon(_paint, [[1.6, 10], [1.6, 2]], 0.15, 0.02)
	_text("START", 0, 11.5, 180)
	_ribbon(_paint, [[-3.5, -25], [3.5, -25]], 0.4, 0.02); _zebra(0, -28.5, 180, 7.0); _text("STOP", 0, -21.5, 180)
	_ribbon(_paint, [[34, -59], [34, -52]], 0.4, 0.02); _zebra(37, -55.5, 90, 7.0)
	_ribbon(_paint, [[45, fin], [52, fin]], 0.4, 0.02)
	_text("FINISH", 48.5, fin + 14.0, 0)
	for x in range(45, 52): _ribbon(_paint, [[x + 0.1, -46], [x + 0.5, -46]], 0.08, 0.02)
	# cones
	for p in A.open: _cone(p[0], p[1] + 0.25)
	_cone(45.4, -46.5); _cone(51.6, -46.5)
	for p in C.zigzag.cones: _cone(p[0], p[1])
	_cone(45.35, P.z0); _cone(45.35, P.z1); _cone(P.x0 - 0.3, P.z0 - 0.3)
	_commit(_asphalt, _road(Color(0.42, 0.42, 0.44)))
	var line_paint := ShaderMaterial.new(); line_paint.shader = load("res://world/shaders/paint.gdshader")
	line_paint.set_shader_parameter("wear", 0.1)
	_commit(_paint, line_paint)
	_surroundings(Rect2(-12, -72, 88, 76 + south))

## What the yard looks out on: pavement, perimeter wall, trees, the examiners' office and the neighbourhood.
func _surroundings(yard: Rect2) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 3
	var blocks := SurfaceTool.new(); blocks.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roofs := SurfaceTool.new(); roofs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var paving := _mat("patterned_paving_02", 2.2, Color(0.85, 0.82, 0.77))
	var concrete := _mat("concrete_floor_02", 3.0, Color(0.86, 0.84, 0.79))
	var trees: Array = []; var tall: Array = []; var bushes: Array = []; var tints: Array = []
	var a := yard.position; var b := yard.end
	for side in [[Vector2(a.x, a.y), Vector2(b.x, a.y), Vector2(0, -1)], [Vector2(a.x, b.y), Vector2(b.x, b.y), Vector2(0, 1)],
			[Vector2(a.x, a.y), Vector2(a.x, b.y), Vector2(-1, 0)], [Vector2(b.x, a.y), Vector2(b.x, b.y), Vector2(1, 0)]]:
		var from: Vector2 = side[0]; var to: Vector2 = side[1]; var out: Vector2 = side[2]
		var along := (to - from).normalized()
		var long := from.distance_to(to)
		var mid := (from + to) * 0.5
		var size := func(l: float, t: float) -> Vector2: return Vector2(l, t) if absf(along.x) > 0.5 else Vector2(t, l)
		# pavement with a kerb, then the wall
		var ps: Vector2 = size.call(long + 6.0, 3.0)
		_slab(Vector3(ps.x, 0.16, ps.y), Vector3(mid.x + out.x * 1.5, 0.08, mid.y + out.y * 1.5), paving)
		var ws: Vector2 = size.call(long + 6.4, 0.2)
		_slab(Vector3(ws.x, 2.0, ws.y), Vector3(mid.x + out.x * 3.1, 1.0, mid.y + out.y * 3.1), concrete)
		var cs: Vector2 = size.call(long + 6.6, 0.34)
		_slab(Vector3(cs.x, 0.1, cs.y), Vector3(mid.x + out.x * 3.1, 2.05, mid.y + out.y * 3.1), concrete)
		var d := 4.0
		while d < long:
			var p := from + along * d + out * rng.randf_range(5.0, 8.0)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.85, 1.25)), Vector3(p.x, 0, p.y))
			if rng.randf() < 0.3: tall.append(xf)
			else: trees.append(xf)
			var q := p + along * 3.0
			bushes.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.5)), Vector3(q.x, 0, q.y)))
			tints.append(Color.from_hsv(rng.randf_range(0.2, 0.27), rng.randf_range(0.4, 0.6), rng.randf_range(0.5, 0.8)))
			d += rng.randf_range(6.5, 10.0)
		# two rows of apartment blocks behind the trees
		for row in 2:
			d = -35.0
			while d < long + 35.0:
				var w := rng.randf_range(13.0, 21.0)
				var c := from + along * (d + w * 0.5) + out * (24.0 + row * 30.0 + rng.randf_range(0.0, 5.0))
				var depth := rng.randf_range(11.0, 15.0)
				_block(blocks, roofs, c, size.call(w, depth), rng.randi_range(3, 6) + row * 2, rng)
				d += w + rng.randf_range(4.0, 11.0)
	_office(blocks, roofs, Vector2(20, -22), Vector2(8, 6), rng)
	_office(blocks, roofs, Vector2(-8.2, 0), Vector2(5, 9), rng)
	var facade := ShaderMaterial.new(); facade.shader = load("res://world/building.gdshader")
	facade.set_shader_parameter("plaster", load("res://assets/textures/white_plaster_02_diff.jpg"))
	_commit(blocks, facade, true)
	_commit(roofs, _mat("concrete_floor_02", 5.0, Color(0.7, 0.68, 0.64)), true)
	MeshUtil.chunked(self, Foliage.mesh("street"), trees, [], 400.0)
	MeshUtil.chunked(self, Foliage.mesh("cypress"), tall, [], 400.0)
	MeshUtil.chunked(self, Foliage.mesh("bush"), bushes, tints, 250.0, false)

func _office(st: SurfaceTool, roof: SurfaceTool, c: Vector2, size: Vector2, rng: RandomNumberGenerator) -> void:
	_block(st, roof, c, size, 1, rng)
	var b := StaticBody3D.new(); b.add_to_group("obstacle")
	var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = Vector3(size.x, 3.9, size.y); cs.shape = sh
	b.add_child(cs); b.position = Vector3(c.x, 1.95, c.y); add_child(b)

## A building in the format building.gdshader expects (UV in metres, COLOR = tint + style).
func _block(st: SurfaceTool, roof: SurfaceTool, c: Vector2, size: Vector2, levels: int, rng: RandomNumberGenerator) -> void:
	var tint: Color = OsmWorld.PALETTE[rng.randi() % OsmWorld.PALETTE.size()]
	tint.a = rng.randf()
	var h := levels * 3.1 + 0.8
	var p := [c + Vector2(-size.x, -size.y) * 0.5, c + Vector2(size.x, -size.y) * 0.5, c + size * 0.5, c + Vector2(-size.x, size.y) * 0.5]
	var u := 0.0
	for k in 4:
		var a: Vector2 = p[k]; var b: Vector2 = p[(k + 1) % 4]
		var l := a.distance_to(b)
		var n := ((a + b) * 0.5 - c).normalized()
		for e in [[a, 0.0, u], [b, 0.0, u + l], [b, h, u + l], [a, 0.0, u], [b, h, u + l], [a, h, u]]:
			st.set_color(tint); st.set_normal(Vector3(n.x, 0, n.y)); st.set_uv(Vector2(e[2], e[1]))
			st.add_vertex(Vector3(e[0].x, e[1], e[0].y))
		u += l
	for k in [0, 1, 2, 0, 2, 3]:
		roof.set_normal(Vector3.UP); roof.add_vertex(Vector3(p[k].x, h - 0.1, p[k].y))

func _slab(size: Vector3, pos: Vector3, m: Material) -> void:
	var b := StaticBody3D.new(); b.add_to_group("obstacle")
	var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = size; cs.shape = sh
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm; mi.material_override = m
	b.add_child(cs); b.add_child(mi); b.position = pos; add_child(b)

func _road(tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = load("res://world/shaders/road.gdshader")
	for t in {"albedo": "diff", "normal": "nor", "arm": "arm"}.keys():
		m.set_shader_parameter(t + "_tex", load("res://assets/textures/aerial_asphalt_01_" + {"albedo": "diff", "normal": "nor", "arm": "arm"}[t] + ".jpg"))
	m.set_shader_parameter("tint", tint)
	return m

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
	b.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	b.center_of_mass = Vector3(0, 0.09, 0)              # the weight is in the rubber base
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

func _commit(st: SurfaceTool, m: Material, shadows := false) -> void:
	var mi = MeshInstance3D.new(); mi.mesh = MeshUtil.commit(st); mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
