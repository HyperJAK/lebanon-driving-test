class_name OsmWorld
extends Node3D
## Builds a drivable world from map data made by tools/map/build_map.py (real OpenStreetMap + elevation).
## Everything is generated at load: terrain, roads + markings, sidewalks with kerbs, apartment buildings,
## balconies, rooftop tanks, street trees and lamps, plus collisions. Designed to be loaded per area/tile
## so more of Lebanon can be added later by just generating more map folders.

const TEX := "res://assets/textures/"
var data: Dictionary
var terrain := {}            # nx, nz, cell, x0, z0, h (PackedFloat32Array)
var detail := true           # balconies, tanks, trees, lamps (Settings "low" turns it off)
var night := false
var _grid := {}              # Vector2i -> Array of road segments, for "is this point on another road?"
const GRID := 20.0
var _mats := {}

func build(map_dir: String) -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string(map_dir + "/map.json"))
	var t: Dictionary = data.terrain
	terrain = {"nx": int(t.nx), "nz": int(t.nz), "cell": float(t.cell), "x0": float(t.x0), "z0": float(t.z0),
		"h": FileAccess.get_file_as_bytes(map_dir + "/" + t.file).to_float32_array()}
	_index_roads()
	_split_carriageways()
	_build_terrain()
	_build_roads()
	_clear_roads()
	_build_buildings()
	if detail:
		_build_vegetation_and_lamps()

# ---------------------------------------------------------------- helpers
func height_at(x: float, z: float) -> float:
	var nx: int = terrain.nx
	var nz: int = terrain.nz
	var fx := clampf((x - terrain.x0) / terrain.cell, 0.0, nx - 1.001)
	var fz := clampf((z - terrain.z0) / terrain.cell, 0.0, nz - 1.001)
	var i := int(fx); var j := int(fz)
	var u := fx - i; var v := fz - j
	var h: PackedFloat32Array = terrain.h
	var a := lerpf(h[j * nx + i], h[j * nx + i + 1], u)
	var b := lerpf(h[(j + 1) * nx + i], h[(j + 1) * nx + i + 1], u)
	return lerpf(a, b, v)

func mat(key: String) -> Material:
	if _mats.has(key): return _mats[key]
	var m: Material
	match key:
		"asphalt":
			var a := ShaderMaterial.new(); a.shader = load("res://world/shaders/road.gdshader")
			for t in ["albedo", "normal", "arm"]:
				a.set_shader_parameter(t + "_tex", load(TEX + "aerial_asphalt_01_" + {"albedo": "diff", "normal": "nor", "arm": "arm"}[t] + ".jpg"))
			m = a
		"paving": m = _pbr("patterned_paving_02", 2.2, Color(0.85, 0.82, 0.77))
		"kerb":
			var k := ShaderMaterial.new(); k.shader = load("res://world/shaders/kerb.gdshader")
			k.set_shader_parameter("albedo_tex", load(TEX + "concrete_floor_02_diff.jpg"))
			m = k
		"grass": m = _pbr("sparse_grass", 6.0, Color(0.8, 0.85, 0.68))
		"ground":   # dry grass / earth / rock between buildings
			var gm := ShaderMaterial.new(); gm.shader = load("res://world/shaders/ground.gdshader")
			gm.set_shader_parameter("grass_tex", load(TEX + "sparse_grass_diff.jpg"))
			gm.set_shader_parameter("grass_nor", load(TEX + "sparse_grass_nor.jpg"))
			gm.set_shader_parameter("dirt_tex", load(TEX + "concrete_floor_02_diff.jpg"))
			m = gm
		"roof": m = _pbr("concrete_floor_02", 5.0, Color(0.7, 0.68, 0.64))
		"paint", "yellow":
			var p := ShaderMaterial.new(); p.shader = load("res://world/shaders/paint.gdshader")
			if key == "yellow": p.set_shader_parameter("paint", Color(0.95, 0.76, 0.12))
			m = p
		"building":
			var s := ShaderMaterial.new()
			s.shader = load("res://world/building.gdshader")
			s.set_shader_parameter("plaster", load(TEX + "white_plaster_02_diff.jpg"))
			s.set_shader_parameter("night", 1.0 if night else 0.0)
			m = s
	if m is BaseMaterial3D: (m as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m

func _pbr(tex: String, scale: float, tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + tex + "_diff.jpg"); m.albedo_color = tint
	m.normal_enabled = true; m.normal_texture = load(TEX + tex + "_nor.jpg")
	var arm: Texture2D = load(TEX + tex + "_arm.jpg")
	m.roughness_texture = arm; m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.ao_enabled = true; m.ao_texture = arm; m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = true; m.uv1_world_triplanar = true; m.uv1_scale = Vector3.ONE / scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

const ROAD_LIFT := 0.03       # the road surface (seen and driven on) lies this much above the terrain grid
const ROAD_LAYER := 2         # render layer of road surfaces: decals (STOP text, zebras) only paint these
const GROUND_LAYER := 8       # everything flat that headlights shine along; it is on no other layer but ROAD_LAYER
func _add_mesh(st: SurfaceTool, material: Material, collide := false, shadows := true, group := "", layer := 0) -> MeshInstance3D:
	var mesh := MeshUtil.commit(st)
	if OS.is_debug_build() and "--autotest" in OS.get_cmdline_user_args():
		print("MESH %s surfaces=%d aabb=%s" % [material.resource_name if material else "?", mesh.get_surface_count(), mesh.get_aabb()])
	if mesh.get_surface_count() == 0: return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	if layer: mi.layers = layer
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		if group != "": body.add_to_group(group)
		var cs := CollisionShape3D.new()
		cs.shape = mesh.create_trimesh_shape()
		body.add_child(cs)
		add_child(body)
	return mi

func _road_pts(r: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in r.pts: out.append(Vector3(p[0], p[1], p[2]))
	return out

func _index_roads() -> void:
	for ri in data.roads.size():
		var r: Dictionary = data.roads[ri]
		var pts := _road_pts(r)
		r["_p"] = pts
		for k in pts.size() - 1:
			var a := pts[k]; var b := pts[k + 1]
			var seg := [ri, a, b, float(r.w) / 2.0]
			for c in [Vector2i(floori(a.x / GRID), floori(a.z / GRID)), Vector2i(floori(b.x / GRID), floori(b.z / GRID))]:
				if not _grid.has(c): _grid[c] = []
				if not _grid[c].has(seg): _grid[c].append(seg)

## distance to the nearest road surface other than road `skip` (negative = inside it)
func on_road(p: Vector3, skip := -1, pad := 0.0) -> bool:
	var c := Vector2i(floori(p.x / GRID), floori(p.z / GRID))
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for seg in _grid.get(c + Vector2i(dx, dz), []):
				if seg[0] == skip: continue
				var a: Vector3 = seg[1]; var b: Vector3 = seg[2]
				var ab := Vector2(b.x - a.x, b.z - a.z)
				var ap := Vector2(p.x - a.x, p.z - a.z)
				var tt := clampf(ap.dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
				if (ap - ab * tt).length() < seg[3] + pad: return true
	return false

## The two directions of a divided road are mapped as separate one-way roads, often closer together than their
## usual widths. Narrow both to what really fits and leave a kerbed strip between them.
func _split_carriageways() -> void:
	for ri in data.roads.size():
		var r: Dictionary = data.roads[ri]
		if not r.oneway or not (r["class"] in ["primary", "secondary", "tertiary"]): continue
		var gaps := {}                  # other road -> distances
		var pts: PackedVector3Array = r._p
		for k in range(1, pts.size() - 1):
			var p := pts[k]
			var f := Vector2(pts[k + 1].x - pts[k - 1].x, pts[k + 1].z - pts[k - 1].z).normalized()
			var found := {}
			var c := Vector2i(floori(p.x / GRID), floori(p.z / GRID))
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for seg in _grid.get(c + Vector2i(dx, dz), []):
						var o: Dictionary = data.roads[seg[0]]
						if seg[0] == ri or not o.oneway or not (o["class"] in ["primary", "secondary", "tertiary"]): continue
						var a := Vector2(seg[1].x, seg[1].z); var b := Vector2(seg[2].x, seg[2].z)
						if f.dot((b - a).normalized()) > -0.94: continue
						var d := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), a, b).distance_to(Vector2(p.x, p.z))
						found[seg[0]] = minf(found.get(seg[0], 1e9), d)
			for o in found:
				if found[o] > 3.0 and found[o] < (float(r.w) + float(data.roads[o].w)) * 0.5 + 1.0:
					if not gaps.has(o): gaps[o] = []
					gaps[o].append(found[o])
		for o in gaps:
			if gaps[o].size() < 14: continue                       # about 60 m side by side
			gaps[o].sort()
			r["_fit"] = minf(r.get("_fit", 1e9), gaps[o][gaps[o].size() / 5])
	for r in data.roads:
		if not r.has("_fit"): continue
		r["_gap"] = maxf(0.5, r._fit - float(r.w))
		r.w = clampf(r._fit - r._gap, 5.2, float(r.w))
	for c in _grid:
		for seg in _grid[c]: seg[3] = float(data.roads[seg[0]].w) / 2.0

# ---------------------------------------------------------------- terrain
func _build_terrain() -> void:
	var nx: int = terrain.nx; var nz: int = terrain.nz; var cs: float = terrain.cell
	var h: PackedFloat32Array = terrain.h
	var verts := PackedVector3Array(); var norms := PackedVector3Array(); var idx := PackedInt32Array()
	verts.resize(nx * nz); norms.resize(nx * nz)
	for j in nz:
		for i in nx:
			var y := h[j * nx + i]
			verts[j * nx + i] = Vector3(terrain.x0 + i * cs, y - 0.12, terrain.z0 + j * cs)
			var hl := h[j * nx + maxi(i - 1, 0)]; var hr := h[j * nx + mini(i + 1, nx - 1)]
			var hu := h[maxi(j - 1, 0) * nx + i]; var hd := h[mini(j + 1, nz - 1) * nx + i]
			norms[j * nx + i] = Vector3(hl - hr, 2.0 * cs, hu - hd).normalized()
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i
			idx.append_array([a, a + 1, a + nx, a + 1, a + nx + 1, a + nx])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts; arrays[Mesh.ARRAY_NORMAL] = norms; arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.material_override = mat("ground")
	mi.layers = GROUND_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# collision uses the exact road surface (no -0.12 visual offset), so tyres touch the asphalt you see
	for k in verts.size(): verts[k].y += 0.12 + ROAD_LIFT
	var faces := PackedVector3Array()
	for k in range(0, idx.size(), 3):
		faces.append_array([verts[idx[k]], verts[idx[k + 1]], verts[idx[k + 2]]])
	var shape := ConcavePolygonShape3D.new(); shape.set_faces(faces)
	var body := StaticBody3D.new(); var col := CollisionShape3D.new(); col.shape = shape
	body.add_child(col); add_child(body)

# ---------------------------------------------------------------- roads, markings, sidewalks
## Strip along a polyline at lateral offset `off`, following the ground. UV.x 0..1 across, UV.y metres along,
## UV2 = (road width, road seed), COLOR.r = two-way (used by the asphalt shader).
func _ribbon(st: SurfaceTool, pts: PackedVector3Array, off: float, width: float, lift: float, keep := Callable(), info := Vector3.ZERO, ri := -1, skirt := false) -> void:
	var n := pts.size()
	var L := []; var R := []; var ok := []; var dist := [0.0]; var jn := []
	for k in n:
		var a := pts[maxi(k - 1, 0)]; var b := pts[mini(k + 1, n - 1)]
		var d := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var left := Vector3(d.z, 0, -d.x)
		var c := pts[k] + left * off
		var l := c + left * width * 0.5
		var r := c - left * width * 0.5
		L.append(Vector3(l.x, height_at(l.x, l.z) + lift, l.z))   # follow the (flattened) ground exactly
		R.append(Vector3(r.x, height_at(r.x, r.z) + lift, r.z))
		ok.append(keep.is_null() or keep.call(c))
		jn.append([1.0 if ri >= 0 and on_road(l, ri, 1.0) else 0.0, 1.0 if ri >= 0 and on_road(r, ri, 1.0) else 0.0])
		if k > 0: dist.append(dist[k - 1] + pts[k].distance_to(pts[k - 1]))
	var uv2 := Vector2(info.x if info.x > 0.0 else width, info.y)
	for k in n - 1:
		if not (ok[k] and ok[k + 1]): continue
		for e in [[L[k], 1.0, k], [R[k], 0.0, k], [L[k + 1], 1.0, k + 1], [R[k], 0.0, k], [R[k + 1], 0.0, k + 1], [L[k + 1], 1.0, k + 1]]:
			st.set_normal(Vector3.UP); st.set_uv(Vector2(e[1], dist[e[2]])); st.set_uv2(uv2); st.set_color(Color(info.z, jn[e[2]][0 if e[1] > 0.5 else 1], 0))
			st.add_vertex(e[0])
		if not skirt: continue
		for side in [[L, 1.0], [R, -1.0]]:               # close the sides down into the ground
			var p0: Vector3 = side[0][k]; var p1: Vector3 = side[0][k + 1]
			var dn := Vector3.DOWN * 0.45
			var out: Vector3 = Vector3(p1.z - p0.z, 0, p0.x - p1.x).normalized() * float(side[1])
			for q in [p0, p1, p0 + dn, p1, p1 + dn, p0 + dn]:
				st.set_normal(out); st.set_uv(Vector2.ZERO); st.set_uv2(uv2); st.set_color(Color(info.z, 0, 0))
				st.add_vertex(q)

const CLASS_STEP := {"trunk": 5, "primary": 4, "secondary": 3, "tertiary": 2, "trunk_link": 4, "secondary_link": 2, "tertiary_link": 2, "unclassified": 1, "residential": 1}
func _build_roads() -> void:
	var asphalt := SurfaceTool.new(); asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	var paint := SurfaceTool.new(); paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walk := SurfaceTool.new(); walk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var kerb := SurfaceTool.new(); kerb.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ri in data.roads.size():
		var r: Dictionary = data.roads[ri]
		var pts: PackedVector3Array = r._p
		var w: float = r.w
		_ribbon(asphalt, pts, 0.0, w, ROAD_LIFT + 0.002 * CLASS_STEP.get(r["class"], 0), Callable(), Vector3(w, float(ri % 97) * 0.731, 0.0 if r.oneway else 1.0), ri)
		var not_junction := func(p: Vector3) -> bool: return not on_road(p, ri, 0.5)
		# markings
		var two_way = not r.oneway and int(r.lanes) >= 2
		if two_way:
			_dashes(paint, pts, 0.0, 0.12, 3.0, 5.0, not_junction, r["class"] in ["trunk", "primary", "secondary"])
		if int(r.lanes) >= 4:
			for side in [-1.0, 1.0]:
				_dashes(paint, pts, side * w / 4.0, 0.12, 3.0, 6.0, not_junction, false)
		elif r.oneway and r.walk:                     # the same lanes the traffic uses (TrafficSystem)
			var n := int(w / 3.4)
			for i in range(1, n): _dashes(paint, pts, w * (float(i) / n - 0.5), 0.12, 3.0, 5.0, not_junction, false)
		if r["class"] in ["trunk", "primary", "secondary", "motorway"]:
			for side in [-1.0, 1.0]:
				_ribbon(paint, pts, side * (w / 2.0 - 0.35), 0.15, 0.055, not_junction)
		# sidewalks with a 15 cm kerb, cut away where they cross other roads
		if r.walk:
			for side in [-1.0, 1.0]:
				var keep := func(p: Vector3) -> bool: return not on_road(p, -1, 0.3)
				var keep_kerb := func(p: Vector3) -> bool: return not on_road(p, ri, 0.3)
				_ribbon(walk, pts, side * (w / 2.0 + 1.5), 3.0, 0.16, keep, Vector3.ZERO, -1, true)
				_kerb(kerb, pts, side * (w / 2.0), side, keep_kerb, 1.0 if r["class"] in ["trunk", "primary", "secondary"] else 0.0)
			if r.has("_gap"):                         # the strip between the two directions
				_ribbon(walk, pts, w / 2.0 + r._gap * 0.5, r._gap, 0.155, func(p: Vector3) -> bool: return not on_road(p, -1, 0.1) and on_road(p, ri, 1.2))
	var green := SurfaceTool.new(); green.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in data.areas:
		if not (a.kind in ["grass", "village_green", "park", "wood", "scrub", "cemetery", "meadow", "garden"]): continue
		var poly := PackedVector2Array()
		for p in a.poly: poly.append(Vector2(p[0], p[1]))
		var tri := Geometry2D.triangulate_polygon(poly)
		for i in tri:
			green.set_normal(Vector3.UP)
			green.add_vertex(Vector3(poly[i].x, height_at(poly[i].x, poly[i].y) + 0.02, poly[i].y))
	_add_mesh(green, mat("grass"), false, false, "", GROUND_LAYER)
	_add_mesh(asphalt, mat("asphalt"), false, false, "", ROAD_LAYER | GROUND_LAYER)
	_add_mesh(paint, mat("paint"), false, false, "", GROUND_LAYER)
	_add_mesh(walk, mat("paving"), true, false, "", GROUND_LAYER)
	_add_mesh(kerb, mat("kerb"), true, false, "", GROUND_LAYER)

func _dashes(st: SurfaceTool, pts: PackedVector3Array, off: float, width: float, on: float, off_len: float, keep: Callable, solid: bool) -> void:
	var dist := 0.0
	var seg := PackedVector3Array()
	for k in pts.size():
		if k > 0: dist += pts[k].distance_to(pts[k - 1])
		var draw := solid or fmod(dist, on + off_len) < on
		if draw: seg.append(pts[k])
		if (not draw or k == pts.size() - 1) and seg.size() > 1:
			_ribbon(st, seg, off, width, 0.055, keep)
		if not draw: seg = PackedVector3Array()

func _kerb(st: SurfaceTool, pts: PackedVector3Array, off: float, side: float, keep: Callable, striped := 0.0) -> void:
	# vertical kerb face between road level and sidewalk level (+ the top edge), UV.x = metres along
	var n := pts.size()
	var dist := 0.0
	for k in n - 1:
		var a := pts[k]; var b := pts[k + 1]
		var seg := Vector2(b.x - a.x, b.z - a.z).length()
		var d := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var left := Vector3(d.z, 0, -d.x)
		var p0 := a + left * off; var p1 := b + left * off
		dist += seg
		if not (keep.call(p0) and keep.call(p1)): continue
		p0.y = height_at(p0.x, p0.z); p1.y = height_at(p1.x, p1.z)
		var u0 := dist - seg; var u1 := dist
		var top := Vector3.UP * 0.16; var inward := left * side * 0.14
		for e in [[p0, u0, -left * side], [p1, u1, -left * side], [p0 + top, u0, -left * side], [p1, u1, -left * side], [p1 + top, u1, -left * side], [p0 + top, u0, -left * side],
				[p0 + top, u0, Vector3.UP], [p1 + top, u1, Vector3.UP], [p0 + top + inward, u0, Vector3.UP], [p1 + top, u1, Vector3.UP], [p1 + top + inward, u1, Vector3.UP], [p0 + top + inward, u0, Vector3.UP]]:
			st.set_normal(e[2]); st.set_uv(Vector2(e[1], 0.0)); st.set_uv2(Vector2(striped, 0.0))
			st.add_vertex(e[0])

# ---------------------------------------------------------------- buildings
## Map outlines and road widths don't always agree: cut buildings back where they stand on a road or its pavement.
func _clear_roads() -> void:
	var keep: Array = []
	for b in data.buildings:
		var poly := PackedVector2Array()
		for p in b.poly: poly.append(Vector2(p[0], p[1]))
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly: box = box.expand(p)
		box = box.grow(9.0)
		var done := {}
		var cut := false
		for gx in range(floori(box.position.x / GRID), floori(box.end.x / GRID) + 1):
			for gz in range(floori(box.position.y / GRID), floori(box.end.y / GRID) + 1):
				for seg in _grid.get(Vector2i(gx, gz), []):
					var id := hash([seg[0], seg[1]])
					if done.has(id) or poly.is_empty(): continue
					done[id] = true
					var r: Dictionary = data.roads[seg[0]]
					var half: float = seg[3] + (1.7 if r.walk else 0.5)
					var a := Vector2(seg[1].x, seg[1].z); var c := Vector2(seg[2].x, seg[2].z)
					var f := (c - a).normalized(); var n := Vector2(f.y, -f.x) * half
					a -= f * 0.3; c += f * 0.3
					var strip := PackedVector2Array([a - n, c - n, c + n, a + n])
					if Geometry2D.intersect_polygons(poly, strip).is_empty(): continue
					cut = true
					var best := PackedVector2Array()
					var most := 24.0                      # smaller leftovers than this aren't a building
					for piece in Geometry2D.clip_polygons(poly, strip):
						var area := 0.0
						for k in piece.size(): area += piece[k].cross(piece[(k + 1) % piece.size()]) * 0.5
						if absf(area) > most:
							most = absf(area)
							best = piece
					poly = best
		if poly.is_empty(): continue
		if cut:
			var out: Array = []
			for k in poly.size():                         # drop slivers left by the cuts
				if poly[k].distance_to(poly[(k + 1) % poly.size()]) > 0.35: out.append([poly[k].x, poly[k].y])
			if out.size() < 3: continue
			b.poly = out
		keep.append(b)
	data.buildings = keep

const PALETTE := [Color(0.93, 0.89, 0.8), Color(0.88, 0.82, 0.7), Color(0.95, 0.94, 0.9), Color(0.8, 0.74, 0.62),
	Color(0.9, 0.85, 0.76), Color(0.78, 0.78, 0.76), Color(0.92, 0.86, 0.72), Color(0.86, 0.8, 0.74)]

func _build_buildings() -> void:
	var walls := SurfaceTool.new(); walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roofs := SurfaceTool.new(); roofs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var balconies: Array = []   # Transform3D list
	var tanks: Array = []
	var acs: Array = []; var awnings: Array = []; var awning_cols: Array = []; var dishes: Array = []
	for b in data.buildings:
		var poly := PackedVector2Array()
		for p in b.poly: poly.append(Vector2(p[0], p[1]))
		var base: float = b.base
		var top: float = base + int(b.levels) * 3.1
		var rng := RandomNumberGenerator.new(); rng.seed = int(b.seed)
		var tint: Color = PALETTE[rng.randi() % PALETTE.size()]
		tint.a = rng.randf()          # facade style seed for building.gdshader
		var centroid := Vector2.ZERO
		for p in poly: centroid += p
		centroid /= poly.size()
		var turn := 0.0
		for k in poly.size(): turn += poly[k].cross(poly[(k + 1) % poly.size()])
		var u := 0.0
		for k in poly.size():
			var a := poly[k]; var c := poly[(k + 1) % poly.size()]
			var len := a.distance_to(c)
			var dir := (c - a) / maxf(len, 0.001)
			var nrm := Vector2(dir.y, -dir.x) * signf(turn)          # points out of the building
			var n3 := Vector3(nrm.x, 0, nrm.y)
			var y0 := base - 3.0
			var verts := [Vector3(a.x, y0, a.y), Vector3(c.x, y0, c.y), Vector3(c.x, top + 0.8, c.y), Vector3(a.x, top + 0.8, a.y)]
			var uvs := [Vector2(u, -3.0), Vector2(u + len, -3.0), Vector2(u + len, top + 0.8 - base), Vector2(u, top + 0.8 - base)]
			for vi in [0, 1, 2, 0, 2, 3]:
				walls.set_color(tint); walls.set_normal(n3); walls.set_uv(uvs[vi]); walls.add_vertex(verts[vi])
			# balconies on long street-facing walls
			if detail and len > 6.0 and int(b.levels) >= 3:
				var mid := Vector3((a.x + c.x) * 0.5, base, (a.y + c.y) * 0.5) + n3 * 6.0
				if on_road(mid, -1, 8.0) and rng.randf() < 0.75:
					var bays := int(len / 3.4)
					for f in range(1, int(b.levels)):
						for bay in range(0, bays, 2):
							var along := (bay + 1.0) * 3.4
							if along > len - 1.0: continue
							var pos2 := a + dir * along + nrm * 0.6
							var basis := Basis(Vector3(dir.x, 0, dir.y), Vector3.UP, n3)
							balconies.append(Transform3D(basis, Vector3(pos2.x, base + f * 3.1, pos2.y)))
			# split AC units under windows, shop awnings (street-facing walls only)
			if detail and len > 4.0:
				var front := Vector3((a.x + c.x) * 0.5, base, (a.y + c.y) * 0.5) + n3 * 5.0
				if on_road(front, -1, 7.0):
					var wb := Basis(Vector3(dir.x, 0, dir.y), Vector3.UP, n3)
					var bay_w := 3.0 + fmod(tint.a * 97.13, 1.0) * 1.2
					for bay in int(len / bay_w):
						var at := a + dir * ((bay + 0.5) * bay_w)
						for f in range(1, int(b.levels)):
							if rng.randf() < 0.22:
								var q := at + dir * (bay_w * 0.36) + nrm * 0.2
								acs.append(Transform3D(wb, Vector3(q.x, base + f * 3.1 + 0.45, q.y)))
						if rng.randf() < 0.28:
							var q2 := at + nrm * 0.55
							awnings.append(Transform3D(wb * Basis(Vector3.RIGHT, -0.35), Vector3(q2.x, base + 2.95, q2.y)))
							awning_cols.append(Color.from_hsv(rng.randf(), rng.randf_range(0.45, 0.8), rng.randf_range(0.45, 0.85)))
			u += len
		# flat roof + water tanks
		var tri := Geometry2D.triangulate_polygon(poly)
		for i in tri:
			roofs.set_normal(Vector3.UP); roofs.add_vertex(Vector3(poly[i].x, top, poly[i].y))
		if detail:
			for k in rng.randi_range(1, 3):
				var off := Vector2(rng.randf_range(-2, 2), rng.randf_range(-2, 2))
				if Geometry2D.is_point_in_polygon(centroid + off, poly):
					tanks.append([Vector3(centroid.x + off.x, top, centroid.y + off.y), rng.randf() < 0.6])
			for k in rng.randi_range(0, 2):     # satellite dishes near the roof edge
				var e := poly[rng.randi() % poly.size()].lerp(centroid, 0.18)
				dishes.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, -0.6), Vector3(e.x, top + 0.9, e.y)))
	_add_mesh(walls, mat("building"), true, true, "obstacle")
	_add_mesh(roofs, mat("roof"), false)
	if balconies.size() > 0: MeshUtil.chunked(self, _balcony_mesh(), balconies, [], 420.0)
	if acs.size() > 0:
		var acm := BoxMesh.new(); acm.size = Vector3(0.8, 0.55, 0.3)
		var am := StandardMaterial3D.new(); am.albedo_color = Color(0.86, 0.86, 0.84); am.roughness = 0.6; acm.material = am
		MeshUtil.chunked(self, acm, acs, [], 170.0, false)
	if awnings.size() > 0:
		var awm := BoxMesh.new(); awm.size = Vector3(2.4, 0.04, 1.1)
		var wm := StandardMaterial3D.new(); wm.vertex_color_use_as_albedo = true; wm.roughness = 0.9; awm.material = wm
		var xs2: Array = []
		for t in awnings: xs2.append(t.translated_local(Vector3(0, 0, 0.45)))
		MeshUtil.chunked(self, awm, xs2, awning_cols, 260.0)
	if dishes.size() > 0:
		var dm := SphereMesh.new(); dm.radius = 0.38; dm.height = 0.18; dm.radial_segments = 12; dm.rings = 4
		var dmat := StandardMaterial3D.new(); dmat.albedo_color = Color(0.9, 0.9, 0.88); dmat.roughness = 0.5; dm.material = dmat
		MeshUtil.chunked(self, dm, dishes, [], 200.0, false)
	if tanks.size() > 0:
		var cyl := CylinderMesh.new(); cyl.top_radius = 0.7; cyl.bottom_radius = 0.7; cyl.height = 1.3; cyl.radial_segments = 12
		var tm := StandardMaterial3D.new(); tm.vertex_color_use_as_albedo = true; tm.roughness = 0.55
		cyl.material = tm
		var xs: Array = []; var cols: Array = []
		for t in tanks:
			xs.append(Transform3D(Basis(), t[0] + Vector3.UP * 0.65))
			cols.append(Color(0.08, 0.08, 0.08) if t[1] else Color(0.9, 0.9, 0.9))
		MeshUtil.chunked(self, cyl, xs, cols, 420.0, false)

func _balcony_mesh() -> ArrayMesh:
	# slab + front parapet + side walls, local x = along wall, z = outward, y = floor level
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.88, 0.85, 0.8); m.roughness = 0.9
	st.set_material(m)
	for box in [[Vector3(0, -0.08, 0), Vector3(2.8, 0.16, 1.2)], [Vector3(0, 0.5, 0.55), Vector3(2.8, 1.0, 0.1)],
			[Vector3(-1.35, 0.5, 0), Vector3(0.1, 1.0, 1.2)], [Vector3(1.35, 0.5, 0), Vector3(0.1, 1.0, 1.2)]]:
		var bm := BoxMesh.new(); bm.size = box[1]
		st.append_from(bm, 0, Transform3D(Basis(), box[0]))
	return st.commit()

# ---------------------------------------------------------------- trees and street lamps
func _build_vegetation_and_lamps() -> void:
	var trees: Array = []; var lamps: Array = []
	var rng := RandomNumberGenerator.new(); rng.seed = 42
	for ri in data.roads.size():
		var r: Dictionary = data.roads[ri]
		var pts: PackedVector3Array = r._p
		var w: float = r.w
		var dist := 0.0
		for k in range(1, pts.size()):
			dist += pts[k].distance_to(pts[k - 1])
			var d := (pts[k] - pts[k - 1]).normalized()
			var left := Vector3(d.z, 0, -d.x)
			if r.walk and fmod(dist, 17.0) < 4.0 and rng.randf() < 0.45:
				var side := 1.0 if rng.randf() < 0.5 else -1.0
				var p := pts[k] + left * side * (w / 2.0 + 2.4)
				if not on_road(p, -1, 1.0):
					trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.75, 1.15)), Vector3(p.x, height_at(p.x, p.z) + 0.15, p.z)))
			if r["class"] in ["trunk", "primary", "secondary", "tertiary"] and fmod(dist, 32.0) < 4.0:
				var p2 := pts[k] - left * (w / 2.0 + 0.6)
				if not on_road(p2, -1, 0.5):
					lamps.append(Transform3D(Basis(Vector3.UP, atan2(left.x, left.z)), Vector3(p2.x, height_at(p2.x, p2.z), p2.z)))
	for a in data.areas:
		if not (a.kind in ["wood", "grass", "village_green", "park", "scrub", "cemetery"]): continue
		var poly := PackedVector2Array()
		for p in a.poly: poly.append(Vector2(p[0], p[1]))
		var box := Rect2(poly[0], Vector2.ZERO)
		for p in poly: box = box.expand(p)
		var n := int(box.get_area() / (90.0 if a.kind == "wood" else 260.0))
		for i in mini(n, 300):
			var q := box.position + Vector2(rng.randf() * box.size.x, rng.randf() * box.size.y)
			if Geometry2D.is_point_in_polygon(q, poly) and not on_road(Vector3(q.x, 0, q.y), -1, 2.0):
				trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.4)), Vector3(q.x, height_at(q.x, q.y), q.y)))
	MeshUtil.chunked(self, Foliage.mesh("street"), trees, [], 420.0, true, 60.0)
	# lamp: pole + arm + glowing head
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := StandardMaterial3D.new(); metal.albedo_color = Color(0.35, 0.36, 0.38); metal.metallic = 0.7; metal.roughness = 0.4
	st.set_material(metal)
	var pole := CylinderMesh.new(); pole.top_radius = 0.07; pole.bottom_radius = 0.1; pole.height = 7.5; pole.radial_segments = 6
	st.append_from(pole, 0, Transform3D(Basis(), Vector3(0, 3.75, 0)))
	var arm := BoxMesh.new(); arm.size = Vector3(0.08, 0.08, 1.8)
	st.append_from(arm, 0, Transform3D(Basis(), Vector3(0, 7.4, 0.9)))
	var mesh := st.commit()
	var st2 := SurfaceTool.new(); st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow := StandardMaterial3D.new(); glow.albedo_color = Color(1, 0.95, 0.85); glow.emission_enabled = true
	glow.emission = Color(1.0, 0.85, 0.6); glow.emission_energy_multiplier = 3.0 if night else 0.0
	st2.set_material(glow)
	var head := BoxMesh.new(); head.size = Vector3(0.35, 0.12, 0.6)
	st2.append_from(head, 0, Transform3D(Basis(), Vector3(0, 7.3, 1.7)))
	MeshUtil.chunked(self, st2.commit(mesh), lamps, [], 380.0)
	if night:
		var reach: float = {"low": 60.0, "medium": 100.0}.get(Settings.preset, 150.0)
		for l in lamps:                              # a pool of light under every lamp near the player
			var sp := SpotLight3D.new()
			sp.transform = l * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 7.2, 1.7))
			sp.spot_angle = 66.0; sp.spot_range = 17.0; sp.spot_attenuation = 0.8; sp.spot_angle_attenuation = 0.7
			sp.light_color = Color(1.0, 0.80, 0.52); sp.light_energy = 9.0
			sp.light_specular = 0.3
			sp.distance_fade_enabled = true
			sp.distance_fade_begin = reach; sp.distance_fade_length = 35.0
			add_child(sp)
	var body := StaticBody3D.new()
	body.add_to_group("obstacle")
	for l in lamps:
		var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = 0.12; sh.height = 7.0
		cs.shape = sh; cs.transform = l.translated_local(Vector3(0, 3.5, 0)); body.add_child(cs)
	for tr in trees:
		var cs2 := CollisionShape3D.new(); var sh2 := CylinderShape3D.new(); sh2.radius = 0.22; sh2.height = 3.0
		cs2.shape = sh2; cs2.position = tr.origin + Vector3.UP * 1.5; body.add_child(cs2)
	add_child(body)

## A spawn point on the right-hand lane of a real street near the map centre.
func spawn_point(classes := ["secondary", "tertiary", "residential"]) -> Transform3D:
	var best := Transform3D()
	var best_d := 1e9
	for r in data.roads:
		if not (r["class"] in classes): continue
		var pts: PackedVector3Array = r._p
		if pts.size() < 30: continue           # at least ~120 m long
		for k in range(10, pts.size() - 10):
			var d := Vector2(pts[k].x, pts[k].z).length()
			if d < best_d:
				best_d = d
				var fwd := Vector3(pts[k + 1].x - pts[k].x, 0, pts[k + 1].z - pts[k].z).normalized()
				var left := Vector3(fwd.z, 0, -fwd.x)
				var pos := pts[k] - left * (float(r.w) / 4.0 if not r.oneway else 0.0) + Vector3.UP * 0.6
				best = Transform3D(Basis(Vector3.UP, atan2(fwd.x, fwd.z)), pos)
	return best
