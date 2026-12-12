extends SceneTree
## Repairs three car models that the Blender step gets wrong, using only Godot (no Blender needed):
##   pickup  full body + cabin + real windows (the Blender step dropped the outer body)
##   taxi    uncoloured CAD model: paint, chrome, glass, leather... assigned per part, window panes added
##   suv     removes a duplicate "tinted" shell that covered the whole car and hid the cabin
## Output contract is the same as prepare_car.py: BODY + WHEEL_FL/FR/RL/RR, front = +Z, left = +X, ground y = 0.
##   godot --headless --path godot --script res://tools/cars/build_cars.gd -- [pickup] [taxi] [suv]
##   godot --headless --path godot --import

var parts := {}      # node name -> {material name -> {v, n, uv, i, mat}}

func _init() -> void:
	var only := OS.get_cmdline_user_args()
	for id in ["pickup", "taxi", "suv"]:
		if only.is_empty() or id in only:
			parts = {}
			call("_" + id)

# ---------------------------------------------------------------- helpers
func _load(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(path).simplify_path(), st)
	assert(err == OK, "cannot read " + path)
	return doc.generate_scene(st)

func _save(id: String, offsets: Dictionary) -> void:
	var root := Node3D.new()
	root.name = id
	for node_name in parts:
		var mesh := ArrayMesh.new()
		for mn in parts[node_name]:
			var p: Dictionary = parts[node_name][mn]
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = p.v; a[Mesh.ARRAY_NORMAL] = p.n; a[Mesh.ARRAY_INDEX] = p.i
			if p.uv.size() == p.v.size(): a[Mesh.ARRAY_TEX_UV] = p.uv
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			p.mat.resource_name = mn
			mesh.surface_set_material(mesh.get_surface_count() - 1, p.mat)
			mesh.surface_set_name(mesh.get_surface_count() - 1, mn)
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = mesh
		mi.position = offsets.get(node_name, Vector3.ZERO)
		root.add_child(mi)
		mi.owner = root
	var doc := GLTFDocument.new()
	doc.image_format = "JPEG"
	doc.lossy_quality = 0.92
	var st := GLTFState.new()
	doc.append_from_scene(root, st)
	var out := ProjectSettings.globalize_path("res://assets/cars/%s.glb" % id)
	print("BUILT ", id, " err=", doc.write_to_filesystem(st, out), " nodes=", parts.keys(), " surfaces=", parts["BODY"].keys())
	root.free()

func _tri(node: String, mat_name: String, mat: Material, v: Array, n: Array, uv: Array, origin := Vector3.ZERO) -> void:
	if not parts.has(node): parts[node] = {}
	if not parts[node].has(mat_name):
		parts[node][mat_name] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "i": PackedInt32Array(), "mat": mat, "seen": {}}
	var p: Dictionary = parts[node][mat_name]
	for k in 3:
		var pos: Vector3 = v[k] - origin
		var key := [Vector3i((pos * 20000.0).round()), Vector3i((n[k] * 100.0).round()), uv[k] if uv.size() else Vector2.ZERO]
		if not p.seen.has(key):
			p.seen[key] = p.v.size()
			p.v.append(pos); p.n.append(n[k])
			if uv.size(): p.uv.append(uv[k])
		p.i.append(p.seen[key])

func _mat(col: Color, rough := 0.5, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col; m.roughness = rough; m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## every triangle of a model: callable(verts[3], normals[3], uvs[3], material)
func _each(root: Node3D, xf: Transform3D, f: Callable) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var t: Transform3D = mi.transform
		var par: Node = mi.get_parent()
		while par is Node3D:
			t = par.transform * t
			par = par.get_parent()
		t = xf * t
		var nb := t.basis.inverse().transposed()
		for s in mi.mesh.get_surface_count():
			var a: Array = mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			for i in range(0, idx.size(), 3):
				var q := [idx[i], idx[i + 1], idx[i + 2]]
				f.call(q.map(func(k): return t * v[k]), q.map(func(k): return (nb * n[k]).normalized()), q.map(func(k): return uv[k]) if uv.size() else [], mi.mesh.surface_get_material(s), mi)

## connected parts: returns [component id per triangle, {id: AABB}]
func _components(tris: Array) -> Array:
	var key := {}
	var par := PackedInt32Array()
	var ids := PackedInt32Array()
	for t in tris:
		for p in t[0]:
			var k := Vector3i((p * 4000.0).round())
			if not key.has(k):
				key[k] = par.size()
				par.append(par.size())
			ids.append(key[k])
	var find := func(a: int) -> int:
		while par[a] != a:
			par[a] = par[par[a]]
			a = par[a]
		return a
	for i in range(0, ids.size(), 3):
		var r: int = find.call(ids[i])
		par[find.call(ids[i + 1])] = r
		par[find.call(ids[i + 2])] = r
	var comp := PackedInt32Array()
	var boxes := {}
	for i in tris.size():
		var r: int = find.call(ids[i * 3])
		comp.append(r)
		var b: AABB = boxes.get(r, AABB(tris[i][0][0], Vector3.ZERO))
		for p in tris[i][0]: b = b.expand(p)
		boxes[r] = b
	return [comp, boxes]

# ---------------------------------------------------------------- cars
func _pickup() -> void:
	var root := _load("res://../assets/cars/game/pickup.glb")
	var hubs := {"WHEEL_FL": Vector3(0.9, 0.365, 1.66), "WHEEL_FR": Vector3(-0.9, 0.365, 1.66), "WHEEL_RL": Vector3(0.9, 0.365, -1.21), "WHEEL_RR": Vector3(-0.9, 0.365, -1.21)}
	var src: Array = [null, null, null]
	_each(root, Transform3D(Basis(), Vector3(0, 0.012, 0)), func(v, n, uv, m, _mi):
		if src[0] == null:
			src[0] = m.duplicate(); src[0].transparency = BaseMaterial3D.TRANSPARENCY_DISABLED; src[0].cull_mode = BaseMaterial3D.CULL_DISABLED
			src[1] = src[0].duplicate()
			src[2] = m.albedo_texture.get_image()
			if src[2].is_compressed(): src[2].decompress()
		var c: Vector3 = (v[0] + v[1] + v[2]) / 3.0
		for h in hubs:
			var o: Vector3 = hubs[h]
			if signf(c.x) == signf(o.x) and absf(c.x) > 0.7 and Vector2(c.y - o.y, c.z - o.z).length() < 0.375:
				_tri(h, "TYRE", src[1], v, n, uv, o)
				return
		var u: Vector2 = (uv[0] + uv[1] + uv[2]) / 3.0
		var im: Image = src[2]
		var a: float = im.get_pixel(int(fposmod(u.x, 1.0) * (im.get_width() - 1)), int(fposmod(u.y, 1.0) * (im.get_height() - 1))).a
		if a < 0.9: _tri("BODY", "GLASS", _glass, v, n, uv)
		else: _tri("BODY", "hilux_1983", src[0], v, n, uv))
	_save("pickup", hubs)
	root.free()

func _suv() -> void:
	# start from the Blender output (wheels already split); drop the duplicate shell on the body and the wheels
	var path := "res://assets/cars/suv.glb"
	var root := _load(path)
	var off := {}
	for mi in root.find_children("*", "MeshInstance3D", true, false): off[str(mi.name)] = mi.position
	_each(root, Transform3D.IDENTITY, func(v, n, uv, m, mi):
		if m.resource_name == "GLASS": return
		var mn: String = "GLASS" if m.resource_name == "GLASS.001" else m.resource_name
		_tri(str(mi.name), mn, m, v, n, uv, mi.position))
	_save("suv", off)
	root.free()

var _glass := _mat(Color(0.02, 0.025, 0.03, 0.5), 0.03)

func _taxi() -> void:
	var root := _load("res://../assets/cars/game/taxi.glb")
	var k := 4.73 / 8.5241
	var xf := Transform3D(Basis(Vector3(0, 0, k), Vector3(0, k, 0), Vector3(-k, 0, 0)), Vector3(0, -1.534549 * k, -0.0057 * k))
	var tris := []
	_each(root, xf, func(v, n, _uv, _m, _mi): tris.append([v, n]))
	var r := _components(tris)
	var m := {
		"PAINT": _mat(Color(0.80, 0.74, 0.58), 0.28), "Chrome": _mat(Color(0.78, 0.79, 0.8), 0.18, 1.0),
		"TYRE": _mat(Color(0.03, 0.03, 0.03), 0.9), "Hubcap": _mat(Color(0.66, 0.67, 0.68), 0.25, 0.9),
		"Leather": _mat(Color(0.17, 0.075, 0.035), 0.55), "DoorCard": _mat(Color(0.12, 0.06, 0.035), 0.7),
		"Dash": _mat(Color(0.025, 0.024, 0.023), 0.6), "Carpet": _mat(Color(0.05, 0.04, 0.035), 0.95),
		"Under": _mat(Color(0.02, 0.02, 0.02), 0.9), "Headliner": _mat(Color(0.55, 0.52, 0.45), 0.95),
		"HEAD_LIGHT": _mat(Color(0.9, 0.92, 0.95), 0.05), "TAIL_LIGHT": _mat(Color(0.5, 0.02, 0.02), 0.2),
		"INDICATOR": _mat(Color(0.95, 0.42, 0.05), 0.2), "Plate": _mat(Color(0.85, 0.85, 0.83), 0.6), "TaxiSign": _mat(Color(0.95, 0.75, 0.1), 0.4)}
	var hubs := {"WHEEL_FL": Vector3(0.72, 0.345, 1.70), "WHEEL_FR": Vector3(-0.72, 0.345, 1.70), "WHEEL_RL": Vector3(0.72, 0.345, -1.32), "WHEEL_RR": Vector3(-0.72, 0.345, -1.32)}
	var what := {}
	for id in r[1]: what[id] = _taxi_part(r[1][id])
	for i in tris.size():
		var w: String = what[r[0][i]]
		if w == "": continue
		var v: Array = tris[i][0]
		var node := "BODY"
		var org := Vector3.ZERO
		if w in ["TYRE", "Hubcap"]:
			var c: Vector3 = r[1][r[0][i]].get_center()
			for h in hubs:
				if signf(c.x) == signf(hubs[h].x) and signf(c.z) == signf(hubs[h].z): node = h; org = hubs[h]
		elif w == "PAINT":          # the painted shell is lined with trim where it can be seen from the seats
			var c: Vector3 = (v[0] + v[1] + v[2]) / 3.0
			var nn: Vector3 = (tris[i][1][0] + tris[i][1][1] + tris[i][1][2]).normalized()
			if c.y > 1.3 and nn.y < -0.5 and absf(c.x) < 0.55: w = "Headliner"
		_tri(node, w, m[w], v, tris[i][1], [], org)
	# window panes (the CAD model has empty openings)
	var pane := func(q: Array) -> void:
		var nn: Vector3 = (q[1] - q[0]).cross(q[2] - q[0]).normalized()
		_tri("BODY", "GLASS", _glass, [q[0], q[1], q[2]], [nn, nn, nn], [])
		_tri("BODY", "GLASS", _glass, [q[0], q[2], q[3]], [nn, nn, nn], [])
	pane.call([Vector3(0.64, 1.07, 0.93), Vector3(-0.64, 1.07, 0.93), Vector3(-0.55, 1.5, 0.52), Vector3(0.55, 1.5, 0.52)])
	pane.call([Vector3(-0.64, 1.05, -1.56), Vector3(0.64, 1.05, -1.56), Vector3(0.55, 1.5, -1.04), Vector3(-0.55, 1.5, -1.04)])
	for s in [1.0, -1.0]:
		pane.call([Vector3(0.69 * s, 1.04, 0.86), Vector3(0.69 * s, 1.04, -1.45), Vector3(0.58 * s, 1.48, -1.0), Vector3(0.58 * s, 1.48, 0.5)])
	_save("taxi", hubs)
	root.free()

## which material a part of the taxi gets, from where it is and how big it is ("" = hidden, left out)
func _taxi_part(b: AABB) -> String:
	var c := b.get_center()
	var s := b.size
	var ax := absf(c.x)
	if ax > 0.5 and c.y < 0.5 and minf(absf(c.z - 1.70), absf(c.z + 1.32)) < 0.12 and s.y < 0.72 and s.z < 0.72 and s.x < 0.4:
		return "TYRE" if s.y > 0.6 else "Hubcap"
	if c.y > 1.56 and s.y < 0.2 and ax < 0.3: return "TaxiSign"
	if c.z > 2.2:                                         # front face
		if ax > 0.2 and c.y > 0.69 and c.y < 0.94 and s.x < 0.45 and s.z < 0.06 and s.y > 0.18: return "HEAD_LIGHT"
		if ax > 0.6 and c.y > 0.7 and c.y < 0.95: return "INDICATOR"
		return "Chrome" if c.y < 1.0 else "PAINT"
	if c.z < -2.2:                                        # rear face
		if ax > 0.35 and c.y > 0.68 and c.y < 0.95 and s.x < 0.6: return "TAIL_LIGHT"
		if c.y < 0.62 or s.y < 0.05: return "Chrome"
		return "PAINT"
	if s.z > 1.2 and s.x < 0.05 and s.y < 0.05: return "Chrome"     # side strips
	if c.y > 1.42: return "PAINT" if s.x > 0.2 or ax > 0.5 else "Dash"
	var inside := ax + s.x * 0.5 < 0.7 and c.z < 0.95 and c.z > -1.45
	if c.y < 0.45 and ax < 0.62: return "Carpet" if inside and s.x > 1.0 else ("Under" if s.x * s.z > 0.05 else "")
	if ax > 0.64 and ax < 0.695 and s.x < 0.08 and c.y > 0.6 and c.y < 1.0 and absf(c.z) < 1.3 and s.z > 0.3: return "DoorCard"
	if ax > 0.5 and ax < 0.68 and c.y > 0.6 and c.y < 1.0 and s.x < 0.2 and s.z < 0.5 and absf(c.z) < 1.2: return "DoorCard"      # armrests
	if inside and c.y < 1.3 and ax < 0.6:
		if c.z > 0.4 and c.y > 0.8:
			# includes the steering wheel ring: the game cuts it out and turns it (cars.json "cabin")
			return "Dash"
		if s.x > 0.3 and c.z < 0.55 and c.y < 1.3 and (c.z < -0.6 or ax > 0.2): return "Leather"
		return "Dash"
	if c.z > 0.95 and ax < 0.6 and c.y < 0.96: return "Dash" if s.x > 1.0 else ""      # engine bay
	if c.z < -1.4 and ax < 0.6 and c.y < 0.95 and s.x < 1.0: return ""                  # boot contents
	return "PAINT"
