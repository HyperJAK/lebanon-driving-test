class_name ExamHud
extends CanvasLayer
## In-game HUD for scenarios: instructions, score, timer, toasts, navigation arrow, dashboard,
## speed limit, 2-second gap and the cockpit checklist (Tab).

var session: ExamSession
var _say: Label
var _hint: Label
var _stage: Label
var _score: Label
var _marks: Label
var _timer: Label
var _toasts: VBoxContainer
var _arrow: Label
var _dist: Label
var _nav: PanelContainer
var _speed: Label
var _gear: Label
var _icons: Label
var _limit: SignArt
var _gap: Label
var _cockpit: CenterContainer
var _mirror_row: HBoxContainer
var _wheel: SteerGauge
var _keys: Label
var _ip: PanelContainer

func _ready() -> void:
	var root = Control.new(); root.set_anchors_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	add_child(root)
	# instructions (top centre)
	var ip = _panel(root, Control.PRESET_CENTER_TOP, Vector2(0, 14), 760)
	_ip = ip
	var iv = VBoxContainer.new(); ip.add_child(iv)
	_stage = UiKit.label("", 13, UiKit.ACCENT); iv.add_child(_stage)
	_say = UiKit.label("", 20, UiKit.TEXT, true); iv.add_child(_say)
	_hint = UiKit.label("", 15, UiKit.DIM, true); iv.add_child(_hint)
	# score (top right)
	var sp = _panel(root, Control.PRESET_TOP_RIGHT, Vector2(-16, 14), 300)
	var sv = VBoxContainer.new(); sp.add_child(sv)
	_score = UiKit.label("20/20", 34, Color("4fd17a")); _score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; sv.add_child(_score)
	_marks = UiKit.label("", 13, Color("ffb3b7"), true); sv.add_child(_marks)
	# timer, nav arrow, gap
	_timer = UiKit.label("", 30); _timer.set_anchors_preset(Control.PRESET_CENTER_TOP); _timer.position = Vector2(-40, 150); _timer.visible = false
	root.add_child(_timer)
	_nav = _panel(root, Control.PRESET_TOP_RIGHT, Vector2(-16, 140), 90)
	var nv = VBoxContainer.new(); _nav.add_child(nv)
	_arrow = UiKit.label("➤", 40, Color("4fc3f7")); _arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_arrow.pivot_offset = Vector2(22, 26); nv.add_child(_arrow)
	_dist = UiKit.label("", 13, UiKit.DIM); _dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; nv.add_child(_dist)
	_gap = UiKit.label("", 18, Color("4fd17a")); _gap.set_anchors_preset(Control.PRESET_TOP_RIGHT); _gap.position = Vector2(-150, 250)
	root.add_child(_gap)
	# toasts (left)
	_toasts = VBoxContainer.new(); _toasts.position = Vector2(16, 330); _toasts.custom_minimum_size.x = 420
	root.add_child(_toasts)
	# dashboard (bottom left)
	var dp = _panel(root, Control.PRESET_BOTTOM_LEFT, Vector2(16, -16), 0)
	var dh = HBoxContainer.new(); dh.add_theme_constant_override("separation", 16); dp.add_child(dh)
	_limit = SignArt.new(); _limit.custom_minimum_size = Vector2(52, 52); dh.add_child(_limit)
	_wheel = SteerGauge.new(); _wheel.custom_minimum_size = Vector2(52, 52); dh.add_child(_wheel)
	_speed = UiKit.label("0", 40); dh.add_child(_speed)
	dh.add_child(UiKit.label("km/h", 14, UiKit.DIM))
	_gear = UiKit.label("P R N D", 22); dh.add_child(_gear)
	_icons = UiKit.label("", 16); dh.add_child(_icons)
	_keys = UiKit.label("W/S gas-brake · A/D turn the wheel · 1-4 P R N D · Space handbrake · I engine · Q/E signals · H hazards · B belt · L lights · M mirrors · Z/X shoulder check · Mouse look · Wheel zoom · C camera · Tab cockpit · Esc pause / settings", 12, Color(1, 1, 1, 0.5))
	_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_keys.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); _keys.offset_top = -24; _keys.offset_right = -16
	_keys.visible = Settings.o.show_keys
	root.add_child(_keys)
	# HUD mirror strip (outside views): left, rear-view, right
	_mirror_row = HBoxContainer.new(); _mirror_row.visible = false
	_mirror_row.add_theme_constant_override("separation", 10)
	_mirror_row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP); _mirror_row.position = Vector2(-370, 10)
	root.add_child(_mirror_row)
	_build_cockpit(root)
	session.say.connect(func(t: String, h: String, st: String) -> void:
		_say.text = t; _hint.text = h; _stage.text = ("STAGE " + st.substr(1)) if st != "" else session.scn.title.to_upper())
	session.timer_changed.connect(func(sec: float) -> void:
		_timer.visible = sec != -1.0
		_timer.text = "%.1f s" % maxf(sec, 0.0)
		_timer.add_theme_color_override("font_color", Color("ff5a64") if sec < 0.0 else UiKit.TEXT))
	session.toast.connect(_toast)
	session.cockpit_requested.connect(func(show: bool) -> void: _cockpit.visible = show)

func menu_open() -> bool:
	return _cockpit.visible

func show_mirrors(m: Mirrors) -> void:
	for c in _mirror_row.get_children(): c.queue_free()
	_mirror_row.visible = m != null
	_ip.position.y = 14 + (138 if m != null else 0)
	if m == null: return
	for n in ["left", "inner", "right"]:
		var tr = TextureRect.new()
		tr.texture = m.textures[n]
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.flip_h = true
		tr.custom_minimum_size = Vector2(300, 100) if n == "inner" else Vector2(200, 125)
		tr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_mirror_row.add_child(tr)

func _panel(root: Control, preset: int, offset: Vector2, width: float) -> PanelContainer:
	var p = PanelContainer.new()
	var sb = StyleBoxFlat.new(); sb.bg_color = Color(0.07, 0.08, 0.1, 0.82); sb.set_corner_radius_all(12)
	sb.content_margin_left = 16; sb.content_margin_right = 16; sb.content_margin_top = 10; sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.x = width
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(p)
	p.set_anchors_and_offsets_preset(preset)
	p.position += offset
	if preset == Control.PRESET_CENTER_TOP: p.position.x -= width / 2.0
	if preset == Control.PRESET_TOP_RIGHT: p.position.x -= width
	if preset == Control.PRESET_BOTTOM_LEFT: p.position.y -= 70
	return p

func _toast(text: String, kind: String) -> void:
	var l = UiKit.label(text, 16, {"mark": Color("ffd166"), "fail": Color("ff5a64")}.get(kind, UiKit.TEXT), true)
	var p = PanelContainer.new()
	var sb = StyleBoxFlat.new(); sb.bg_color = Color(0.07, 0.08, 0.1, 0.85); sb.set_corner_radius_all(8)
	sb.content_margin_left = 12; sb.content_margin_right = 12; sb.content_margin_top = 6; sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb); p.add_child(l)
	_toasts.add_child(p); _toasts.move_child(p, 0)
	get_tree().create_timer(4.0, true).timeout.connect(p.queue_free)

func _build_cockpit(root: Control) -> void:
	# full-screen centre container so the panel is always in the middle whatever its size
	_cockpit = CenterContainer.new(); _cockpit.visible = false
	_cockpit.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_cockpit)
	var p = PanelContainer.new(); p.custom_minimum_size.x = 460; _cockpit.add_child(p)
	var v = VBoxContainer.new(); v.add_theme_constant_override("separation", 8); p.add_child(v)
	v.add_child(UiKit.label("Cockpit checklist", 24))
	v.add_child(UiKit.label("Do these in order before starting the engine. Tab to close.", 14, UiKit.DIM, true))
	for a in [["inspect", "🔍 Walk around: inspect body & tyres"], ["seat", "💺 Adjust seat & headrest"], ["mirrorsAdj", "🪞 Adjust mirrors"],
			["wheelAdj", "🎯 Adjust steering wheel"], ["belt", "🔗 Fasten seatbelt"], ["dash", "📟 Check dashboard lights"]]:
		var b = UiKit.button(a[1], func() -> void:
			if a[0] == "belt": session.car.belt = true
			session.car.act(a[0]))
		b.focus_mode = Control.FOCUS_NONE
		v.add_child(b)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_TAB:
		_cockpit.visible = not _cockpit.visible
		get_viewport().set_input_as_handled()

func _process(_dt: float) -> void:
	var c = session.car
	if c == null: return
	_wheel.angle = c.steer_in * deg_to_rad(450.0)
	_wheel.queue_redraw()
	_speed.text = str(roundi(c.kmh()))
	var g = ""
	for x in ["P", "R", "N", "D"]: g += ("[%s]" % x) if c.gear_mode == x else (" %s " % x)
	_gear.text = g
	var blink = fmod(c.t, 0.7) < 0.35
	var ic = []
	ic.append("◀" if (c.indicator == "L" or c.hazards) and blink else "  ")
	if c.hazards: ic.append("⚠")
	ic.append("▶" if (c.indicator == "R" or c.hazards) and blink else "  ")
	if c.engine_on: ic.append("⚙")
	if c.handbrake: ic.append("(P)")
	ic.append("🔗" if c.belt else "NO BELT")
	if c.lights: ic.append("💡" if c.lights == 1 else "HIGH")
	_icons.text = " ".join(ic)
	var sc = session.score
	_score.text = "%d/20" % sc.value()
	_score.add_theme_color_override("font_color", Color("4fd17a") if sc.value() >= 10 else Color("ff5a64"))
	var last = sc.marks.slice(maxi(0, sc.marks.size() - 3))
	_marks.text = "\n".join(last.map(func(m): return "−%d %s" % [m.pts, m.text]))
	var lim: float = session.traffic.speed_limit_at(c.global_position) if session.traffic else 20.0
	var zone: Dictionary = session.mem.get("zone", {})
	if not zone.is_empty() and c.global_position.distance_to(zone.pos) < zone.r: lim = zone.limit
	var lt = "speed%d" % roundi(lim)
	if _limit.type != lt:
		_limit.type = lt; _limit.queue_redraw()
	var tgt = session.step.get("target", null)
	_nav.visible = tgt != null
	if tgt != null:
		var to: Vector3 = tgt - c.global_position
		var a = wrapf(atan2(to.x, to.z) - c.heading(), -PI, PI)
		_arrow.rotation = -a - PI / 2.0
		_dist.text = "%d m" % roundi(Vector2(to.x, to.z).length())
	_gap.visible = session.hud_gap >= 0.0
	if _gap.visible:
		_gap.text = "Gap %.1f s" % session.hud_gap
		_gap.add_theme_color_override("font_color", Color("4fd17a") if session.hud_gap >= 2.0 else Color("ff5a64"))


## Little steering wheel on the dashboard showing how far the wheel is turned (±1.25 turns lock to lock).
class SteerGauge extends Control:
	var angle := 0.0
	func _draw() -> void:
		var c := size / 2.0
		var r := minf(size.x, size.y) / 2.0 - 3.0
		draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, 0.85), 4.0, true)
		for a in [PI / 2.0, PI * 1.25, PI * 1.75]:
			var d := Vector2(cos(a - angle), sin(a - angle))
			draw_line(c, c + d * r, Color(1, 1, 1, 0.85), 3.0, true)
		draw_circle(c, r * 0.22, Color(0.9, 0.2, 0.25))
		var top := c + Vector2(cos(-PI / 2.0 - angle), sin(-PI / 2.0 - angle)) * r
		draw_circle(top, 3.5, Color(0.9, 0.2, 0.25))
