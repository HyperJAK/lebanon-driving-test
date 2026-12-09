extends Node3D
## Free drive in a real-map town (default: Dekwaneh). Exam scenarios will run on top of this scene.
## `-- --autotest` drives a short scripted route and saves screenshots to tools/shots/.

@export var map_dir := "res://world/maps/dekwaneh"
@export var night := false
var car: Vehicle
var cam: ChaseCamera
var world: OsmWorld
var autotest := "--autotest" in OS.get_cmdline_user_args()

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	WorldSetup.create(self, night)
	world = OsmWorld.new()
	world.night = night
	world.detail = Settings.preset != "low"
	add_child(world)
	world.build(map_dir)
	print("WORLD built in %d ms" % (Time.get_ticks_msec() - t0))
	var cars: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var id: String = Settings.selected_car
	var a := OS.get_cmdline_user_args()
	if "--car" in a: id = a[a.find("--car") + 1]
	car = Vehicle.new()
	car.ai = autotest
	car.setup(id, cars.get(id, cars["picanto"]))
	car.transform = world.spawn_point()
	add_child(car)
	cam = ChaseCamera.new(); cam.target = car; add_child(cam); cam.make_current()
	var hud := Hud.new(); hud.car = car; add_child(hud)
	if autotest: _autotest()

func _physics_process(_dt: float) -> void:
	if car and Input.is_action_just_pressed("reset_car"):
		car.linear_velocity = Vector3.ZERO; car.angular_velocity = Vector3.ZERO
		car.global_transform = Transform3D(Basis(Vector3.UP, car.global_rotation.y), car.global_position + Vector3.UP * 1.0)

func _autotest() -> void:
	var shots := ProjectSettings.globalize_path("res://tools/shots/")
	DirAccess.make_dir_recursive_absolute(shots)
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(shots + "town_start.png")
	# aerial overviews of the generated town
	var air := Camera3D.new(); air.far = 3000.0; add_child(air)
	for v in [[Vector3(0, 380, 420), Vector3(0, 40, 0), "town_aerial.png"], [car.global_position + Vector3(-60, 45, -60), car.global_position, "town_birdseye.png"]]:
		air.global_position = v[0]; air.look_at(v[1]); air.make_current()
		await get_tree().create_timer(0.4).timeout
		get_viewport().get_texture().get_image().save_png(shots + v[2])
	cam.make_current()
	car.engine_on = true; car.shift_to("D"); car.handbrake = false
	car.throttle = 0.6
	for i in 12:
		await get_tree().create_timer(0.5).timeout
		print("TELE v=%.1f km/h gear=D%d pos=%s y=%.1f" % [car.kmh(), car.gear + 1, car.global_position.snapped(Vector3.ONE * 0.1), car.global_position.y])
	get_viewport().get_texture().get_image().save_png(shots + "town_drive.png")
	cam.mode = 3
	await get_tree().create_timer(0.3).timeout
	get_viewport().get_texture().get_image().save_png(shots + "town_top.png")
	get_tree().quit()
