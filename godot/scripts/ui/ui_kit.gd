class_name UiKit
## Shared look for all menus/panels (dark glass + red accent) and small builders to keep UI code short.

const ACCENT := Color("e63946")
const BG := Color(0.07, 0.08, 0.1, 0.94)
const TEXT := Color("eef0f3")
const DIM := Color("9aa3ae")
static var _theme: Theme

static func theme() -> Theme:
	if _theme: return _theme
	var t = Theme.new()
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "Button", TEXT)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var sb = StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(1, 1, 1, 0.06), "hover": Color(1, 1, 1, 0.14), "pressed": ACCENT, "focus": Color(1, 1, 1, 0.1), "disabled": Color(1, 1, 1, 0.03)}[state]
		sb.set_corner_radius_all(10)
		sb.set_border_width_all(1)
		sb.border_color = ACCENT if state == "focus" else Color(1, 1, 1, 0.12)
		sb.content_margin_left = 14; sb.content_margin_right = 14; sb.content_margin_top = 9; sb.content_margin_bottom = 9
		t.set_stylebox(state, "Button", sb)
	var panel = StyleBoxFlat.new()
	panel.bg_color = BG; panel.set_corner_radius_all(16)
	panel.content_margin_left = 26; panel.content_margin_right = 26; panel.content_margin_top = 22; panel.content_margin_bottom = 22
	panel.shadow_color = Color(0, 0, 0, 0.5); panel.shadow_size = 24
	t.set_stylebox("panel", "PanelContainer", panel)
	var pb_bg = StyleBoxFlat.new(); pb_bg.bg_color = Color(1, 1, 1, 0.1); pb_bg.set_corner_radius_all(3)
	var pb_fill = StyleBoxFlat.new(); pb_fill.bg_color = ACCENT; pb_fill.set_corner_radius_all(3)
	t.set_stylebox("background", "ProgressBar", pb_bg); t.set_stylebox("fill", "ProgressBar", pb_fill)
	_theme = t
	return t

static func label(text: String, size := 18, color := TEXT, wrap := false) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 200
	return l

static func button(text: String, cb: Callable, primary := false) -> Button:
	var b = Button.new()
	b.text = text
	if cb.is_valid(): b.pressed.connect(cb)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if primary:
		var sb: StyleBoxFlat = theme().get_stylebox("normal", "Button").duplicate()
		sb.bg_color = ACCENT; sb.border_color = ACCENT
		b.add_theme_stylebox_override("normal", sb)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	return b

## Centered modal panel on its own CanvasLayer; returns [layer, vbox]
static func modal(parent: Node, width := 680.0, layer_index := 20) -> Array:
	var layer = CanvasLayer.new(); layer.layer = layer_index
	parent.add_child(layer)
	var dim = ColorRect.new(); dim.color = Color(0, 0, 0, 0.5); dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center = CenterContainer.new(); center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.theme = theme()
	layer.add_child(center)
	var panel = PanelContainer.new(); panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var box = VBoxContainer.new(); box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	return [layer, box]
