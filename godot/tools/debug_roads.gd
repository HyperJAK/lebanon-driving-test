extends SceneTree
# godot --headless --path . --script tools/debug_roads.gd
func _init() -> void:
	var w := OsmWorld.new()
	w.detail = false
	get_root().add_child(w)
	w.build("res://world/maps/dekwaneh")
	var sp := w.spawn_point()
	print("spawn ", sp.origin, " terrain h=", w.height_at(sp.origin.x, sp.origin.z))
	for c in w.get_children():
		if c is MeshInstance3D:
			var m: Mesh = c.mesh
			var n := 0
			for s in m.get_surface_count(): n += m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX].size()
			print(c.material_override.resource_path if c.material_override else "-", " verts=", n, " aabb=", m.get_aabb())
	quit()
