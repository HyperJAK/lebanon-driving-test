class_name Screens
## Modal screens: pause, results, quiz results, graphics, game settings.

static func pause(host: Node) -> void:
	host.get_tree().paused = true
	var m = UiKit.modal(host, 420)
	var layer: CanvasLayer = m[0]; var box: VBoxContainer = m[1]
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	box.add_child(UiKit.label("Paused", 30))
	var close = func() -> void:
		layer.queue_free()
		host.get_tree().paused = false
	box.add_child(UiKit.button("Resume", close, true))
	box.add_child(UiKit.button("Restart", func() -> void: Game.play(Game.scenario_id)))
	box.add_child(UiKit.button("Settings (driving, camera, mirrors)", func() -> void: options(host)))
	box.add_child(UiKit.button("Graphics", func() -> void: graphics(host)))
	box.add_child(UiKit.button("Main menu", func() -> void: Game.menu()))

static func results(host: Node, s: ExamSession) -> void:
	var m = UiKit.modal(host, 640)
	var box: VBoxContainer = m[1]
	var sc = s.score
	box.add_child(UiKit.label(s.scn.title, 18, UiKit.DIM))
	var ok_pass = sc.passed()
	box.add_child(UiKit.label("%s   %d/20" % ["PASSED" if ok_pass else "FAILED", sc.value()], 34, Color("4fd17a") if ok_pass else Color("ff5a64")))
	if sc.failed != "": box.add_child(UiKit.label("Eliminated: " + sc.failed, 18, Color("ff8a90"), true))
	if sc.marks.is_empty():
		box.add_child(UiKit.label("No deductions. Clean drive!", 16))
	for mk in sc.marks:
		box.add_child(UiKit.label("−%d  %s" % [mk.pts, mk.text], 15, UiKit.TEXT, true))
	_save_best(s.scn.id, sc.value() if sc.failed == "" else -1)
	var row = HBoxContainer.new(); box.add_child(row)
	row.add_child(UiKit.button("Try again", func() -> void: Game.play(Game.scenario_id), true))
	row.add_child(UiKit.button("Main menu", func() -> void: Game.menu()))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

static func quiz_results(host: Node, title: String, verdict: String, ok: bool, results: Array, again: Callable) -> void:
	var m = UiKit.modal(host, 680)
	var box: VBoxContainer = m[1]
	box.add_child(UiKit.label(title, 18, UiKit.DIM))
	box.add_child(UiKit.label(verdict, 32, Color("4fd17a") if ok else Color("ff5a64")))
	var scroll = ScrollContainer.new(); scroll.custom_minimum_size = Vector2(0, 360); box.add_child(scroll)
	var list = VBoxContainer.new(); list.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(list)
	var wrong = results.filter(func(r): return not r.ok)
	if wrong.is_empty(): list.add_child(UiKit.label("Perfect, no mistakes!", 16))
	for r in wrong:
		var row = HBoxContainer.new()
		if r.sign != "":
			var art = SignArt.new(); art.type = r.sign; art.custom_minimum_size = Vector2(44, 44); row.add_child(art)
		var t = UiKit.label("%s\n✔ %s" % [r.q, r.a], 15, UiKit.TEXT, true); t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(t); list.add_child(row)
	var row2 = HBoxContainer.new(); box.add_child(row2)
	row2.add_child(UiKit.button("Try again", func() -> void:
		m[0].queue_free()
		again.call(), true))
	row2.add_child(UiKit.button("Close", func() -> void: m[0].queue_free()))

static func graphics(host: Node) -> void:
	var m = UiKit.modal(host, 520, 40)
	var layer: CanvasLayer = m[0]; var box: VBoxContainer = m[1]
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	box.add_child(UiKit.label("Graphics", 26))
	box.add_child(UiKit.label("Low suits Intel integrated graphics. High / Ultra are for gaming GPUs like an RTX 3050.", 14, UiKit.DIM, true))
	for p in ["low", "medium", "high", "ultra"]:
		var b = UiKit.button(("● " if Settings.preset == p else "○ ") + p.capitalize(), func() -> void:
			Settings.preset = p
			Settings.g = Settings.PRESETS[p].duplicate()
			Settings.save()
			layer.queue_free()
			host.get_tree().reload_current_scene())
		box.add_child(b)
	box.add_child(UiKit.button("Close", func() -> void: layer.queue_free()))

static func best(id: String) -> int:
	var cfg = ConfigFile.new()
	cfg.load("user://best.cfg")
	return cfg.get_value("best", id, -999)

static func _save_best(id: String, v: int) -> void:
	var cfg = ConfigFile.new()
	cfg.load("user://best.cfg")
	if v > cfg.get_value("best", id, -999):
		cfg.set_value("best", id, v)
		cfg.save("user://best.cfg")

## Game settings: driving feel, camera, mirrors. Values apply at once and are saved on Close.
## Each row: [key, label, min, max, step] for sliders, [key, label] for on/off, [key, label, [choices]].
const OPTION_ROWS := [
	["DRIVING"],
	["steer_mode", "Steering", ["wheel", "direct"]],
	["steer_speed", "Steering wheel turn speed", 0.3, 3.0, 0.05],
	["steer_return", "Steering self-centring (0 = stays put)", 0.0, 3.0, 0.05],
	["steer_lock", "Steering lock", 0.6, 1.2, 0.02],
	["speed_sens", "Less steering at speed", 0.0, 0.85, 0.05],
	["throttle_rise", "Throttle pedal speed (keyboard)", 0.4, 5.0, 0.1],
	["brake_rise", "Brake pedal speed (keyboard)", 0.5, 8.0, 0.1],
	["grip", "Tyre grip", 0.7, 1.3, 0.02],
	["assist", "Stability assist"],
	["CAMERA"],
	["mouse_sens", "Mouse sensitivity", 0.03, 0.5, 0.01],
	["invert_y", "Invert mouse Y"],
	["fov", "Chase camera field of view", 50.0, 90.0, 1.0],
	["fp_fov", "Driver's seat field of view", 50.0, 100.0, 1.0],
	["cam_return", "Chase camera returns after (s)", 0.3, 6.0, 0.1],
	["seat_up", "Seat height (m)", -0.2, 0.2, 0.01],
	["seat_fwd", "Seat forward / back (m)", -0.35, 0.35, 0.01],
	["seat_side", "Seat left / right (m)", -0.12, 0.12, 0.01],
	["MIRRORS & HUD"],
	["mirrors", "Mirror quality (on restart)", ["off", "low", "high"]],
	["hud_mirrors", "Show mirrors on screen in outside views"],
	["show_keys", "Show key help"],
]

static func options(host: Node) -> void:
	var m = UiKit.modal(host, 640, 40)
	var layer: CanvasLayer = m[0]; var box: VBoxContainer = m[1]
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	box.add_child(UiKit.label("Settings", 26))
	var scroll = ScrollContainer.new(); scroll.custom_minimum_size = Vector2(0, 520); box.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list = VBoxContainer.new(); list.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(list)
	var refresh: Array = []
	for r in OPTION_ROWS:
		if r.size() == 1:
			list.add_child(UiKit.label(r[0], 13, UiKit.ACCENT)); continue
		var row = HBoxContainer.new(); list.add_child(row)
		var lab = UiKit.label(r[1], 15); lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(lab)
		var key: String = r[0]
		if r.size() == 5:
			var sl = HSlider.new(); sl.min_value = r[2]; sl.max_value = r[3]; sl.step = r[4]
			sl.custom_minimum_size = Vector2(200, 24); sl.value = Settings.o[key]
			var val = UiKit.label("", 15, UiKit.DIM); val.custom_minimum_size.x = 56
			var show = func() -> void: val.text = ("%.2f" % sl.value).rstrip("0").rstrip(".")
			show.call()
			sl.value_changed.connect(func(x: float) -> void:
				Settings.o[key] = x
				show.call())
			row.add_child(sl); row.add_child(val)
			refresh.append(func() -> void:
				sl.set_value_no_signal(Settings.o[key])
				show.call())
		else:
			var choices: Array = r[2] if r.size() == 3 else [true, false]
			var b = Button.new(); b.custom_minimum_size.x = 140; b.focus_mode = Control.FOCUS_NONE
			var show = func() -> void:
				var v = Settings.o[key]
				b.text = ("On" if v else "Off") if v is bool else str(v).capitalize()
			show.call()
			b.pressed.connect(func() -> void:
				var i = choices.find(Settings.o[key])
				Settings.o[key] = choices[(i + 1) % choices.size()]
				show.call())
			row.add_child(b)
			refresh.append(show)
	var foot = HBoxContainer.new(); box.add_child(foot)
	foot.add_child(UiKit.button("Close", func() -> void:
		Settings.save()
		layer.queue_free(), true))
	foot.add_child(UiKit.button("Reset to defaults", func() -> void:
		Settings.o = Settings.OPTS.duplicate()
		for f in refresh: f.call()))

## Exam guide (procedure and deductions as described on yalladriveapp.com), opened from the main menu.
const GUIDE := [
	["THE PRACTICAL EXAM", "Driven on a closed circuit. You start with 20 points; the examiner deducts points for mistakes. Pass mark: 10/20.\nInstant fail: not following the examiner's instructions, any accident or collision, tyres crossing a boundary line or the pedestrian stop line, hitting a cone."],
	["Errors in every stage", "touchLine touchCone wheelspin speedTamper wrongGear"],
	["Stage 1 · Start and prepare the car", "Drive to the start area and stop. Handbrake, then P, then engine off. Answer the Show Me / Tell Me questions. Back in the car: walk around (body and tyres), then seat, mirrors, steering wheel, seatbelt, dashboard lights. Hold the brake, start the engine, shift to D, release the handbrake. Right signal and merge, keeping to the right.\nunsafeStop noInspect prepOrder startOrder showMe"],
	["Stage 2 · Pedestrian crossing", "Stop 20-60 cm before the stop line (tip: the ground pins, stop as the front tyres pass them). Wait for the examiner's signal.\nbumperOverStop stopTooEarly"],
	["Stage 3 · Reverse angled parking (30 s)", "Hazards on. Reverse slowly until the rear wheels line up with the right cone, full right lock, straighten when parallel to the lines, stop when the front is just behind the front-left cone. Handbrake, P, hazards off. Wait. To leave: D, handbrake off, left signal, mirrors and blind spots, go. Stop before the pedestrian crossing, wait, right signal, blind spots, continue.\nangledNoHazard angledTime angledNoSignal angledNoBlind"],
	["Stage 4 · U-turn (30 s)", "Entering the area: right signal off, hazards on. Three-point turn. Stop at the far left of the exit before the left cone. Hazards off, left signal, wait, check blind spots, go to the zigzag.\nuturnNoHazard uturnTime uturnSameArc"],
	["Stage 5 · Zigzag (20 s)", "Weave through the three cones without touching them and without stopping.\nzigzag"],
	["Stage 6 · Parallel parking (30 s)", "Right signal, drive alongside and stop 20-60 cm before the finish line. Signal off, hazards on. R, reverse until the rear right wheel lines up with the right cone, full right lock, when the last cone shows in the left mirror full left lock until parallel. Creep forward a little. Hazards off, handbrake, P, engine off. Wait.\nparallelSignalOrder parallelTime parallelNotSecured"],
	["Stage 7 · Exit", "Start the engine, R, handbrake off, hazards on, full right lock and reverse a little. Hazards off, left signal, D, mirrors and blind spots, leave the circuit.\nparallelNoSignal parallelNoBlind exitArea"],
	["THEORY EXAM", "30 questions in 15 minutes on traffic rules and road signs. You need 24/30 to pass."],
	["ROAD SCENARIOS (practice only)", "The town scenarios are extra practice on real Dekwaneh streets and are not part of the official exam. They use these marks:\nspeeding speedingBad stopSign noYieldPed noBelt noSignalTurn wrongSide noLights dazzle tailgating rollback noYield harshBrake noHazardEmergency blockEmergency noMergeCheck slowMerge quizWrong horn"],
]

static func guide(host: Node) -> void:
	var marks: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/marks.json"))
	var m = UiKit.modal(host, 820, 40)
	var layer: CanvasLayer = m[0]; var box: VBoxContainer = m[1]
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	box.add_child(UiKit.label("Exam guide", 28))
	var scroll = ScrollContainer.new(); scroll.custom_minimum_size = Vector2(0, 600); box.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list = VBoxContainer.new(); list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6); scroll.add_child(list)
	for sec in GUIDE:
		list.add_child(UiKit.label(sec[0], 15, UiKit.ACCENT))
		for para in sec[1].split("\n"):
			var keys = para.split(" ")
			if keys.size() > 0 and marks.has(keys[0]):
				for k in keys:
					if not marks.has(k): continue
					var row = HBoxContainer.new()
					var pts = UiKit.label("−%d" % marks[k].pts, 15, Color("ffd166")); pts.custom_minimum_size.x = 44
					row.add_child(pts)
					var t = UiKit.label(marks[k].text, 15, UiKit.TEXT, true); t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					row.add_child(t); list.add_child(row)
			else:
				list.add_child(UiKit.label(para, 15, UiKit.DIM if sec[0].begins_with("Errors") else UiKit.TEXT, true))
	box.add_child(UiKit.label("Source: yalladriveapp.com (practical exam circuit and point deduction pages). Always check the official rules.", 12, UiKit.DIM, true))
	box.add_child(UiKit.button("Close", func() -> void: layer.queue_free(), true))
