extends Node3D
## Measures every car on a flat test ground: stance, acceleration, braking, turning circle, grip, kerbs and slopes.
##   godot --headless --fixed-fps 60 --path . res://tools/tests/car_check.tscn -- [--cars picanto,suv]

var car: Vehicle
var bad := 0

func _ready() -> void:
	Settings.o.steer_mode = "direct"
	_ground(Vector3(0, -0.5, 0), Vector3(3000, 1, 3000), 0.0)
	_ground(Vector3(300, 0.06, 0), Vector3(20, 0.12, 200), 0.0)                      # a 12 cm kerb
	_ground(Vector3(-300, 0, 0), Vector3(40, 1, 400), atan(0.16))                    # a 16% hill
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var ids: Array = all.keys().filter(func(k): return all[k] is Dictionary)
	if Game.arg("--cars") != "": ids = Array(Game.arg("--cars").split(","))
	for id in ids: await _check(id, all[id])
	print("CARS wrong=%d" % bad)
	get_tree().quit()

func _ground(pos: Vector3, size: Vector3, pitch: float) -> void:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new(); s.size = size; c.shape = s
	b.add_child(c); b.position = pos; b.rotation.x = -pitch
	add_child(b)

func tick(sec := 0.0) -> void:
	for i in maxi(1, int(sec * 120.0)): await get_tree().physics_frame

func place(p: Vector3, h := 0.0, v := 0.0) -> void:
	for a in ["throttle", "brake", "steer_left", "steer_right"]: Input.action_release(a)
	var xf := Transform3D(Basis(Vector3.UP, h), p)
	car.global_transform = xf
	car.linear_velocity = xf.basis.z * v
	car.angular_velocity = Vector3.ZERO
	car.throttle = 0.0; car.brake = 0.0; car.steer_in = 0.0; car.steer = 0.0
	car.engine_on = true; car.gear_mode = "D"; car.gear = 0; car.handbrake = false

func expect(ok: bool, what: String) -> String:
	if not ok: bad += 1
	return what + ("" if ok else " <<<")

func _check(id: String, spec: Dictionary) -> void:
	car = Vehicle.new()
	car.setup(id, spec)
	add_child(car)
	place(Vector3(0, 0.4, 0)); car.gear_mode = "P"; car.handbrake = true
	await tick(3.0)
	var out := []
	var b := car.global_transform.basis
	var pitch := rad_to_deg(asin(b.z.y)); var roll := rad_to_deg(asin(b.x.y))
	out.append(expect(absf(pitch) < 0.5 and absf(roll) < 0.3 and absf(car.global_position.y) < 0.03, "stance y=%.3f pitch=%.2f roll=%.2f" % [car.global_position.y, pitch, roll]))
	# creep
	place(car.global_position); await tick(6.0)
	out.append(expect(car.kmh() > 4.0 and car.kmh() < 9.0, "creep %.1f km/h" % car.kmh()))
	# acceleration and top gear
	place(Vector3(0, 0.02, -1200)); Input.action_press("throttle")
	var t := 0.0; var t50 := 0.0; var t100 := 0.0
	while t < 30.0 and t100 == 0.0:
		await tick(); t += 1.0 / 120.0
		if t50 == 0.0 and car.kmh() > 50.0: t50 = t
		if car.kmh() > 100.0: t100 = t
		if Game.arg("--trace") == "1" and int(t * 120.0) % 90 == 0: print("   t=%.1f %.1f km/h gear=%d rpm=%d thr=%.2f shift=%.2f" % [t, car.kmh(), car.gear + 1, car.rpm, car.throttle, car.shift_timer])
	out.append(expect(t50 > 2.5 and t50 < 9.0 and t100 > 6.0, "0-50 %.1fs 0-100 %.1fs" % [t50, t100]))
	Input.action_release("throttle")
	# braking from 50 and 100
	for v in [50.0, 100.0]:
		place(Vector3(0, 0.02, -800), 0.0, v / 3.6); await tick(0.4)
		var z0 := car.global_position.z; var v0 := car.kmh()
		car.brake = 1.0; Input.action_press("brake"); t = 0.0
		while car.kmh() > 0.3 and t < 12.0:
			await tick(); t += 1.0 / 120.0
			if Game.arg("--trace") == "1" and int(t * 120.0) % 30 == 0: print("   brake t=%.2f %.1f km/h z=%.1f brake=%.2f Fz=%s fx" % [t, car.kmh(), car.global_position.z - z0, car.brake, car.wheels.map(func(w): return roundi(w.Fz))])
		var d := (car.global_position.z - z0) * pow(v / v0, 2.0)
		out.append(expect(d > v * v / 254.0 and d < v * v / 254.0 * 1.45 and absf(rad_to_deg(car.heading())) < 3.0, "stop from %d: %.1f m" % [v, d]))
	await tick(1.5)
	out.append(expect(absf(car.speed) < 0.02, "holds %.3f" % car.speed))
	# turning circle at walking pace
	place(Vector3(0, 0.02, 0)); Input.action_press("steer_left"); await tick(2.0)
	var h0 := car.heading(); var turned := 0.0; var dist := 0.0
	while turned < TAU and dist < 80.0:
		await tick()
		turned += absf(wrapf(car.heading() - h0, -PI, PI)); h0 = car.heading(); dist += absf(car.speed) / 120.0
	var circle := 2.0 * dist / TAU
	out.append(expect(circle > 6.0 and circle < 11.5, "turning circle %.1f m (rear axle path)" % circle))
	# cornering at 60: grip used, no spin, no roll-over
	place(Vector3(0, 0.02, 0), 0.0, 60.0 / 3.6); Input.action_press("steer_left", 1.0); t = 0.0
	var g := 0.0; var lean := 0.0; var slide := 0.0
	while t < 4.0:
		Input.action_press("throttle", 0.35)
		await tick(); t += 1.0 / 120.0
		if t > 1.0: g = maxf(g, absf(car.angular_velocity.y * car.linear_velocity.length()) / 9.81)
		lean = maxf(lean, absf(rad_to_deg(asin(car.global_transform.basis.x.y))))
		var lv := car.global_transform.basis.inverse() * car.linear_velocity
		slide = maxf(slide, absf(rad_to_deg(atan2(lv.x, maxf(absf(lv.z), 1.0)))))
	out.append(expect(g > 0.5 and g < 1.15 and lean < 9.0 and slide < 14.0, "60 km/h full lock: %.2f g, leans %.1f deg, slides %.1f deg" % [g, lean, slide]))
	# swerve at 90
	place(Vector3(0, 0.02, 0), 0.0, 25.0); lean = 0.0; slide = 0.0
	for k in 4:
		Input.action_release("steer_right" if k % 2 == 0 else "steer_left"); Input.action_press("steer_left" if k % 2 == 0 else "steer_right")
		for i in 84:
			await tick()
			lean = maxf(lean, absf(rad_to_deg(asin(car.global_transform.basis.x.y))))
	for a in ["steer_left", "steer_right"]: Input.action_release(a)
	await tick(2.0)
	var lv2 := car.global_transform.basis.inverse() * car.linear_velocity
	slide = absf(rad_to_deg(atan2(lv2.x, maxf(absf(lv2.z), 1.0))))
	out.append(expect(lean < 12.0 and slide < 4.0, "swerves at 90: leans %.1f deg, settles to %.1f deg" % [lean, slide]))
	# over a kerb at 25 km/h
	place(Vector3(280, 0.02, 0), PI / 2, 25.0 / 3.6); t = 0.0
	var up := 0.0; var tilt := 0.0; var low := 99.0
	while t < 3.0:
		await tick(); t += 1.0 / 120.0
		up = maxf(up, car.linear_velocity.y); tilt = maxf(tilt, rad_to_deg(acos(clampf(car.global_transform.basis.y.y, -1.0, 1.0))))
		if car.global_position.x > 288.0: low = minf(low, car.kmh())
	out.append(expect(up < 1.6 and tilt < 9.0 and low > 8.0 and car.global_position.x > 295.0, "kerb: up %.2f m/s, tilts %.1f deg, keeps %.0f km/h" % [up, tilt, low]))
	# hill: brake, handbrake, P hold it; letting go of the brake in D barely rolls back
	var hill := func() -> Vector3: return Vector3(-300, 0.5 / cos(atan(0.16)) + 0.03, 0)
	for mode in ["brake", "handbrake", "P"]:
		place(hill.call()); car.global_transform.basis = Basis(Vector3.RIGHT, -atan(0.16))
		if mode == "brake": car.brake = 1.0; Input.action_press("brake")
		if mode == "handbrake": car.handbrake = true; car.gear_mode = "N"
		if mode == "P": car.gear_mode = "P"
		await tick(1.0)
		var p0 := car.global_position
		await tick(4.0)
		out.append(expect(car.global_position.distance_to(p0) < 0.03, "16%% hill %s %.3f m" % [mode, car.global_position.distance_to(p0)]))
	place(hill.call()); car.global_transform.basis = Basis(Vector3.RIGHT, -atan(0.16)); car.brake = 1.0; Input.action_press("brake")
	await tick(1.0)
	var p1 := car.global_position
	Input.action_release("brake"); await tick(0.25); Input.action_press("throttle", 0.5); await tick(2.5)
	out.append(expect((car.global_position - p1).z > 1.0, "hill start gains %.1f m" % (car.global_position - p1).z))
	print("%s (%s, %d kg)\n   %s" % [id, spec.drive, spec.mass, "\n   ".join(out)])
	for a in ["throttle", "brake", "steer_left", "steer_right"]: Input.action_release(a)
	car.queue_free()
	await tick()
