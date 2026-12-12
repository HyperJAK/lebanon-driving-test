class_name Mirrors
extends Node3D
## Real reflections on the car's own mirror glass: left, right and interior.
## Each mirror has a camera at the driver's eye reflected in the glass, looking out through it, so the picture
## shifts when the head moves like in a real mirror. The image is projected back onto the glass from the same
## camera, which makes it left-right reversed and fitted to the exact shape of the glass.
## Door mirrors are slightly convex (wider view, things look smaller), the interior one is almost flat.
## Quality: Settings.o.mirrors = off / low / high. The same images feed the HUD strip in outside views.

const FOCAL := {"left": 0.62, "right": 0.62, "inner": 1.5}     # metres; half the radius of curvature
const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D view : filter_linear, repeat_disable;
uniform mat4 proj;
varying vec4 clip;
void vertex() { clip = proj * vec4(VERTEX, 1.0); }
void fragment() {
	vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
	vec3 c = texture(view, vec2(uv.x, 1.0 - uv.y)).rgb;
	// a sun glint can overflow the picture's number range; unchecked, the glow effect turns it into a white blob
	if (any(isnan(c)) || any(isinf(c))) c = vec3(3.0);
	ALBEDO = clamp(c, vec3(0.0), vec3(3.0)) * vec3(0.90, 0.92, 0.93);
}
"""

var car: Vehicle
var views: Array = []        # [{name, vp, cam, mat, c, n, w, h, focal}]
var textures: Dictionary = {}      # name -> viewport texture (linear light)
var aspects: Dictionary = {}
var active := true
var driver_cam: Camera3D     # set while the player sits in the driver's seat
var _turn := 0
var _per_frame := 3
var _quality := "high"

static func attach(c: Vehicle) -> Mirrors:
	if Settings.o.mirrors == "off" or c.cabin == null or c.cabin.glass.is_empty(): return null
	var m := Mirrors.new()
	m.car = c
	m._quality = Settings.o.mirrors
	c.add_child(m)
	m._build()
	return m

static func eye_point(s: Dictionary) -> Vector3:
	var e: Array = s.get("eye", [s.W * 0.2, s.H * 0.78, -s.L * 0.04])
	var o: Dictionary = Settings.o
	return Vector3(e[0] + o.seat_side, e[1] + o.seat_up, e[2] + o.seat_fwd)

func _build() -> void:
	var high := _quality == "high"
	_per_frame = 2 if high else 1
	var sh := Shader.new()
	sh.code = SHADER
	for k in ["left", "right", "inner"]:
		if not car.cabin.glass.has(k): continue
		var mi: MeshInstance3D = car.cabin.glass[k]
		var g := _measure(mi)
		var vp := SubViewport.new()
		var px := (512 if k == "inner" else 320) if high else (320 if k == "inner" else 200)
		vp.size = Vector2i(px, int(ceilf(px * g.h / g.w / 4.0)) * 4)
		vp.use_hdr_2d = true           # keeps real brightness: the main picture tone-maps it once, like everything else
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.msaa_3d = Viewport.MSAA_2X if high else Viewport.MSAA_DISABLED
		vp.positional_shadow_atlas_size = 0
		vp.mesh_lod_threshold = 3.0
		add_child(vp)
		var cam := Camera3D.new()
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.far = 160.0 if high else 90.0
		cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		vp.add_child(cam)
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("view", vp.get_texture())
		mi.material_override = mat
		g.merge({"name": k, "vp": vp, "cam": cam, "mat": mat, "focal": FOCAL[k]})
		views.append(g)
		textures[k] = vp.get_texture()
		aspects[k] = float(vp.size.x) / vp.size.y

## centre, facing direction and size of a mirror glass, in car space
func _measure(mi: MeshInstance3D) -> Dictionary:
	var c := Vector3.ZERO
	var area := 0.0
	var pts := PackedVector3Array()
	for s in mi.mesh.get_surface_count():
		var a := mi.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var p := v[ix[t]]; var q := v[ix[t + 1]]; var r := v[ix[t + 2]]
			var w := (q - p).cross(r - p).length()
			c += (p + q + r) / 3.0 * w
			area += w
		pts.append_array(v)
	c /= maxf(area, 1e-9)
	return {"c": c, "pts": pts, "w": mi.mesh.get_aabb().size.x, "h": mi.mesh.get_aabb().size.y}

## The environment without the post-processing that the main view applies anyway.
func _plain_env() -> Environment:
	var w := get_viewport().find_world_3d()
	if w == null or w.environment == null: return null
	var e: Environment = w.environment.duplicate()
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.glow_enabled = false; e.ssao_enabled = false; e.ssr_enabled = false; e.ssil_enabled = false
	e.sdfgi_enabled = false; e.volumetric_fog_enabled = false
	return e

## Where the reflected eye is for this mirror, with the glass set like a driver sets it: door mirrors show a
## sliver of the car and the horizon a little above the middle, the interior one the rear window.
func _aim(v: Dictionary) -> void:
	var seat := Mirrors.eye_point(car.spec)
	var eye := seat
	if driver_cam: eye = car.get_global_transform_interpolated().affine_inverse() * driver_cam.get_global_transform_interpolated().origin
	var c: Vector3 = v.c
	var d := seat.distance_to(c)
	var dv: float = d * v.focal / (d + v.focal)                 # convex mirror: the virtual eye sits closer
	var half_w := atan(v.w * 0.5 / dv)
	var want := Vector3(0, sin(deg_to_rad(-2.5)), -1.0)
	if v.name != "inner":
		var out := half_w - deg_to_rad(4.0)
		want = Vector3(sin(out) * signf(c.x), sin(deg_to_rad(-4.0)), -cos(out))
	else:
		want = Vector3(0.0, car.spec.H * 0.80, -car.spec.L * 0.42) - c     # middle of the rear window
		want.y = maxf(want.y, want.z * 0.055)                                  # but never so low that the horizon is lost
	want = want.normalized()
	# the set angle of the glass halves the angle between the seat and the wanted direction; then the real head
	# position is reflected in that plane
	var n := ((seat - c).normalized() + want).normalized()
	var r := (eye - c) - n * (eye - c).dot(n) * 2.0              # reflected eye, relative to the glass
	r *= v.focal / (r.length() + v.focal)
	var cam: Camera3D = v.cam
	var look := (-r).normalized()
	var local := Transform3D(Basis.looking_at(look, Vector3.UP), c + r)
	# narrowest view that still covers every point of the glass
	var inv := local.affine_inverse()
	var tx := 0.0
	var ty := 0.0
	var near := 9.0
	var far_edge := 0.0
	for p in v.pts:
		var q: Vector3 = inv * p
		var z := maxf(-q.z, 0.02)
		tx = maxf(tx, absf(q.x) / z)
		ty = maxf(ty, absf(q.y) / z)
		near = minf(near, z); far_edge = maxf(far_edge, z)
	ty = maxf(ty, tx * v.vp.size.y / v.vp.size.x) * 1.02
	cam.fov = rad_to_deg(atan(ty) * 2.0)
	cam.near = clampf(far_edge + (0.015 if v.name == "inner" else 0.035), 0.05, 3.0)     # past the glass and the rim of its housing
	cam.global_transform = car.get_global_transform_interpolated() * local
	v.mat.set_shader_parameter("proj", cam.get_camera_projection() * Projection(inv))

func set_active(on: bool) -> void:
	active = on
	for v in views:
		if v.cam.environment == null: v.cam.environment = _plain_env()
		if not on: v.vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

## Every mirror is a whole extra picture of the scene, so they take turns; the ones in view go first.
func _process(_dt: float) -> void:
	if not active or views.is_empty(): return
	var order := views
	if driver_cam:
		var f := -driver_cam.global_transform.basis.z
		var o := driver_cam.global_position
		order = views.filter(func(v): return f.dot((car.global_transform * v.c - o).normalized()) > 0.25)
	if order.is_empty(): return
	for i in mini(_per_frame, order.size()):
		_turn = (_turn + 1) % order.size()
		var v: Dictionary = order[_turn]
		_aim(v)
		v.vp.render_target_update_mode = SubViewport.UPDATE_ONCE
