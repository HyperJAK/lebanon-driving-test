extends "res://tools/tests/exam_bot.gd"
## Drives every town scenario the way a careful player would, using only the player's inputs, and prints the score.
##   godot --headless --fixed-fps 60 --path . res://tools/tests/town_bot.tscn -- [--scenario lights,hill,...] [--car picanto] [--v 1]
## To measure the frame rate on the way, run it in a window: leave out --headless and --fixed-fps and add
##   --resolution 1920x1080 ... -- --fps 1 [--preset high] [--cam 1]      (--cam 0 chase, 1 driver's seat)
## A clean drive should finish each scenario without losing marks, so whatever it loses is worth a look.

const ALL := ["lights", "hill", "school", "ambulance", "night", "merge", "burst", "free"]
const ROUTE := {"lights": [750.0, ["left", "right", "straight"]], "school": [450.0, ["straight"]], "night": [800.0, ["right", "left"]],
	"ambulance": [300.0, ["straight"]], "hill": [400.0, ["right"]], "merge": [1500.0, []], "burst": [1500.0, []], "free": [900.0, ["right", "left", "right"]]}

var tr: TrafficSystem
var path: Array = []             # [{p: Vector3, road, turn: signed angle of the junction ahead (0 = none), j: in a junction}]
var at := 0
var aside := 0.0                 # metres to the right of the lane (making room)
var max_v := 99.0
var waited := 0.0
var served := {}                 # STOP lines already stopped at
var why := ""

func _ready() -> void:
	Settings.o.steer_mode = "direct"
	if arg("--preset") != "":
		Settings.preset = arg("--preset")
		Settings.g = Settings.PRESETS[Settings.preset].duplicate()
	if arg("--mirrors") != "":
		Settings.o.mirrors = arg("--mirrors")
		Settings.o.hud_mirrors = Settings.o.mirrors != "off"
	if arg("--fps") == "1":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	var list: Array = Array(arg("--scenario", ",".join(ALL)).split(","))
	var lost := 0
	for id in list:
		Settings.selected_car = arg("--car", "picanto")
		await _drive(id)
		lost += 0 if sheet.failed == "" and sheet.marks.is_empty() and stuck == "" else 1
	print("TOWN not clean: %d of %d" % [lost, list.size()])
	get_tree().quit()

func _drive(id: String) -> void:
	Game.scenario_id = id
	Game.autotest = false
	drive = load("res://scenes/drive.tscn").instantiate()
	if arg("--mark") == "1": print("M instantiated")
	add_child(drive)
	if arg("--quick") != "" or arg("--v") == "1": print("loaded %s" % id)
	if arg("--cam") != "": drive.cam.set_mode(int(arg("--cam")))
	Game.autotest = true
	car = drive.car
	s = drive.session
	tr = drive.traffic
	rear = car.wheels[2].rest_pos.z
	wb = car.spec.wheelbase_real
	at = 0; aside = 0.0; max_v = 99.0; waited = 0.0; served = {}; stuck = ""; why = ""
	var log := []
	s.toast.connect(func(t: String, k: String) -> void: if k != "info" or arg("--v") == "1": log.append("   %5.1fs [%s] %s  at %s %.0f km/h (%s)" % [s.time, k, t, car.global_position.round(), car.kmh(), why]))
	s.say.connect(func(t: String, _h: String, _st: String) -> void: if arg("--v") == "1": log.append("   %5.1fs > %s" % [s.time, t]))
	car.crashed.connect(func(b: Node) -> void: log.append("   %5.1fs hit %s at %s, off the path by %.1f m (%.2f to the right); %s" % [s.time, b.car_id if b is Vehicle else str(b.get_groups()), car.global_position.round(), _off_path(), _lateral(), _what(b)]))
	var t0 := Time.get_ticks_msec()
	_plan_path(ROUTE[id][0], ROUTE[id][1])
	await _quizzes()
	if car.lights == 0 and id == "night": await tap("lights")
	for k in 3:
		if not car.belt: await tap("belt")
	if not car.engine_on: await tap("gear_p"); hold("brake", 1.0); await tap("ignition")
	if car.gear_mode != "D": hold("brake", 1.0); await wait(0.2); await tap("gear_d")
	if car.handbrake: await tap("handbrake")
	var t := 0.0
	var stand := 0.0
	var limit := 150.0 if id == "free" else 260.0
	while not s.ended and t < limit:
		t += 1.0 / 120.0
		var say: String = str(s.step.get("say", ""))
		match id:
			"ambulance":
				aside = move_toward(aside, 1.0 if say.contains("Siren") else 0.0, 0.01)
				max_v = 2.5 if say.contains("Siren") else 11.0
			"burst":
				if say.contains("BANG"):
					if not car.hazards: await tap("hazards")
					aside = move_toward(aside, _edge_room(), 0.012)
					max_v = maxf(0.0, max_v - 1.2 / 120.0) if max_v < 90.0 else car.speed
				elif say.contains("Secure"):
					hold("throttle", 0.0); hold("brake", 1.0)
					if not car.handbrake: await tap("handbrake")
					if car.gear_mode != "P": await tap("gear_p")
				else: max_v = 99.0
			"merge":
				var side := Scenarios._merge_side(s)
				if say.contains("slip road") and s.time > 0.5 and _to_trunk() < 45.0 and _to_trunk() > 5.0 and not car.did("blind" + side, 5.0):
					if car.indicator != side: _press("ind_left" if side == "L" else "ind_right")
					elif not car.did("mirrors", 5.0): _press("mirrors")
					else: _press("look_left" if side == "L" else "look_right")
		if say.contains("Pull over") or say.contains("Stop completely"):
			if say.contains("Pull over"): max_v = 0.0
		_step()
		await tick()
		if s.ended or (arg("--quick") != "" and t > float(arg("--quick"))): break       # --quick 3: only try the switching between scenarios
		stand = stand + 1.0 / 120.0 if absf(car.speed) < 0.1 else 0.0
		if id == "free" and stand > 3.0 and why == "end of the route": break
		if stand > 70.0: stuck = "stood still for 70 s: " + why; break
		if arg("--trace") == "1" and int(t * 120.0) % 120 == 0:
			print("      t=%.0f %s v=%.0f km/h at=%d/%d off=%.1f lat=%.2f %s steer=%.2f thr=%.2f brk=%.2f up=%.2f aside=%.1f | %s%s" % [s.time, car.global_position.round(), car.kmh(), at, path.size(), _off_path(), _lateral(), why, car.steer_in, car.throttle, car.brake, car.global_transform.basis.y.y, aside, say.substr(0, 30), " amb %s v=%.1f road=%d" % [s.mem.amb.car.global_position.round(), s.mem.amb.v, s.mem.amb.road] if s.mem.has("amb") and is_instance_valid(s.mem.amb.car) else ""])
			for o in tr.cars:                    # who is around
				if _flat(o.car.global_position, car.global_position) < 30.0:
					print("           %s at %s heading %.0f, road %d dir %d d=%.1f v=%.1f target=%.1f side=%.1f %s junction %s holds %s asked %.1f waits for %s" % [o.car.car_id, o.car.global_position.round(), rad_to_deg(o.car.heading()), o.road, o.dir, o.d, o.v, o._target, o._off, "turning" if o._on_curve else "in lane", o._nj.get("ji", -1), o._held, o._asked, o.blocker.car_id if o.blocker else "-"])
	var done: bool = s.ended or (id == "free" and stuck == "")
	if not done and stuck == "": stuck = "ran out of time at: " + str(s.step.get("say", ""))
	print("TOWN %-10s %s score=%d/20 sim=%.0fs real=%.0fs marks=%s %s%s" % [id, "ok  " if done and s.score.failed == "" and s.score.marks.is_empty() else "LOOK", s.score.value(), s.time, (Time.get_ticks_msec() - t0) / 1000.0, s.score.marks.map(func(m): return m.text), s.score.failed, stuck])
	for l in log: print(l)
	if arg("--fps") == "1": _print_fps(id)
	sheet = s.score
	_release()
	if arg("--quick") != "" or arg("--v") == "1": print("leaving %-10s memory %.0f MB, video %.0f MB, %d objects, %d resources, %d orphan nodes" % [id, OS.get_static_memory_usage() / 1048576.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)])
	get_tree().paused = false
	drive.queue_free()
	await get_tree().process_frame
	if arg("--mark") == "1": print("M frame 1")
	await get_tree().process_frame
	if arg("--mark") == "1": print("M frame 2")

## Instructor questions at the start: pick the right answer.
func _quizzes() -> void:
	for i in 400:
		if str(s.step.get("say", "")) != "Instructor question!" or s.ended: return
		for n in drive.find_children("*", "Quiz", true, false) + get_tree().root.find_children("*", "Quiz", true, false):
			if n.is_queued_for_deletion() or n._locked or n._buttons.is_empty(): continue
			n._answer(n._opts.find(n.items[n._i].a))
		await get_tree().process_frame

## The part of `b` nearest to the car, and where that is on the road.
func _what(b: Node) -> String:
	var best := ""
	for z in tr.zebras:
		for p in z.peds:
			if p.body == b: return "crossing a zebra (%s) s=%.1f of %.1f held=%s busy=%s light=%s car speed %.1f m/s" % [z._centre.round(), p.s, z._side(), p.get("held"), z.busy(), z.light.get("state", "none"), car.speed]
	for p in drive.peds.people:
		if p.node == b: best = "walking along road %d d=%.0f side %.0f off %.1f wait %.1f; " % [p.road, p.d, p.side, p.off, p.wait]
	var bd := 1e9
	for c in b.find_children("*", "CollisionShape3D", true, false):
		var q: Vector3 = c.global_position
		var d := _flat(q, car.global_position)
		if d > bd: continue
		bd = d
		var n: Dictionary = tr.nearest_road(q)
		best = best.get_slice("; ", 0) + "; " + "%s %s at %s" % [c.shape.get_class(), c.shape.size if c.shape is BoxShape3D else "", q]
		if not n.is_empty(): best += ", road %d (%s) %.1f m from its middle, half width %.1f, d=%.0f of %.0f, junction %d" % [n.road, tr.roads[n.road].cls, n.dist, tr.roads[n.road].w / 2.0, tr.dist_along(n.road, q), tr.roads[n.road].len, tr.junction_at(q, true)]
	return best

# ---------------------------------------------------------------- the way to go
func _plan_path(length: float, turns: Array) -> void:
	path = []
	var p: Dictionary = s.place
	var ri: int = p.road; var d: float = p.d; var dir: int = p.dir
	for w in tr.route(ri, d, dir, length, turns):
		if w.kind != "junction": continue
		var r: float = tr.junctions[w.ji].r
		var angle: float = tr.turn_angle(w.ji, w.from.road, w.from.dir, w.to.road, w.to.dir)
		var f1: Vector3 = tr.dir_at(ri, w.from.d - dir * 4.0) * dir
		var f2: Vector3 = tr.dir_at(w.to.road, w.to.d + w.to.dir * 6.0) * w.to.dir
		_lane(ri, d, w.from.d - dir * (r + 1.0), dir, angle)
		var n_from := path.size()
		ri = w.to.road; dir = w.to.dir
		d = clampf(w.to.d + dir * (45.0 if s.scn.id == "merge" and tr.roads[ri].cls == "trunk" else r + 1.0), 0.0, tr.roads[ri].len)      # a highway is joined over a long stretch
		var a: Vector3 = tr.lane_xform(w.from.road, w.from.d - w.from.dir * (r + 1.0), w.from.dir).origin
		var b: Vector3 = tr.lane_xform(ri, d, dir).origin
		var l := a.distance_to(b) * 0.4
		var parts := maxi(12, int(l))
		for k in range(1, parts): path.append({"p": a.bezier_interpolate(a + f1 * l, b - f2 * l, b, float(k) / parts), "road": ri, "turn": angle, "j": true})
		if n_from == 0: continue
	var end: float = tr.roads[ri].len if dir > 0 else 0.0
	_lane(ri, d, clampf(d + dir * 400.0, minf(d, end), maxf(d, end)), dir, 0.0)

func _lane(ri: int, d0: float, d1: float, dir: int, turn: float) -> void:
	var x := d0
	while (d1 - x) * dir > 0.0:
		path.append({"p": tr.lane_xform(ri, x, dir).origin, "road": ri, "turn": turn, "j": false})
		x += dir * 2.0

static func _flat(a: Vector3, b: Vector3) -> float: return Vector2(a.x - b.x, a.z - b.z).length()

func _off_path() -> float: return _flat(car.global_position, path[at].p) if at < path.size() else 0.0

## Metres the car's rear axle sits to the right of the line it should follow.
func _lateral() -> float:
	var k := clampi(at, 1, path.size() - 2)
	var f: Vector3 = (path[k + 1].p - path[k - 1].p)
	f.y = 0.0
	f = f.normalized()
	return (car.global_transform * Vector3(0, 0, rear) - path[k].p).dot(Vector3(-f.z, 0, f.x))

func _edge_room() -> float:
	var n: Dictionary = tr.nearest_road(car.global_position)
	if n.is_empty(): return aside
	return tr.roads[n.road].w * 0.5 - tr.right_lane(n.road) - car.spec.W * 0.5 - 0.35

func _to_trunk() -> float:
	for i in range(at, path.size()):
		if tr.roads[path[i].road].cls == "trunk": return (i - at) * 2.0
	return 999.0

# ---------------------------------------------------------------- driving
func _step() -> void:
	var here := car.global_transform * Vector3(0, 0, rear)
	for k in range(at + 1, mini(at + 12, path.size())):
		if _flat(here, path[k].p) <= _flat(here, path[at].p): at = k
	var v := absf(car.speed)
	# steer at a point ahead
	var ahead := 3.0 + v * 0.45
	var i := at
	var run := _flat(here, path[at].p)
	while i < path.size() - 1 and run < ahead:
		run += _flat(path[i].p, path[i + 1].p)
		i += 1
	var tgt: Vector3 = path[i].p
	var f: Vector3 = (path[mini(i + 1, path.size() - 1)].p - path[maxi(i - 1, 0)].p).normalized()
	var side := aside - maxf(0.0, car.spec.W - 1.6) * 0.5      # a wide car keeps a little to the left
	tgt += Vector3(-f.z, 0, f.x) * (side + clampf(side - _lateral(), -0.8, 0.8) * 0.5)      # pull back onto the line in long bends
	var l: Vector3 = car.global_transform.affine_inverse() * tgt - Vector3(0, 0, rear)
	steer_to(atan(2.0 * l.x / maxf(l.x * l.x + l.z * l.z, 0.1) * wb))
	# how fast
	var lim: float = tr.speed_limit_at(car.global_position)
	var zone: Dictionary = s.mem.get("zone", {})
	if not zone.is_empty() and car.global_position.distance_to(zone.pos) < zone.r + 25.0: lim = minf(lim, zone.limit)
	var want := minf(lim / 3.6 - 0.6, max_v)
	why = "limit"
	var dist := 0.0
	for k in range(at, mini(at + 60, path.size() - 2)):              # bends, the end of the path
		dist += _flat(path[k].p, path[k + 1].p)
		var k2 := mini(k + 5, path.size() - 2)
		var a1: Vector3 = path[k + 1].p - path[k].p; var a2: Vector3 = path[k2 + 1].p - path[k2].p
		var bend := absf(a1.signed_angle_to(a2, Vector3.UP)) / maxf(_flat(path[k].p, path[k2].p), 1.0)
		var vb := sqrt((3.4 if s.scn.id == "merge" else 2.8) / maxf(bend, 0.001))
		var allow := sqrt(vb * vb + 2.0 * 1.6 * maxf(dist - 3.0, 0.0))
		if allow < want: want = allow; why = "bend"
	var left := 0.0
	for k in range(at, path.size() - 1): left += _flat(path[k].p, path[k + 1].p) if left < 80.0 else 0.0
	if left < 80.0: want = _brake_for(want, left - 4.0, "end of the route")
	want = _obey_lines(want, v)
	want = _mind_others(want, v)
	if want < 0.3: pedals(0.0)
	else: pedals(want)
	if want > v + 1.0 and car.global_transform.basis.z.y > 0.06: hold("throttle", clampf(0.4 + car.global_transform.basis.z.y * 3.0, 0.0, 1.0))      # uphill takes more
	_signal()

func _brake_for(want: float, room: float, reason: String) -> float:
	var v := sqrt(2.0 * 2.0 * maxf(room, 0.0)) if room > 0.15 else 0.0
	if v < want: why = reason
	return minf(want, v)

func _obey_lines(want: float, v: float) -> float:
	var fb := car.front_bumper()
	for ln in tr.lines:
		if absf(fb.x - ln.x) > 70.0 or absf(fb.z - ln.z) > 70.0 or Geo.aligned(car, ln.h) < 0.6: continue
		var rel := Geo.line_rel(fb, ln)
		if rel.x > 0.0 or rel.x < -65.0 or absf(rel.y) > ln.hw + 1.5 or not _on_my_way(ln): continue
		var room := -rel.x - 0.9
		match ln.kind:
			"light":
				var st: String = ln.ref.state
				if st == "R" or (st != "G" and room > v * v / 7.0): want = _brake_for(want, room, "light " + st)
			"stop":
				if served.get(ln.i, false):
					if not _clear(): want = 0.0; why = "giving way"
				else:
					want = _brake_for(want, room, "STOP")
					if room < 1.6 and v < 0.05:
						waited += 1.0 / 120.0
						if waited > 1.0: served[ln.i] = true; waited = 0.0
			"zebra":
				if ln.ref.busy(): want = _brake_for(want, room, "zebra")
				elif room < 30.0 and ln.ref.light.is_empty(): want = minf(want, 7.0)
	return want

func _on_my_way(ln: Dictionary) -> bool:
	for k in range(at, mini(at + 45, path.size())):
		if path[k].road == ln.road and _flat(path[k].p, Vector3(ln.x, 0, ln.z)) < ln.hw + 1.0 and absf(Geo.line_rel(path[k].p, ln).x) < 2.5: return true
	return false

## Nobody with priority close to the junction (the same test as the give-way rule, with some margin).
func _clear() -> bool:
	for a in tr.cars:
		var o: Vehicle = a.car
		if o.speed < 1.0: continue
		var d := car.global_position - o.global_position
		if d.length() < maxf(38.0, o.speed * 5.0) and d.normalized().dot(o.global_transform.basis.z) > 0.3 and Geo.aligned(car, o.heading()) < 0.8: return false
	return true

func _mind_others(want: float, v: float) -> float:
	var dist: float = -car.spec.L * 0.8
	var people := []
	for z in tr.zebras:
		if _flat(z._centre, car.global_position) < 60.0:
			for p in z.walkers(): people.append(p.body.global_position)
	for p in drive.peds.people:
		if _flat(p.node.global_position, car.global_position) < 40.0: people.append(p.node.global_position)
	for k in range(at, mini(at + 40, path.size() - 1)):
		dist += _flat(path[k].p, path[k + 1].p)
		for q in people:
			if _flat(q, path[k].p) < 1.7 and (car.global_transform.affine_inverse() * q).z > 0.5: want = _brake_for(want, dist - 2.0, "person on the road")
		for o in tr.cars:
			var c: Vehicle = o.car
			if absf(c.global_position.y - path[k].p.y) > 3.0: continue
			var f: Vector3 = (path[k + 1].p - path[k].p).normalized()
			var q: Vector3 = path[k].p + Vector3(-f.z, 0, f.x) * aside
			var rel: Vector3 = c.global_transform.affine_inverse() * q
			if absf(rel.x) > c.spec.W * 0.5 + 1.1 or absf(rel.z) > c.spec.L * 0.5 + 0.3: continue
			if (car.global_transform.affine_inverse() * c.global_position).z < 1.0: continue
			var same := Geo.aligned(car, c.heading()) > 0.5
			var gap: float = dist - 2.5 - (v * 2.2 if s.scn.id == "merge" else v * 1.2) if same else dist - 4.0
			var v2: float = maxf(c.speed, 0.0) if same else 0.0
			var allow := maxf(0.0, v2 + gap * 0.5) if same else sqrt(4.0 * maxf(gap, 0.0))
			if allow < want: want = allow; why = "car ahead"
	return want

func _signal() -> void:
	var need := ""
	for k in range(at, mini(at + 18, path.size())):
		if path[k].j:
			if absf(path[k].turn) > 0.6: need = "L" if path[k].turn > 0.0 else "R"
			break
	if need != "" and car.indicator != need: _press("ind_left" if need == "L" else "ind_right")
	elif need == "" and car.indicator != "" and s.scn.id != "merge" and not (at < path.size() and path[at].j): _press("ind_left" if car.indicator == "L" else "ind_right")

var _busy := false
func _press(a: String) -> void:              # a tap that doesn't hold up the driving
	if _busy: return
	_busy = true
	await tap(a)
	await wait(0.2)
	_busy = false
