class_name Cabin
extends Node3D
## The working parts of the player's cabin. They are cut out of the car model itself, so what moves is the real
## thing: the steering wheel turns, the gear lever slides through P R N D, the mirror glass shows a live
## reflection (Mirrors) and the instruments are a live screen (InstrumentFace).
## Per car data: cars.json "cabin". Boxes are [x0, y0, z0, x1, y1, z1] in car space (+x left, +y up, +z forward).
##   steer / lever   {box, mat}: model parts lying completely inside the box (mat = material name regex, optional)
##   steer           split = metres behind the rim where the fixed column starts; or make {pos, r, tilt, spokes}:
##                   a round wheel instead of the model's own (which is then left out)
##   lever           also pivot [x, y, z] (bottom of the stick), plate [x, y, z] = where the P R N D letters sit
##   glass / inner   {box, mat} of the left / interior mirror glass (the right one is the left one mirrored),
##                   or {quad: [x, y, z, width, height]} when the model has none,
##                   with {face: normal, corner: radius} to lay it in the back of the model's housing
##   lever.cover     [x, y, z, width, length] of a small black plate under the letters, hiding printed ones
##   lever.upright   the letters stand in a row on a wall facing the driver
##   stack           {w, top, mid, low, bottom}: centre stack (vents, radio, heater) built over a plain one,
##                   each a [y, z] point of its outline
##   light           strength of the light from the headliner (1)
##   dash            {style, pos, w, tilt}: live instruments. hide: [{box, mat}] = model parts to leave out

const GEARS := ["P", "R", "N", "D"]
const LEVER_SHEAR := [0.42, 0.14, -0.10, -0.36]      # forward lean of the stick in each position
const CAR_LAYER := 4                                # render layer of the player's car (cabin light)
const STEER_TURNS := 480.0                          # degrees of steering wheel from centre to full lock

var car: Vehicle
var glass := {}                  # "left" / "right" / "inner" -> MeshInstance3D in car space
var _steer: Node3D
var _steer_axis := Vector3.BACK
var _lever: Node3D
var _lever_pos := 0.0            # 0 = P ... 3 = D, moves through the positions in between
var _letters: Array[Label3D] = []
var _face: InstrumentFace
var _face_mat: StandardMaterial3D
var _click: AudioStreamPlayer3D
var _last_detent := 0
var _lamp: OmniLight3D
var _light := 1.0

static func attach(c: Vehicle) -> Cabin:
	var n := Cabin.new()
	n.car = c
	n.name = "Cabin"
	c.add_child(n)
	n._build(c.spec.get("cabin", {}))
	return n

func _build(d: Dictionary) -> void:
	var want := {}
	for k in ["steer", "lever"]:
		if d.get(k, {}).has("box"): want[k] = d[k]
	if d.get("glass", {}).has("box"):
		want["left"] = d.glass
		var r: Dictionary = d.glass.duplicate()
		var b: Array = r.box
		r.box = [-b[3], b[1], b[2], -b[0], b[4], b[5]]
		want["right"] = r
	if d.get("inner", {}).has("box"): want["inner"] = d.inner
	for i in d.get("hide", []).size(): want["hide%d" % i] = d.hide[i]
	var got := Cabin.extract(car.model, want) if car.model else {}
	if d.get("steer", {}).has("make"): _make_steering(d.steer.make)
	elif got.has("steer"): _mount_steering(got.steer, d.steer.get("split", 0.0))
	_mount_lever(got.get("lever"), d.get("lever", {}))
	for k in ["left", "right", "inner"]:
		if got.has(k):
			glass[k] = _add_mesh(got[k], self)
	_fallback_glass(d)
	if d.has("dash"): _mount_dash(d.dash)
	if d.has("stack"): _make_stack(d.stack)
	for t in d.get("tint", []): _tint(t)
	_soft_light()

## A little light from the headliner, on the car only, so a dark interior keeps its shape.
func _soft_light() -> void:
	_light = car.spec.get("cabin", {}).get("light", 1.0)
	if car.model:
		for mi in car.model.find_children("*", "MeshInstance3D", true, false): mi.layers = 1 | CAR_LAYER
	for mi in find_children("*", "MeshInstance3D", true, false): mi.layers = 1 | CAR_LAYER
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0, car.spec.H * 0.86, Mirrors.eye_point(car.spec).z + 0.12)
	_lamp.omni_range = 2.2
	_lamp.omni_attenuation = 0.8
	_lamp.light_specular = 0.0              # no lamp glints in shiny trim
	_lamp.light_color = Color(0.95, 0.97, 1.0)
	_lamp.light_cull_mask = CAR_LAYER
	_lamp.shadow_enabled = false
	add_child(_lamp)

func _add_mesh(m: Mesh, parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

## Interior materials the model author left plain (or too shiny): {mat, color (multiplies), rough, metal, normal}
func _tint(t: Dictionary) -> void:
	var rx := RegEx.create_from_string(t.mat)
	for root in [car.model, self]:
		for mi in root.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or String(mi.name).begins_with("WHEEL_"): continue
			for s in mi.mesh.get_surface_count():
				var m = mi.mesh.surface_get_material(s)
				if not (m is StandardMaterial3D) or rx.search(m.resource_name) == null: continue
				var n: StandardMaterial3D = m.duplicate()
				if t.has("color"): n.albedo_color *= Color(t.color)
				if t.has("rough"): n.roughness = t.rough; n.roughness_texture = null
				if t.has("metal"): n.metallic = t.metal; n.metallic_texture = null
				if t.has("normal"): n.normal_scale = t.normal
				mi.mesh.surface_set_material(s, n)

static func _v(a: Array, i := 0) -> Vector3:
	return Vector3(a[i], a[i + 1], a[i + 2])

# ---------------------------------------------------------------- cutting parts out of the model
## Moves the connected parts that lie completely inside each wanted box out of the body and into new meshes
## (car space). want: {key: {box, mat, back}}; back = only the faces looking backwards (mirror glass that is
## modelled in one piece with its housing). Returns {key: ArrayMesh}.
static func extract(model: Node3D, want: Dictionary) -> Dictionary:
	var out := {}
	if want.is_empty(): return out
	var boxes := {}
	var rx := {}
	for k in want:
		var b: Array = want[k].box
		boxes[k] = AABB(_v(b), _v(b, 3) - _v(b))
		rx[k] = RegEx.create_from_string(want[k].get("mat", "."))
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("WHEEL_"): continue
		var body: MeshInstance3D = mi
		var bounds := body.mesh.get_aabb()
		var taken := {}          # surface -> {triangle start: true}
		for s in body.mesh.get_surface_count():
			var mat := body.mesh.surface_get_material(s)
			var mn := mat.resource_name if mat else ""
			var keys := want.keys().filter(func(k): return rx[k].search(mn) != null and boxes[k].intersects(bounds))
			if keys.is_empty(): continue
			var arrays := body.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var ix: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for k in keys:
				var tris := _parts_inside(v, ix, boxes[k])
				if want[k].get("back", false):
					var nn: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
					tris = Array(tris).filter(func(t): return nn[ix[t]].z + nn[ix[t + 1]].z + nn[ix[t + 2]].z < -2.1)
				if tris.is_empty(): continue
				if not taken.has(s): taken[s] = {}
				var pick := PackedInt32Array()
				for t in tris:
					if taken[s].has(t): continue
					taken[s][t] = true
					pick.append(ix[t]); pick.append(ix[t + 1]); pick.append(ix[t + 2])
				if pick.is_empty(): continue
				if not out.has(k): out[k] = ArrayMesh.new()
				_add_indexed(out[k], arrays, pick, mat)
		if not taken.is_empty(): body.mesh = _without(body.mesh, taken)
	return out

## start indices of the triangles whose whole connected part lies inside the box
static func _parts_inside(v: PackedVector3Array, ix: PackedInt32Array, box: AABB) -> Array:
	var near := box.grow(0.02)
	var flag := PackedByteArray()
	flag.resize(v.size())
	var any := false
	for i in v.size():
		if near.has_point(v[i]):
			flag[i] = 2 if box.has_point(v[i]) else 1
			any = true
	if not any: return []
	var par := {}
	var weld := {}
	var find := func(a) -> Variant:
		while par[a] != a:
			par[a] = par[par[a]]
			a = par[a]
		return a
	var cand := []
	var bad := {}
	for t in range(0, ix.size(), 3):
		var a := ix[t]; var b := ix[t + 1]; var c := ix[t + 2]
		if flag[a] == 0 and flag[b] == 0 and flag[c] == 0: continue
		var ids := []
		for q in [a, b, c]:
			var key := Vector3i((v[q] * 4000.0).round())
			if not par.has(key): par[key] = key
			ids.append(key)
		var r = find.call(ids[0])
		par[find.call(ids[1])] = r
		par[find.call(ids[2])] = r
		cand.append([t, ids[0]])
		if flag[a] != 2 or flag[b] != 2 or flag[c] != 2: bad[ids[0]] = true
	var reject := {}
	for k in bad: reject[find.call(k)] = true
	var out := []
	for e in cand:
		if not reject.has(find.call(e[1])): out.append(e[0])
	return out

## a surface with only the vertices it uses
static func _add_indexed(mesh: ArrayMesh, arrays: Array, pick: PackedInt32Array, mat: Material) -> void:
	var map := {}
	var idx := PackedInt32Array()
	var order := PackedInt32Array()
	for i in pick:
		if not map.has(i):
			map[i] = order.size()
			order.append(i)
		idx.append(map[i])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array(); var n := PackedVector3Array()
	for i in order:
		v.append(arrays[Mesh.ARRAY_VERTEX][i])
		n.append(arrays[Mesh.ARRAY_NORMAL][i])
	a[Mesh.ARRAY_VERTEX] = v; a[Mesh.ARRAY_NORMAL] = n; a[Mesh.ARRAY_INDEX] = idx
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		var uv := PackedVector2Array()
		for i in order: uv.append(arrays[Mesh.ARRAY_TEX_UV][i])
		a[Mesh.ARRAY_TEX_UV] = uv
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var tg := PackedFloat32Array()
		for i in order:
			for q in 4: tg.append(arrays[Mesh.ARRAY_TANGENT][i * 4 + q])
		a[Mesh.ARRAY_TANGENT] = tg
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

## copy of a mesh without the taken triangles; untouched surfaces keep their levels of detail
static func _without(src: Mesh, taken: Dictionary) -> ArrayMesh:
	var m := ArrayMesh.new()
	for s in src.get_surface_count():
		var a := src.surface_get_arrays(s)
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]: a[c] = null
		var lods := {}
		if taken.has(s):
			var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var keep := PackedInt32Array()
			for t in range(0, ix.size(), 3):
				if not taken[s].has(t):
					keep.append(ix[t]); keep.append(ix[t + 1]); keep.append(ix[t + 2])
			if keep.is_empty(): continue
			a[Mesh.ARRAY_INDEX] = keep
		else:
			var raw := RenderingServer.mesh_get_surface(src.get_rid(), s)
			var wide: bool = raw.vertex_count > 65535
			for l in raw.get("lods", []):
				var data: PackedByteArray = l.index_data
				var li := PackedInt32Array()
				if wide: li = data.to_int32_array()
				else:
					li.resize(data.size() / 2)
					for q in li.size(): li[q] = data.decode_u16(q * 2)
				lods[l.edge_length] = li
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lods)
		m.surface_set_material(m.get_surface_count() - 1, src.surface_get_material(s))
	return m

static func _points(m: Mesh) -> PackedVector3Array:
	var p := PackedVector3Array()
	for s in m.get_surface_count(): p.append_array(m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	return p

# ---------------------------------------------------------------- steering wheel
## Pivots the wheel at its centre around the column (the disc's thinnest direction, found from its points).
func _mount_steering(m: Mesh, split: float) -> void:
	var pts := _points(m)
	var bb := m.get_aabb()
	var rim := PackedVector3Array()      # the rim only: the column and the stalks would tilt the axis
	var mid := bb.get_center()
	for p in pts:
		if Vector2(p.x - mid.x, p.y - mid.y).length() > bb.size.x * 0.40: rim.append(p)
	if rim.size() < 12: rim = pts
	var c := Vector3.ZERO
	for p in rim: c += p
	c /= rim.size()
	c.x = mid.x
	var cov := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	for k in range(0, rim.size(), maxi(1, rim.size() / 3000)):
		var d := rim[k] - c
		cov.x += d * d.x; cov.y += d * d.y; cov.z += d * d.z
	var tr := cov.x.x + cov.y.y + cov.z.z
	var inv := Basis(Vector3(tr, 0, 0) - cov.x, Vector3(0, tr, 0) - cov.y, Vector3(0, 0, tr) - cov.z)
	var ax := Vector3(0.0, 0.3, -1.0)
	for it in 60: ax = (inv * ax).normalized()      # largest of (tr*I - C) = thinnest direction
	ax.x = 0.0
	ax = ax.normalized()
	if ax.z > 0.0: ax = -ax                          # points at the driver
	if split > 0.0:                                  # the column behind the wheel stays where it is
		var turn := ArrayMesh.new()
		var fixed := ArrayMesh.new()
		for s in m.get_surface_count():
			var a := m.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var sides := [PackedInt32Array(), PackedInt32Array()]
			for t in range(0, ix.size(), 3):
				var behind: bool = ((v[ix[t]] + v[ix[t + 1]] + v[ix[t + 2]]) / 3.0 - c).dot(ax) < -split
				sides[int(behind)].append_array([ix[t], ix[t + 1], ix[t + 2]])
			if sides[0].size() > 0: _add_indexed(turn, a, sides[0], m.surface_get_material(s))
			if sides[1].size() > 0: _add_indexed(fixed, a, sides[1], m.surface_get_material(s))
		if fixed.get_surface_count() > 0: _add_mesh(fixed, self)
		m = turn
	_steer = Node3D.new()
	_steer.position = c
	add_child(_steer)
	_add_mesh(m, _steer).position = -c
	_steer_axis = ax

## A classic round wheel: thin rim, spokes, padded centre, column behind it.
func _make_steering(d: Dictionary) -> void:
	var mount := Node3D.new()
	mount.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(d.get("tilt", 22.0))), _v(d.pos))
	add_child(mount)
	_steer = Node3D.new()
	mount.add_child(_steer)
	_steer_axis = Vector3(0, 0, -1)
	var r: float = d.get("r", 0.19)
	var skin := StandardMaterial3D.new(); skin.albedo_color = Color(0.035, 0.034, 0.033); skin.roughness = 0.5
	var trim := StandardMaterial3D.new(); trim.albedo_color = Color(0.6, 0.6, 0.62); trim.metallic = 0.9; trim.roughness = 0.3
	var add := func(mesh: Mesh, mat: Material, parent: Node3D, xf: Transform3D) -> void:
		var mi := _add_mesh(mesh, parent)
		mi.material_override = mat
		mi.transform = xf
	var flat := Basis(Vector3.RIGHT, PI * 0.5)
	var rim := TorusMesh.new(); rim.outer_radius = r + 0.014; rim.inner_radius = r - 0.014; rim.rings = 56; rim.ring_segments = 14
	add.call(rim, skin, _steer, Transform3D(flat, Vector3.ZERO))
	var pad := CylinderMesh.new(); pad.top_radius = r * 0.40; pad.bottom_radius = r * 0.34; pad.height = 0.03; pad.radial_segments = 36
	add.call(pad, skin, _steer, Transform3D(flat.scaled(Vector3(1.15, 0.85, 1.0)), Vector3(0, 0, 0.018)).rotated(Vector3.UP, PI))
	var badge := CylinderMesh.new(); badge.top_radius = 0.019; badge.bottom_radius = 0.019; badge.height = 0.004
	add.call(badge, trim, _steer, Transform3D(flat, Vector3(0, 0, -0.034)))
	for a in d.get("spokes", [0, 180, 270]):
		var sp := BoxMesh.new(); sp.size = Vector3(r * 0.72, 0.036, 0.012)
		add.call(sp, skin, _steer, Transform3D(Basis(Vector3.BACK, deg_to_rad(a)), Vector3(cos(deg_to_rad(a)), sin(deg_to_rad(a)), 0) * r * 0.63))
	var col := CylinderMesh.new(); col.top_radius = 0.036; col.bottom_radius = 0.036; col.height = 0.24
	add.call(col, skin, mount, Transform3D(flat, Vector3(0, 0, 0.15)))
	for side in [-1.0, 1.0]:                          # indicator / wiper stalks
		var st := CylinderMesh.new(); st.top_radius = 0.006; st.bottom_radius = 0.008; st.height = 0.12
		add.call(st, skin, mount, Transform3D(Basis(Vector3.BACK, PI * 0.5 - side * 0.12), Vector3(side * 0.095, 0.0, 0.075)))

# ---------------------------------------------------------------- gear lever
func _mount_lever(m, d: Dictionary) -> void:
	if not d.has("pivot"): return
	var pivot := _v(d.pivot)
	_lever = Node3D.new()
	_lever.position = pivot
	add_child(_lever)
	if m: _add_mesh(m, _lever).position = -pivot
	else: _make_lever(_lever, d.get("h", 0.2))
	if d.has("cover"):                                              # over the model's own printed letters
		var c: Array = d.cover
		var b := BoxMesh.new(); b.size = Vector3(c[3], 0.002, c[4])
		var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.012, 0.012, 0.013); mat.roughness = 0.45
		var mi := _add_mesh(b, self)
		mi.material_override = mat
		mi.position = Vector3(c[0], c[1], c[2])
	var at := _v(d.plate)
	for i in 4:
		var l := Label3D.new()
		l.text = GEARS[i]
		l.font_size = 48
		l.outline_size = 0
		l.pixel_size = 0.018 / 48.0
		var tilt := deg_to_rad(float(d.get("plate_tilt", 0.0)))       # the console rises towards the front
		l.position = at + Vector3(0, tan(tilt), 1.0) * 0.024 * (1.5 - i)
		l.rotation = Vector3(tilt - PI * 0.5, PI, 0)
		if d.get("upright", false):
			l.position = at + Vector3(0.03 * (1.5 - i), 0, 0)
			l.rotation = Vector3(0, PI, 0)
		l.shaded = false
		l.double_sided = false
		l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		add_child(l)
		_letters.append(l)
	_lever_pos = GEARS.find(car.gear_mode)
	_last_detent = roundi(_lever_pos)
	_click = AudioStreamPlayer3D.new()
	_click.stream = Sfx.clunk()
	_click.volume_db = -8.0
	_click.position = pivot
	add_child(_click)

## Vents, a radio with a lit scale and heater sliders, on a plain block in the dashboard.
func _make_stack(d: Dictionary) -> void:
	var w: float = d.w
	var skin := StandardMaterial3D.new(); skin.albedo_color = Color(0.045, 0.045, 0.05); skin.roughness = 0.7
	var dark := StandardMaterial3D.new(); dark.albedo_color = Color(0.012, 0.012, 0.013); dark.roughness = 0.5
	var trim := StandardMaterial3D.new(); trim.albedo_color = Color(0.5, 0.5, 0.52); trim.metallic = 0.8; trim.roughness = 0.35
	var glow := StandardMaterial3D.new(); glow.albedo_color = Color(0.05, 0.09, 0.07); glow.emission_enabled = true
	glow.emission = Color(0.25, 0.75, 0.45); glow.emission_energy_multiplier = 0.35
	var box := func(mat: Material, x: float, y: float, z: float, sx: float, sy: float, sz: float, tilt := 0.0) -> void:
		var b := BoxMesh.new(); b.size = Vector3(sx, sy, sz)
		var mi := _add_mesh(b, self); mi.material_override = mat
		mi.transform = Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(x, y, z))
	var knob := func(x: float, y: float, z: float, r: float) -> void:
		var c := CylinderMesh.new(); c.top_radius = r; c.bottom_radius = r * 0.88; c.height = 0.016; c.radial_segments = 24
		var mi := _add_mesh(c, self); mi.material_override = dark
		mi.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, y, z - 0.008))
		box.call(trim, x, y + r * 0.55, z - 0.0165, 0.002, r * 0.7, 0.001)
	var top := Vector2(d.top[0], d.top[1]); var mid := Vector2(d.mid[0], d.mid[1])
	var low := Vector2(d.low[0], d.low[1]); var bot := Vector2(d.bottom[0], d.bottom[1])
	# upper panel: two vents
	var z := top.y - 0.004
	box.call(skin, 0.0, (top.x + mid.x) * 0.5, z, w + 0.004, top.x - mid.x + 0.004, 0.006)
	for side in [-1.0, 1.0]:
		var x: float = side * w * 0.245
		var y := lerpf(mid.x, top.x, 0.56)
		box.call(dark, x, y, z - 0.003, w * 0.43, (top.x - mid.x) * 0.60, 0.003)
		for k in 5: box.call(skin, x, y + (k - 2) * (top.x - mid.x) * 0.115, z - 0.0065, w * 0.42, 0.0035, 0.011, 0.5)
		box.call(skin, x, y, z - 0.011, 0.006, (top.x - mid.x) * 0.22, 0.008)
	# slope between the two panels
	var span := low - mid
	box.call(skin, 0.0, (mid.x + low.x) * 0.5, (mid.y + low.y) * 0.5 - 0.003, w + 0.004, span.length() + 0.006, 0.006, atan2(span.y, span.x) + PI)
	# lower panel: radio above, heater below, the gear letters under them
	z = low.y - 0.004
	var h := low.x - bot.x
	box.call(skin, 0.0, (low.x + bot.x) * 0.5, z, w + 0.004, h + 0.004, 0.006)
	var ry := bot.x + h * 0.76
	box.call(dark, 0.0, ry, z - 0.004, 0.19, 0.052, 0.004)
	box.call(glow, 0.0, ry + 0.011, z - 0.0065, 0.10, 0.015, 0.001)
	for k in 5: box.call(skin, (k - 2) * 0.021, ry - 0.012, z - 0.008, 0.018, 0.010, 0.006)
	knob.call(0.073, ry, z - 0.006, 0.013)
	knob.call(-0.073, ry, z - 0.006, 0.013)
	var hy := bot.x + h * 0.44
	for k in 2:
		box.call(dark, 0.0, hy + (k - 0.5) * 0.015, z - 0.0035, 0.13, 0.004, 0.002)
		box.call(trim, 0.035 - 0.07 * k, hy + (k - 0.5) * 0.015, z - 0.007, 0.006, 0.010, 0.009)
	var scale := Label3D.new()
	scale.text = "88  92  96  100  104  108"
	scale.font_size = 32; scale.outline_size = 0; scale.pixel_size = 0.0065 / 32.0
	scale.modulate = Color(0.75, 1.0, 0.85); scale.shaded = false; scale.double_sided = false
	scale.position = Vector3(0, ry + 0.011, z - 0.0075); scale.rotation.y = PI
	add_child(scale)

## a plain selector for models without one: boot, chrome stick, knob
func _make_lever(root: Node3D, h: float) -> void:
	var black := StandardMaterial3D.new(); black.albedo_color = Color(0.02, 0.02, 0.02); black.roughness = 0.55
	var chrome := StandardMaterial3D.new(); chrome.albedo_color = Color(0.75, 0.75, 0.76); chrome.metallic = 1.0; chrome.roughness = 0.2
	var boot := CylinderMesh.new(); boot.bottom_radius = 0.045; boot.top_radius = 0.012; boot.height = h * 0.45
	var stick := CylinderMesh.new(); stick.bottom_radius = 0.006; stick.top_radius = 0.006; stick.height = h * 0.7
	var knob := CapsuleMesh.new(); knob.radius = 0.021; knob.height = 0.062
	for e in [[boot, black, h * 0.2], [stick, chrome, h * 0.55], [knob, black, h * 0.95]]:
		var mi := _add_mesh(e[0], root)
		mi.material_override = e[1]
		mi.position.y = e[2]

# ---------------------------------------------------------------- mirrors without glass in the model
func _fallback_glass(d: Dictionary) -> void:
	var eye := Mirrors.eye_point(car.spec)
	for k in ["left", "right", "inner"]:
		if glass.has(k): continue
		var src: Dictionary = d.get("inner" if k == "inner" else "glass", {})
		if not src.has("quad"): continue
		var q: Array = src.quad
		var pos := _v(q)
		if k == "right": pos.x = -pos.x
		var face := (eye * Vector3(1.0, 1.0, 1.0) - pos).normalized()
		face = (face + Vector3(0, 0, -1.0 if k == "inner" else -3.0)).normalized()    # turned towards the driver
		if src.has("face"):                                      # lies in the back of the model's own housing
			face = _v(src.face).normalized()
			if k == "right": face.x = -face.x
		var b := Basis.looking_at(-face, Vector3.UP)
		var mi := _add_mesh(_pane(q[3], q[4], src.get("corner", 0.018 if k == "inner" else 0.02), Transform3D(b, pos)), self)
		glass[k] = mi
		if k == "inner" and not src.get("housing", true): continue
		if k != "inner": continue
		var black := StandardMaterial3D.new(); black.albedo_color = Color(0.015, 0.015, 0.015); black.roughness = 0.6
		var shell := BoxMesh.new(); shell.size = Vector3(q[3] + 0.016, q[4] + 0.014, 0.022)
		var sm := _add_mesh(shell, self); sm.material_override = black
		sm.transform = Transform3D(b, pos - face * 0.013)
		var arm := CylinderMesh.new(); arm.top_radius = 0.008; arm.bottom_radius = 0.008; arm.height = src.get("arm", 0.1)
		var am := _add_mesh(arm, self); am.material_override = black
		am.rotation.x = src.get("lean", 0.5)
		am.position = pos + Vector3(0, 0.0, 0.018) + am.basis.y * arm.height * 0.5

## flat rounded rectangle, vertices in car space, facing +Z of xf
static func _pane(w: float, h: float, r: float, xf: Transform3D) -> ArrayMesh:
	var v := PackedVector3Array([xf.origin])
	var n := PackedVector3Array([xf.basis.z])
	var ix := PackedInt32Array()
	for c in 4:
		var cc := Vector2((w * 0.5 - r) * (1 if c in [0, 3] else -1), (h * 0.5 - r) * (1 if c < 2 else -1))
		for s in 5:
			var a := (c + s / 4.0) * PI * 0.5
			v.append(xf * Vector3(cc.x + cos(a) * r, cc.y + sin(a) * r, 0))
			n.append(xf.basis.z)
	for i in 20: ix.append_array([0, 1 + (i + 1) % 20, 1 + i])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v; a[Mesh.ARRAY_NORMAL] = n; a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

# ---------------------------------------------------------------- instruments
func _mount_dash(d: Dictionary) -> void:
	_face = InstrumentFace.new()
	_face.setup(car, d)
	var vp := SubViewport.new()
	vp.size = Vector2i(_face.size)
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.msaa_2d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.add_child(_face)
	add_child(vp)
	var q := QuadMesh.new()
	q.size = Vector2(d.w, d.w * _face.size.y / _face.size.x)
	var mi := _add_mesh(q, self)
	_face_mat = StandardMaterial3D.new()
	_face_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_face_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if d.get("style", "dials") == "digital" else BaseMaterial3D.TRANSPARENCY_ALPHA
	_face_mat.albedo_texture = vp.get_texture()
	_face_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mi.material_override = _face_mat
	mi.transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(-float(d.get("tilt", 0.0)))), _v(d.pos))
	_face.viewport = vp

# ---------------------------------------------------------------- every frame
func _process(dt: float) -> void:
	if _steer:
		_steer.transform.basis = Basis(_steer_axis, car.steer_in * deg_to_rad(STEER_TURNS))
	if _lever:
		var want := float(GEARS.find(car.gear_mode))
		_lever_pos = move_toward(_lever_pos, want, dt * 11.0)
		var detent := roundi(_lever_pos)
		if detent != _last_detent:
			_last_detent = detent
			_click.pitch_scale = randf_range(0.94, 1.06)
			_click.play()
		# rests in its slot, eases out of it and into the next one
		var i := clampi(floori(_lever_pos), 0, 2)
		var lean := lerpf(LEVER_SHEAR[i], LEVER_SHEAR[i + 1], smoothstep(0.0, 1.0, _lever_pos - i))
		_lever.transform.basis = Basis(Vector3.RIGHT, Vector3(0, 1.0 - absf(lean) * 0.12, lean), Vector3.BACK)
		for k in 4:
			var on: bool = GEARS[k] == car.gear_mode
			_letters[k].modulate = (Color(1.0, 0.45, 0.2) if on else Color(0.5, 0.5, 0.52)) if car.engine_on or car.ignition else (Color(0.6, 0.6, 0.62) if on else Color(0.25, 0.25, 0.26))
	_lamp.light_energy = (0.05 if car.night else 0.42) * _light
	if _face:
		_face.tick(dt)
		_face_mat.albedo_color = Color.WHITE * (0.55 if car.lights > 0 and car.night else 1.0)
