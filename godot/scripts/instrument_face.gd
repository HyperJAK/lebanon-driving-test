class_name InstrumentFace
extends Control
## Live instruments, drawn in 2D and shown on the dashboard (Cabin). Redraws only when something changed.
## style: "digital" (screen), "dials" (two round gauges with a small display between them), "wide" (one long display)

var car: Vehicle
var viewport: SubViewport
var style := "dials"
var dial_r := 84.0
var max_kmh := 220
var _spd := 0.0
var _rpm := 0.0
var _km := 0.0
var _sig := []
var _wait := 0.0
var _font: Font

const AMBER := Color(1.0, 0.6, 0.12)
const RED := Color(1.0, 0.16, 0.1)
const GREEN := Color(0.2, 1.0, 0.35)
const BLUE := Color(0.3, 0.55, 1.0)
const DIM := Color(0.16, 0.17, 0.19)

func setup(c: Vehicle, d: Dictionary) -> void:
	car = c
	style = d.get("style", "dials")
	dial_r = d.get("r", 84.0)
	max_kmh = d.get("max", 220)
	size = Vector2(512, 112) if style == "wide" else Vector2(512, 205)
	_font = ThemeDB.fallback_font

func tick(dt: float) -> void:
	var live: bool = car.engine_on or car.ignition
	_spd = lerpf(_spd, car.kmh() if live else 0.0, 1.0 - exp(-dt * 12.0))      # needles have a little inertia
	_rpm = lerpf(_rpm, car.rpm if car.engine_on else 0.0, 1.0 - exp(-dt * 10.0))
	_km += absf(car.speed) * dt / 1000.0
	_wait -= dt
	if _wait > 0.0: return
	var sig := [roundi(_spd * 3.0), roundi(_rpm / 25.0), car.gear_mode, car.gear, car.blink_left(), car.blink_right(), car.lights, car.handbrake, car.belt, car.engine_on, live, int(_km * 10.0)]
	if sig == _sig: return
	_sig = sig
	_wait = 1.0 / 30.0
	queue_redraw()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _text(p: Vector2, s: String, px: int, col: Color) -> void:      # centred
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	draw_string(_font, p + Vector2(-w.x * 0.5, px * 0.36), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)

func _draw() -> void:
	var live: bool = car.engine_on or car.ignition
	match style:
		"digital": _digital(live)
		"wide": _wide(live)
		_: _dials(live)

func _gear_text() -> String:
	return car.gear_mode + (str(car.gear + 1) if car.gear_mode == "D" and car.engine_on else "")

func _arrow(p: Vector2, dir: float, on: bool, k := 1.0) -> void:
	var c := GREEN if on else DIM
	draw_colored_polygon(PackedVector2Array([p + Vector2(dir * 13, 0) * k, p + Vector2(0, -10) * k, p + Vector2(0, -4) * k, p + Vector2(-dir * 11, -4) * k, p + Vector2(-dir * 11, 4) * k, p + Vector2(0, 4) * k, p + Vector2(0, 10) * k]), c)

func _tell_brake(p: Vector2) -> void:
	var c := RED if car.handbrake else DIM
	draw_arc(p, 8.5, 0, TAU, 24, c, 2.0, true)
	_text(p, "P", 12, c)
	draw_arc(p, 12.5, -0.8, 0.8, 8, c, 2.0, true)
	draw_arc(p, 12.5, PI - 0.8, PI + 0.8, 8, c, 2.0, true)

func _tell_belt(p: Vector2) -> void:
	var c := DIM if car.belt else RED
	draw_circle(p + Vector2(0, -7), 4.0, c)
	draw_line(p + Vector2(-6, 10), p + Vector2(0, -1), c, 5.0, true)
	draw_line(p + Vector2(6, 10), p + Vector2(0, -1), c, 5.0, true)
	draw_line(p + Vector2(-6, 9), p + Vector2(6, -2), Color.BLACK, 1.6, true)

func _tell_lights(p: Vector2) -> void:
	var c: Color = [DIM, GREEN, BLUE][car.lights]
	draw_arc(p + Vector2(3, 0), 7.0, -PI * 0.5, PI * 0.5, 12, c, 2.0, true)
	draw_line(p + Vector2(3, -7), p + Vector2(3, 7), c, 2.0)
	for k in 3: draw_line(p + Vector2(-9, -5 + k * 5 + (0 if car.lights == 2 else 2)), p + Vector2(0, -5 + k * 5), c, 1.8, true)

func _tell_engine(p: Vector2) -> void:
	var c := DIM if car.engine_on else AMBER
	draw_rect(Rect2(p + Vector2(-8, -4), Vector2(14, 10)), c, false, 2.0)
	draw_line(p + Vector2(-4, -8), p + Vector2(3, -8), c, 2.0)
	draw_line(p + Vector2(8, -2), p + Vector2(8, 5), c, 2.0)

func _tells(y: float, x0: float, gap: float) -> void:
	_tell_brake(Vector2(x0, y)); _tell_belt(Vector2(x0 + gap, y)); _tell_engine(Vector2(x0 + gap * 2, y)); _tell_lights(Vector2(x0 + gap * 3, y))

func _gauge(c: Vector2, r: float, frac: float, n: int, labels: Array, red_from: float, unit: String) -> void:
	var a0 := deg_to_rad(135.0)
	var sweep := deg_to_rad(270.0)
	draw_circle(c, r, Color(0.012, 0.013, 0.016))
	draw_arc(c, r - 1.5, 0, TAU, 64, Color(0.3, 0.31, 0.33), 1.5, true)
	if red_from < 1.0: draw_arc(c, r - 7.0, a0 + sweep * red_from, a0 + sweep, 16, RED, 4.0, true)
	for i in n * 2 + 1:
		var a := a0 + sweep * i / (n * 2.0)
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * (r - 5.0), c + d * (r - (15.0 if i % 2 == 0 else 10.0)), Color(0.92, 0.94, 0.97), 2.2 if i % 2 == 0 else 1.2, true)
	for i in labels.size():
		var a := a0 + sweep * i / (labels.size() - 1.0)
		_text(c + Vector2(cos(a), sin(a)) * (r - 28.0), str(labels[i]), 14, Color(0.92, 0.94, 0.97))
	_text(c + Vector2(0, r * 0.42), unit, 11, Color(0.6, 0.62, 0.66))
	var an := a0 + sweep * clampf(frac, 0.0, 1.0)
	var dn := Vector2(cos(an), sin(an))
	var side := Vector2(-dn.y, dn.x)
	draw_colored_polygon(PackedVector2Array([c - dn * 14.0 + side * 2.6, c + dn * (r - 12.0) + side * 0.9, c + dn * (r - 12.0) - side * 0.9, c - dn * 14.0 - side * 2.6]), Color(1.0, 0.25, 0.12))
	draw_circle(c, 8.0, Color(0.06, 0.06, 0.07))
	draw_arc(c, 8.0, 0, TAU, 24, Color(0.3, 0.3, 0.32), 1.0, true)

func _dials(live: bool) -> void:
	var y := size.y * 0.5
	var lx := 102.0
	var rx := size.x - 102.0
	var rk: int = ceili(car.spec.maxRpm / 1000.0) + 1
	_gauge(Vector2(lx, y), dial_r, _rpm / (rk * 1000.0), rk, range(rk + 1), car.spec.maxRpm / (rk * 1000.0), "x1000 rpm")
	_gauge(Vector2(rx, y), dial_r, _spd / max_kmh, max_kmh / 20, range(0, max_kmh + 1, 40), 1.0, "km/h")
	var box := Rect2(lx + dial_r + 6, 14, rx - lx - dial_r * 2 - 12, size.y - 28)
	draw_style_box(_panel(), box)
	var cx := size.x * 0.5
	if live:
		_text(Vector2(cx, 88), _gear_text(), 44, Color(0.95, 0.97, 1.0))
		_text(Vector2(cx, 126), "%d km/h" % roundi(_spd), 18, Color(0.75, 0.8, 0.86))
		_text(Vector2(cx, 150), "%06.1f km" % (41873.0 + _km), 11, Color(0.5, 0.54, 0.6))
	_arrow(Vector2(cx - 34, 38), -1.0, car.blink_left())
	_arrow(Vector2(cx + 34, 38), 1.0, car.blink_right())
	_tells(172.0, cx - 45, 30)

func _panel() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.01, 0.012, 0.015)
	s.set_corner_radius_all(10)
	return s

## Kia-style screen: speed on the left, rpm on the right, teal frames
func _digital(live: bool) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.004, 0.006, 0.01))
	if not live: 
		_tells(176.0, 211, 30)
		return
	var teal := Color(0.1, 0.75, 0.8)
	for s in [[118.0, _spd / 180.0, str(roundi(_spd)), "km/h"], [394.0, _rpm / 7000.0, "%.1f" % (_rpm / 1000.0), "x1000 rpm"]]:
		var c := Vector2(s[0], 100)
		draw_arc(c, 76, deg_to_rad(140), deg_to_rad(400), 48, Color(0.05, 0.14, 0.17), 9.0, true)
		var f: float = clampf(s[1], 0.0, 1.0)
		if f > 0.004: draw_arc(c, 76, deg_to_rad(140), deg_to_rad(140.0 + 260.0 * f), 48, teal if f < 0.88 else RED, 9.0, true)
		_text(c + Vector2(0, -4), s[2], 56, Color(0.95, 0.98, 1.0))
		_text(c + Vector2(0, 38), s[3], 14, Color(0.55, 0.65, 0.7))
	_text(Vector2(256, 92), _gear_text(), 58, Color(1, 1, 1))
	_text(Vector2(256, 140), "%06.1f km" % (41873.0 + _km), 12, Color(0.5, 0.58, 0.64))
	_arrow(Vector2(226, 34), -1.0, car.blink_left(), 1.2)
	_arrow(Vector2(286, 34), 1.0, car.blink_right(), 1.2)
	_tells(176.0, 211, 30)

func _wide(live: bool) -> void:
	draw_style_box(_panel(), Rect2(Vector2.ZERO, size))
	if live:
		_text(Vector2(256, 52), str(roundi(_spd)), 74, AMBER)
		_text(Vector2(336, 72), "km/h", 14, AMBER)
		_text(Vector2(400, 48), _gear_text(), 46, Color(0.95, 0.97, 1.0))
		for i in 24:
			var on: bool = i < _rpm / car.spec.maxRpm * 24.0
			var c := RED if i > 20 else AMBER
			draw_rect(Rect2(28 + i * 6.6, 70 - i * 1.6, 4.6, 14 + i * 1.6), c if on else Color(c.r * 0.14, c.g * 0.14, c.b * 0.14))
		_text(Vector2(104, 22), "rpm", 12, Color(0.6, 0.5, 0.35))
	_arrow(Vector2(196, 24), -1.0, car.blink_left())
	_arrow(Vector2(318, 24), 1.0, car.blink_right())
	_tells(94.0, 372, 32)
