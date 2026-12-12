extends Node
## Takes the practical exam by pressing the same inputs as a player, and prints the score sheet.
##   godot --headless --fixed-fps 60 --path . res://tools/tests/exam_bot.tscn -- --cars picanto,suv --skip hazS3,sigS3
## --cars a,b|all   --scenario final|s1..s6   --skip <things the candidate forgets>   --keys 1 (plain on/off steering keys)
## --shots 1 saves a picture of every stage (needs a window, so without --headless).
## --check 1 makes one mistake at a time and checks that exactly the right marks come off.
## --fps 1 [--preset high] [--cam 1] measures the frame rate on the way (in a window, without --headless and --fixed-fps).
## Nothing is written to the player's settings or best scores.

## [stage, what the candidate does wrong, marks expected, text of the elimination ("" = none)]
const MISTAKES := [
	["s1", "", [], ""], ["s1", "orderS1", ["unsafeStop"], ""], ["s1", "quiz", ["showMe", "showMe"], ""],
	["s1", "prep", ["prepOrder", "noInspect"], ""], ["s1", "brakeS1", ["startOrder"], ""], ["s1", "sigS1", [], ""],
	["s2", "", [], ""], ["s2", "earlyS2", ["stopTooEarly"], ""], ["s2", "overS2", ["bumperOverStop"], ""],
	["s2", "waitS2", [], "before the examiner"], ["s2", "runS2", ["bumperOverStop"], "crossed the stop line"],
	["s2", "fastS2", ["speedTamper"], ""], ["s2", "revS2", ["wheelspin"], ""], ["s2", "gearS2", ["wrongGear"], ""],
	["s3", "", [], ""], ["s3", "hazS3", ["angledNoHazard"], ""], ["s3", "slowS3", ["angledTime"], ""],
	["s3", "sigS3", ["angledNoSignal"], ""], ["s3", "lookS3", ["angledNoBlind"], ""],
	["s4", "", [], ""], ["s4", "hazS4", ["uturnNoHazard"], ""], ["s4", "arcS4", ["uturnSameArc", "uturnTime"], ""], ["s4", "slowS4", ["uturnTime"], ""],
	["s5", "", [], ""], ["s5", "weaveS5", ["zigzag"], ""], ["s5", "stopS5", ["zigzag"], ""], ["s5", "coneS5", ["touchCone"], "Knocked over a cone"],
	["s6", "", [], ""], ["s6", "sigS6", ["parallelSignalOrder"], ""], ["s6", "hazS6", ["parallelSignalOrder"], ""],
	["s6", "slowS6", ["parallelTime"], ""], ["s6", "offS6", ["parallelNotSecured"], ""], ["s6", "sigS7", ["parallelNoSignal"], ""],
	["s6", "lookS7", ["parallelNoBlind"], ""], ["s6", "leave", ["exitArea"], ""],
]

var drive: Node
var car: Vehicle
var s: ExamSession
var skip: PackedStringArray = []
var keys := false
var print_quiet := false
var sheet: Score                 # result of the last run
var ended := false
var stuck := ""
var rear := -1.2                 # rear axle position along the car
var wb := 2.4
var r_min := 3.4
var C: Dictionary
var rest: Array = []             # what is left of the turn after the stop at the U-turn exit

func arg(n: String, d := "") -> String: return Game.arg(n, d)

func _ready() -> void:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cars.json"))
	var ids: Array = all.keys().filter(func(k): return all[k] is Dictionary) if arg("--cars", "picanto") == "all" else Array(arg("--cars", "picanto").split(","))
	skip = arg("--skip").split(",", false)
	keys = arg("--keys") == "1"
	if not keys: Settings.o.steer_mode = "direct"
	if arg("--preset") != "":
		Settings.preset = arg("--preset")
		Settings.g = Settings.PRESETS[Settings.preset].duplicate()
	if arg("--fps") == "1":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	var bad := 0
	for id in ids:
		Settings.selected_car = id
		if arg("--check") != "1":
			await _exam(id, arg("--scenario", "final"))
			continue
		for m in MISTAKES:
			skip = str(m[1]).split(",", false)
			await _exam(id, m[0])
			var got: Array = sheet.marks.map(func(x): return x.key)
			var want: Array = m[2].duplicate()
			got.sort(); want.sort()
			var ok: bool = got == want and ended and (sheet.failed == "" if m[3] == "" else sheet.failed.contains(m[3]))
			if not ok:
				bad += 1
				print("      got %s %s" % [got, sheet.failed if ended else "never finished: " + stuck])
			print("%s %s %-9s expected %s %s" % ["  ok " if ok else "WRONG", m[0], m[1] if m[1] != "" else "(clean)", m[2], m[3]])
	if arg("--check") == "1": print("CHECK wrong=%d" % bad)
	get_tree().quit()

func _exam(id: String, scn: String) -> void:
	Game.scenario_id = scn
	Game.autotest = false
	drive = load("res://scenes/drive.tscn").instantiate()
	add_child(drive)
	if arg("--cam") != "": drive.cam.set_mode(int(arg("--cam")))
	Game.autotest = true                  # no result screen, no saved score, free mouse
	car = drive.car
	s = drive.session
	C = CircuitWorld.C
	rear = car.wheels[2].rest_pos.z
	wb = car.spec.wheelbase_real
	rest = []
	r_min = wb / tan(deg_to_rad(car.spec.steerMax)) * 1.12
	var log := []
	print_quiet = arg("--check") == "1"
	s.toast.connect(func(t: String, k: String) -> void: if k != "info" or arg("--v") == "1": log.append("   %5.1fs %s [%s] %s" % [s.time, s.stage_tag, k, t]))
	s.say.connect(func(t: String, _h: String, st: String) -> void: if arg("--v") == "1": log.append("   %5.1fs %s > %s" % [s.time, st, t]))
	var t0 := Time.get_ticks_msec()
	match scn:
		"final": await _all()
		"s1": await _s1()
		"s2": await _s2()
		"s3": await _s3()
		"s4": await _s4()
		"s5": await _s5()
		"s6": await _s6()
	if scn == "s4" and not rest.is_empty(): await follow([axle()] + rest + [Vector2(rest[-1].x, C.zigzag.start_z + 3.0)], 2.2, 1.2, false)
	for i in 1200:                        # roll on until the last step is done
		if s.ended: break
		steer_to(0.0); pedals(2.5)
		await tick()
	if not print_quiet: print("EXAM %-11s %-5s %s score=%d/20 sim=%.0fs real=%.0fs marks=%s%s" % [id, scn, "PASS" if s.ended and s.score.passed() else "FAIL", s.score.value(), s.time, (Time.get_ticks_msec() - t0) / 1000.0,
		str(s.score.marks.map(func(m): return m.key)), "" if s.ended and s.score.failed == "" else "  << " + (s.score.failed if s.ended else "stuck at: " + str(s.step.get("say", "")))])
	if not print_quiet:
		for l in log: print(l)
	if arg("--fps") == "1": _print_fps(id)
	sheet = s.score
	ended = s.ended
	stuck = str(s.step.get("say", ""))
	_release()
	get_tree().paused = false
	drive.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

func _all() -> void:
	for f in [_s1, _s2, _s3, _s4, _s5, _s6]:
		await f.call()
		if s.ended: return

# ---------------------------------------------------------------- inputs
func tick() -> void: await get_tree().physics_frame

func tap(a: String) -> void:
	Input.action_press(a)
	await tick(); await tick()
	Input.action_release(a)
	await tick(); await tick()

## Tap unless the candidate "forgets" it.
func maybe(what: String, a: String) -> void:
	if not skip.has(what): await tap(a)

func hold(a: String, v: float) -> void:
	if v > 0.001: Input.action_press(a, v)
	else: Input.action_release(a)

func _release() -> void:
	for a in ["throttle", "brake", "steer_left", "steer_right"]: Input.action_release(a)

func wait(sec: float) -> void:
	for i in int(sec * 120.0): await tick()

func until(f: Callable, limit := 20.0) -> bool:
	for i in int(limit * 120.0):
		if s.ended: return false
		if f.call(): return true
		await tick()
	return false

func saying(part: String, limit := 8.0) -> bool:
	return await until(func() -> bool: return str(s.step.get("say", "")).containsn(part), limit)

func shot(n: String) -> void:
	if arg("--shots") != "1": return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(ProjectSettings.globalize_path("res://tools/shots/exam_%s_%s.jpg" % [car.car_id, n]), 0.88)

# ---------------------------------------------------------------- driving
func axle() -> Vector2:
	var p := car.global_transform * Vector3(0, 0, rear)
	return Vector2(p.x, p.z)

func steer_to(angle: float) -> void:          # road-wheel angle wanted, + = left
	var lim: float = deg_to_rad(car.spec.steerMax) * Settings.o.steer_lock
	var want := clampf(angle / lim, -1.0, 1.0)
	if not keys:
		hold("steer_left", maxf(want, 0.0)); hold("steer_right", maxf(-want, 0.0))
		return
	var d := want - car.steer_in              # a player tapping A / D
	hold("steer_left", 1.0 if d > 0.04 else 0.0); hold("steer_right", 1.0 if d < -0.04 else 0.0)

func pedals(v: float) -> void:                # wanted speed (m/s, always positive)
	var e := v - absf(car.speed)
	if v <= 0.0:
		hold("throttle", 0.0); hold("brake", 0.7)
	else:
		hold("throttle", clampf(e * 0.35, 0.0, 0.4) if e > 0.1 else 0.0)
		hold("brake", clampf(-e * 0.45, 0.0, 0.8) if e < -0.1 else 0.0)

## Follow a line of points with the rear axle, forwards or in reverse, and stop at its end.
func follow(path: Array, v := 2.6, look := 1.5, stop_end := true) -> void:
	var pts: Array = []
	for i in path.size() - 1:
		var n := maxi(1, int(path[i].distance_to(path[i + 1]) / 0.1))
		for k in n: pts.append(path[i].lerp(path[i + 1], float(k) / n))
	pts.append(path[-1])
	var i := 0
	var t := 0.0
	while not s.ended and t < 60.0:
		t += 1.0 / 120.0
		var p := axle()
		if arg("--trace") == "1" and int(t * 120.0) % 60 == 0:
			print("      t=%.1f axle=(%.2f, %.2f) line=(%.2f, %.2f) h=%.1f v=%.2f wheel=%.2f gear=%s" % [s.time, p.x, p.y, pts[i].x, pts[i].y, rad_to_deg(car.heading()), car.speed, car.steer_in, car.gear_mode])
		for k in range(i + 1, mini(i + 12, pts.size())):
			if p.distance_to(pts[k]) <= p.distance_to(pts[i]): i = k
		var left: float = (pts.size() - 1 - i) * 0.1
		var tgt: Vector2 = pts[mini(pts.size() - 1, i + int(look / 0.1))]
		if left < look:                       # aim beyond the end, along the last bit
			var dir: Vector2 = (pts[-1] - pts[maxi(0, pts.size() - 4)]).normalized()
			tgt = pts[-1] + dir * (look - left)
		var h := car.heading()
		var to := tgt - p
		var lat := to.dot(Vector2(cos(h), -sin(h)))
		steer_to(atan(2.0 * lat / maxf(to.length_squared(), 0.05) * wb))
		var end_d: float = (pts[-1] - p).dot((pts[-1] - pts[maxi(0, pts.size() - 4)]).normalized())
		if end_d < 0.05 and left < 0.4: break
		pedals(minf(v, sqrt(2.0 * 0.9 * maxf(end_d, 0.0)) + 0.12) if stop_end else v)
		await tick()
	if stop_end: await halt()

func halt() -> void:
	hold("throttle", 0.0); hold("brake", 1.0)
	await until(func() -> bool: return absf(car.speed) < 0.02, 5.0)
	await wait(0.1)

static func line(a: Vector2, b: Vector2) -> Array: return [a, b]

## Arc from point p with heading h (0 = +z), turning by `ang` (+ = left) at radius r, travelling forwards (dir 1) or back (-1).
static func arc(p: Vector2, h: float, r: float, ang: float, dir := 1.0) -> Array:
	var out := []
	var side := signf(ang) * dir
	var c := p + Vector2(cos(h), -sin(h)) * r * side
	for i in 25:
		var a := h + ang * i / 24.0
		out.append(c - Vector2(cos(a), -sin(a)) * r * side)
	return out

func wheels_clear(m := 0.35) -> bool:         # far enough from every line, where the car will be in a moment
	var lead: float = car.speed * 0.45
	var f := car.global_transform.basis.z * (lead + 0.12 * signf(car.speed))
	for p in car.wheel_points():
		for b in s.world.boundaries:
			if Geo.seg_dist(Vector2(p.x + f.x, p.z + f.z), b[0], b[1]) < m: return false
	return true

## Smallest distance to a cone or (for the wheels) to a line when the rear axle follows this path.
func clearance(path: Array, dir: float) -> float:
	var best := 9.0
	var L: float = car.spec.L * 0.5
	var W: float = car.spec.W * 0.5
	for i in range(0, path.size() - 1):
		if path[i].distance_to(path[i + 1]) < 0.02: continue
		var n := maxi(1, int(path[i].distance_to(path[i + 1]) / 0.25))
		var f: Vector2 = (path[i + 1] - path[i]).normalized() * dir
		var lf := Vector2(f.y, -f.x)
		for k in n:
			var mid: Vector2 = path[i].lerp(path[i + 1], float(k) / n) - f * rear
			for c in s.world.cones:
				var home: Vector3 = c.get_meta("home")
				var d := Vector2(home.x, home.z) - mid
				best = minf(best, Vector2(maxf(absf(d.dot(lf)) - W, 0.0), maxf(absf(d.dot(f)) - L, 0.0)).length() - 0.2)
			for w in car.wheels:
				var q: Vector2 = mid + lf * w.rest_pos.x + f * w.rest_pos.z
				for b in s.world.boundaries:
					best = minf(best, Geo.seg_dist(q, b[0], b[1]) - 0.17)
	return best

# ---------------------------------------------------------------- the stages
func _s1() -> void:
	await halt()
	if skip.has("orderS1"): await tap("gear_p"); await tap("handbrake")
	else: await tap("handbrake"); await tap("gear_p")
	await tap("ignition")
	for i in 3:
		var q: Quiz = null
		for k in 400:
			for n in drive.get_children():
				if n is Quiz and not n.is_queued_for_deletion() and not n._locked and n._i == i and n._buttons.size() > 0: q = n
			if q: break
			await get_tree().process_frame
		if q == null: break
		var it: Dictionary = q.items[q._i]
		var right: int = q._opts.find(it.a)
		q._answer((right + 1) % q._opts.size() if skip.has("quiz") else right)
	if not await saying("Get ready"): return
	await shot("S1")
	await wait(0.3)
	var order := [0, 1, 2, 3, 4, 5]
	if skip.has("prep"): order = [2, 1, 3, 4, 5]
	for k in order:
		drive.hud._cockpit_buttons[k].pressed.emit()
		await wait(0.2)
	if not await saying("Start:"): return
	hold("brake", 0.0 if skip.has("brakeS1") else 1.0)
	await wait(0.4)
	await tap("ignition")
	await tap("gear_d")
	await tap("handbrake")
	await maybe("sigS1", "ind_right")

func _s2() -> void:
	var x := 1.0
	var from := axle()
	var short := 0.4
	if skip.has("earlyS2"): short = 1.6
	if skip.has("overS2"): short = -0.25
	if skip.has("runS2"): short = -2.5
	var z_stop: float = C.stop1.z + short + car.spec.L / 2.0 - rear      # rear axle when the bumper is 40 cm short
	if skip.has("revS2"):
		await halt()
		await tap("handbrake"); hold("brake", 0.0); hold("throttle", 1.0); await wait(1.2); hold("throttle", 0.0); await wait(0.5); await tap("handbrake")
	if skip.has("fastS2"):
		hold("brake", 0.0); hold("throttle", 1.0)
		await until(func() -> bool: return car.kmh() > 22.0, 6.0)
		hold("throttle", 0.0)
		from = axle()
	if skip.has("gearS2"):
		await until(func() -> bool: return car.speed > 1.0, 5.0)
		await tap("gear_p")
	await follow([from, Vector2(lerpf(from.x, x, 0.6), from.y - 3.0), Vector2(x, from.y - 6.0), Vector2(x, z_stop)], 4.2)
	await shot("S2")
	if skip.has("waitS2"):
		hold("brake", 0.0); hold("throttle", 0.5)
		await wait(1.5)
	if not await saying("Proceed"): return
	var r := 10.5 - x
	await follow([axle(), Vector2(x, -45.0)] + arc(Vector2(x, -45.0), PI, r, -PI / 2) + [Vector2(14.5, -54.5)], 4.2, 2.2, false)

func bay_path() -> Array:                     # where the rear axle goes when reversing into the angled bay
	var A: Dictionary = C.angled
	var d := Vector2(A.dir[0], A.dir[1]).normalized()
	var mid: Vector2 = (Vector2(A.open[0][0], A.open[0][1]) + Vector2(A.open[1][0], A.open[1][1])) * 0.5 + d * A.depth * 0.5
	var end: Vector2 = mid - d * rear                  # the car points out of the bay (-d)
	var zl := -54.3
	var x: float = end.x + (end.y - zl)              # where the bay's axis meets the driving line
	var t := r_min * tan(PI / 8.0)
	var st := Vector2(x + t, zl)
	return [st + Vector2(0.4, 0)] + arc(st, PI / 2, r_min, PI / 4, -1.0) + [end]

func _s3() -> void:
	var back := bay_path()
	if skip.has("signal"): pass
	var p := axle()
	await follow([p, Vector2(minf(p.x + 4.0, back[0].x - 5.0), back[0].y), back[0] + Vector2(0.15, 0)], 3.2)
	await maybe("hazS3", "hazards")
	await tap("gear_r")
	if skip.has("slowS3"): await wait(31.0)
	hold("brake", 0.0)
	await follow(back, 1.5, 1.1)
	await shot("S3")
	if not await saying("Secure the car", 2.0): return
	await tap("handbrake"); await tap("gear_p")
	if car.hazards: await tap("hazards")
	if not await saying("Leave the spot"): return
	await tap("gear_d"); await maybe("sigS3", "ind_left"); await maybe("lookS3", "mirrors"); await maybe("lookS3", "look_left")
	await tap("handbrake")
	hold("brake", 0.0)
	var out := back.duplicate(); out.reverse()
	var stop_x: float = C.stop2.x - 0.4 - car.spec.L / 2.0 + rear
	if out[-1].x < stop_x - 0.3: out.append(Vector2(stop_x, out[-1].y))
	else: out[-1].x = stop_x
	await follow(out, 2.4, 1.3)
	if not await saying("Right signal", 6.0): return
	if car.indicator != "R": await tap("ind_right")
	await tap("mirrors"); await tap("look_right")

func _s4() -> void:
	hold("brake", 0.0)
	var U: Dictionary = C.uturn
	var lane := -53.6
	var p := axle()
	follow([p, Vector2(minf(p.x + 6.0, 46.0), lane), Vector2(U.x0 + 1.2, lane)], 3.0, 1.6)
	if not await saying("U-turn", 15.0): return
	if car.indicator != "": await tap("ind_right")
	await maybe("hazS4", "hazards")
	await until(func() -> bool: return axle().x > U.x0 + 0.9 and absf(car.speed) < 0.05, 12.0)
	var fwd := true
	if skip.has("slowS4"): await wait(31.0)
	for leg in 7:
		if s.ended: return
		await halt()
		await tap("gear_d" if fwd else "gear_r")
		var lock := 1.2 if fwd else -1.2
		if skip.has("arcS4"): lock = 1.2
		steer_to(lock)
		await until(func() -> bool: return absf(car.steer_in - clampf(lock, -1.0, 1.0)) < 0.05, 2.0)
		var done := false
		var t := 0.0
		while t < 12.0 and not s.ended:
			t += 1.0 / 120.0
			steer_to(lock); pedals(1.6)
			if sin(car.heading()) < -0.97: done = true; break
			if absf(car.speed) > 0.2 and not wheels_clear(): break
			await tick()
		if done and fwd: break
		if skip.has("arcS4") and leg == 1: skip.remove_at(skip.find("arcS4"))
		fwd = not fwd
	await halt()
	await shot("S4")
	if car.gear_mode != "D": await tap("gear_d")
	if not await saying("Stop before the exit", 3.0): return
	var q := axle()
	var h := car.heading()
	var ang := TAU - fposmod(h, TAU)                     # left turn until it points south again
	var zs: float = C.uturn_exit.z - 0.6 - car.spec.L / 2.0 + rear
	var path: Array = []
	var best := -9.0
	for k in [1.0, 1.15, 1.3, 1.5, 1.8]:
		for go in [0.0, 0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 5.0, 6.0, 8.0]:
			var st: Vector2 = q + Vector2(sin(h), cos(h)) * go
			var way: Array = [q] + arc(st, h, r_min * k, ang)
			way.append(Vector2(way[-1].x, C.uturn_exit.z + 3.0))
			var c := clearance(way, 1.0)
			if c > best: best = c; path = way
	if arg("--v") == "1": print("   S4 plan: %.2f m clear" % best)
	rest = path.filter(func(v: Vector2) -> bool: return v.y > zs).slice(0, -1)
	if rest.is_empty(): path[-1].y = zs
	else: path = path.filter(func(v: Vector2) -> bool: return v.y <= zs)
	await follow(path, 2.4, 1.3)
	if car.hazards: await tap("hazards")
	await tap("ind_left")
	if not await saying("Check your blind spots"): return
	await tap("mirrors"); await tap("look_left")
	hold("brake", 0.0)

func weave(amp: float, lead: float) -> Array:
	var z: Array = C.zigzag.cones
	var gap: float = z[1][1] - z[0][1]
	var path: Array = [axle()] + rest
	var zz: float = maxf(path[-1].y + 1.5, z[0][1] - gap * 0.75)
	while zz < z[2][1] + gap * 0.3:
		var a: float = PI * (zz + lead - z[0][1]) / gap
		path.append(Vector2(z[0][0] + amp * cos(maxf(a, 0.0)), zz))
		zz += 0.25
	path.append(Vector2(path[-1].x - 0.6, C.zigzag.end_z + 1.0))
	return path

func _s5() -> void:
	var best := -9.0
	var path: Array = []
	for amp in [0.5, 0.6, 0.7, 0.8, 0.9, 1.0]:
		for lead in [0.0, 0.5, 1.0, 1.5]:
			var p := weave(car.spec.W * 0.5 + amp - 0.2, lead)
			var c := clearance(p, 1.0)
			if c > best: best = c; path = p
	if arg("--v") == "1": print("   S5 plan: %.2f m clear" % best)
	if skip.has("weaveS5"): path = [axle(), Vector2(46.6, C.zigzag.start_z + 2.0), Vector2(46.6, C.zigzag.end_z + 2.0)]
	if skip.has("coneS5"): path = [axle(), Vector2(48.5, C.zigzag.start_z), Vector2(48.5, C.zigzag.end_z)]
	if skip.has("stopS5"):
		await follow(path.slice(0, int(path.size() * 0.45)), 2.6, 1.2)
		path = path.slice(int(path.size() * 0.45) - 1)
	await follow(path, 1.9 if keys else 2.6, 1.7 if keys else 1.2, false)
	await shot("S5")

func s_curve(a: Vector2, side: float, r: float, dir: float) -> Array:      # two equal arcs that move the car sideways
	var th := acos(clampf(1.0 - absf(side) / (2.0 * r), -1.0, 1.0)) * signf(side) * dir
	var a1 := arc(a, 0.0, r, th, dir)
	return a1 + arc(a1[-1], th, r, -th, dir)

func _s6() -> void:
	var P: Dictionary = C.parallel
	var w: float = car.spec.W
	var z_stop: float = C.finish_line.z - 0.4 - car.spec.L / 2.0 + rear
	await maybe("sigS6", "ind_right")
	var plan: Array = []
	var best := -9.0
	var xs := 0.0
	for gx in [0.8, 0.95, 1.1, 1.3]:
		for k in [1.0, 1.12, 1.25, 1.45]:
			for mx in [0.3, 0.45, 0.6]:
				for mz in [0.4, 0.7, 1.0, 1.4]:
					var x0: float = 45.0 + gx + w * 0.5
					var x1: float = P.x1 - w * 0.5 - mx
					var z1: float = P.z0 + mz + car.spec.L / 2.0 + rear
					var r: float = r_min * k
					var run: float = 2.0 * r * sin(acos(clampf(1.0 - (x0 - x1) / (2.0 * r), -1.0, 1.0)))
					if z1 + run > z_stop: continue
					var path: Array = [Vector2(x0, z_stop)] + s_curve(Vector2(x0, z1 + run), x1 - x0, r, -1.0)
					var c := clearance(path, -1.0)
					if c > best: best = c; plan = path; xs = x0
	if arg("--v") == "1": print("   S6 plan: %.2f m clear" % best)
	var p := axle()
	await follow([p, Vector2(lerpf(p.x, xs, 0.7), p.y + 4.0), Vector2(xs, p.y + 7.0), Vector2(xs, z_stop)], 2.6, 1.6)
	if not await saying("Signal off", 5.0): return
	if car.indicator != "": await tap("ind_right" if car.indicator == "R" else "ind_left")
	await maybe("hazS6", "hazards")
	await tap("gear_r")
	if skip.has("slowS6"): await wait(31.0)
	hold("brake", 0.0)
	await follow(plan, 1.2, 0.9)
	await shot("S6")
	if not await saying("Hazards off, handbrake", 2.0): return
	if car.hazards: await tap("hazards")
	await tap("handbrake"); await tap("gear_p")
	await maybe("offS6", "ignition")
	if skip.has("offS6"): await wait(26.0)
	if not await saying("Exit:"): return
	hold("brake", 1.0)
	await wait(0.3)
	if not car.engine_on: await tap("ignition")
	await tap("hazards"); await tap("gear_r"); await tap("handbrake")
	steer_to(-1.2)
	hold("brake", 0.0)
	await until(func() -> bool: return car.speed < -0.25, 4.0)
	await halt()
	await tap("hazards"); await maybe("sigS7", "ind_left"); await tap("gear_d"); await maybe("lookS7", "mirrors"); await maybe("lookS7", "look_left")
	hold("brake", 0.0)
	var q := axle()
	var way: Array = []
	best = -9.0
	for x in [47.4, 47.8, 48.2, 48.6, 49.0]:
		for k in [1.0, 1.15, 1.3, 1.6]:
			var path := s_curve(q, x - q.x, r_min * k, 1.0) + [Vector2(x, C.exit_z + 4.0)]
			var c := clearance(path, 1.0)
			if c > best: best = c; way = path
	if arg("--v") == "1": print("   S7 plan: %.2f m clear" % best)
	if skip.has("leave"):
		await follow(way.slice(0, -1), 1.6, 1.0)
		await wait(42.0)
		hold("brake", 0.0)
		way = [axle(), way[-1]]
	await follow(way, 1.5 if keys else 2.0, maxf(1.3 if keys else 1.0, wb * 0.5), false)

var _frames: PackedFloat32Array = []
func _process(dt: float) -> void:
	if arg("--fps") == "1" and s and is_instance_valid(s) and s.time > 3.0: _frames.append(dt * 1000.0)

func _print_fps(id: String) -> void:
	if _frames.is_empty(): return
	var sum := 0.0
	for f in _frames: sum += f
	var sorted := _frames.duplicate()
	sorted.sort()
	var n := sorted.size()
	print("FPS  %-10s %s %s: average %.0f, slowest 5%% below %.0f, slowest 1%% below %.0f, worst frame %.0f ms, over 33 ms: %d of %d, VRAM %d MB" % [id, Settings.preset, DisplayServer.window_get_size(),
		1000.0 * n / sum, 1000.0 / sorted[int(n * 0.95)], 1000.0 / sorted[int(n * 0.99)], sorted[n - 1], n - sorted.bsearch(33.4), n, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	_frames.clear()
