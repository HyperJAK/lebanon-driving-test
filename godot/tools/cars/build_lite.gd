extends SceneTree
## Bakes the light versions of the cars used for traffic and parked cars (assets/cars/lite/<id>.scn).
## A full model is up to 450k triangles in 80 surfaces, most of it cabin parts nobody sees from the street. Here
## everything hidden is dropped, all materials become one (colour, roughness, metal and lamps stored per vertex),
## windows become dark reflective glass, and the triangle count is brought down with LODs on top.
## Same contract as the full models: BODY + WHEEL_FL/FR/RL/RR. Re-run after changing a car model:
##   godot --headless --path godot --script res://tools/cars/build_lite.gd -- [car ids]

const BODY_TRIS := 26000
const WHEEL_TRIS := 2200
const KIND := {"PAINT": 0.25, "TAIL_LIGHT": 0.5, "HEAD_LIGHT": 0.75}

var dirs: Array = []

func _init() -> void:
	for i in 44:                                          # evenly spread directions a street camera could look from
		var y := lerpf(-0.12, 1.0, (i + 0.5) / 44.0)
		var a := i * 2.399963
		var r := sqrt(1.0 - y * y)
		dirs.append(Vector3(cos(a) * r, y, sin(a) * r))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/cars/lite"))
	var specs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var only := OS.get_cmdline_user_args()
	for id in specs:
		if specs[id] is Dictionary and (only.is_empty() or id in only): _bake(id, specs[id].model, specs[id].get("looks", []))
	quit()

func _bake(id: String, path: String, looks: Array) -> void:
	var t0 := Time.get_ticks_msec()
	var src: Node3D = (load(path) as PackedScene).instantiate()
	_retouch(src, looks)
	# 1. every triangle of the car, sorted into the five moving parts
	var parts := {}
	for n in ["BODY", "WHEEL_FL", "WHEEL_FR", "WHEEL_RL", "WHEEL_RR"]: parts[n] = _part()
	var offsets := {}
	for mi in src.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var name_ := "BODY"
		var n: Node = mi
		while n != src:
			if String(n.name) in parts and n.name != "BODY":
				name_ = n.name
				offsets[name_] = (n as Node3D).transform
				break
			xf = (n as Node3D).transform * xf
			n = n.get_parent()
		_collect(parts[name_], mi.mesh, xf)
	src.free()
	# 2. drop what can't be seen from outside
	var all := PackedVector3Array()
	for pn in parts:
		var o: Transform3D = offsets.get(pn, Transform3D.IDENTITY)
		for p in parts[pn].v: all.append(o * p)
	var tm := TriangleMesh.new()
	tm.create_from_faces(all)
	var root := Node3D.new(); root.name = id
	var total := [0, 0]
	var at := 0
	for pn in parts:
		var p: Dictionary = parts[pn]
		var count: int = p.v.size() / 3
		var seen := PackedByteArray(); seen.resize(count)
		var rim := {}                                      # corners of visible triangles: their neighbours stay too
		for t in count:
			var a := all[at + t * 3]; var b := all[at + t * 3 + 1]; var c := all[at + t * 3 + 2]
			var side := _visible(tm, a, b, c)
			if side != 0:
				seen[t] = 1
				if side < 0: _flip(p, t)
				for q in [a, b, c]: rim[Vector3i((q * 2000.0).round())] = true
		var keep := PackedInt32Array()
		for t in count:
			if seen[t] == 0:
				var touching := 0
				for k in 3:
					if rim.has(Vector3i((all[at + t * 3 + k] * 2000.0).round())): touching += 1
				if touching < 2: continue
			keep.append(t)
		at += p.v.size()
		if keep.is_empty(): continue
		var mesh := _build(p, keep, BODY_TRIS if pn == "BODY" else WHEEL_TRIS)
		total[0] += count; total[1] += mesh.surface_get_array_index_len(0) / 3
		var node := MeshInstance3D.new(); node.name = pn; node.mesh = mesh
		node.transform = offsets.get(pn, Transform3D.IDENTITY)
		root.add_child(node); node.owner = root
	var pack := PackedScene.new(); pack.pack(root)
	var err := ResourceSaver.save(pack, "res://assets/cars/lite/%s.scn" % id, ResourceSaver.FLAG_COMPRESS)
	print("LITE %s err=%d triangles %d -> %d in %.0f s" % [id, err, total[0], total[1], (Time.get_ticks_msec() - t0) / 1000.0])
	root.free()

func _part() -> Dictionary:
	return {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "uv": PackedVector2Array(), "uv2": PackedVector2Array()}

## 1 = seen from its front, -1 = only from behind (a pane modelled inside out), 0 = hidden.
func _visible(tm: TriangleMesh, a: Vector3, b: Vector3, c: Vector3) -> int:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-16: return 0
	n = n.normalized()
	var mid := (a + b + c) / 3.0
	for side in [1, -1]:
		for d in dirs:
			if n.dot(d) * side < 0.08: continue
			if tm.intersect_ray(mid + d * 0.0015, d).is_empty(): return side
	return 0

func _flip(p: Dictionary, t: int) -> void:
	for ch in ["v", "n", "c", "uv", "uv2"]:
		var x = p[ch][t * 3 + 1]
		p[ch][t * 3 + 1] = p[ch][t * 3 + 2]
		p[ch][t * 3 + 2] = x

## Same corrections as Vehicle.retouch (which can't be loaded without the game's autoloads).
func _retouch(root: Node3D, looks: Array) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m: StandardMaterial3D = mi.mesh.surface_get_material(i)
			for l in looks:
				if RegEx.create_from_string(l.mat).search(m.resource_name) == null: continue
				m.albedo_color = Color(l.set, m.albedo_color.a)
				m.roughness = l.get("rough", m.roughness)
				m.metallic = l.get("metal", 0.0)

## Adds a mesh as loose triangles with its materials boiled down to per-vertex values.
func _collect(p: Dictionary, mesh: Mesh, xf: Transform3D) -> void:
	for i in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(i)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv = arr[Mesh.ARRAY_TEX_UV]
		var ix = arr[Mesh.ARRAY_INDEX]
		if ix == null or ix.is_empty(): ix = PackedInt32Array(range(v.size()))
		var m: StandardMaterial3D = mesh.surface_get_material(i)
		var col := m.albedo_color
		var rough := m.roughness
		var metal := m.metallic
		var kind := 0.0
		for k in KIND:
			if m.resource_name.begins_with(k): kind = KIND[k]
		var img: Image = null
		if m.albedo_texture and uv != null and not uv.is_empty():
			img = m.albedo_texture.get_image()
			if img.is_compressed(): img.decompress()
		if m.metallic_texture or m.roughness_texture: rough = clampf(rough, 0.35, 0.8); metal = 0.1      # maps are averaged out
		if m.resource_name.begins_with("GLASS") or (m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and kind == 0.0 and col.a < 0.8):
			var lamp := maxf(col.r - col.b, 0.0) > 0.25                   # red and orange lamp covers
			if not lamp: col = Color(0.1, 0.115, 0.12)
			rough = 0.04; metal = 0.0; img = null
			kind = 1.0 if not lamp else 0.5 if col.g < 0.3 else 0.0
		var tint := Color(col.r, col.g, col.b)
		var id := Vector2(kind, (hash(m.resource_name) % 997) / 997.0)       # keeps materials apart when simplified
		for k in ix:
			p.v.append(xf * v[k])
			p.n.append((xf.basis * nn[k]).normalized())
			var c := tint
			if img:
				var q: Vector2 = uv[k]
				var t := img.get_pixel(int(fposmod(q.x, 1.0) * (img.get_width() - 1)), int(fposmod(q.y, 1.0) * (img.get_height() - 1)))
				c = Color(t.r * tint.r, t.g * tint.g, t.b * tint.b)
			p.c.append(c)
			p.uv.append(Vector2(rough, metal))
			p.uv2.append(id)

func _build(p: Dictionary, keep: PackedInt32Array, budget: int) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for t in keep:
		var face: Vector3 = (p.v[t * 3 + 2] - p.v[t * 3]).cross(p.v[t * 3 + 1] - p.v[t * 3])
		for k in 3:
			var j := t * 3 + k
			st.set_normal(p.n[j] if p.n[j].dot(face) >= 0.0 else -p.n[j]); st.set_color(p.c[j]); st.set_uv(p.uv[j]); st.set_uv2(p.uv2[j])
			st.add_vertex(p.v[j])
	st.index()
	var arr := st.commit_to_arrays()
	if keep.size() > budget:                              # start from the first level of detail inside the budget
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
		im.generate_lods(45.0, 60.0, [])
		for l in im.get_surface_lod_count(0):
			var ix := im.get_surface_lod_indices(0, l)
			arr[Mesh.ARRAY_INDEX] = ix
			if ix.size() / 3 <= budget: break
		arr = _compact(arr)
	var out := ImporterMesh.new()
	out.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.generate_lods(45.0, 60.0, [])
	return out.get_mesh()

## Removes the vertices no triangle uses any more.
func _compact(arr: Array) -> Array:
	var map := {}
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var order := PackedInt32Array()
	for i in ix.size():
		if not map.has(ix[i]):
			map[ix[i]] = order.size()
			order.append(ix[i])
		ix[i] = map[ix[i]]
	var out := []; out.resize(Mesh.ARRAY_MAX)
	for ch in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		var from = arr[ch]
		var to = from.duplicate(); to.resize(order.size())
		for i in order.size(): to[i] = from[order[i]]
		out[ch] = to
	out[Mesh.ARRAY_INDEX] = ix
	return out
