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
		if d < 0.2:                            # the edge of its base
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
	var near: Array = tr.lines_near(fb)
	if not is_same(near, m.get("near")):          # moved on: forget the lines left behind
		for ln in m.get("near", []):
			if not near.has(ln): m.erase("L%d" % ln.i)
		m.near = near
	for ln in near:
		if Geo.aligned(car, ln.h) < 0.5:
			continue
		var r = Geo.line_rel(fb, ln)
		var key = "L%d" % ln.i
		if absf(r.y) > ln.hw:
			m.erase(key)
			continue
		if ln.kind == "stop" and r.x > -7.0 and r.x < 0.5:
			m["min" + key] = minf(m.get("min" + key, 99.0), absf(car.speed))
		if m.has(key) and m[key] < 0.0 and r.x >= 0.0 and tr.is_on(ln.road, car.global_position - car.global_transform.basis.z * car.spec.L * 0.3):      # not the line of a road beside yours
			match ln.kind:
				"light":
					if ln.ref.state == "R": s.fail("Ran a red traffic light")
				"stop":
					if m.get("min" + key, 99.0) > 0.3: s.score.add("stopSign", "%s:%d" % [key, int(t / 20.0)])
					m.erase("min" + key)
					if _cut_off(car, tr): s.score.add("noYield", "%s:%d" % [key, int(t / 10.0)])
				"zebra":
					if ln.ref.busy(): s.score.add("noYieldPed", "%s:%d" % [key, int(t / 15.0)])
		m[key] = r.x
	# driving on the left side of a two-way road
	var side: float = tr.lane_side(car)
	m.wrong = (m.get("wrong", 0.0) + s.dt) if side > 0.6 and absf(car.speed) > 1.0 else 0.0
	if m.wrong > 1.0:
		s.score.add("wrongSide", str(int(t / 15.0)))
	# indicator when turning at junctions. A turn is leaving by a road that points another way than the one you came
	# on: following a road through its own bend needs no signal. It counts if it was on at any time before or during.
	var j: int = tr.junction_at(car.global_position)
	if m.has("J"):
		m.J.ind[car.indicator] = true
		var c: Vector3 = tr.junctions[m.J.id].pos
		var out: bool = j < 0 and Vector2(c.x - car.global_position.x, c.z - car.global_position.z).length() > tr.junctions[m.J.id].r + 3.0
		if out or (j >= 0 and j != m.J.id):
			var a: Array = m.J.from
			var b := _road_under(car, tr)
			var dh := 0.0
			if not a.is_empty() and not b.is_empty() and _on_junction(tr, m.J.id, a[0]) and _on_junction(tr, m.J.id, b[0]):
				dh = tr.turn_angle(m.J.id, a[0], a[1], b[0], b[1])
			if absf(dh) > 0.8 and not m.J.ind.has("L" if dh > 0 else "R"):
				s.score.add("noSignalTurn", "J%d:%d" % [m.J.id, int(t)])
			m.on_road = b
			m.erase("J")
	elif j < 0: m.on_road = _road_under(car, tr)
	if j >= 0 and not m.has("J"):
		m.J = {"id": j, "from": m.get("on_road", []), "ind": {car.indicator: true}}
		if car.did("indL", 3.0): m.J.ind["L"] = true
		if car.did("indR", 3.0): m.J.ind["R"] = true
	if car.did("horn", 0.02) and not s.scn.get("allow_horn", false):
		s.score.add("horn", str(int(t / 10.0)))

## [road, direction of travel along it] under the car, or [] off the road.
static func _road_under(car: Vehicle, tr) -> Array:
	var n: Dictionary = tr.nearest_road(car.global_position)
	if n.is_empty(): return []
	return [n.road, 1 if n.dir.dot(car.global_transform.basis.z) > 0.0 else -1]

static func _on_junction(tr, ji: int, ri: int) -> bool:
	return tr.junctions[ji].legs.any(func(l): return l[0] == ri)

## Pulling out from a STOP line in front of a car on the main road: one that would be here within 3 seconds.
## Cars following you, or standing at their own line, don't count.
static func _cut_off(car: Vehicle, tr) -> bool:
	for v in tr.cars:
		var o: Vehicle = v.car
		if o.speed < 2.0 or Geo.aligned(car, o.heading()) > 0.7: continue
		var d := car.front_bumper() - o.global_position
		if absf(d.y) < 4.0 and d.length() < o.speed * 3.0 and d.normalized().dot(o.global_transform.basis.z) > 0.6: return true
	return false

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
