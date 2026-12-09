extends Node3D
## Test track for tuning the car: asphalt pad, slalom cones (knockable), speed bumps, a hill and a jump.
## Run with `-- --autotest` to drive a scripted lap, print telemetry and save screenshots, then quit.

var car: Vehicle
var cam: ChaseCamera
var env: Environment
var sun: DirectionalLight3D
var autotest := "--autotest" in OS.get_cmdline_user_args()

func _ready() -> void:
	_build_environment()
	_build_track()
	_spawn_car(Settings.selected_car if not autotest else _arg("--car", "picanto"))
	if autotest: _run_autotest()

func _arg(name: String, def: String) -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find(name)
	return a[i + 1] if i >= 0 and i + 1 < a.size() else def

# ---------------------------------------------------------------- environment
func _build_environment() -> void:
	var e := WorldSetup.create(self, false)
	env = e[0]; sun = e[1]

static func pbr(tex: String, scale: float, tint := Color.WHITE) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var base := "res://assets/textures/" + tex
	m.albedo_texture = load(base + "_diff.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(base + "_nor.jpg")
	var arm: Texture2D = load(base + "_arm.jpg")
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func _static_box(size: Vector3, pos: Vector3, rot := Vector3.ZERO, mat: Material = null) -> StaticBody3D:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new(); sh.size = size; cs.shape = sh
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm
	if mat: mi.material_override = mat
	b.add_child(cs); b.add_child(mi)
	b.position = pos; b.rotation_degrees = rot
	add_child(b)
	return b

func _build_track() -> void:
	var grass := pbr("sparse_grass", 6.0, Color(0.85, 0.9, 0.75))
	var asphalt := pbr("aerial_asphalt_01", 7.0, Color(0.62, 0.62, 0.64))
	var concrete := pbr("concrete_floor_02", 4.0)
	# ground: infinite collision plane + big grass mesh + asphalt pad
	var ground := StaticBody3D.new()
	var plane := CollisionShape3D.new(); plane.shape = WorldBoundaryShape3D.new()
	ground.add_child(plane); add_child(ground)
	var gm := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(3000, 3000); gm.mesh = pm
	gm.material_override = grass; gm.position.y = -0.02; add_child(gm)
	var am := MeshInstance3D.new(); var ap := PlaneMesh.new(); ap.size = Vector2(320, 320); am.mesh = ap
	am.material_override = asphalt; add_child(am)
	var white := StandardMaterial3D.new(); white.albedo_color = Color(0.92, 0.92, 0.9); white.roughness = 0.7
	# dashed lane line down the main straight
	for z in range(-140, 140, 8):
		var d := MeshInstance3D.new(); var dm := BoxMesh.new(); dm.size = Vector3(0.15, 0.02, 4.0); d.mesh = dm
		d.material_override = white; d.position = Vector3(0, 0.005, z); add_child(d)
	# Lebanese speed bumps
	var yellow := StandardMaterial3D.new(); yellow.albedo_color = Color(0.95, 0.75, 0.1)
	for z in [40.0, 46.0]:
		_static_box(Vector3(8, 0.09, 0.9), Vector3(-6, 0.03, z), Vector3.ZERO, yellow)
	# slalom cones (dynamic, they fall over when hit)
	for i in 8:
		_cone(Vector3(14, 0, -60 + i * 12))
	# hill with a plateau for hill starts (about 10% grade)
	_static_box(Vector3(10, 1, 40), Vector3(40, -0.5 + 2.0, 30), Vector3(-5.7, 0, 0), concrete)
	_static_box(Vector3(10, 4, 20), Vector3(40, 2.0, 59.5), Vector3.ZERO, concrete)
	# small jump
	_static_box(Vector3(6, 0.6, 8), Vector3(-40, 0.3, 80), Vector3(-9, 0, 0), concrete)
	# walls / obstacles
	_static_box(Vector3(30, 2, 1), Vector3(-60, 1, -40), Vector3.ZERO, concrete)
	for i in 20:
		var tree := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.0; cm.bottom_radius = 2.0; cm.height = 6.0
		tree.mesh = cm; tree.position = Vector3(-170 + (i % 10) * 34, 3.5, 175 + (i / 10) * 12); add_child(tree)

func _cone(p: Vector3) -> void:
	var b := RigidBody3D.new(); b.mass = 3.0
	var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = 0.18; sh.height = 0.7; cs.shape = sh; cs.position.y = 0.35
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.03; cm.bottom_radius = 0.2; cm.height = 0.7; mi.mesh = cm; mi.position.y = 0.35
	var m := StandardMaterial3D.new(); m.albedo_color = Color(1.0, 0.3, 0.05); mi.material_override = m
	b.add_child(cs); b.add_child(mi); b.position = p
	add_child(b)

# ---------------------------------------------------------------- car + camera
func _spawn_car(id: String) -> void:
	var cars: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	car = Vehicle.new()
	car.ai = autotest
	car.setup(id, cars.get(id, cars["picanto"]))
	car.position = Vector3(-6, 0.6, -100)
	add_child(car)
	cam = ChaseCamera.new()
	cam.target = car
	add_child(cam)
	cam.make_current()
	var hud := Hud.new(); hud.car = car; add_child(hud)

func _physics_process(_dt: float) -> void:
	if car and Input.is_action_just_pressed("reset_car"):
		car.linear_velocity = Vector3.ZERO; car.angular_velocity = Vector3.ZERO
		var yaw := car.global_rotation.y
		car.global_transform = Transform3D(Basis(Vector3.UP, yaw), car.global_position + Vector3.UP * 1.0)
	if car: sun.global_position = car.global_position

# ---------------------------------------------------------------- scripted test drive
func _run_autotest() -> void:
	var shots := ProjectSettings.globalize_path("res://tools/shots/")
	DirAccess.make_dir_recursive_absolute(shots)
	await get_tree().create_timer(1.0).timeout
	_tele("parked")
	car.engine_on = true; car.shift_to("D"); car.handbrake = false
	var steps := [[3.0, 1.0, 0.0, 0.0, false, "launch"], [4.0, 1.0, 0.0, 0.0, false, "accelerate"],
		[2.5, 0.5, 0.0, 1.0, false, "turn left"], [1.5, 0.0, 0.8, 0.0, false, "brake"],
		[2.0, 0.8, 0.0, -1.0, true, "handbrake turn"], [3.0, 0.0, 1.0, 0.0, false, "stop"]]
	for s in steps:
		car.throttle = s[1]; car.brake = s[2]; car.steer_in = s[3]; car.handbrake = s[4]
		var end := Time.get_ticks_msec() + int(s[0] * 1000)
		while Time.get_ticks_msec() < end:
			await get_tree().create_timer(0.5).timeout
			_tele(s[5])
		if s[5] in ["accelerate", "handbrake turn"]:
			get_viewport().get_texture().get_image().save_png(shots + s[5].replace(" ", "_") + ".png")
	get_tree().quit()

func _tele(tag: String) -> void:
	var r := car.global_rotation_degrees
	var fz := []
	for w in car.wheels: fz.append(roundi(w.Fz))
	print("TELE %-15s v=%5.1f km/h gear=%s%d rpm=%4d pos=(%.1f,%.1f,%.1f) yaw=%.0f roll=%.1f pitch=%.1f slide=%.2f Fz=%s" % [
		tag, car.kmh(), car.gear_mode, car.gear + 1, car.rpm, car.global_position.x, car.global_position.y, car.global_position.z,
		r.y, r.z, r.x, car.sliding, fz])
