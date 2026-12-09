extends SceneTree
## Lists BODY material names per car with face-centre bounds (dev tool for finding mirror glass etc).
func _init() -> void:
	var cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var only = OS.get_cmdline_user_args()
	for id in cars:
		if not (cars[id] is Dictionary): continue
		if only.size() and not only.has(id): continue
		var m = load(cars[id].model).instantiate()
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			if not mi.name.begins_with("BODY"): continue
			for i in mi.mesh.get_surface_count():
				var mat = mi.mesh.surface_get_material(i)
				var n = mat.resource_name if mat else "?"
				var v: PackedVector3Array = mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
				var bb = AABB(v[0], Vector3.ZERO)
				for p in v: bb = bb.expand(p)
				print("%s | %s | %d | %s .. %s" % [id, n, v.size(), bb.position.snapped(Vector3.ONE*0.01), bb.end.snapped(Vector3.ONE*0.01)])
		m.free()
	quit()
