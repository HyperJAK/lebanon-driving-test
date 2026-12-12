class_name Scenarios
## Every playable mode. Circuit modes use fixed spawns; town modes find real map features at load
## (traffic-light junctions, the steepest STOP approach, zebras, the trunk road...), so they work on any map area.
## Fields: id, group, title, desc, map ("circuit"|"town"|""), night, rules, spawn (circuit) or place (town Callable),
##         state (car state), steps: Callable(s) -> Array, setup: Callable(s), quiz: "theory"|"showme"|"signs"

const READY := {"engine_on": true, "gear_mode": "D", "handbrake": false, "belt": true}

static func list() -> Array:
	return [
		{"id": "final", "group": "Final exam", "title": "Official practical exam", "map": "circuit", "rules": ["circuit"],
			"desc": "The full Lebanese circuit: Show Me / Tell Me, crossing, angled parking, U-turn, zigzag, parallel parking. Score /20, pass at 10.",
			"spawn": [0.0, 6.0, 180.0], "state": {"engine_on": true, "gear_mode": "D", "handbrake": false, "belt": true},
			"steps": func(_s) -> Array: return Stages.full_exam()},
		_stage("s1", "1 · Start & vehicle prep", "Secure the car, Show Me / Tell Me, cockpit drill, correct start sequence.", [0.0, 6.0, 180.0], func(_s) -> Array: return Stages.stage1()),
		_stage("s2", "2 · Pedestrian crossing stop", "Stop 20-60 cm before the stop line. Bumper over it −7, tyres over it = eliminated.", [0.0, -2.0, 180.0], func(_s) -> Array: return Stages.stage2()),
		_stage("s3", "3 · Angled reverse parking", "Hazards on, reverse into the angled bay in 30 s, leave with signal and blind-spot check.", [13.0, -55.5, 90.0], func(_s) -> Array: return Stages.stage3()),
		_stage("s4", "4 · U-turn (three-point)", "Turn around in the box in 30 s, alternating the steering direction.", [40.0, -55.5, 90.0], func(_s) -> Array: return [Stages.stage3()[-1]] + Stages.stage4()),
		_stage("s5", "5 · Zigzag", "Weave through three cones in under 20 s without stopping.", [48.5, -50.0, 0.0], func(_s) -> Array: return Stages.stage5()),
		_stage("s6", "6 · Parallel parking & exit", "Signal, stop at the line, hazards, reverse into the space in 30 s, secure, exit safely.", func() -> Array: return [48.5, CircuitWorld.C.parallel.z0 - 6.4, 0.0], func(_s) -> Array: return Stages.stage6() + Stages.stage7()),
		{"id": "free", "group": "Real roads · Dekwaneh", "title": "Free drive", "map": "town", "rules": ["road"],
			"desc": "Explore real Dekwaneh streets with traffic. Road rules are scored; press Esc to stop.",
			"place": func(s) -> Dictionary: return _place_main(s), "steps": func(_s) -> Array: return [Stages.step("", "Free drive: obey the lights, STOP signs and speed limits.", func(_s2) -> bool: return false)]},
		{"id": "lights", "group": "Real roads · Dekwaneh", "title": "Traffic lights & turns", "map": "town", "rules": ["road"],
			"desc": "Follow the route through real junctions with traffic lights. Signal every turn, stay on the right.",
			"place": func(s) -> Dictionary: return _place_before(s, "light", 110.0), "steps": func(s) -> Array: return [_pop("The traffic light turns amber")] + _route_steps(s, 750.0, ["left", "right", "straight"])},
		{"id": "hill", "group": "Real roads · Dekwaneh", "title": "STOP sign hill start", "map": "town", "rules": ["road"],
			"desc": "The steepest real STOP approach in the area: full stop, give way, pull away without rolling back.",
			"place": func(s) -> Dictionary: return _place_hill(s), "steps": func(s) -> Array: return _hill_steps(s)},
		{"id": "school", "group": "Real roads · Dekwaneh", "title": "Zebra crossing & 30 zone", "map": "town", "rules": ["road"],
			"desc": "30 km/h zone with people crossing at a zebra. Give way to pedestrians.",
			"place": func(s) -> Dictionary: return _place_before(s, "zebra", 120.0, func(ln) -> bool: return ln.ref.light.is_empty()), "setup": func(s) -> void: _school_setup(s),
			"steps": func(s) -> Array: return [_pop_sign("school")] + _route_steps(s, 450.0, ["straight"])},
		{"id": "ambulance", "group": "Real roads · Dekwaneh", "title": "Ambulance behind you", "map": "town", "rules": ["road"], "keep_clear": true,
			"desc": "An ambulance comes up behind you with lights flashing. Move right and let it pass.",
			"place": func(s) -> Dictionary: return _place_long(s), "steps": func(s) -> Array: return _ambulance_steps(s)},
		{"id": "night", "group": "Real roads · Dekwaneh", "title": "Night drive", "map": "town", "night": true, "rules": ["road", "night"],
			"desc": "Headlights on, dip to low beam for oncoming traffic, follow the route.",
			"place": func(s) -> Dictionary: return _place_main(s), "state_extra": {"lights": 0},
			"steps": func(s) -> Array: return [_pop("When must you dip")] + _route_steps(s, 800.0, ["right", "left"])},
		{"id": "merge", "group": "Real roads · Dekwaneh", "title": "Highway merge & 2-second rule", "map": "town", "rules": ["road", "following"],
			"desc": "Join the real Dekwaneh highway from the slip road: signal, check your blind spot, match the speed, keep 2 s.",
			"place": func(s) -> Dictionary: return _place_merge(s), "steps": func(s) -> Array: return _merge_steps(s)},
		{"id": "burst", "group": "Real roads · Dekwaneh", "title": "Tyre burst at speed", "map": "town", "rules": ["road"],
			"desc": "A tyre bursts on the highway. Hold the wheel, no harsh braking, hazards, stop at the right edge.",
			"place": func(s) -> Dictionary: return _place_class(s, "trunk", 0), "state_extra": {"start_speed": 19.0}, "steps": func(s) -> Array: return _burst_steps(s)},
		{"id": "theory", "group": "Timed tests", "title": "Theory exam (30 Q / 15 min)", "quiz": "theory", "desc": "Rules and road signs. Pass with 24/30, like the real theory test."},
		{"id": "showme", "group": "Timed tests", "title": "Show Me / Tell Me drill", "quiz": "showme", "desc": "Ten vehicle-check questions, 20 seconds each."},
		{"id": "signs", "group": "Timed tests", "title": "Sign sprint (60 s)", "quiz": "signs", "desc": "Name as many signs as you can in 60 seconds. Wrong answers cost 3 s."},
	]

static func by_id(id: String) -> Dictionary:
	for s in list():
		if s.id == id: return s
	return list()[0]

## spawn = [x, z, heading], or a Callable returning that when it depends on the size of the circuit
static func _stage(id: String, title: String, desc: String, spawn: Variant, steps: Callable) -> Dictionary:
	return {"id": id, "group": "Exam stages", "title": title, "desc": desc, "map": "circuit", "rules": ["circuit"], "spawn": spawn, "state": READY, "steps": steps}

# ---------------------------------------------------------------- placing scenarios on the real map
## Every place* returns {road, d, dir} for the spawn on the right-hand lane.
static func _place_main(s) -> Dictionary:
	var tr: TrafficSystem = s.traffic
	var best = {}
	var bd = 1e9
	for i in tr.roads.size():
		var r: Dictionary = tr.roads[i]
		if r.cls in ["secondary", "tertiary"] and r.len > 150.0:
			var mid = tr.point_at(i, r.len / 2.0)
			var dist = Vector2(mid.x, mid.z).length()
			if dist < bd:
				bd = dist
				best = {"road": i, "d": r.len * 0.3, "dir": 1}
	return best

static func _place_before(s, kind: String, back: float, want := Callable()) -> Dictionary:
	var tr: TrafficSystem = s.traffic
	var fallback = {}
	for ln in tr.lines:
		if ln.kind != kind or (want.is_valid() and not want.call(ln)): continue
		var d: float = clampf(ln.d - ln.dir * back, 5.0, tr.roads[ln.road].len - 5.0)
		var run_up: float = (ln.d - d) * ln.dir
		if run_up < 40.0: continue
		var clear = true                 # no other stop line between the spawn and the target
		for o in tr.lines:
			if o != ln and o.road == ln.road and o.dir == ln.dir and (o.d - d) * ln.dir > -5.0 and (o.d - d) * ln.dir < run_up - 1.0:
				clear = false
		var cand = {"road": ln.road, "d": d, "dir": ln.dir, "line": ln}
		if clear and run_up > 60.0: return cand
		if fallback.is_empty() or (clear and run_up > (fallback.line.d - fallback.d) * fallback.dir): fallback = cand
	return fallback if not fallback.is_empty() else _place_main(s)

static func _place_hill(s) -> Dictionary:
	var tr: TrafficSystem = s.traffic
	var best = {}
	var steep = -1.0
	for ln in tr.lines:
		if ln.kind != "stop": continue
		var back: float = ln.d - ln.dir * 30.0
		if back < 2.0 or back > tr.roads[ln.road].len - 2.0: continue
		var rise: float = ln.y - tr.point_at(ln.road, back).y
		if rise / 30.0 > 0.18: continue      # steeper than any real street: data artefact (e.g. an overpass)
		if rise > steep:
			steep = rise
			best = {"road": ln.road, "d": clampf(ln.d - ln.dir * 70.0, 4.0, tr.roads[ln.road].len - 4.0), "dir": ln.dir, "line": ln, "grade": rise / 30.0}
	return best if not best.is_empty() else _place_main(s)

static func _place_long(s) -> Dictionary:
	var tr: TrafficSystem = s.traffic
	var best = {}
	var bl = 0.0
	for i in tr.roads.size():
		var r: Dictionary = tr.roads[i]
		if not r.oneway and r.cls in ["secondary", "tertiary", "unclassified", "residential"] and r.len > bl:
			bl = r.len
			best = {"road": i, "d": 15.0, "dir": 1}
	return best

static func _place_class(s, cls: String, which: int) -> Dictionary:
	var tr: TrafficSystem = s.traffic
	var found = []
	for i in tr.roads.size():
		if tr.roads[i].cls == cls and tr.roads[i].len > 60.0: found.append(i)
	if found.is_empty(): return _place_main(s)
	found.sort_custom(func(a, b): return tr.roads[a].len > tr.roads[b].len)
	var ri: int = found[mini(which, found.size() - 1)]
	return {"road": ri, "d": 8.0, "dir": 1}

## The side to signal and look to: "L" where the slip road joins from the right of the highway, "R" from the left.
static func _merge_side(s) -> String:
	var tr: TrafficSystem = s.traffic
	var n := tr._next_junction(s.place.road, s.place.d, 1)
	if n.ji < 0: return "L"
	var on: Dictionary = tr._turn_options(n.ji, s.place.road, 1).get("straight", {})
	if on.is_empty(): return "L"
	var ahead: Vector3 = tr.dir_at(on.road, on.d + on.dir * 8.0) * on.dir
	var back: Vector3 = tr.point_at(s.place.road, maxf(0.0, n.d - 25.0)) - tr.junctions[n.ji].pos
	return "R" if ahead.cross(back).y > 0.0 else "L"

static func _place_merge(s) -> Dictionary:
	var tr: TrafficSystem = s.traffic
	var best = {}
	var score = 0.0
	for i in tr.roads.size():
		var r: Dictionary = tr.roads[i]
		if r.cls != "trunk_link" or r.len < 60.0: continue
		var n := tr._next_junction(i, r.len - 8.0, 1)
		if n.ji < 0 or r.len - n.d > 2.0: continue
		var on: Dictionary = tr._turn_options(n.ji, i, 1).get("straight", {})
		if on.is_empty() or tr.roads[on.road].cls != "trunk": continue
		var pts := minf(r.len, 220.0) + minf(tr.roads[on.road].len - on.d, 300.0) * 0.5      # run-up + highway after it
		if pts > score:
			score = pts
			best = {"road": i, "d": maxf(6.0, r.len - 220.0), "dir": 1}
	return best if not best.is_empty() else _place_class(s, "trunk_link", 0)

# ---------------------------------------------------------------- step builders
static func _pop(prefix: String) -> Dictionary:
	return _pop_q(Questions.by_prefix(prefix))

static func _pop_sign(t: String) -> Dictionary:
	return _pop_q(Questions.sign_question(t))

static func _pop_q(q: Dictionary) -> Dictionary:
	var enter = func(s) -> void:
		s.mem.pq = false
		var done = func(r: Array) -> void:
			if not r[0].ok: s.score.add("quizWrong", q.q.substr(0, 20))
			s.mem.pq = true
		s.ask([q], {"per_question": 12.0, "title": "Instructor question"}, done)
	var chk = func(s) -> bool:
		return s.mem.get("pq", false)
	return Stages.step("", "Instructor question!", chk, "", enter)

## Turn-by-turn steps along real streets. Whoever misses a turn gets a new route from where they are.
static func _route_steps(s, length: float, turns: Array) -> Array:
	var p: Dictionary = s.place
	var out := _way(s, p.road, p.d, p.dir, length, turns)
	out.append(Stages.step("", "Route complete. Pull over safely and stop.", func(s2) -> bool: return absf(s2.car.speed) < 0.1))
	return out

static func _way(s, road: int, d: float, dir: int, length: float, turns: Array) -> Array:
	var tr: TrafficSystem = s.traffic
	var out = []
	var left := length
	var ti := 0
	var keep := "Drive on the right and follow the arrow."
	var wps: Array = tr.route(road, d, dir, length, turns)
	for i in wps.size():
		var w: Dictionary = wps[i]
		if w.kind != "junction":
			left -= 40.0
			out.append(_leg(w.pos, w.say if w.say != "" else keep, left, turns.slice(ti), Vector3.INF, 12.0))
			continue
		if w.to.turn != "straight": ti += 1
		# through the junction: first to its middle, then on to the road you leave by
		var away: float = w.to.d + w.to.dir * (tr.junctions[w.ji].r + 7.0)
		var exit: Vector3 = tr.lane_xform(w.to.road, clampf(away, 0.0, tr.roads[w.to.road].len), w.to.dir).origin
		out.append(_leg(w.pos, w.say if w.to.turn != "straight" else keep, left, turns.slice(ti), exit, tr.junctions[w.ji].r + 3.0))
		keep = "Continue on the right-hand lane."
	return out

## One leg: reach `pos` (within r metres), then `exit` if there is one.
static func _leg(pos: Vector3, say: String, left: float, turns: Array, exit: Vector3, r: float) -> Dictionary:
	var m := {"best": 1e9, "through": false}
	var chk = func(s) -> bool:
		var tgt: Vector3 = exit if m.through else pos
		var gap := Vector2(s.car.global_position.x - tgt.x, s.car.global_position.z - tgt.z).length()
		if gap < (7.0 if m.through else r):
			if m.through or exit == Vector3.INF: return true
			m.through = true
			m.best = 1e9
			s.step.target = exit
			return false
		m.best = minf(m.best, gap)
		if gap > m.best + 35.0: _reroute(s, maxf(left, 120.0), turns)
		return false
	return Stages.step("", say, chk, "", Callable(), {"target": pos, "leg": true})

static func _reroute(s, length: float, turns: Array) -> void:
	var tr: TrafficSystem = s.traffic
	var n: Dictionary = tr.nearest_road(s.car.global_position)
	if n.is_empty(): return
	var dir := 1 if n.dir.dot(s.car.global_transform.basis.z) > 0.0 else -1
	if tr.roads[n.road].oneway: dir = 1
	var way := _way(s, n.road, tr.dist_along(n.road, s.car.global_position), dir, length, turns)
	if way.is_empty(): return
	var rest: Array = s.steps.slice(s.si + 1).filter(func(x): return not x.has("leg"))
	s.steps = s.steps.slice(0, s.si + 1) + way + rest
	s.feedback("New route")
	s._next()

static func _hill_steps(s) -> Array:
	var ln: Dictionary = s.place.get("line", {})
	if ln.is_empty(): return _route_steps(s, 400.0, [])
	var line_pos = Vector3(ln.x, ln.y, ln.z)
	var near = func(s2) -> bool:
		return Geo.line_rel(s2.car.front_bumper(), ln).x > -4.0 and absf(s2.car.speed) < 0.05
	var hold_in = func(s2) -> void:
		s2.mem.hx = s2.car.global_position
	var pull = func(s2) -> bool:
		var back: float = (s2.car.global_position - s2.mem.hx).dot(s2.car.global_transform.basis.z)
		if back < -0.5: s2.score.add("rollback")
		return Geo.line_rel(s2.car.front_bumper(), ln).x > 3.0
	var grade = "%d%%" % roundi(s.place.get("grade", 0.0) * 100.0)
	return [
		Stages.step("", "Climb to the STOP sign (%s slope)." % grade, func(s2) -> bool: return s2.car.global_position.distance_to(line_pos) < 25.0, "", Callable(), {"target": line_pos}),
		Stages.step("", "Stop completely at the STOP line. Hold the car with the handbrake.", near, "Space = handbrake"),
		Stages.step("", "Give way, signal, then pull away without rolling back.", pull, "Release the handbrake while pressing W", hold_in),
	] + _route_steps_from_line(s, ln, 250.0)

static func _route_steps_from_line(s, ln: Dictionary, length: float) -> Array:
	return _way(s, ln.road, ln.d - ln.dir * 3.0, ln.dir, length, ["right"])

static func _school_setup(s) -> void:
	var ln: Dictionary = s.place.get("line", {})
	if ln.is_empty(): return
	s.mem.zone = {"pos": Vector3(ln.x, ln.y, ln.z), "r": 90.0, "limit": 30.0}
	ln.ref.eager = true

static func _ambulance_steps(s) -> Array:
	var tr: TrafficSystem = s.traffic
	var p: Dictionary = s.place
	var spawn_amb = func(s2) -> void:
		var d: float = maxf(2.0, s2.car_d() - 55.0)
		var amb: TrafficSystem.AICar = tr.spawn_car(p.road, d, p.dir, "taxi", {"ignore_lights": true, "cruise": 15.0, "lane_offset": 1.0})
		amb.car.set_paint(Color(0.95, 0.95, 0.95))
		s2.mem.amb = amb
		s2.mem.block = 0.0
		Siren.attach(amb.car)
	var passed = func(s2) -> bool:
		var amb: Vehicle = s2.mem.amb.car
		var rel = s2.car.global_transform.affine_inverse() * amb.global_position
		if rel.z < 0.0 and rel.z > -15.0 and amb.speed < 2.0: s2.mem.block += s2.dt
		if s2.mem.block > 6.0: s2.score.add("blockEmergency")
		return rel.z > 8.0 or rel.length() > 130.0              # past you, or gone another way
	var drive = func(s2) -> bool:
		return s2.car_d() > p.d + 70.0
	return [
		Stages.step("", "Drive on the right at normal speed.", drive),
		Stages.step("", "Siren behind you! Move to the right edge and slow down or stop.", passed, "Steer right towards the kerb", spawn_amb),
	] + _route_steps(s, 400.0, ["straight"]).slice(-4)

static func _merge_steps(s) -> Array:
	var tr: TrafficSystem = s.traffic
	var side := _merge_side(s)
	var on_trunk = func(s2) -> bool:
		var n: Dictionary = tr.nearest_road(s2.car.global_position)
		if n.is_empty() or tr.roads[n.road].cls != "trunk" or n.dist > tr.roads[n.road].w / 2.0: return false
		var c: Vehicle = s2.car
		if not (c.indicator == side or c.did("ind" + side, 4.0)) or not c.did("blind" + side, 6.0) or not c.did("mirrors", 8.0): s2.score.add("noMergeCheck")
		if c.kmh() < 40.0: s2.score.add("slowMerge")            # the slip road itself is limited to 50
		return true
	var word := "left" if side == "L" else "right"
	return [
		Stages.step("", "Follow the slip road and build up to 50. Signal %s, check the mirror and your %s blind spot, then merge." % [word, word], on_trunk, "Q · M · Z" if side == "L" else "E · M · X"),
		Stages.step("", "Keep at least a 2-second gap to the car ahead (shown on screen).", func(s2) -> bool: return s2.time > s2.mem.get("t_m", s2.time) + 40.0, "", func(s2) -> void: s2.mem.t_m = s2.time),
	]

static func _burst_steps(s) -> Array:
	var burst_in = func(s2) -> void:
		s2.car.pull = -0.06
		s2.car.extra_drag = 0.8
		s2.mem.tb = s2.time
		s2.shake(1.2)
	var burst = func(s2) -> bool:
		var c: Vehicle = s2.car
		c.pull = -0.06 + sin(s2.time * 9.0) * 0.015
		if s2.time - s2.mem.tb < 3.0 and c.brake > 0.8 and c.kmh() > 45.0: s2.score.add("harshBrake")
		if c.kmh() < 0.5:
			var beside: Vector3 = c.global_position - c.global_transform.basis.x * (c.spec.W * 0.5 + 1.0)
			if s2.world.on_road(beside, -1, 0.0): s2.score.add("noHazardEmergency", "lane", "stopped in a live lane")
			if not c.hazards: s2.score.add("noHazardEmergency")
			c.pull = 0.0
			return true
		return false
	return [
		Stages.step("", "Cruise in the right lane.", func(s2) -> bool: return s2.time > 8.0),
		Stages.step("", "BANG! Tyre burst. Hold it straight, ease off, hazards on, stop at the right edge.", burst, "Don't slam the brakes · H hazards", burst_in),
		Stages.step("", "Secure the car: handbrake and P. Then call for help.", func(s2) -> bool: return s2.car.handbrake and s2.car.gear_mode == "P"),
	]
