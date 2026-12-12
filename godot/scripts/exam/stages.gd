class_name Stages
## Exam stages as step lists (follows the YallaDrive "Practical Exam Circuit and Procedure").
## A step: {stage, say, hint, enter: Callable(s), check: Callable(s) -> bool (true = done), pass: stop line now allowed}
## `s` is the ExamSession (s.car, s.score, s.mem, s.time, s.dt, s.fail(), s.feedback(), s.timer(), s.ask(), s.cockpit()).

static var C: Dictionary:                              # the circuit's positions (sized for the car)
	get: return CircuitWorld.C

static func stopped(s) -> bool:
	return absf(s.car.speed) < 0.05

static func first_after(car: Vehicle, a: String, t0: float) -> float:
	for e in car.action_log:
		if e.a == a and e.t >= t0:
			return e.t
	return -1.0

## Last time the driver did `a` (-1 = not since t0).
static func last_of(car: Vehicle, a: String, t0 := 0.0) -> float:
	for i in range(car.action_log.size() - 1, -1, -1):
		if car.action_log[i].a == a:
			return car.action_log[i].t if car.action_log[i].t >= t0 else -1.0
	return -1.0

static func front(s, line: Dictionary) -> float:
	return Geo.line_rel(s.car.front_bumper(), line).x

static func checked(car: Vehicle, side: String, within := 4.0) -> bool:
	return car.did("blindL" if side == "L" else "blindR", within) and car.did("mirrors", within + 2.0)

static func step(stage: String, say: String, check: Callable, hint := "", enter := Callable(), extra := {}) -> Dictionary:
	var d = {"stage": stage, "say": say, "hint": hint, "check": check, "enter": enter}
	d.merge(extra, true)
	return d

static func wait(stage: String, say := "Wait for the examiner…", sec := 1.5) -> Dictionary:
	var chk = func(s) -> bool:
		if s.car.global_position.distance_to(s.mem.wp) > 0.5:
			s.fail("Moved before the examiner's signal (non-compliance)")
			return false
		if stopped(s):
			s.mem.w = s.mem.get("w", 0.0) + s.dt
		return s.mem.get("w", 0.0) > sec
	var enter = func(s) -> void:
		s.mem.w = 0.0
		s.mem.wp = s.car.global_position
	return step(stage, say, chk, "Keep the car still: hold S or use the handbrake", enter)

static func move_off(stage: String, side: String, signal_key: String, blind_key: String) -> Dictionary:
	var chk = func(s) -> bool:
		if s.car.gear_mode != "D" or s.car.speed < 0.3:
			return false
		if signal_key != "" and s.car.indicator != side:
			s.score.add(signal_key, stage)
		if blind_key != "" and not checked(s.car, side):
			s.score.add(blind_key, stage)
		return true
	var hint = "%s indicator, M mirrors, %s shoulder check" % ["Q" if side == "L" else "E", "Z" if side == "L" else "X"]
	return step(stage, "Signal %s, check mirrors and blind spot, then move off" % ("left" if side == "L" else "right"), chk, hint)

static func stop_at(stage: String, say: String, line: Dictionary, tag: String, marks := true, hint := "Stop 20-60 cm before the line: bumper over the line −7, tyres over it = fail, more than 1 m short −3") -> Dictionary:
	var chk = func(s) -> bool:
		var d = front(s, line)
		if d > 0.05 and marks:
			s.score.add("bumperOverStop", tag)
		if stopped(s) and d > -6.0 and d < 0.5 and (s.car.brake > 0.2 or s.car.handbrake):
			if d < -1.0 and marks:
				s.score.add("stopTooEarly", tag)
			s.feedback("Stopped %d cm before the line" % maxi(0, roundi(-d * 100)))
			return true
		return false
	return step(stage, say, chk, hint)

static func reach(stage: String, say: String, test: Callable, extra := {}) -> Dictionary:
	return step(stage, say, test, "", Callable(), extra)

# ---------------------------------------------------------------- stage 1: start & preparation
static func stage1() -> Array:
	var secure = func(s) -> bool:
		var c: Vehicle = s.car
		if not (c.handbrake and c.gear_mode == "P" and not c.engine_on):
			return false
		var a = first_after(c, "handbrakeOn", s.mem.t0)
		var b = first_after(c, "gearP", s.mem.t0)
		var e = first_after(c, "engineOff", s.mem.t0)
		if not (a <= b and b <= e):
			s.score.add("unsafeStop")
		return true
	var secure_in = func(s) -> void:
		s.mem.t0 = s.car.t
	var quiz_in = func(s) -> void:
		s.mem.qd = false
		var done = func(r: Array) -> void:
			var wrong = 0
			for x in r:
				if not x.ok:
					wrong += 1
			for i in range(1, wrong):
				s.score.add("showMe", "q%d" % i)
			s.mem.qd = true
		s.ask(Questions.pick(Questions.SHOW_ME, 3), {"per_question": 25.0, "title": "Show Me / Tell Me"}, done)
	var quiz_done = func(s) -> bool:
		return s.mem.get("qd", false)
	var prep = func(s) -> bool:
		var c: Vehicle = s.car
		var ts = []
		for a in ["seat", "mirrorsAdj", "wheelAdj", "belt", "dash"]:
			var t = first_after(c, a, s.mem.t1)
			if t < 0:
				return false
			ts.append(t)
		for i in range(1, ts.size()):
			if ts[i] < ts[i - 1]:
				s.score.add("prepOrder")
				break
		var ins = first_after(c, "inspect", s.mem.t1)
		if ins < 0 or ins > ts[0]:
			s.score.add("noInspect")
		s.cockpit(false)
		return true
	var prep_in = func(s) -> void:
		s.mem.t1 = s.car.t
		s.car.belt = false                     # you got out to inspect the car
		s.cockpit(true)
	var start = func(s) -> bool:
		var c: Vehicle = s.car
		if not (c.engine_on and c.gear_mode == "D" and not c.handbrake):
			return false
		var on = -1.0
		var with_brake = false
		for e in c.action_log:
			if e.a.begins_with("engineOn") and e.t >= s.mem.t2:
				on = e.t
				with_brake = e.a == "engineOnBrake"
				break
		var d = first_after(c, "gearD", s.mem.t2)
		var hb = first_after(c, "handbrakeOff", s.mem.t2)
		if on < 0 or not with_brake or not (on <= d and d <= hb):
			s.score.add("startOrder")
		return true
	var start_in = func(s) -> void:
		s.mem.t2 = s.car.t
	return [
		step("S1", "Welcome to the exam. Secure the car: handbrake, then P, then engine off.", secure, "In this order: Space = handbrake, 1 = P, I = engine off (wrong order −5)", secure_in),
		step("S1", "Examiner: three Show Me / Tell Me questions (one mistake allowed).", quiz_done, "", quiz_in),
		step("S1", "Get ready: inspect the car, then seat → mirrors → steering wheel → seatbelt → dashboard.", prep, "Tab: walk around (body & tyres) first, then seat → mirrors → steering wheel → seatbelt → dashboard (wrong order −4, no inspection −1)", prep_in),
		step("S1", "Start: hold the brake and start the engine, shift to D, release the handbrake.", start, "Hold S (brake) and press I, then 4 = D, then Space to release the handbrake (wrong order −4)", start_in),
		move_off("S1", "R", "", ""),
		_signal_note("S1", "R", "Merge with the right signal on, keeping to the right of the lane"),
	]

# ---------------------------------------------------------------- stage 2: pedestrian crossing
static func stage2() -> Array:
	var past = func(s) -> bool:
		return s.car.global_position.x > 14.0
	return [
		stop_at("S2", "Drive to the pedestrian crossing and stop 20-60 cm before the stop line.", C.stop1, "p1"),
		wait("S2"),
		reach("S2", "Proceed. Follow the lane around to the angled parking.", past, {"pass": "stop1"}),
	]

# ---------------------------------------------------------------- stage 3: angled reverse parking
static func bay_poly() -> Array:
	var A: Dictionary = C.angled
	var o0: Array = A.open[0]
	var o1: Array = A.open[1]
	return [o0, [o0[0] + A.dir[0] * A.depth, o0[1] + A.dir[1] * A.depth], [o1[0] + A.dir[0] * A.depth, o1[1] + A.dir[1] * A.depth], o1]

static func stage3() -> Array:
	var park = func(s) -> bool:
		var c: Vehicle = s.car
		if c.gear_mode == "R" and not s.mem.has("tR"):
			s.mem.tR = s.time
			if not c.hazards:
				s.score.add("angledNoHazard")
		if s.mem.has("tR"):
			s.timer(30.0 - (s.time - s.mem.tR))
			if s.time - s.mem.tR > 30.0:
				s.score.add("angledTime")
		if Geo.car_in(c, bay_poly()) and stopped(s):
			s.timer(-1)
			return true
		return false
	var secure = func(s) -> bool:
		return s.car.handbrake and s.car.gear_mode == "P" and not s.car.hazards
	var ready = func(s) -> bool:
		return s.car.gear_mode == "D" and not s.car.handbrake
	var to_uturn = func(s) -> bool:
		return s.car.global_position.x > C.uturn.x0 - 4.0
	return [
		step("S3", "Angled parking: pass the bay, hazards on, reverse into it (30 s).", park, "H hazards on (−4 without) → 2 = R → reverse slowly until the rear wheels line up with the right cone → full right lock → straighten when parallel to the lines → stop just behind the front-left cone"),
		step("S3", "Secure the car: handbrake, P, hazards off.", secure, "Space = handbrake · 1 = P · H = hazards off"),
		wait("S3"),
		step("S3", "Leave the spot: D, release the handbrake, left signal, check mirrors and blind spots.", ready, "4 = D · Space · Q left signal (−5 without) · M mirrors + Z shoulder check (−4 without)"),
		move_off("S3", "L", "angledNoSignal", "angledNoBlind"),
		stop_at("S3", "Continue and stop before the second pedestrian crossing.", C.stop2, "p2"),
		wait("S3"),
		reach("S3", "Right signal, check blind spots, continue to the U-turn area.", to_uturn, {"pass": "stop2", "hint": "E right signal · X shoulder check"}),
	]

# ---------------------------------------------------------------- stage 4: U-turn
static func stage4() -> Array:
	var turn = func(s) -> bool:
		var c: Vehicle = s.car
		var m: Dictionary = s.mem
		if s.time - m.tU > 2.5 and not c.hazards:
			s.score.add("uturnNoHazard")
		s.timer(30.0 - (s.time - m.tU))
		if s.time - m.tU > 30.0:
			s.score.add("uturnTime")
		# each move (forward or back) counts by the side it was mostly steered to, once it is a real move
		if absf(c.speed) > 0.1:
			var dir = signf(c.speed)
			if m.leg.dir != dir:
				if absf(m.leg.len) > 1.0: m.last = signf(m.leg.turn)
				m.leg = {"dir": dir, "len": 0.0, "turn": 0.0}
			m.leg.len += absf(c.speed) * s.dt
			m.leg.turn += c.steer * absf(c.speed) * s.dt
			if m.leg.len > 1.5 and absf(m.leg.turn) / m.leg.len > 0.12 and signf(m.leg.turn) == m.last:
				s.score.add("uturnSameArc")
		if sin(c.heading()) < -0.85 and stopped(s):
			s.timer(-1)
			return true
		return false
	var turn_in = func(s) -> void:
		s.mem.tU = s.time
		s.mem.leg = {"dir": 0.0, "len": 0.0, "turn": 0.0}
		s.mem.last = 0.0
	var at_exit = func(s) -> bool:
		var r: Vector2 = Geo.line_rel(s.car.front_bumper(), C.uturn_exit)
		return stopped(s) and not s.car.hazards and s.car.indicator == "L" and r.x > -8.0 and r.x < 0.3 and absf(r.y) < 4.5
	var gone = func(s) -> bool:
		return s.car.global_position.z > C.uturn_exit.z + 1.0
	return [
		step("S4", "U-turn: hazards on as you enter, three-point turn, 30 seconds.", turn, "Right signal off, H hazards on (−4 without) → forward with full left lock → reverse with full right lock → forward. Never go forward and back on the same lock (−3). 30 s (−5)", turn_in),
		step("S4", "Stop before the exit cones, hazards off, left signal.", at_exit, "Far left of the exit, stop before the left cone · H off · Q on"),
		wait("S4"),
		step("S4", "Check your blind spots and go to the zigzag.", gone, "M mirrors · Z shoulder check, then go"),
	]

# ---------------------------------------------------------------- stage 5: zigzag
static func stage5() -> Array:
	var weave = func(s) -> bool:
		var c: Vehicle = s.car
		var Z: Dictionary = C.zigzag
		var fz = c.front_bumper().z
		var m: Dictionary = s.mem
		if fz > Z.start_z and not m.has("tZ"):
			m.tZ = s.time
		if not m.has("tZ"):
			return false
		s.timer(20.0 - (s.time - m.tZ))
		if stopped(s) and fz < Z.end_z:
			s.score.add("zigzag")
		if s.time - m.tZ > 20.0:
			s.score.add("zigzag")
		for i in Z.cones.size():
			if not m.side.has(i) and c.global_position.z > Z.cones[i][1]:
				m.side[i] = signf(c.global_position.x - Z.cones[i][0])
		if fz > Z.end_z:
			s.timer(-1)
			var a: float = m.side.get(0, 0.0)
			var b: float = m.side.get(1, 0.0)
			var d: float = m.side.get(2, 0.0)
			if not ((a > 0 and b < 0 and d > 0) or (a < 0 and b > 0 and d < 0)):
				s.score.add("zigzag", "weave")
			return true
		return false
	var weave_in = func(s) -> void:
		s.mem.side = {}
	return [step("S5", "Zigzag: weave through the three cones without stopping (20 s).", weave, "Left of the 1st, right of the 2nd, left of the 3rd", weave_in)]

# ---------------------------------------------------------------- stage 6 + 7: parallel parking, exit
static func par_poly() -> Array:
	var P: Dictionary = C.parallel
	return [[P.x0, P.z0], [P.x1, P.z0], [P.x1, P.z1], [P.x0, P.z1]]

static func stage6() -> Array:
	var park = func(s) -> bool:
		var c: Vehicle = s.car
		var m: Dictionary = s.mem
		if c.gear_mode == "R" and not m.has("tP"):
			m.tP = s.time
			var ind = last_of(c, "indR", m.t6)
			var haz = last_of(c, "hazOn", m.t6)
			if not (ind >= 0 and haz > ind and c.hazards):
				s.score.add("parallelSignalOrder")
		if m.has("tP"):
			s.timer(30.0 - (s.time - m.tP))
			if s.time - m.tP > 30.0:
				s.score.add("parallelTime")
		if Geo.car_in(c, par_poly()) and stopped(s):
			s.timer(-1)
			return true
		return false
	var secure = func(s) -> bool:
		var c: Vehicle = s.car
		if not c.hazards and c.handbrake and c.gear_mode == "P" and not c.engine_on:
			return true
		s.mem.w6 = s.mem.get("w6", 0.0) + s.dt
		if s.mem.w6 > 25.0:
			s.score.add("parallelNotSecured")
			return true
		return false
	var line_up = stop_at("S6", "Parallel parking: right signal, stop 20-60 cm before the finish line.", C.finish_line, "fin", false, "E right signal on, drive alongside the space and stop 20-60 cm before the finish line")
	line_up.enter = func(s) -> void:
		s.mem.t6 = s.car.t - 6.0               # a signal given just before also counts
	return [
		line_up,
		step("S6", "Signal off, hazards on, then reverse into the space (30 s).", park, "Signal off, then H hazards on (signal → hazards order, −4) → 2 = R → reverse until the rear right wheel lines up with the right cone → full right lock → when the last cone shows in the left mirror, full left lock → straighten, creep forward a little. 30 s (−3)"),
		step("S6", "Hazards off, handbrake, P, engine off.", secure, "H off · Space handbrake · 1 = P · I engine off (−2 if not)"),
		wait("S6"),
	]

static func stage7() -> Array:
	var backing = func(s) -> bool:
		return s.car.engine_on and s.car.speed < -0.2
	var in_d = func(s) -> bool:
		return s.car.gear_mode == "D"
	var out = func(s) -> bool:
		if s.time - s.mem.tLeave > 40.0:       # dawdling in the exam area
			s.score.add("exitArea")
		return s.car.global_position.z > C.exit_z
	var leave_in = func(s) -> void:
		s.mem.tLeave = s.time
	return [
		step("S7", "Exit: start the engine, R, release the handbrake, hazards on, reverse a little with full right lock.", backing, "I start · 2 = R · Space release · H hazards · full right lock and reverse a little, watching the cones", Callable(), {"pass": "finish"}),
		step("S7", "Hazards off, left signal, D, check mirrors and blind spots, leave the circuit.", in_d, "H off · Q left signal (−5 without) · 4 = D · M mirrors + Z shoulder check (−4 without)"),
		move_off("S7", "L", "parallelNoSignal", "parallelNoBlind"),
		step("S7", "Drive out past the FINISH marking.", out, "Within 40 seconds (−4)", leave_in),
	]

## No points on the website for this one: the examiner just reminds you (shown as feedback).
static func _signal_note(stage: String, side: String, text: String) -> Dictionary:
	var chk = func(s) -> bool:
		if s.car.indicator != side and not s.car.did("ind" + side, 3.0):
			s.feedback("Examiner: " + text)
		return true
	return step(stage, "", chk)

static func full_exam() -> Array:
	return stage1() + stage2() + stage3() + stage4() + stage5() + stage6() + stage7()
