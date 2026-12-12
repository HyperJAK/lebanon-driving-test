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
var _ip_box: VBoxContainer
var _keys_t := 0.0
var _timer: Label
var _toasts: VBoxContainer
var _arrow: NavArrow
var _dist: Label
var _nav: PanelContainer
var _speed: Label
var _gear: GearStrip
var _icons: Telltales
var _limit: SignArt
var _gap: Label
var _cockpit: CenterContainer
var _cockpit_buttons: Array = []
var _mirror_row: HBoxContainer
var _wheel: SteerGauge
var _keys: Label

func _ready() -> void:
	var root = Control.new(); root.set_anchors_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiKit.theme()
	add_child(root)
	# instructions: top centre from the driver's seat, top left beside the mirrors from outside
	_ip_box = VBoxContainer.new(); _ip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(_ip_box)
	var ip = _panel(_ip_box)
	var iv = VBoxContainer.new(); iv.add_theme_constant_override("separation", 3); ip.add_child(iv)
	_stage = UiKit.label("", 12, UiKit.ACCENT.lightened(0.15)); iv.add_child(_stage)
	_say = UiKit.label("", 19, UiKit.TEXT, true); iv.add_child(_say)
	_hint = UiKit.label("", 14, UiKit.DIM, true); iv.add_child(_hint)
	_place_instructions(false)
	# right-hand column: score and marks lost, navigation arrow, gap. Each panel is only as big as its contents.
	var col = VBoxContainer.new(); col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 8)
	col.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	col.offset_left = -296; col.offset_right = -16; col.offset_top = 14
	root.add_child(col)
	var sp = _panel(col); sp.size_flags_horizontal = Control.SIZE_SHRINK_END
	var sv = VBoxContainer.new(); sp.add_child(sv)
	_score = UiKit.label("20/20", 30, Color("4fd17a")); _score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; sv.add_child(_score)
	_marks = UiKit.label("", 13, Color("ffb3b7"), true); _marks.custom_minimum_size.x = 240; _marks.visible = false; sv.add_child(_marks)
	_nav = _panel(col); _nav.size_flags_horizontal = Control.SIZE_SHRINK_END
	var nv = VBoxContainer.new(); nv.add_theme_constant_override("separation", 0); _nav.add_child(nv)
	_arrow = NavArrow.new(); _arrow.custom_minimum_size = Vector2(54, 54); nv.add_child(_arrow)
	_dist = UiKit.label("", 14, UiKit.TEXT); _dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; nv.add_child(_dist)
	_gap = UiKit.label("", 18, Color("4fd17a")); _gap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; col.add_child(_gap)
	_timer = UiKit.label("", 30); _timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer.add_theme_constant_override("outline_size", 8); _timer.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_timer.set_anchors_preset(Control.PRESET_CENTER_TOP); _timer.offset_left = -100; _timer.offset_right = 100; _timer.offset_top = 146; _timer.visible = false
	root.add_child(_timer)
	# toasts (left)
	_toasts = VBoxContainer.new(); _toasts.position = Vector2(16, 330); _toasts.custom_minimum_size.x = 420
	root.add_child(_toasts)
	# dashboard (bottom left)
	var dbox = VBoxContainer.new(); dbox.alignment = BoxContainer.ALIGNMENT_END; dbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dbox.set_anchors_preset(Control.PRESET_BOTTOM_LEFT); dbox.offset_left = 16; dbox.offset_right = 700; dbox.offset_top = -140; dbox.offset_bottom = -16
	root.add_child(dbox)
	var dp = _panel(dbox); dp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var dh = HBoxContainer.new(); dh.add_theme_constant_override("separation", 14); dp.add_child(dh)
	_limit = SignArt.new(); _limit.custom_minimum_size = Vector2(50, 50); dh.add_child(_limit)
	_wheel = SteerGauge.new(); _wheel.custom_minimum_size = Vector2(50, 50); dh.add_child(_wheel)
	_speed = UiKit.label("0", 38); _speed.custom_minimum_size.x = 66; _speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; dh.add_child(_speed)
	dh.add_child(UiKit.label("km/h", 14, UiKit.DIM))
	_gear = GearStrip.new(); _gear.custom_minimum_size = Vector2(112, 50); dh.add_child(_gear)
	_icons = Telltales.new(); _icons.custom_minimum_size = Vector2(196, 50); dh.add_child(_icons)
	_keys = UiKit.label("W/S gas-brake · A/D turn the wheel · 1-4 P R N D · Space handbrake · I engine · Q/E signals · H hazards · B belt · L lights · M mirrors · Z/X shoulder check · Mouse look · Wheel zoom · C camera · Tab cockpit · Esc pause / settings · F1 hide this", 12, Color(1, 1, 1, 0.6))
	_keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_keys.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE); _keys.offset_top = -44; _keys.offset_right = -16; _keys.offset_left = 660
	_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; _keys.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM; _keys.grow_vertical = Control.GROW_DIRECTION_BEGIN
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
	session.cockpit_requested.connect(func(show: bool) -> void:
		_cockpit.visible = show
		if show:
			for b in _cockpit_buttons: b.text = b.text.trim_prefix("✔ ")
			session.car.ignition = false)

func menu_open() -> bool:
	return _cockpit.visible

func show_mirrors(m: Mirrors) -> void:
	for c in _mirror_row.get_children(): c.queue_free()
	_mirror_row.visible = m != null
	_place_instructions(m != null)
	if m == null: return
	for n in ["left", "inner", "right"]:
		if not m.textures.has(n): continue
		var tr = TextureRect.new()
		tr.texture = m.textures[n]
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.material = _strip_material()
		var w := 320.0 if n == "inner" else 190.0
		tr.custom_minimum_size = Vector2(w, minf(w / m.aspects[n], 128.0))
		tr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_mirror_row.add_child(tr)

## The mirror pictures are in linear light: reverse them like a mirror and bring them to screen brightness.
static var _strip_mat: ShaderMaterial
static func _strip_material() -> ShaderMaterial:
	if _strip_mat: return _strip_mat
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	vec3 c = max(texture(TEXTURE, vec2(1.0 - UV.x, UV.y)).rgb, vec3(0.0)) * 0.9;
	c = clamp((c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14), 0.0, 1.0);
	c = mix(12.92 * c, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
	vec2 e = min(UV, 1.0 - UV) / fwidth(UV);
	COLOR = vec4(mix(vec3(0.02), c, step(2.0, min(e.x, e.y))), 1.0);
}
"""
	_strip_mat = ShaderMaterial.new()
	_strip_mat.shader = sh
	return _strip_mat

func _place_instructions(outside: bool) -> void:
	if outside:
		_ip_box.anchor_left = 0.0; _ip_box.anchor_right = 0.5
		_ip_box.offset_left = 16; _ip_box.offset_right = -392           # up to the mirror strip
	else:
		_ip_box.anchor_left = 0.5; _ip_box.anchor_right = 0.5
		_ip_box.offset_left = -330; _ip_box.offset_right = 330
	_ip_box.offset_top = 12

static func _panel(parent: Control) -> PanelContainer:
	var p = PanelContainer.new()
	var sb = StyleBoxFlat.new(); sb.bg_color = Color(0.07, 0.08, 0.1, 0.78); sb.set_corner_radius_all(10)
	sb.content_margin_left = 14; sb.content_margin_right = 14; sb.content_margin_top = 8; sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(p)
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
		var b = UiKit.button(a[1], Callable())
		_cockpit_buttons.append(b)
		b.pressed.connect(func() -> void:
			if a[0] == "belt": session.car.belt = true
			if a[0] == "dash": session.car.ignition = true      # key on: the warning lights come up
			if not b.text.begins_with("✔"): b.text = "✔ " + b.text
			session.car.act(a[0]))
		b.focus_mode = Control.FOCUS_NONE
		v.add_child(b)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_TAB:
		_cockpit.visible = not _cockpit.visible
		get_viewport().set_input_as_handled()
	elif e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_F1:
		_keys.visible = not _keys.visible
		_keys.modulate.a = 1.0
		_keys_t = -1e9

func _process(_dt: float) -> void:
	var c = session.car
	if c == null: return
	_wheel.angle = c.steer_in * deg_to_rad(450.0)
	_wheel.queue_redraw()
	_speed.text = str(roundi(c.kmh()))
	_gear.mode = c.gear_mode
	_icons.show_car(c)
	_hint.visible = _hint.text != ""
	if _keys.visible:                                   # the key list fades once you are on your way
		_keys_t += _dt
		_keys.modulate.a = clampf((40.0 - _keys_t) * 0.5, 0.0, 1.0)
	var sc = session.score
	_score.text = "%d/20" % sc.value()
	_score.add_theme_color_override("font_color", Color("4fd17a") if sc.value() >= 10 else Color("ff5a64"))
	var last = sc.marks.slice(maxi(0, sc.marks.size() - 3))
	_marks.text = "\n".join(last.map(func(m): return "−%d %s" % [m.pts, m.text]))
	_marks.visible = not last.is_empty()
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
		_arrow.angle = -a
		_arrow.queue_redraw()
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

## Arrow to the next point of the route: straight up = straight ahead.
class NavArrow extends Control:
	var angle := 0.0
	func _draw() -> void:
		draw_set_transform(size / 2.0, angle, Vector2.ONE * minf(size.x, size.y) / 54.0)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -24), Vector2(17, 19), Vector2(0, 10)]), Color("4fc3f7"))
		draw_colored_polygon(PackedVector2Array([Vector2(0, -24), Vector2(0, 10), Vector2(-17, 19)]), Color("81d4fa"))

## P R N D with the engaged one lit, like the display beside a selector lever.
class GearStrip extends Control:
	var mode := "P":
		set(v):
			if v != mode: queue_redraw()
			mode = v
	func _draw() -> void:
		var font := get_theme_default_font()
		for i in 4:
			var x := size.x * (i + 0.5) / 4.0
			var on: bool = "PRND"[i] == mode
			if on:
				var sb := StyleBoxFlat.new(); sb.bg_color = UiKit.ACCENT; sb.set_corner_radius_all(6)
				draw_style_box(sb, Rect2(x - 12, size.y / 2.0 - 15, 24, 30))
			draw_string(font, Vector2(x - 12, size.y / 2.0 + 7), "PRND"[i], HORIZONTAL_ALIGNMENT_CENTER, 24, 20, Color.WHITE if on else Color(1, 1, 1, 0.4))

## Dashboard lamps drawn like the real symbols: indicators, hazards, handbrake, seatbelt, lights, engine off.
class Telltales extends Control:
	var _state := []
	func show_car(c: Vehicle) -> void:
		var s := [c.blink_left(), c.blink_right(), c.hazards, c.handbrake, not c.belt, c.lights, not c.engine_on]
		if s == _state: return
		_state = s
		queue_redraw()
	func _draw() -> void:
		if _state.is_empty(): return
		var off := Color(1, 1, 1, 0.14)
		var y := size.y / 2.0
		var green := Color("4fd17a"); var red := Color("ff5a64")
		for k in 2:                                   # indicators at both ends
			var x := 10.0 if k == 0 else size.x - 10.0
			var d := -1.0 if k == 0 else 1.0
			draw_colored_polygon(PackedVector2Array([Vector2(x + d * 9, y), Vector2(x - d * 1, y - 9), Vector2(x - d * 1, y - 4), Vector2(x - d * 9, y - 4), Vector2(x - d * 9, y + 4), Vector2(x - d * 1, y + 4), Vector2(x - d * 1, y + 9)]), green if _state[k] else off)
		var step := (size.x - 44.0) / 4.0
		var x0 := 22.0 + step / 2.0
		# handbrake: P in a circle with brake-shoe arcs
		var col: Color = red if _state[3] else off
		var font := get_theme_default_font()
		var c := Vector2(x0, y)
		draw_arc(c, 9, 0, TAU, 28, col, 2.0, true)
		draw_arc(c, 13.5, -0.8, 0.8, 12, col, 2.0, true); draw_arc(c, 13.5, PI - 0.8, PI + 0.8, 12, col, 2.0, true)
		draw_string(font, c + Vector2(-8, 5), "P", HORIZONTAL_ALIGNMENT_CENTER, 16, 13, col)
		# seatbelt: a person with a sash
		col = red if _state[4] else off
		c = Vector2(x0 + step, y)
		draw_circle(c + Vector2(0, -8), 4.0, col)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-7, 12), c + Vector2(-7, 0), c + Vector2(-3, -3), c + Vector2(3, -3), c + Vector2(7, 0), c + Vector2(7, 12)]), col)
		draw_line(c + Vector2(6, -3), c + Vector2(-7, 11), Color(0.07, 0.08, 0.1), 2.5, true)
		# headlights: green low beam, blue high beam
		col = off if _state[5] == 0 else (green if _state[5] == 1 else Color("5aa2ff"))
		c = Vector2(x0 + step * 2.0, y)
		var lamp := PackedVector2Array()
		for i in 13: lamp.append(c + Vector2(1.0 + sin(PI * i / 12.0) * 9.0, -8.0 + 16.0 * i / 12.0))
		draw_colored_polygon(lamp, col)
		for i in 4:
			var ly := c.y - 6.0 + i * 4.0
			draw_line(Vector2(c.x - 2, ly), Vector2(c.x - 11, ly + (3.0 if _state[5] != 2 else 0.0)), col, 2.0, true)
		# engine off
		col = Color("ffd166") if _state[6] else off
		c = Vector2(x0 + step * 3.0, y)
		draw_arc(c, 8.5, -PI / 2.0 + 0.55, TAU - PI / 2.0 - 0.55, 24, col, 2.4, true)
		draw_line(c + Vector2(0, -11), c + Vector2(0, -2), col, 2.4, true)
