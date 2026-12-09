extends SceneTree
## Prints wheel pivot vs mesh centre for every car (dev tool).
func _rel(n: Node, root: Node) -> Transform3D:
	var xf = Transform3D.IDENTITY
	while n != root and n != null:
		if n is Node3D: xf = n.transform * xf
		n = n.get_parent()
	return xf
func _init() -> void:
	var cars = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	for id in cars:
		if not (cars[id] is Dictionary): continue
		var m = load(cars[id].model).instantiate()
		var out = id + " R=%.2f WB=%.2f: " % [cars[id].wheelR, cars[id].wheelbase]
		for c in ["FL", "RL"]:
			var w = m.find_child("WHEEL_" + c, true, false)
			if w == null: out += c + " none  "; continue
			var bb = AABB(); var first = true
			for mi in [w] + w.find_children("*", "MeshInstance3D", true, false):
				if not (mi is MeshInstance3D): continue
				var a = _rel(mi, m) * mi.get_aabb()
				bb = a if first else bb.merge(a); first = false
			out += "%s piv=%s ctr=%s size=%s  " % [c, _rel(w, m).origin.snapped(Vector3.ONE*0.01), bb.get_center().snapped(Vector3.ONE*0.01), bb.size.snapped(Vector3.ONE*0.01)]
		print(out)
		m.free()
	quit()
