class_name Rules
## Continuous checks run every physics frame by ExamSession. Scenarios list the sets they want:
## "circuit" (exam yard), "road" (Lebanese road rules on the town map), "night", "following".

static func run(name: String, s) -> void:
	match name:
		"circuit": circuit(s)
		"road": road(s)
		"night": night(s)
		"following": following(s)

# ---------------------------------------------------------------- exam circuit
static func circuit(s) -> void:
	var car: Vehicle = s.car
	var m: Dictionary = s.mem
	var tag: String = s.stage_tag
	var w = []
	for p in car.wheel_points(): w.append(Vector2(p.x, p.z))
	if m.has("prev_w"):
		for i in 4:
			for b in s.world.boundaries:
				if Geo.seg_cross(m.prev_w[i], w[i], b[0], b[1]):
					s.fail("Tyres crossed a boundary line")
					return
				if Geo.seg_dist(w[i], b[0], b[1]) < 0.17:
					s.score.add("touchLine", tag)
	m.prev_w = w
	# tyres over a pedestrian stop line = eliminated, until the examiner says proceed
	for key in s.world.stop_lines:
		if s.passed.has(key): continue
		var line: Dictionary = s.world.stop_lines[key]
		var fw = [car.wheel_points()[0], car.wheel_points()[1]]
		var mk = "sl_" + key
		var rel = [Geo.line_rel(fw[0], line), Geo.line_rel(fw[1], line)]
		if m.has(mk):
			for i in 2:
				if m[mk][i].x < 0 and rel[i].x >= 0 and absf(rel[i].y) < line.hw:
					s.fail("Tyres crossed the stop line")
					return
		m[mk] = rel
	# cones: touching = -6, knocking over = eliminated
	for cone in s.world.cones:
		var d = Geo.dist_to_car(car, cone.global_position)
		var tipped: bool = cone.global_transform.basis.y.dot(Vector3.UP) < 0.8 or cone.global_position.distance_to(cone.get_meta("home")) > 0.35
		if tipped:
			s.fail("Knocked over a cone")
			return
		if d < 0.17 + 0.12:
			s.score.add("touchCone", str(s.world.cones.find(cone)))
	if car.kmh() > 20.0:
		s.score.add("speedTamper", tag)
	m.strain = (m.get("strain", 0.0) + s.dt) if car.strain else 0.0
	if m.strain > 0.6:
		s.score.add("wheelspin", tag)

# ---------------------------------------------------------------- road rules (town)
static func road(s) -> void:
	var car: Vehicle = s.car
	var m: Dictionary = s.mem
	var t: float = s.time
	var tr = s.traffic
	if not car.belt and car.kmh() > 5.0:
		s.score.add("noBelt")
	var lim: float = s.traffic.speed_limit_at(car.global_position) if s.traffic else s.world.speed_limit_at(car.global_position)
	var zone: Dictionary = s.mem.get("zone", {})          # scenario zones, e.g. 30 km/h around a school
	if not zone.is_empty() and car.global_position.distance_to(zone.pos) < zone.r: lim = zone.limit
	if lim > 0:
		m.over = (m.get("over", 0.0) + s.dt) if car.kmh() > lim + 5.0 else 0.0
		if m.over > 2.0:
			s.score.add("speeding", "z%d:%d" % [lim, int(t / 30.0)], "%d in a %d zone" % [roundi(car.kmh()), lim])
		if car.kmh() > lim + 20.0:
			s.score.add("speedingBad", "z%d" % lim)
	if tr == null: return
	var fb = car.front_bumper()
	# traffic lights, stop signs, zebras: detect the bumper crossing the line
	for i in tr.lines.size():
		var ln: Dictionary = tr.lines[i]
		if Geo.aligned(car, ln.h) < 0.5:
			continue
		var r = Geo.line_rel(fb, ln)
		var key = "L%d" % i
		if absf(r.y) > ln.hw:
			m.erase(key)
			continue
		if ln.kind == "stop" and r.x > -7.0 and r.x < 0.5:
			m["min" + key] = minf(m.get("min" + key, 99.0), absf(car.speed))
		if m.has(key) and m[key] < 0.0 and r.x >= 0.0:
			match ln.kind:
				"light":
					if ln.ref.state == "R": s.fail("Ran a red traffic light")
				"stop":
					if m.get("min" + key, 99.0) > 0.3: s.score.add("stopSign", "%s:%d" % [key, int(t / 20.0)])
					m.erase("min" + key)
				"zebra":
					if ln.ref.busy(): s.score.add("noYieldPed", "%s:%d" % [key, int(t / 15.0)])
		m[key] = r.x
	# driving on the left side of a two-way road
	var side: float = tr.lane_side(car)
	m.wrong = (m.get("wrong", 0.0) + s.dt) if side > 0.6 and absf(car.speed) > 1.0 else 0.0
	if m.wrong > 1.0:
		s.score.add("wrongSide", str(int(t / 15.0)))
	# indicator when turning at junctions
	var j: int = tr.junction_at(car.global_position)
	if j >= 0 and not m.has("J"):
		m.J = {"id": j, "h": car.heading(), "ind": car.indicator if car.indicator != "" else ("L" if car.did("indL", 3.0) else ("R" if car.did("indR", 3.0) else ""))}
	elif j < 0 and m.has("J"):
		var dh = wrapf(car.heading() - m.J.h, -PI, PI)
		if absf(dh) > 0.8 and m.J.ind != ("L" if dh > 0 else "R"):
			s.score.add("noSignalTurn", "J%d:%d" % [m.J.id, int(t)])
		m.erase("J")
	# give way: entering a STOP / give-way junction while a car with priority is close
	var yz: int = tr.yield_zone_at(car.global_position)
	if yz >= 0 and not m.has("Y%d" % yz) and car.speed > 0.5:
		m["Y%d" % yz] = true
		for v in tr.cars:
			var other: Vehicle = v.car
			if other.speed < 2.0: continue
			var d = car.global_position - other.global_position
			if d.length() < 30.0 and d.normalized().dot(other.global_transform.basis.z) > 0.5:
				s.score.add("noYield", "Y%d:%d" % [yz, int(t / 10.0)])
				break
	elif yz < 0:
		for k in m.keys():
			if str(k).begins_with("Y"): m.erase(k)
	if car.did("horn", 0.02) and not s.scn.get("allow_horn", false):
		s.score.add("horn", str(int(t / 10.0)))

static func night(s) -> void:
	var car: Vehicle = s.car
	if car.kmh() > 5.0 and car.lights == 0:
		s.score.add("noLights", str(int(s.time / 20.0)))
	if car.lights == 2 and s.traffic:
		for v in s.traffic.cars:
			var o: Vehicle = v.car
			var rel = car.global_transform.affine_inverse() * o.global_position
			if rel.z > 0 and rel.z < 150 and absf(rel.x) < 15 and Geo.aligned(car, o.heading() + PI) > 0.7:
				s.score.add("dazzle", str(int(s.time / 10.0)))
				break

static func following(s) -> void:
	var car: Vehicle = s.car
	var gap = INF
	if s.traffic:
		for v in s.traffic.cars:
			var o: Vehicle = v.car
			if Geo.aligned(car, o.heading()) < 0.8: continue
			var rel = car.global_transform.affine_inverse() * o.global_position
			if rel.z > 0 and absf(rel.x) < 1.6:
				gap = minf(gap, rel.z - (car.spec.L + o.spec.L) / 2.0)
	s.hud_gap = gap / car.speed if car.speed > 3.0 and gap < 150.0 else -1.0
	s.mem.tail = (s.mem.get("tail", 0.0) + s.dt) if car.speed > 8.0 and gap / car.speed < 2.0 else 0.0
	if s.mem.tail > 3.0:
		s.score.add("tailgating", str(int(s.time / 20.0)))
