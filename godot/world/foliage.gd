class_name Foliage
## Trees and bushes made of leaf cards (textures drawn once in code): street trees, olives, stone pines, cypresses.

static var _meshes := {}
static var _mats := {}

static func mesh(kind: String) -> ArrayMesh:
	if not _meshes.has(kind): _meshes[kind] = _build(kind)
	return _meshes[kind]

static func _build(kind: String) -> ArrayMesh:
	var rng := RandomNumberGenerator.new(); rng.seed = hash(kind)
	match kind:
		"street":     # ficus-like round crown
			return _tree(rng, 0.11, 0.17, 2.9, Color(0.33, 0.26, 0.19), "broad", Color(0.3, 0.42, 0.16), 1.15, 15,
				[[Vector3(0, 4.1, 0), Vector3(1.75, 1.6, 1.75)], [Vector3(0.85, 3.5, 0.45), Vector3(1.2, 1.0, 1.2)], [Vector3(-0.75, 3.6, -0.5), Vector3(1.3, 1.1, 1.3)], [Vector3(0.1, 5.2, 0.2), Vector3(1.15, 1.0, 1.15)]])
		"olive":      # low, wide, grey-green
			return _tree(rng, 0.13, 0.26, 1.5, Color(0.36, 0.32, 0.27), "olive", Color(0.46, 0.52, 0.36), 0.95, 15,
				[[Vector3(0.1, 2.5, 0), Vector3(1.4, 1.0, 1.4)], [Vector3(-0.9, 2.1, 0.4), Vector3(1.0, 0.75, 1.0)], [Vector3(0.8, 2.2, -0.5), Vector3(1.05, 0.8, 1.05)]])
		"pine":       # Mediterranean stone pine: umbrella crown on a tall trunk
			return _tree(rng, 0.12, 0.24, 6.6, Color(0.36, 0.24, 0.16), "needle", Color(0.2, 0.33, 0.15), 1.35, 18,
				[[Vector3(0, 7.2, 0), Vector3(2.5, 0.85, 2.5)], [Vector3(1.2, 6.8, 0.7), Vector3(1.5, 0.6, 1.5)], [Vector3(-1.2, 6.9, -0.5), Vector3(1.6, 0.6, 1.6)]])
		"cypress":
			return _tree(rng, 0.1, 0.16, 1.0, Color(0.3, 0.23, 0.17), "needle", Color(0.16, 0.26, 0.13), 0.85, 16,
				[[Vector3(0, 2.0, 0), Vector3(0.7, 1.3, 0.7)], [Vector3(0, 4.0, 0), Vector3(0.6, 1.5, 0.6)], [Vector3(0, 6.0, 0), Vector3(0.36, 1.4, 0.36)]])
	return _tree(rng, 0.0, 0.0, 0.0, Color.BLACK, "broad", Color(0.6, 0.6, 0.6), 0.75, 14, [[Vector3(0, 0.45, 0), Vector3(0.75, 0.6, 0.75)], [Vector3(0.45, 0.35, 0.3), Vector3(0.5, 0.45, 0.5)]])

static func _tree(rng: RandomNumberGenerator, r_top: float, r_base: float, height: float, bark: Color, leaf: String, tint: Color, card: float, per_blob: int, blobs: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	if height > 0.0:
		var st0 := SurfaceTool.new(); st0.begin(Mesh.PRIMITIVE_TRIANGLES)
		var bm := StandardMaterial3D.new(); bm.albedo_color = bark; bm.roughness = 1.0
		var trunk := CylinderMesh.new(); trunk.top_radius = r_top; trunk.bottom_radius = r_base; trunk.height = height + 0.4
		trunk.radial_segments = 7; trunk.rings = 1; trunk.cap_bottom = false
		st0.set_material(bm)
		st0.append_from(trunk, 0, Transform3D(Basis(Vector3.FORWARD, 0.03), Vector3(0, height * 0.5 - 0.1, 0)))
		# a few branches from the top of the trunk into the crown
		var limb := CylinderMesh.new(); limb.top_radius = r_top * 0.35; limb.bottom_radius = r_top * 0.8; limb.height = 1.0; limb.radial_segments = 5; limb.rings = 1
		for b in blobs:
			var from := Vector3(0, height - 0.25, 0)
			var to: Vector3 = b[0]
			var l := from.distance_to(to)
			if l < 0.4: continue
			var y := (to - from) / l
			var x := y.cross(Vector3(0.3, 0.1, 1)).normalized()
			st0.append_from(limb, 0, Transform3D(Basis(x, y * l, x.cross(y)), (from + to) * 0.5))
		st0.commit(out)
	var mid := Vector3.ZERO
	var low := 1e9; var top := -1e9
	for b in blobs:
		mid += b[0] / blobs.size()
		low = minf(low, b[0].y - b[1].y); top = maxf(top, b[0].y + b[1].y)
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in blobs:
		var c: Vector3 = b[0]; var r: Vector3 = b[1]
		for i in per_blob:
			var h := 1.0 - 2.0 * (i + 0.5) / per_blob                       # evenly spread directions
			var a := i * 2.399963 + rng.randf() * 0.5
			var dir := Vector3(cos(a) * sqrt(1.0 - h * h), h, sin(a) * sqrt(1.0 - h * h))
			var p := c + dir * r * rng.randf_range(0.62, 0.86)
			# cards lean between facing outwards and lying flat, at random angles, so no side looks like a grid
			var z := (dir + Vector3(rng.randf_range(-0.7, 0.7), rng.randf_range(-0.2, 0.9), rng.randf_range(-0.7, 0.7))).normalized()
			var x := z.cross(Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT).normalized().rotated(z, rng.randf() * TAU)
			var y := z.cross(x)
			var s := card * rng.randf_range(0.8, 1.2)
			var corners := [p - x * s - y * s, p + x * s - y * s, p + x * s + y * s, p - x * s + y * s]
			var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
			var shade := rng.randf_range(0.85, 1.12)
			for k in [0, 2, 1, 0, 3, 2]:
				var q: Vector3 = corners[k]
				var deep := clampf((q.y - low) / (top - low), 0.0, 1.0)      # darker underneath
				st.set_normal((((q - c) / r).normalized() + (q - mid).normalized() * 0.7 + Vector3.UP * 0.25).normalized())
				st.set_uv(uv[k])
				st.set_color(tint * shade * lerpf(0.5, 1.1, deep))
				st.add_vertex(q)
	st.set_material(_leaf_mat(leaf))
	st.commit(out)
	return out

static func _leaf_mat(kind: String) -> ShaderMaterial:
	if not _mats.has(kind):
		var m := ShaderMaterial.new(); m.shader = load("res://world/shaders/foliage.gdshader")
		m.set_shader_parameter("leaf", _texture(kind))
		_mats[kind] = m
	return _mats[kind]

## A twig full of leaves on a transparent card.
static func _texture(kind: String) -> Texture2D:
	const N := 128
	var rng := RandomNumberGenerator.new(); rng.seed = hash(kind)
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8); img.fill(Color(0.5, 0.55, 0.45, 0.0))
	var count: int = {"broad": 120, "olive": 150, "needle": 230}[kind]
	var long: float = {"broad": 8.5, "olive": 8.0, "needle": 11.0}[kind]
	var wide: float = {"broad": 4.4, "olive": 2.3, "needle": 1.3}[kind]
	for i in count:
		var t := float(i) / count
		var a := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * (N * 0.5 - long - 2.0)
		var c := Vector2(N * 0.5, N * 0.5) + Vector2.from_angle(a) * rad
		var ax := Vector2.from_angle(a + rng.randf_range(-0.9, 0.9))           # leaves point outwards
		var l := long * rng.randf_range(0.7, 1.15); var w := wide * rng.randf_range(0.8, 1.15)
		var shade := lerpf(0.5, 1.0, t) * rng.randf_range(0.85, 1.1)           # the later ones lie on top, brighter
		var col := Color(shade * rng.randf_range(0.86, 1.04), shade, shade * rng.randf_range(0.72, 0.9), 1.0)
		for y in range(int(c.y - l), int(c.y + l) + 1):
			for x in range(int(c.x - l), int(c.x + l) + 1):
				if x < 0 or y < 0 or x >= N or y >= N: continue
				var d := Vector2(x, y) - c
				var u := d.dot(ax) / l; var v := d.dot(Vector2(-ax.y, ax.x)) / w
				if absf(u) < 1.0 and absf(v) < 1.0 - u * u:
					img.set_pixel(x, y, col * (0.82 if absf(v) < 0.16 else 1.0) if kind != "needle" else col)
					var px := img.get_pixel(x, y); px.a = 1.0; img.set_pixel(x, y, px)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
