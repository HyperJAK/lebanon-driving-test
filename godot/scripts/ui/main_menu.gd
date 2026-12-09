extends Node3D
## Main menu: car showroom turntable + list of cars, exam, stage drills, road scenarios and timed tests.

var _car_root: Node3D
var _cars: Dictionary
var _car_buttons = {}

func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	_build_showroom()
	_build_ui()
	_show_car(Settings.selected_car)
	if Game.autotest and Game.arg("--scenario") == "":
		await get_tree().create_timer(2.0).timeout
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://tools/shots/menu.png"))
		get_tree().quit()

func _build_showroom() -> void:
	var env_sun = WorldSetup.create(self, false)
	var env: Environment = env_sun[0]
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.08, 0.1)
	env.fog_enabled = false
	var floor = MeshInstance3D.new(); var cm = CylinderMesh.new(); cm.top_radius = 6; cm.bottom_radius = 6; cm.height = 0.05; cm.radial_segments = 64
	floor.mesh = cm
	var fm = StandardMaterial3D.new(); fm.albedo_color = Color(0.12, 0.13, 0.15); fm.metallic = 0.6; fm.roughness = 0.25
	floor.material_override = fm; add_child(floor)
	var cam = Camera3D.new(); cam.position = Vector3(-3.2, 1.9, 7.2); cam.fov = 40; add_child(cam)
	cam.look_at(Vector3(-2.6, 0.7, 0)); cam.make_current()
	var key = SpotLight3D.new(); key.position = Vector3(3, 6, 4); key.light_energy = 6; key.spot_range = 20; key.spot_angle = 40
	key.shadow_enabled = true; add_child(key); key.look_at(Vector3.ZERO)
	_car_root = Node3D.new(); add_child(_car_root)

func _process(dt: float) -> void:
	_car_root.rotation.y += dt * 0.3

func _show_car(id: String) -> void:
	for c in _car_root.get_children(): c.queue_free()
	var spec: Dictionary = _cars.get(id, _cars["picanto"])
	if ResourceLoader.exists(spec.model):
		_car_root.add_child((load(spec.model) as PackedScene).instantiate())
	for k in _car_buttons:
		_car_buttons[k].modulate = Color(1, 0.5, 0.5) if k == id else Color.WHITE

func _build_ui() -> void:
	var layer = CanvasLayer.new(); add_child(layer)
	var root = Control.new(); root.set_anchors_preset(Control.PRESET_FULL_RECT); root.theme = UiKit.theme()
	layer.add_child(root)
	var scroll = ScrollContainer.new()
	scroll.anchor_bottom = 1.0; scroll.offset_left = 40; scroll.offset_top = 30; scroll.offset_bottom = -20
	scroll.custom_minimum_size.x = 820
	root.add_child(scroll)
	var v = VBoxContainer.new(); v.add_theme_constant_override("separation", 10); v.custom_minimum_size.x = 800
	scroll.add_child(v)
	var title = UiKit.label("Lebanon Driving Test", 44); v.add_child(title)
	v.add_child(UiKit.label("Practise the Lebanese licence test: exam circuit, real Dekwaneh roads, timed theory.", 16, UiKit.DIM))
	v.add_child(_section("CHOOSE YOUR CAR"))
	var grid = GridContainer.new(); grid.columns = 4; v.add_child(grid)
	for id in _cars:
		if id.begins_with("_"): continue
		var c: Dictionary = _cars[id]
		var b = UiKit.button("%s\n%s" % [c.name, c.type], func() -> void:
			Settings.selected_car = id
			Settings.save()
			_show_car(id))
		b.custom_minimum_size = Vector2(190, 0)
		b.add_theme_font_size_override("font_size", 14)
		grid.add_child(b); _car_buttons[id] = b
	var group = ""
	var sg: GridContainer
	for s in Scenarios.list():
		if s.group != group:
			group = s.group
			v.add_child(_section(group.to_upper()))
			sg = GridContainer.new(); sg.columns = 2; v.add_child(sg)
		var best = Screens.best(s.id)
		var label: String = "%s\n%s" % [s.title, s.desc]
		if best > -999: label += "\nBest: %s" % (str(best) + ("/20" if not s.has("quiz") else "")) if best >= 0 else "\nBest: failed"
		var b = UiKit.button(label, func() -> void: _start(s))
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(390, 96)
		b.add_theme_font_size_override("font_size", 14)
		sg.add_child(b)
	var row = HBoxContainer.new(); v.add_child(_section("")); v.add_child(row)
	row.add_child(UiKit.button("⚙ Graphics: " + Settings.preset.capitalize(), func() -> void: Screens.graphics(self)))
	row.add_child(UiKit.button("📘 Exam guide", func() -> void: Screens.guide(self)))
	row.add_child(UiKit.button("⚙ Settings", func() -> void: Screens.options(self)))
	row.add_child(UiKit.button("Quit", func() -> void: get_tree().quit()))
	v.add_child(UiKit.label("Exam procedure and deduction marks based on yalladriveapp.com. Map data © OpenStreetMap contributors. Practice tool only.", 12, UiKit.DIM, true))

func _section(t: String) -> Label:
	var l = UiKit.label(t, 13, UiKit.DIM)
	l.add_theme_constant_override("line_spacing", 8)
	return l

func _start(s: Dictionary) -> void:
	if s.has("quiz"):
		_run_quiz(s)
	else:
		Game.play(s.id)

func _run_quiz(s: Dictionary) -> void:
	var items: Array
	var opts = {}
	match s.quiz:
		"theory":
			items = Questions.theory_exam(30); opts = {"total": 15.0 * 60.0, "title": "Theory exam"}
		"showme":
			items = Questions.pick(Questions.SHOW_ME, 10); opts = {"per_question": 20.0, "title": "Show Me / Tell Me"}
		"signs":
			items = []
			for i in 6: items += Questions.pick(Questions.SIGNS, Questions.SIGNS.size())
			opts = {"total": 60.0, "title": "Sign sprint", "sprint": true}
	var r: Array = await Quiz.run(self, items, opts)
	var right = r.filter(func(x): return x.ok).size()
	var verdict = "%d/%d correct" % [right, r.size()]
	var ok = right * 2 >= r.size()
	if s.quiz == "theory":
		ok = right >= 24
		verdict = ("PASS: %d/30" if ok else "FAIL: %d/30 (need 24)") % right
	elif s.quiz == "signs":
		verdict = "%d signs in 60 s" % right
		ok = true
	Screens._save_best(s.id, right)
	Screens.quiz_results(self, s.title, verdict, ok, r, func() -> void: _run_quiz(s))
