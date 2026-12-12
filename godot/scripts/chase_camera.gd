class_name ChaseCamera
extends Camera3D
## Modes: 0 chase, 1 driver's seat, 2 bonnet, 3 top-down. C cycles.
## Mouse (or right stick) orbits the chase camera like GTA and swings back behind the car after a moment;
## in the driver's seat it turns your head (look around the cabin, over your shoulder). Mouse wheel zooms,
## middle click recentres. Z / X still give a quick look left / right (blind-spot checks).

signal mode_changed(mode: int)
var target: Vehicle
var mode = 0
var shake = 0.0
var _pos = Vector3.ZERO
var _snap = true
var _yaw := 0.0        # chase orbit offsets (+ = towards the car's left)
var _pitch := 0.0
var _zoom := 1.0
var _idle := 99.0
var _head_yaw := 0.0   # driver's head
var _head_pitch := 0.0
var _vel_prev := Vector3.ZERO
var _lean := Vector3.ZERO
var _glance := {}      # how long the head has looked at each mirror / over each shoulder

func _ready() -> void:
	fov = Settings.o.fov
	near = 0.03
	far = Settings.g.draw

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn(e.relative * Settings.o.mouse_sens * 0.01)
	elif e is InputEventMouseButton and e.pressed:
		match e.button_index:
			MOUSE_BUTTON_WHEEL_UP: _zoom = clampf(_zoom - 0.1, 0.55, 2.2)
			MOUSE_BUTTON_WHEEL_DOWN: _zoom = clampf(_zoom + 0.1, 0.55, 2.2)
			MOUSE_BUTTON_MIDDLE: recenter()

func _turn(d: Vector2) -> void:
	var inv := -1.0 if Settings.o.invert_y else 1.0
	if mode == 1:
		_head_yaw = clampf(_head_yaw - d.x, -2.7, 2.7)
		_head_pitch = clampf(_head_pitch - d.y * inv, -1.1, 0.9)
	else:
		_yaw = wrapf(_yaw - d.x, -PI, PI)
		_pitch = clampf(_pitch + d.y * inv, -0.3, 1.2)
	_idle = 0.0

func recenter() -> void:
	_yaw = 0.0; _pitch = 0.0; _head_yaw = 0.0; _head_pitch = 0.0

func set_mode(m: int) -> void:
	mode = m
	_snap = true
	mode_changed.emit(mode)

## Go to where the current mode wants the camera at once (the game may be paused before the first physics tick).
func place() -> void:
	_snap = true
	_physics_process(0.0)
	_snap = true

func _physics_process(dt: float) -> void:
	if target == null: return
	if Input.is_action_just_pressed("camera"):
		set_mode((mode + 1) % 4)
	if Input.get_connected_joypads().size() > 0:      # gamepad right stick
		var rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
		if rs.length() > 0.2: _turn(rs * dt * 3.0)
	_idle += dt
	var xf: Transform3D = target.global_transform
	var s: Dictionary = target.spec
	var flat := Vector3(xf.basis.z.x, 0, xf.basis.z.z).normalized()
	var quick: float = -target.look * 1.75      # Z = look left, X = look right
	match mode:
		0: _chase(dt, xf, s, flat, quick)
		1: _driver(dt, xf, s, quick)
		2: global_transform = Transform3D(xf.basis * Basis(Vector3.UP, quick + PI), xf * Vector3(0, s.H + 0.1, s.L * 0.12))
		_: look_at_from_position(xf.origin + Vector3.UP * 26.0 * _zoom - flat * 0.01, xf.origin, Vector3.UP)
	if shake > 0.0:
		shake -= dt
		global_position += Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 0.08
	var want: float = (Settings.o.fov + clampf(absf(target.speed) * 0.5, 0.0, 14.0)) if mode == 0 else Settings.o.fp_fov
	fov = want if _snap else lerpf(fov, want, minf(1.0, dt * 3.0))
	_snap = false

func _chase(dt: float, xf: Transform3D, s: Dictionary, flat: Vector3, quick: float) -> void:
	var v: Vector3 = target.linear_velocity
	# swing back behind the car once the player stops moving the mouse and the car is moving
	if _idle > Settings.o.cam_return and v.length() > 1.5:
		var k := 1.0 - exp(-dt * 2.5)
		_yaw = lerp_angle(_yaw, 0.0, k)
		_pitch = lerpf(_pitch, 0.0, k)
	var dir := flat
	if v.length() > 4.0 and target.speed > 0.0:
		dir = flat.slerp(Vector3(v.x, 0, v.z).normalized(), 0.3)
	if target.gear_mode == "R" and target.speed < -0.5 and _idle > Settings.o.cam_return: dir = -dir
	dir = dir.rotated(Vector3.UP, _yaw + quick)
	var dist: float = (s.L * 0.85 + 3.4) * _zoom
	var pivot: Vector3 = xf.origin + Vector3.UP * (s.H * 0.8)
	var pitch := 0.2 + _pitch
	var want: Vector3 = pivot - dir * dist * cos(pitch) + Vector3.UP * (dist * sin(pitch) + 0.3)
	# keep the camera out of walls and buildings
	var q := PhysicsRayQueryParameters3D.create(pivot, want, 1, [target.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty(): want = hit.position + (pivot - want).normalized() * 0.3
	_pos = want if _snap else _pos.lerp(want, 1.0 - exp(-dt * (12.0 if _idle < 0.3 else 7.0)))
	look_at_from_position(_pos, pivot + dir * 1.5, Vector3.UP)

## Head in the driver's seat: turns with the mouse, moves with the car, leans with g-forces and moves
## towards the window when looking over the shoulder.
func _driver(dt: float, xf: Transform3D, s: Dictionary, quick: float) -> void:
	if _idle > 4.0 and absf(quick) < 0.01:
		_head_yaw = lerpf(_head_yaw, 0.0, 1.0 - exp(-dt * 1.5))
	var yaw := clampf(_head_yaw + quick, -2.7, 2.7)
	_examiner_sees(dt, _head_yaw)
	var acc: Vector3 = (target.linear_velocity - _vel_prev) / maxf(dt, 0.001)
	_vel_prev = target.linear_velocity
	var la: Vector3 = xf.basis.inverse() * acc
	_lean = _lean.lerp((Vector3(-la.x, 0, -la.z) * 0.004).limit_length(0.05), 1.0 - exp(-dt * 4.0))
	var eye: Vector3 = Mirrors.eye_point(s)
	var over := clampf((absf(yaw) - 1.2) / 1.2, 0.0, 1.0)
	eye += Vector3(signf(yaw) * over * 0.12, 0.02 * over, -0.08 * over) + _lean
	var b: Basis = xf.basis * Basis(Vector3.UP, yaw + PI) * Basis(Vector3.RIGHT, _head_pitch - 0.06)
	global_transform = Transform3D(b, xf * eye)

## Looking around with the mouse counts for the examiner like the keys do: over the shoulder (> 85°) is
## a blind-spot check, a look at a side mirror (30-65°) or the rear-view mirror (up and right) a mirror check.
func _examiner_sees(dt: float, yaw: float) -> void:
	var zones := {"blindL": yaw > 1.5, "blindR": yaw < -1.5,
		"mirrors": (absf(yaw) > 0.5 and absf(yaw) < 1.15) or (yaw < -0.2 and yaw > -0.7 and _head_pitch > 0.12)}
	for a in zones:
		if zones[a]:
			_glance[a] = _glance.get(a, 0.0) + dt
			if _glance[a] > 0.35 and _glance[a] - dt <= 0.35: target.act(a)
		else:
			_glance[a] = 0.0
