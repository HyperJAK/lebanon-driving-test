class_name Mirrors
extends Node3D
## Working mirrors: left, right and interior rear-view, each rendered live by its own camera into a
## SubViewport and shown (flipped like a real mirror) on a glass in the car. The same images feed the HUD
## mirror strip in outside camera views. Quality: Settings.o.mirrors = off / low / high.
## Mirror positions are derived from the car size; override per car in cars.json with
## "mirrors": {"side": [x, y, z], "inner": [x, y, z]} (car space: +x left, +z forward, metres).

var car: Vehicle
var views: Array = []        # [{name, vp, cam, quad, local: Transform3D}]
var textures: Dictionary = {}
var active := true
var _frame := 0

static func attach(c: Vehicle) -> Mirrors:
	var q: String = Settings.o.mirrors
	if q == "off": return null
	var m := Mirrors.new()
	m.car = c
	c.add_child(m)
	m._build(q == "high")
	return m

func _build(high: bool) -> void:
	var s: Dictionary = car.spec
	var eye: Vector3 = Mirrors.eye_point(s)
	var mo: Dictionary = s.get("mirrors", {})
	var side: Vector3 = _v(mo.get("side", [s.W / 2.0 + 0.07, eye.y - 0.16, eye.z + 0.75]))
	var inner: Vector3 = _v(mo.get("inner", [eye.x * 0.35, eye.y + 0.1, eye.z + 0.45]))
	var res := Vector2i(320, 200) if high else Vector2i(200, 124)
	# name, glass position, glass size, camera aim (yaw outwards), camera fov
	var ss: Array = mo.get("side_size", [0.2, 0.11]); var si: Array = mo.get("inner_size", [0.27, 0.07])
	_add("left", side, Vector2(ss[0], ss[1]), deg_to_rad(-12.0), 30.0, res)
	_add("right", Vector3(-side.x, side.y, side.z), Vector2(ss[0], ss[1]), deg_to_rad(12.0), 30.0, res)
	_add("inner", inner, Vector2(si[0], si[1]), 0.0, 22.0, Vector2i(res.x * 3 / 2, res.y / 2))

static func eye_point(s: Dictionary) -> Vector3:
	var e: Array = s.get("eye", [s.W * 0.2, s.H * 0.78, -s.L * 0.04])
	var o: Dictionary = Settings.o
	return Vector3(e[0] + o.seat_side, e[1] + o.seat_up, e[2] + o.seat_fwd)

func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _add(n: String, pos: Vector3, size: Vector2, yaw: float, fov: float, res: Vector2i) -> void:
	var vp := SubViewport.new()
	vp.size = res
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.positional_shadow_atlas_size = 0
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = fov
	cam.near = 0.1
	cam.far = 260.0
	vp.add_child(cam)
	# glass in the car: shows the camera image mirrored left-right
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new(); qm.size = size
	quad.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = vp.get_texture()
	mat.uv1_scale = Vector3(-1, 1, 1)
	mat.uv1_offset = Vector3(1, 0, 0)
	# drawn over the model's own mirror glass (no depth test) so a slightly-off position never hides it;
	# only shown from the driver's seat (set_overlay)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 10
	quad.material_override = mat
	quad.visible = false
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# the glass faces the driver (backwards, turned slightly towards the driver's eye)
	var eye: Vector3 = Mirrors.eye_point(car.spec)
	var to_eye := (eye - pos); to_eye.y = 0.0
	to_eye = to_eye.normalized()
	# a few cm in front of the model's own mirror glass so it is never hidden by it
	quad.transform = Transform3D(Basis.looking_at(-to_eye, Vector3.UP), pos + to_eye * 0.03)
	car.add_child.call_deferred(quad)
	# camera sits at the mirror; a Camera3D looks down -Z = backwards in car space ( a little outwards for the side mirrors)
	var local := Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, deg_to_rad(-4.0)), pos)
	if n == "inner": local.origin = Vector3(0, car.spec.H * 0.85, -car.spec.L * 0.3)
	views.append({"name": n, "vp": vp, "cam": cam, "quad": quad, "local": local})
	textures[n] = vp.get_texture()

func set_overlay(on: bool) -> void:
	for v in views: v.quad.visible = on

func set_active(on: bool) -> void:
	active = on
	for v in views:
		v.vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED

func _process(_dt: float) -> void:
	if not active: return
	var xf := car.global_transform
	for v in views:
		v.cam.global_transform = xf * v.local
