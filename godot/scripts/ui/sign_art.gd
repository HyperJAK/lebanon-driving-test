class_name SignArt
extends Control
## Draws a road sign (128x128 design space) with Godot's 2D drawing API. Used in quizzes and,
## rendered once into a texture by Signs.texture(), on the 3D sign posts. Add a sign: data/signs.json + a case below.

static var INFO: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/signs.json"))
static var _cache = {}
var type = "stop"

const R := Color("dd2222"); const B := Color("1d5bbf"); const W := Color.WHITE; const K := Color("111111")

## Texture of a sign (cached). The off-screen viewport that holds the picture lives under the root window, because the
## cache outlives the scene: owned by the scene, every sign would be blank from the second drive on.
static func texture(type_: String, host: Node) -> Texture2D:
	if _cache.has(type_): return _cache[type_]
	var vp = SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var art = SignArt.new(); art.type = type_; art.size = Vector2(256, 256)
	vp.add_child(art)
	host.get_tree().root.add_child.call_deferred(vp)
	_cache[type_] = vp.get_texture()
	return _cache[type_]

func _draw() -> void:
	var s = minf(size.x, size.y) / 128.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(s, s))
	var c = Vector2(64, 64)
	if type.begins_with("speed"):     # any limit: speed20, speed40, speed120...
		_ring(W, R, 14)
		var n = type.substr(5)
		_txt(n, 44 if n.length() > 2 else 54, K, 66)
		return
	match type:
		"stop":
			var oct = PackedVector2Array()
			for i in 8: oct.append(c + Vector2.from_angle(PI / 8 + i * PI / 4) * 62)
			draw_colored_polygon(oct, R)
			oct.append(oct[0]); draw_polyline(oct, W, 4)
			_txt("STOP", 30, W, 54); _txt("قف", 28, W, 90)
		"yield": _tri(true)
		"noEntry": draw_circle(c, 60, R); draw_rect(Rect2(22, 54, 84, 20), W)
		"speed30", "speed50", "speed80", "speed100": _ring(W, R, 14); _txt(type.substr(5), 44 if type == "speed100" else 54, K, 66)
		"roundabout":
			draw_circle(c, 60, B)
			for i in 3:
				var a0 = i * TAU / 3
				draw_arc(c, 28, a0, a0 + 1.4, 10, W, 11)
				var tip = c + Vector2.from_angle(a0 + 1.6) * 28
				var dir = Vector2.from_angle(a0 + 1.6 + PI / 2)
				draw_colored_polygon(PackedVector2Array([tip + dir * 12, tip - dir.orthogonal() * 12 - dir * 4, tip + dir.orthogonal() * 12 - dir * 4]), W)
		"pedestrian":
			draw_rect(Rect2(4, 4, 120, 120), B)
			draw_colored_polygon(PackedVector2Array([Vector2(64, 14), Vector2(116, 108), Vector2(12, 108)]), W)
			_person(Vector2(64, 80), 1.1); draw_rect(Rect2(30, 104, 68, 4), K)
		"school": _tri(false); _person(Vector2(52, 78), 0.8); _person(Vector2(78, 82), 0.65)
		"noParking": _ring(B, R, 12); _slash()
		"noStopping": _ring(B, R, 12); _slash(); draw_line(Vector2(106, 22), Vector2(22, 106), R, 12)
		"noOvertaking": _ring(W, R, 14); draw_rect(Rect2(70, 48, 26, 36), R); draw_rect(Rect2(32, 48, 26, 36), K)
		"noUturn":
			_ring(W, R, 14)
			draw_polyline(PackedVector2Array([Vector2(48, 100), Vector2(48, 56)]), K, 10)
			draw_arc(Vector2(64, 56), 16, PI, TAU, 10, K, 10); draw_line(Vector2(80, 56), Vector2(80, 80), K, 10)
			_slash()
		"keepRight": draw_circle(c, 60, B); _arrow(PI * 0.75)
		"priority":
			draw_colored_polygon(PackedVector2Array([Vector2(64, 2), Vector2(126, 64), Vector2(64, 126), Vector2(2, 64)]), W)
			draw_colored_polygon(PackedVector2Array([Vector2(64, 19), Vector2(109, 64), Vector2(64, 109), Vector2(19, 64)]), Color("f2c230"))
		"signals":
			_tri(false); draw_rect(Rect2(54, 46, 20, 50), K)
			for i in 3: draw_circle(Vector2(64, 55 + i * 16), 6, [R, Color("f2c230"), Color("22aa22")][i])
		"slippery": _tri(false); draw_rect(Rect2(48, 60, 32, 16), K); draw_polyline(_bez(Vector2(44, 98), Vector2(56, 84), Vector2(64, 104), Vector2(84, 86)), K, 4)
		"steepHill": _tri(false); draw_colored_polygon(PackedVector2Array([Vector2(30, 100), Vector2(98, 100), Vector2(98, 60)]), K); _txt("10%", 18, W, 90)
		"hairpin": _tri(false); draw_polyline(_bez(Vector2(56, 102), Vector2(40, 80), Vector2(88, 76), Vector2(70, 50)), K, 7)
		"noHorn":
			_ring(W, R, 14)
			draw_colored_polygon(PackedVector2Array([Vector2(36, 54), Vector2(60, 54), Vector2(90, 36), Vector2(90, 92), Vector2(60, 74), Vector2(36, 74)]), K)
			_slash()
		"oneWay": draw_rect(Rect2(4, 24, 120, 80), B); _arrow(PI / 2)
		_: _ring(W, R, 14); _txt("?", 50, K, 66)

func _ring(fill: Color, ring: Color, rw: float) -> void:
	draw_circle(Vector2(64, 64), 60, ring); draw_circle(Vector2(64, 64), 60 - rw, fill)

func _tri(inverted: bool) -> void:
	if inverted:
		draw_colored_polygon(PackedVector2Array([Vector2(4, 10), Vector2(124, 10), Vector2(64, 118)]), R)
		draw_colored_polygon(PackedVector2Array([Vector2(24, 22), Vector2(104, 22), Vector2(64, 94)]), W)
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(64, 6), Vector2(124, 116), Vector2(4, 116)]), R)
		draw_colored_polygon(PackedVector2Array([Vector2(64, 30), Vector2(104, 104), Vector2(24, 104)]), W)

func _txt(t: String, sz: int, col: Color, y: float) -> void:
	var f = ThemeDB.fallback_font
	var w = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string(f, Vector2(64 - w / 2, y + sz * 0.35), t, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)

func _slash() -> void: draw_line(Vector2(22, 22), Vector2(106, 106), R, 12)

func _arrow(rot: float) -> void:
	var pts = PackedVector2Array()
	for p in [Vector2(0, -36), Vector2(22, -8), Vector2(8, -8), Vector2(8, 34), Vector2(-8, 34), Vector2(-8, -8), Vector2(-22, -8)]:
		pts.append(Vector2(64, 64) + p.rotated(rot))
	draw_colored_polygon(pts, W)

func _person(p: Vector2, s: float) -> void:
	draw_circle(p + Vector2(0, -22 * s), 7 * s, K)
	draw_rect(Rect2(p + Vector2(-5, -14) * s, Vector2(10, 22) * s), K)
	draw_rect(Rect2(p + Vector2(-9, 6) * s, Vector2(6, 18) * s), K)
	draw_rect(Rect2(p + Vector2(3, 6) * s, Vector2(6, 18) * s), K)

func _bez(a: Vector2, b: Vector2, c2: Vector2, d: Vector2) -> PackedVector2Array:
	var out = PackedVector2Array()
	for i in 13:
		var t = i / 12.0
		out.append(a.bezier_interpolate(b, c2, d, t))
	return out
