class_name MeshUtil
## Shared helpers for the generated worlds.

## Finishes a SurfaceTool mesh so every triangle faces the way its normals point. The engine lights a triangle
## seen from its back as if from below, which turns roads black, so the builders don't have to get this right.
static func commit(st: SurfaceTool) -> ArrayMesh:
	st.index()
	var arr := st.commit_to_arrays()
	var mesh := ArrayMesh.new()
	if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null or (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty(): return mesh
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for t in range(0, ix.size(), 3):
		var a := ix[t]; var b := ix[t + 1]; var c := ix[t + 2]
		if (v[c] - v[a]).cross(v[b] - v[a]).dot(n[a]) < 0.0:
			ix[t + 1] = c
			ix[t + 2] = b
	arr[Mesh.ARRAY_INDEX] = ix
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

## Joins several surfaces (arrays with the same channels) into one mesh with fresh LODs.
static func join(surfaces: Array, channels: Array, flags := 0) -> ArrayMesh:
	var out := []; out.resize(Mesh.ARRAY_MAX)
	var ix := PackedInt32Array()
	var base := 0
	for arr in surfaces:
		var n: int = arr[Mesh.ARRAY_VERTEX].size()
		for ch in channels:
			if out[ch] == null: out[ch] = arr[ch].duplicate()
			else: out[ch].append_array(arr[ch])
		for i in arr[Mesh.ARRAY_INDEX]: ix.append(base + i)
		base += n
	out[Mesh.ARRAY_INDEX] = ix
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, null, "", flags)
	im.generate_lods(45.0, 60.0, [])
	return im.get_mesh()

## Many copies of one mesh, split into map squares so what is far away or behind the camera (and the mirrors) costs
## nothing. Mesh LOD is picked per square, so detailed meshes want smaller ones.
static func chunked(parent: Node3D, mesh: Mesh, xforms: Array, colors: Array = [], range_end := 380.0, shadows := true, chunk := 120.0, shadow_only := false, range_begin := 0.0, custom := false, material: Material = null) -> void:
	var groups := {}
	for i in xforms.size():
		var o: Vector3 = xforms[i].origin
		var k := Vector2i(floori(o.x / chunk), floori(o.z / chunk))
		if not groups.has(k): groups[k] = []
		groups[k].append(i)
	for k in groups:
		var ids: Array = groups[k]
		var centre := Vector3.ZERO
		for i in ids: centre += xforms[i].origin / ids.size()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = colors.size() > 0 and not custom
		mm.use_custom_data = custom
		mm.mesh = mesh
		mm.instance_count = ids.size()
		for j in ids.size():
			var xf: Transform3D = xforms[ids[j]]
			mm.set_instance_transform(j, Transform3D(xf.basis, xf.origin - centre))
			if mm.use_colors: mm.set_instance_color(j, colors[ids[j]])
			if custom: mm.set_instance_custom_data(j, colors[ids[j]])
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
		mmi.material_override = material
		mmi.position = centre                    # the visibility range is measured from here
		mmi.visibility_range_end = range_end
		mmi.visibility_range_begin = range_begin
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if shadow_only: mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		parent.add_child(mmi)
