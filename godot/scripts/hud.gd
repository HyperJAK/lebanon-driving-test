class_name Hud
extends CanvasLayer
## Minimal driving HUD (speed, gear, rpm, cabin icons). The full exam HUD gets ported later.

var car: Vehicle
var _label: Label
var _keys: Label

func _ready() -> void:
	_label = Label.new()
	_label.position = Vector2(24, 24)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	add_child(_label)
	_keys = Label.new()
	_keys.text = "W/S gas-brake  A/D steer  1 P 2 R 3 N 4 D  Space handbrake  I engine  Q/E signals  H hazards  L lights  C camera  R reset"
	_keys.add_theme_font_size_override("font_size", 14)
	_keys.add_theme_constant_override("outline_size", 4)
	_keys.add_theme_color_override("font_outline_color", Color.BLACK)
	_keys.anchor_top = 1.0; _keys.anchor_bottom = 1.0
	_keys.position = Vector2(24, -36)
	add_child(_keys)

func _process(_dt: float) -> void:
	if car == null: return
	var g := car.gear_mode
	if g == "D": g += str(car.gear + 1)
	var flags := []
	if car.engine_on: flags.append("ENGINE")
	if car.handbrake: flags.append("(P) HANDBRAKE")
	if car.indicator: flags.append("<-" if car.indicator == "L" else "->")
	if car.hazards: flags.append("HAZARDS")
	if car.lights: flags.append("LIGHTS" if car.lights == 1 else "HIGH BEAM")
	if not car.belt: flags.append("NO BELT")
	_label.text = "%s\n%d km/h   %s   %d rpm\n%s" % [car.spec.name, roundi(car.kmh()), g, roundi(car.rpm), "  ".join(flags)]
