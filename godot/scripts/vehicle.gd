class_name Vehicle
extends RigidBody3D
## Raycast-suspension car: per-wheel springs/dampers, Pacejka-style tyre grip with a friction circle,
## anti-roll bars, engine torque curve and an automatic gearbox (P R N D) with creep.
## Forward = +Z, left = +X (car local). Tuning values live in TUNE and data/cars.json.

signal driver_action(name: String)          # every control the exam rules care about

const TUNE := {
	"susp_freq": 1.55, "susp_damping": 0.38, "travel_up": 0.12, "travel_down": 0.16,
	"mu": 1.05, "B": 9.0, "C": 1.45, "E": 0.95,            # tyre curve (peak ~7 deg of slip)
	"arb": 0.45, "drag": 0.36, "roll_res": 0.013, "brake_g": 1.05, "brake_front": 0.66,
	"handbrake_grip": 0.42, "creep_speed": 1.7, "reverse_max": 7.0, "idle_rpm": 850.0,
	"shift_time": 0.28, "cog_height": 0.48, "yaw_assist": 0.6,
}

var spec: Dictionary
var car_id := ""
var wheels: Array = []        # each: {pos, steer, drive, front, left, node, comp, prev_comp, Fz, slip, contact, spin}
var model: Node3D
var ai := false
var controls_enabled := true

# driver inputs (0..1, steer -1..1, +left)
var throttle := 0.0
var brake := 0.0
var steer_in := 0.0
var steer := 0.0
var handbrake := true
# drivetrain
var gear_mode := "P"
var gear := 0
var rpm := 850.0
var shift_timer := 0.0
var engine_on := false
# cabin state used by rules / HUD
var belt := false
var indicator := ""          # "", "L", "R"
var hazards := false
var lights := 0              # 0 off, 1 low, 2 high
var look := 0.0
var action_log: Array = []   # [{t, a}]
var t := 0.0
var speed := 0.0             # signed forward speed m/s
var sliding := 0.0           # 0..1 how much the tyres are sliding (for sound/smoke)
var strain := false          # revving against the handbrake / in N (exam: wheelspin fault)
var pull := 0.0              # extra steer angle (tyre burst scenario)
var extra_drag := 0.0        # extra resistance in g (burst tyre)
signal crashed(body: Node)   # hit an obstacle, another car or a pedestrian
var _engine_audio: AudioStreamPlayer3D
var _audio_phase := 0.0
var _head: Array = []

func setup(id: String, s: Dictionary) -> void:
	car_id = id
	spec = s
	mass = s.mass
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, TUNE.cog_height, 0)
	can_sleep = false
	continuous_cd = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(s.W * 0.94, s.H * 0.62, s.L * 0.96)
	shape.shape = box
	shape.position.y = s.wheelR * 0.75 + box.size.y * 0.5
	add_child(shape)
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(func(b: Node) -> void:
		if b.is_in_group("obstacle") or b is Vehicle or b.is_in_group("pedestrian"): crashed.emit(b))
	_load_model(s)
	if model and s.has("steering") and not ai: _split_steering(s.steering)
	_find_lamps()
	_build_lights()
	if not ai:
		_build_audio()

func _load_model(s: Dictionary) -> void:
	var wheel_nodes := {}
	if s.has("model") and ResourceLoader.exists(s.model):
		model = (load(s.model) as PackedScene).instantiate()
		add_child(model)
		for n in ["WHEEL_FL", "WHEEL_FR", "WHEEL_RL", "WHEEL_RR"]:
			var w := model.find_child(n, true, false)
			if w: wheel_nodes[n] = w
	var hz: float = s.wheelbase / 2.0
	var hx: float = s.track / 2.0
	for corner in ["FL", "FR", "RL", "RR"]:
		var front: bool = corner[0] == "F"
		var left: bool = corner[1] == "L"
		var node: Node3D = wheel_nodes.get("WHEEL_" + corner)
		var pos := Vector3(hx if left else -hx, s.wheelR, hz if front else -hz)
		if node:
			pos = node.position
		elif s.get("staticWheels", false):
			node = Node3D.new()        # the model's wheels are part of the body: invisible pivot only
			node.position = pos
			add_child(node)
		else:
			node = _make_wheel(s.wheelR)
			node.position = pos
			add_child(node)
		var drive: bool = (s.drive == "awd") or (s.drive == "fwd" and front) or (s.drive == "rwd" and not front)
		wheels.append({"name": corner, "pos": pos, "rest_pos": pos, "steer": front, "drive": drive, "front": front, "left": left,
			"node": node, "basis": node.transform.basis, "comp": 0.0, "prev_comp": 0.0, "Fz": 0.0, "slip": 0.0, "contact": false, "spin": 0.0, "r": s.wheelR})

var _steering: Node3D        # the model's own steering wheel, split out so it turns with steer_in
var _steer_axis := Vector3.BACK

## Moves the surfaces whose material matches spec.steering out of the body into their own mesh, pivoted
## at their centre and turning around the column axis (the disc's thinnest direction, found by PCA).
func _split_steering(rx: String) -> void:
	var re := RegEx.create_from_string(rx)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var body: MeshInstance3D = mi
		var keep := ArrayMesh.new()
		var wheel := ArrayMesh.new()
		var pts := PackedVector3Array()
		for i in body.mesh.get_surface_count():
			var mat := body.mesh.surface_get_material(i)
			var arrays := body.mesh.surface_get_arrays(i)
			for ci in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
				arrays[ci] = null      # custom channels would need their format flags; the car doesn't use them
			var target := wheel if mat and re.search(mat.resource_name) else keep
			target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			target.surface_set_material(target.get_surface_count() - 1, mat)
			if target == wheel: pts.append_array(arrays[Mesh.ARRAY_VERTEX])
		if pts.is_empty(): continue
		var c := Vector3.ZERO
		for p in pts: c += p
		c /= pts.size()
		var cov := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
		for k in range(0, pts.size(), maxi(1, pts.size() / 3000)):
			var d := pts[k] - c
			cov.x += d * d.x; cov.y += d * d.y; cov.z += d * d.z
		var tr := cov.x.x + cov.y.y + cov.z.z
		var inv := Basis(Vector3(tr, 0, 0), Vector3(0, tr, 0), Vector3(0, 0, tr))
		inv.x -= cov.x; inv.y -= cov.y; inv.z -= cov.z
		var ax := Vector3(0.1, 0.3, -1.0)
		for it in 40: ax = (inv * ax).normalized()        # largest of (tr*I - C) = thinnest axis of the wheel
		if ax.dot(Vector3(0, 0.3, -1)) < 0: ax = -ax        # point towards the driver
		body.mesh = keep
		_steering = Node3D.new()
		_steering.transform = body.transform.translated_local(c)
		body.get_parent().add_child(_steering)
		var wm := MeshInstance3D.new()
		wm.mesh = wheel
		wm.position = -c
		_steering.add_child(wm)
		_steer_axis = ax
		_steering.set_meta("rest", _steering.transform.basis)
		return

var _tail_mats: Array = []
var _paint_mats: Array = []

## Materials named by the Blender pipeline: TAIL_LIGHT glows when braking, PAINT can be recoloured.
func _find_lamps() -> void:
	if model == null: return
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m3: MeshInstance3D = mi
		for i in m3.mesh.get_surface_count():
			var mat := m3.mesh.surface_get_material(i)
			if mat == null: continue
			if mat.resource_name == "TAIL_LIGHT" and mat is StandardMaterial3D:
				var dup: StandardMaterial3D = mat.duplicate()
				dup.emission_enabled = true
				dup.emission = Color(1.0, 0.05, 0.02)
				m3.set_surface_override_material(i, dup)
				_tail_mats.append(dup)
			elif mat.resource_name.begins_with("GLASS"):
				m3.set_surface_override_material(i, _glass_mat())
			elif mat.resource_name == "PAINT":
				_paint_mats.append([m3, i, mat])

static var _glass: StandardMaterial3D
## Real see-through car glass: clear with a slight green-grey tint and sharp reflections.
static func _glass_mat() -> StandardMaterial3D:
	if _glass: return _glass
	var m := StandardMaterial3D.new()
	m.resource_name = "GLASS"
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.16, 0.2, 0.2, 0.22)
	m.metallic = 0.0
	m.roughness = 0.03
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_glass = m
	return m

func set_paint(c: Color) -> void:
	for e in _paint_mats:
		var dup: StandardMaterial3D = e[2].duplicate()
		dup.albedo_color = c
		e[0].set_surface_override_material(e[1], dup)

func _make_wheel(r: float) -> Node3D:
	var root := Node3D.new()
	var tyre := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = r; cyl.bottom_radius = r; cyl.height = 0.22; cyl.radial_segments = 24
	tyre.mesh = cyl
	tyre.rotation.z = PI / 2
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.06, 0.06, 0.06); m.roughness = 0.9
	tyre.material_override = m
	var rim := MeshInstance3D.new()
	var rc := CylinderMesh.new(); rc.top_radius = r * 0.62; rc.bottom_radius = r * 0.62; rc.height = 0.235; rc.radial_segments = 12
	rim.mesh = rc; rim.rotation.z = PI / 2
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color(0.7, 0.7, 0.72); rm.metallic = 0.9; rm.roughness = 0.3
	rim.material_override = rm
	root.add_child(tyre); root.add_child(rim)
	return root

func _build_lights() -> void:
	for x in [-0.55, 0.55]:
		var sp := SpotLight3D.new()
		sp.position = Vector3(x * spec.W * 0.8, 0.7, spec.L / 2.0)
		sp.rotation.x = deg_to_rad(-4)
		sp.rotation.y = PI  # SpotLight points along -Z; car front is +Z
		sp.spot_range = 60.0; sp.spot_angle = 32.0; sp.light_energy = 0.0
		sp.light_color = Color(1.0, 0.95, 0.85)
		sp.shadow_enabled = false
		add_child(sp)
		_head.append(sp)

# ---------------------------------------------------------------- driver controls
func act(a: String) -> void:
	action_log.append({"t": t, "a": a})
	driver_action.emit(a)

func did(a: String, within := 1e9) -> bool:
	for e in action_log:
		if e.a == a and t - e.t <= within: return true
	return false

func _read_player_input(dt: float) -> void:
	if Input.is_action_just_pressed("ignition"):
		if engine_on:
			engine_on = false
			act("engineOff")
		elif gear_mode in ["P", "N"]:
			engine_on = true
			act("engineOnBrake" if Input.is_action_pressed("brake") else "engineOnNoBrake")
	for g in ["P", "R", "N", "D"]:
		if Input.is_action_just_pressed("gear_" + g.to_lower()):
			shift_to(g)
	if Input.is_action_just_pressed("handbrake"):
		handbrake = not handbrake
		act("handbrakeOn" if handbrake else "handbrakeOff")
	if Input.is_action_just_pressed("ind_left"):
		indicator = "" if indicator == "L" else "L"
		act("indL" if indicator else "indOff")
	if Input.is_action_just_pressed("ind_right"):
		indicator = "" if indicator == "R" else "R"
		act("indR" if indicator else "indOff")
	if Input.is_action_just_pressed("hazards"):
		hazards = not hazards
		act("hazOn" if hazards else "hazOff")
	if Input.is_action_just_pressed("lights"):
		lights = 0 if lights else 1
		act("lightsOn" if lights else "lightsOff")
	if Input.is_action_just_pressed("high_beam") and lights:
		lights = 1 if lights == 2 else 2
		act("highBeam" if lights == 2 else "lowBeam")
	if Input.is_action_just_pressed("seatbelt"):
		belt = not belt
		act("belt" if belt else "unbelt")
	for pair in [["mirrors", "mirrors"], ["look_left", "blindL"], ["look_right", "blindR"], ["horn", "horn"]]:
		if Input.is_action_just_pressed(pair[0]):
			act(pair[1])
	look = Input.get_action_strength("look_right") - Input.get_action_strength("look_left")
	# analog-friendly pedals: keyboard ramps, gamepad triggers pass straight through
	var thr := Input.get_action_strength("throttle")
	var brk := Input.get_action_strength("brake")
	var o: Dictionary = Settings.o
	var pad := Input.get_connected_joypads().size() > 0 and absf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT)) + absf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)) > 0.05
	throttle = thr if pad else move_toward(throttle, thr, dt * (o.throttle_rise if thr > throttle else 5.0))
	brake = brk if pad else move_toward(brake, brk, dt * (o.brake_rise if brk > brake else 6.0))
	_steer_wheel(dt, o)

## Keyboard turns the steering wheel gradually (Truck Simulator style); releasing lets it self-centre,
## faster at speed like a real car. A gamepad stick or "direct" mode sets the wheel straight from the input.
func _steer_wheel(dt: float, o: Dictionary) -> void:
	var key := Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	var stick := absf(Input.get_joy_axis(0, JOY_AXIS_LEFT_X)) > 0.15 if Input.get_connected_joypads().size() > 0 else false
	if o.steer_mode == "direct" or stick:
		steer_in = move_toward(steer_in, key, dt * 5.0)
	elif absf(key) > 0.01:
		var against := signf(key) != signf(steer_in) and absf(steer_in) > 0.02
		steer_in = move_toward(steer_in, signf(key), dt * o.steer_speed * (1.5 if against else 1.0) * absf(key))
	else:
		steer_in = move_toward(steer_in, 0.0, dt * o.steer_return * clampf(absf(speed) / 8.0, 0.2, 1.2))

func shift_to(g: String) -> void:
	if g == gear_mode: return
	if absf(speed) > 0.5 and (g == "P" or (g == "R" and speed > 0) or (g == "D" and speed < 0)):
		act("wrongGear")
		if g == "P": return
	gear_mode = g
	gear = 0
	act("gear" + g)

# ---------------------------------------------------------------- physics
func _physics_process(dt: float) -> void:
	t += dt
	if not ai and controls_enabled:
		_read_player_input(dt)
	elif not controls_enabled:
		throttle = 0.0
	# speed-sensitive steering with self-centring
	var v := absf(speed)
	var o: Dictionary = Settings.o
	var sens: float = o.speed_sens if not ai else 0.7
	var max_steer: float = deg_to_rad(spec.steerMax) * (o.steer_lock if not ai else 1.0) * lerpf(1.0, 1.0 - minf(sens * 1.03, 0.9), clampf(v / 33.0, 0.0, 1.0))
	var target: float = steer_in * max_steer
	if ai or o.steer_mode == "direct":
		var rate := (3.2 if absf(target) < absf(steer) else 1.9 - clampf(v / 40.0, 0.0, 0.9)) * dt
		steer = move_toward(steer, target, rate)
	else:
		steer = move_toward(steer, target, dt * 4.0)   # the wheel itself is already rate-limited
	_update_visuals(dt)
	if _engine_audio: _update_audio()

func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	var dt := st.step
	var xf := st.transform
	var up := xf.basis.y
	var fwd_body := xf.basis.z
	speed = st.linear_velocity.dot(fwd_body)
	var space := st.get_space_state()
	var g := 9.81
	var corner_mass: float = mass / 4.0
	var k: float = corner_mass * pow(TAU * TUNE.susp_freq * float(spec.get("susp", 1.0)), 2.0)
	var c: float = 2.0 * TUNE.susp_damping * sqrt(k * corner_mass)
	var static_def: float = corner_mass * g / k
	var ray_len: float = TUNE.travel_up + TUNE.travel_down
	# ---- drivetrain force available this step
	var drive_force := _drivetrain(dt)
	var driven := 0
	for w in wheels:
		if w.drive:
			driven += 1
	var brake_total: float = brake * mass * g * TUNE.brake_g
	if gear_mode == "P":
		brake_total = mass * g * 1.5
	sliding = 0.0
	# ---- suspension pass
	for w in wheels:
		var anchor: Vector3 = xf * (w.rest_pos + Vector3.UP * TUNE.travel_up)
		var q := PhysicsRayQueryParameters3D.create(anchor, anchor - up * (ray_len + w.r), collision_mask, [get_rid()])
		var hit := space.intersect_ray(q)
		w.prev_comp = w.comp
		if hit.is_empty():
			w.contact = false
			w.comp = 0.0
			w.Fz = 0.0
			continue
		w.contact = true
		var dist: float = anchor.distance_to(hit.position) - w.r     # anchor -> wheel centre
		w.comp = clampf(ray_len - dist, 0.0, ray_len)
		w.hit_pos = hit.position
		w.normal = hit.normal
	# anti-roll bars: transfer load between left/right of each axle
	var arb_k: float = k * TUNE.arb
	for axle in [[0, 1], [2, 3]]:
		var a: Dictionary = wheels[axle[0]]
		var b: Dictionary = wheels[axle[1]]
		var d: float = (a.comp - b.comp) * arb_k
		a["arb"] = d      # more upward force on the compressed side resists body roll
		b["arb"] = -d
	# ---- tyre forces
	for w in wheels:
		if not w.contact: continue
		var rel: Vector3 = w.hit_pos - xf.origin
		var spring: float = k * (w.comp - (TUNE.travel_down - static_def))
		var damper: float = c * (w.comp - w.prev_comp) / dt
		var Fz := maxf(0.0, spring + damper + w.get("arb", 0.0))
		w.Fz = Fz
		st.apply_force(up * Fz, rel)
		# wheel frame on the ground
		var n: Vector3 = w.normal
		var yaw: float = (steer + pull) if w.steer else 0.0
		var wf: Vector3 = xf.basis * Vector3(sin(yaw), 0, cos(yaw))
		wf = (wf - n * wf.dot(n)).normalized()
		var side := n.cross(wf).normalized()          # points to the car's left
		var vel := st.get_velocity_at_local_position(rel)
		var v_long := vel.dot(wf)
		var v_lat := vel.dot(side)
		var mu: float = TUNE.mu * (Settings.o.grip if not ai else 1.0)
		# longitudinal: drive, brakes, handbrake, rolling resistance
		var fx := 0.0
		if w.drive and driven > 0: fx += drive_force / driven
		var bshare: float = TUNE.brake_front if w.front else 1.0 - TUNE.brake_front
		var bforce: float = brake_total * bshare / 2.0
		var locked: bool = handbrake and not w.front
		if locked: bforce = maxf(bforce, mu * Fz * 0.9)
		if bforce > 0.0:
			var hold: float = absf(v_long) * corner_mass / dt         # never push the car backwards
			fx -= signf(v_long) * minf(bforce, hold)
		fx -= signf(v_long) * Fz * TUNE.roll_res
		# lateral: Pacejka-style curve on slip angle, static friction at very low speed
		var slip := atan2(v_lat, maxf(absf(v_long), 1.5))
		var x: float = TUNE.B * slip
		var shape := sin(TUNE.C * atan(x - TUNE.E * (x - atan(x))))
		var fy := -Fz * mu * shape
		var lowv := clampf(1.0 - vel.length() / 3.0, 0.0, 1.0)
		fy = lerpf(fy, clampf(-v_lat * corner_mass / dt * 0.8, -mu * Fz, mu * Fz), lowv)
		if locked: fy *= TUNE.handbrake_grip
		# friction circle (combined slip): sliding when over the limit
		var limit := mu * Fz
		var total := Vector2(fx, fy).length()
		if total > limit:
			var s := limit / total
			fx *= s; fy *= s
			sliding = maxf(sliding, clampf((total - limit) / limit, 0.0, 1.0))
		w.slip = slip
		w.spin = 0.0 if locked else v_long / w.r
		st.apply_force(wf * fx + side * fy, rel)
	# aero drag + light downforce
	var lv := st.linear_velocity
	st.apply_central_force(-lv * lv.length() * TUNE.drag - up * lv.length_squared() * 0.4 - lv.normalized() * mass * 9.81 * extra_drag * minf(1.0, lv.length()))
	# driving assist (GTA-style stability): damp unwanted yaw when not steering or drifting on purpose
	if not handbrake and absf(steer_in) < 0.05 and absf(speed) > 5.0 and (ai or Settings.o.assist):
		var av := st.angular_velocity
		st.angular_velocity = Vector3(av.x, av.y * (1.0 - TUNE.yaw_assist * dt), av.z)

## Engine, automatic gearbox, creep and engine braking. Returns the total drive force (N) at the road.
func _drivetrain(dt: float) -> float:
	var ratios: Array = spec.gears
	var r: float = spec.wheelR
	var idle: float = TUNE.idle_rpm
	var max_rpm: float = spec.maxRpm
	var v := speed
	if not engine_on:
		rpm = move_toward(rpm, 0.0, dt * 3000.0)
		return 0.0
	strain = throttle > 0.5 and (handbrake or gear_mode in ["P", "N"])
	if gear_mode in ["P", "N"]:
		rpm = move_toward(rpm, idle + throttle * (max_rpm - idle) * 0.85, dt * 6000.0)
		return 0.0
	var reverse := gear_mode == "R"
	var ratio: float = 3.3 if reverse else ratios[gear]
	var final: float = spec.final
	var wheel_rpm := absf(v) / r * 60.0 / TAU
	rpm = clampf(wheel_rpm * ratio * final, idle, max_rpm)
	# automatic shifting
	shift_timer = maxf(0.0, shift_timer - dt)
	if not reverse and shift_timer == 0.0:
		var up_at := max_rpm * (0.42 + 0.48 * throttle)
		var down_at := idle * 1.6 + throttle * 1400.0
		if rpm > up_at and gear < ratios.size() - 1:
			gear += 1
			shift_timer = TUNE.shift_time
		elif rpm < down_at and gear > 0:
			gear -= 1
			shift_timer = TUNE.shift_time * 0.6
	# torque curve (peak around 60% of max rpm) limited by power
	var tq: float = spec.torque * (0.72 + 0.28 * sin(clampf(rpm / max_rpm, 0.0, 1.0) * PI * 0.85))
	var omega := rpm * TAU / 60.0
	tq = minf(tq, spec.power * 1000.0 / maxf(omega, 1.0))
	if shift_timer > 0.0: tq *= 0.35
	var dir := -1.0 if reverse else 1.0
	var f := dir * tq * ratio * final * 0.88 / r * throttle
	if reverse and v < -TUNE.reverse_max: f = 0.0
	# creep (automatic gearbox) and engine braking
	if brake < 0.05 and throttle < 0.05 and absf(v) < TUNE.creep_speed:
		f += dir * mass * 0.9 * (1.0 - absf(v) / TUNE.creep_speed)
	if throttle < 0.05 and absf(v) > TUNE.creep_speed:
		f -= signf(v) * mass * 0.25 * (rpm / max_rpm)
	return f

# ---------------------------------------------------------------- visuals & audio
func _update_visuals(dt: float) -> void:
	for w in wheels:
		var y_off: float = w.comp - TUNE.travel_down if w.contact else -TUNE.travel_down
		if freeze: y_off = 0.0     # AI cars moved directly along the road
		var node: Node3D = w.node
		node.position = w.rest_pos + Vector3.UP * y_off
		w.spin_angle = fmod(w.get("spin_angle", 0.0) + w.spin * dt, TAU)
		var b: Basis = w.basis
		node.transform.basis = Basis(Vector3.UP, steer if w.steer else 0.0) * Basis(Vector3.RIGHT, w.spin_angle) * b
	if _steering:
		_steering.transform.basis = Basis(_steer_axis, steer_in * deg_to_rad(450.0)) * _steering.get_meta("rest")
	for sp in _head:
		sp.light_energy = (6.0 if lights == 2 else 3.0) if lights else 0.0
	for m in _tail_mats:
		m.emission_energy_multiplier = 4.0 if brake > 0.1 else (1.0 if lights else 0.0)

func _build_audio() -> void:
	_engine_audio = AudioStreamPlayer3D.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.1
	_engine_audio.stream = gen
	_engine_audio.unit_size = 8.0
	_engine_audio.volume_db = -6.0
	add_child(_engine_audio)

## Tiny synthesized engine: firing pulses at rpm-dependent frequency + some noise.
func _update_audio() -> void:
	if not _engine_audio.playing:
		if _engine_audio.is_inside_tree(): _engine_audio.play()
		return
	var pb := _engine_audio.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null: return
	var frames := pb.get_frames_available()
	var f0 := (maxf(rpm, 1.0) / 60.0) * 2.0           # 4-cylinder: 2 firings per revolution
	var engine_load := 0.35 + throttle * 0.65
	var vol := 0.0 if not engine_on else 0.25 + engine_load * 0.3
	for i in frames:
		_audio_phase = fmod(_audio_phase + f0 / 22050.0, 1.0)
		var pulse := pow(1.0 - _audio_phase, 6.0) - 0.15
		var s := (pulse * 0.8 + sin(_audio_phase * TAU * 0.5) * 0.3 + (randf() - 0.5) * 0.08 * engine_load) * vol
		s += (randf() - 0.5) * 0.25 * sliding        # tyre noise
		pb.push_frame(Vector2(s, s))

func corners(margin := 0.0) -> Array:
	var xf := global_transform
	var hl: float = spec.L / 2.0 + margin
	var hw: float = spec.W / 2.0 + margin
	var out := []
	for p in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1)]:
		out.append(xf * Vector3(p.y * hw, 0, p.x * hl))
	return out

func heading() -> float:
	var f := global_transform.basis.z
	return atan2(f.x, f.z)

func front_bumper() -> Vector3:
	return global_transform * Vector3(0, 0, spec.L / 2.0)

## wheel contact points (FL, FR, RL, RR) in world space
func wheel_points() -> Array:
	var out := []
	for w in wheels: out.append(global_transform * Vector3(w.rest_pos.x, 0, w.rest_pos.z))
	return out

func kmh() -> float:
	return absf(speed) * 3.6
