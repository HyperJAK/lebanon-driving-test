extends Node3D
## Builds and runs the selected scenario (Game.scenario_id): world (exam circuit or real-map town), traffic,
## the player's car, camera, HUD and the ExamSession. Esc = pause, Tab = cockpit checklist.
## `-- --autotest --scenario lights --car sedan` runs a scripted check and saves screenshots to tools/shots/.

const MAP := "res://world/maps/dekwaneh"
const TRAFFIC := {"low": 6, "medium": 10, "high": 14, "ultra": 20}
const PEDS := {"low": 14, "medium": 26, "high": 40, "ultra": 60}

var scn: Dictionary
var world
var traffic: TrafficSystem
var car: Vehicle
var cam: ChaseCamera
var hud: ExamHud
var session: ExamSession
var mirrors: Mirrors
var peds: Pedestrians

func _ready() -> void:
	if Game.autotest and Game.arg("--scenario") != "": Game.scenario_id = Game.arg("--scenario")
	scn = Scenarios.by_id(Game.scenario_id)
	var night: bool = scn.get("night", false)
	WorldSetup.create(self, night)
	session = ExamSession.new()
	session.scn = scn
	var specs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var id = Game.arg("--car", Settings.selected_car) if Game.autotest else Settings.selected_car
	var spec: Dictionary = specs.get(id, specs["picanto"])
	if scn.map == "circuit":
		CircuitWorld.fit(spec)
		world = CircuitWorld.new()
		add_child(world)
		world.build()
	else:
		world = OsmWorld.new()
		world.night = night
		world.detail = Settings.preset != "low"
		add_child(world)
		world.build(MAP)
		traffic = TrafficSystem.new()
		traffic.night = night
		add_child(traffic)
		traffic.build(world, TRAFFIC.get(Settings.preset, 10))
		session.traffic = traffic
		session.place = scn.place.call(session)
		var details = StreetDetails.new()
		add_child(details)
		details.build(world, traffic, {"low": 0, "medium": 1}.get(Settings.preset, 2), session.place.road if scn.get("keep_clear", false) else -1)
		peds = Pedestrians.new()
		add_child(peds)
	session.world = world
	session.traffic = traffic
	# player car
	car = Vehicle.new()
	car.setup(id, spec)
	if scn.map == "circuit":
		var sp: Array = scn.spawn.call() if scn.spawn is Callable else scn.spawn
		car.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(sp[2])), Vector3(sp[0], 0.5, sp[1]))
	else:
		var xf = traffic.lane_xform(session.place.road, session.place.d, session.place.dir)
		car.transform = xf.translated(Vector3.UP * 0.5)
		traffic.player = car
	add_child(car)
	if traffic:
		traffic.clear_near(car.global_position, 35.0)
		peds.build(world, traffic, PEDS.get(Settings.preset, 30))
	for k in scn.get("state", Scenarios.READY): car.set(k, scn.get("state", Scenarios.READY)[k])
	var extra: Dictionary = scn.get("state_extra", {})
	if extra.has("lights"): car.lights = extra.lights
	if night: car.lights = extra.get("lights", 1)
	car.night = night
	if extra.has("start_speed"): car.linear_velocity = car.global_transform.basis.z * extra.start_speed
	cam = ChaseCamera.new(); cam.target = car; add_child(cam); cam.make_current()
	mirrors = Mirrors.attach(car)
	cam.mode_changed.connect(_on_cam_mode)
	session.camera = cam
	session.car = car
	hud = ExamHud.new(); hud.session = session; add_child(hud)
	session.finished.connect(_on_finished)
	add_child(session)
	_on_cam_mode(cam.mode)
	cam.place()
	session.begin()
	if Game.autotest: _autotest()

## Mirrors render only when they can be seen: in the driver's seat, or as the HUD strip in outside views.
func _on_cam_mode(m: int) -> void:
	if mirrors == null: return
	var seated: bool = m == 1
	var hud_strip: bool = not seated and Settings.o.hud_mirrors
	mirrors.driver_cam = cam if seated else null
	mirrors.set_active(seated or hud_strip)
	hud.show_mirrors(mirrors if hud_strip else null)

## The mouse steers the camera while driving and is freed whenever a menu, quiz or the checklist is open.
func _process(_dt: float) -> void:
	var free: bool = get_tree().paused or session.ended or hud.menu_open() or not get_window().has_focus()
	var want := Input.MOUSE_MODE_VISIBLE if free else Input.MOUSE_MODE_CAPTURED
	if Game.autotest: want = Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != want: Input.mouse_mode = want

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("pause") and not session.ended:
		Screens.pause(self)
	elif e.is_action_pressed("reset_car"):
		car.linear_velocity = Vector3.ZERO; car.angular_velocity = Vector3.ZERO
		car.global_transform = Transform3D(Basis(Vector3.UP, car.heading()), car.global_position + Vector3.UP)

func _physics_process(_dt: float) -> void:
	for n in get_children():
		if n is DirectionalLight3D: n.global_position = car.global_position

func _on_finished(s: ExamSession) -> void:
	if Game.autotest: return
	Screens.results(self, s)

# ---------------------------------------------------------------- scripted check
func _autotest() -> void:
	var shots = ProjectSettings.globalize_path("res://tools/shots/")
	DirAccess.make_dir_recursive_absolute(shots)
	if Game.arg("--at") != "" and traffic:      # look at a road feature: --at stop | light | zebra
		for ln in traffic.lines:
			if ln.kind == Game.arg("--at"):
				car.global_transform = traffic.lane_xform(ln.road, ln.d - ln.dir * 14.0, ln.dir).translated(Vector3.UP * 0.3)
				car.linear_velocity = Vector3.ZERO
				break
	if Game.arg("--cam") != "": cam.set_mode(int(Game.arg("--cam")))
	if Game.arg("--yaw") != "":
		cam._head_yaw = float(Game.arg("--yaw"))
		cam._yaw = float(Game.arg("--yaw"))
	await get_tree().create_timer(2.0, true).timeout
	get_viewport().get_texture().get_image().save_png(shots + "%s_start.png" % scn.id)
	print("AUTOTEST %s step=%s say=%s" % [scn.id, session.si, session.step.get("say", "")])
	if traffic:
		print("TRAFFIC lights=%d lines=%d zebras=%d cars=%d" % [traffic.lights.size(), traffic.lines.size(), traffic.zebras.size(), traffic.cars.size()])
	# drive gently forward along the first part of the scenario
	car.ai = true
	car.engine_on = true; car.shift_to("D"); car.handbrake = false; car.belt = true
	for i in 16:
		var tgt: Vector3 = session.step.get("target", car.global_position + car.global_transform.basis.z * 20.0)
		if traffic:   # follow the right-hand lane of the current road
			var n = traffic.nearest_road(car.global_position)
			if not n.is_empty():
				var dd = traffic.dist_along(n.road, car.global_position)
				var dir = 1 if car.global_transform.basis.z.dot(n.dir) > 0 else -1
				tgt = traffic.lane_xform(n.road, dd + dir * 10.0, dir).origin
		var to = (tgt - car.global_position)
		var ang = wrapf(atan2(to.x, to.z) - car.heading(), -PI, PI)
		car.steer_in = clampf(ang * 2.0, -1.0, 1.0)
		car.throttle = 0.35 if car.kmh() < 30.0 else 0.0
		await get_tree().create_timer(0.5, true).timeout
		print("TELE t=%.1f v=%.0f step=%d score=%d failed=%s" % [session.time, car.kmh(), session.si, session.score.value(), session.score.failed])
		if session.ended: break
	get_viewport().get_texture().get_image().save_png(shots + "%s_drive.png" % scn.id)
	print("MARKS ", session.score.marks.map(func(m): return m.key))
	get_tree().quit()
