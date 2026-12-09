class_name RoadPaint
## Painted road markings as Decals, so they lie exactly on the (sloped, curved) road surface instead of
## floating boxes: stop bars, "STOP" lettering, zebra crossings. Textures are drawn once in code.
## Decals only paint render layer OsmWorld.ROAD_LAYER (road surfaces), never cars or people.

static var _tex := {}

## Place a decal lying on the road: centre p, heading h (direction of travel = local +Z), size in metres.
static func decal(parent: Node, p: Vector3, h: float, size_x: float, size_z: float, tex: Texture2D, layer := 2) -> Decal:
	var d := Decal.new()
	d.size = Vector3(size_x, 1.6, size_z)
	d.texture_albedo = tex
	d.cull_mask = layer
	d.modulate = Color(0.93, 0.93, 0.9)
	d.albedo_mix = 1.0
	d.upper_fade = 0.05; d.lower_fade = 0.05
	d.distance_fade_enabled = true; d.distance_fade_begin = 140.0; d.distance_fade_length = 30.0
	parent.add_child(d)
	d.global_transform = Transform3D(Basis(Vector3.UP, h), p + Vector3.UP * 0.3)
	return d

static func stop_bar(parent: Node, ln: Dictionary) -> void:
	var p := Vector3(ln.x, ln.y, ln.z)
	decal(parent, p, ln.h, ln.lane_w, 0.5, texture("bar"))
	# STOP lettering before the bar, readable by the approaching driver
	if ln.get("kind", "") == "stop":
		decal(parent, p - ln.f * 3.6, ln.h + PI, minf(ln.lane_w * 0.9, 3.0), 3.2, texture("stop"))

static func zebra(parent: Node, ln: Dictionary, road_w: float) -> void:
	var c: Vector3 = Vector3(ln.x, ln.y, ln.z) + ln.left * (0.0 if road_w <= ln.lane_w else ln.lane_w / 2.0)
	decal(parent, c, ln.h, road_w - 0.4, 3.5, texture("zebra"))

static func texture(kind: String) -> Texture2D:
	if _tex.has(kind): return _tex[kind]
	var img: Image
	match kind:
		"bar":
			img = Image.create(64, 16, false, Image.FORMAT_RGBA8); img.fill(Color.WHITE)
		"zebra":   # stripes across the road: 0.5 m paint, 0.5 m gap (the texture covers 1 stripe per 32 px)
			img = Image.create(512, 32, false, Image.FORMAT_RGBA8); img.fill(Color(0, 0, 0, 0))
			for x in range(0, 512, 32): img.fill_rect(Rect2i(x + 4, 0, 16, 32), Color.WHITE)
		"stop":
			img = Image.create(256, 512, false, Image.FORMAT_RGBA8); img.fill(Color(0, 0, 0, 0))
			_word(img, "STOP")
	_wear(img)
	img.generate_mipmaps()
	_tex[kind] = ImageTexture.create_from_image(img)
	return _tex[kind]

## Block letters on a 5 x 9 grid, stretched lengthways as on real roads (they read normally from a car).
const GLYPHS := {
	"S": [[0, 0, 5, 1], [0, 0, 1, 5], [0, 4, 5, 5], [4, 4, 5, 9], [0, 8, 5, 9]],
	"T": [[0, 0, 5, 1], [2, 0, 3, 9]],
	"O": [[0, 0, 5, 1], [0, 8, 5, 9], [0, 0, 1, 9], [4, 0, 5, 9]],
	"P": [[0, 0, 5, 1], [0, 0, 1, 9], [4, 0, 5, 5], [0, 4, 5, 5]],
}
static func _word(img: Image, word: String) -> void:
	var n := word.length()
	var cw := img.get_width() / float(n)
	var ux := cw * 0.78 / 5.0
	var uy := img.get_height() * 0.9 / 9.0
	for i in n:
		var x0 := i * cw + cw * 0.11
		for r in GLYPHS[word[i]]:
			img.fill_rect(Rect2i(roundi(x0 + r[0] * ux), roundi(img.get_height() * 0.05 + r[1] * uy), roundi((r[2] - r[0]) * ux), roundi((r[3] - r[1]) * uy)), Color.WHITE)

## Chip the paint a little so it looks like years of traffic went over it.
static func _wear(img: Image) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = img.get_width() * 31 + img.get_height()
	for i in img.get_width() * img.get_height() / 40:
		var x := rng.randi() % img.get_width(); var y := rng.randi() % img.get_height()
		var c: Color = img.get_pixel(x, y)
		if c.a > 0.0:
			var s := rng.randi_range(1, 3)
			img.fill_rect(Rect2i(x, y, s, s), Color(1, 1, 1, rng.randf_range(0.0, 0.6)))
