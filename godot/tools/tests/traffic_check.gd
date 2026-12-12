extends Node
## Watches the town traffic for a while and counts everything that should not happen.
##   godot --headless --fixed-fps 60 --path . res://tools/tests/traffic_check.tscn -- [--minutes 4] [--v 1] [--seed 7]
##   --trace 165,166 [--until 15] prints what every car on these roads is doing, five times a second
## A car that waits at a dead end or the edge of the map until nobody looks is not counted as stuck.
## The player's car is parked beside the road and moved to another street every minute.

var tr: TrafficSystem
var bad := {}
var where := {}

func note(what: String, info: String, key := "") -> void:
	var k := what + key
	if key != "" and where.has(k): return
	where[k] = info
	bad[what] = bad.get(what, 0) + 1
	if Game.arg("--v") == "1" and bad[what] <= 8: print("   %s: %s" % [what, info])

func _ready() -> void:
	Game.scenario_id = "free"
	var drive: Node = load("res://scenes/drive.tscn").instantiate()
	add_child(drive)
	Game.autotest = true
	tr = drive.traffic
	if Game.arg("--seed") != "": tr._rng.seed = int(Game.arg("--seed"))      # another mix of cars and turns
	var me: Vehicle = drive.car
	me.controls_enabled = false
	me.freeze = true
	var rng := RandomNumberGenerator.new(); rng.seed = int(Game.arg("--seed", "5"))
	var trace := Game.arg("--trace").split(",", false)
	var prev := {}
	var still := {}
	var longest := 0.0
	var dist := 0.0
	var turns := 0
	var T := float(Game.arg("--minutes", "4")) * 60.0
	var t := 0.0
	var n := 0
	var next_move := 0.0
	while t < T:
		if t >= next_move:
			next_move += 60.0
			for k in 200:                     # a spot on a pavement, next to a busy road
				var ri := rng.randi() % tr.roads.size()
				var r: Dictionary = tr.roads[ri]
				if tr.rank(ri) < 2 or r.len < 80.0: continue
				var xf := tr.lane_xform(ri, rng.randf_range(20.0, r.len - 20.0), 1)
				var p: Vector3 = xf.origin - xf.basis.x * (r.w * (0.5 if r.oneway else 0.25) + 3.0)
				if tr.world.on_road(p, -1, 1.5): continue
				me.global_transform = Transform3D(xf.basis, Vector3(p.x, tr.world.height_at(p.x, p.z) + 0.1, p.z))
				break
			tr.clear_near(me.global_position, 20.0)
			prev.clear(); still.clear()
			await get_tree().process_frame
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt; n += 1
		if not trace.is_empty() and n % 12 == 0:
			for a in tr.cars:
				if str(a.road) in trace and t < float(Game.arg("--until", "15")): print("   t=%.1f %s #%d %s" % [t, a.car.car_id, tr.cars.find(a), _who(a)])
		for a in tr.cars:
			if a.lag > 0.0:                           # far away: moves only every few frames
				if prev.has(a.car.get_instance_id()): prev[a.car.get_instance_id()].since = t
				continue
			var c: Vehicle = a.car
			var id := c.get_instance_id()
			var p := c.global_position
			var h := c.heading()
			if prev.has(id):
				var q: Dictionary = prev[id]
				var moved: float = p.distance_to(q.p)
				var el: float = maxf(t - q.t, 0.001)
				if moved > a.v * el * 1.6 + 0.12:
					if moved > 20.0:
						if (tr.seen(q.p) or tr.seen(p)) and t - next_move + 60.0 > 2.0: note("teleport in view", "%.1f s from %s (%.0f m away%s) to %s (%.0f m away%s)" % [t, q.p.round(), tr._centre().distance_to(q.p), ", seen" if tr.seen(q.p) else "", p.round(), tr._centre().distance_to(p), ", seen" if tr.seen(p) else ""])
					elif tr.seen(p): note("jump", "%s %.2f m at %.1f m/s curve=%s" % [p, moved, a.v, a._on_curve], str(int(t / 2.0)) + str(id))
				else:
					dist += moved
					var dh := absf(wrapf(h - q.h, -PI, PI)) / el
					if dh > 2.5 and a.v > 0.5: note("sharp turn", "%s %.0f deg/s at %.1f m/s curve=%s road=%d d=%.1f/%.1f" % [p, rad_to_deg(dh), a.v, a._on_curve, a.road, a.d, tr.roads[a.road].len], str(int(t / 2.0)) + str(id))
				# lines
				for ln in tr.lines_on(a.road):
					if a._on_curve: break                # has left this road already, though it still counts as being on it
					if ln.dir != a.dir or ln.kind == "zebra": continue
					var r0: float = Geo.line_rel(q.fb, ln).x; var r1: float = Geo.line_rel(c.front_bumper(), ln).x
					if r0 < 0.0 and r1 >= 0.0 and r1 < 2.0 and absf(Geo.line_rel(p, ln).y) < ln.hw:
						if ln.kind == "light" and ln.ref.state == "R": note("ran a red light", "%s v=%.1f" % [p, a.v])
						if ln.kind == "stop" and t - q.still > 8.0 and t - q.since > 8.0: note("ran a STOP", "%.1f s line at road %d d=%.1f, %s, last stood still %.0f s ago" % [t, ln.road, ln.d, _who(a), t - q.still])
				if a.v < 0.4: q.still = t
				if a._on_curve and not q.curve: turns += 1
				q.t = t; q.p = p; q.h = h; q.fb = c.front_bumper(); q.curve = a._on_curve
			else: prev[id] = {"t": t, "p": p, "h": h, "fb": c.front_bumper(), "still": -99.0, "since": t, "curve": false}
			# standing still for a long time
			if a.v < 0.1:
				still[id] = still.get(id, 0.0) + (t - prev[id].get("s", t))
				longest = maxf(longest, still[id])
				if still[id] > 45.0 and a.d > 2.5 and a.d < tr.roads[a.road].len - 2.5: note("stuck over 45 s", "%s road=%d d=%.1f/%.1f target=%.1f blocker=%s wait=%.1f nj=%s" % [p, a.road, a.d, tr.roads[a.road].len, a._target, a.blocker, a._wait, a._nj], str(id) + str(next_move))
			else: still[id] = 0.0
			prev[id].s = t
		if n % 6 == 0:
			for i in tr.cars.size():
				var a: Vehicle = tr.cars[i].car
				if not tr.world.on_road(a.global_position, -1, 0.6) and not tr.cars[i]._on_curve: note("off the road", "%s road=%d d=%.1f" % [a.global_position, tr.cars[i].road, tr.cars[i].d], str(int(t / 4.0)) + str(i))
				for k in range(i + 1, tr.cars.size()):
					var b: Vehicle = tr.cars[k].car
					if a.global_position.distance_to(b.global_position) < 6.0 and _hit(a, b) and _hit(b, a): note("cars inside each other", "%.1f s at %s: %s | %s" % [t, a.global_position.round(), _who(tr.cars[i]), _who(tr.cars[k])], "%d-%d-%d" % [i, k, int(t / 5.0)])
				for z in tr.zebras:
					for p in z.peds:
						var at: Vector3 = z._centre + z.line.left * p.s + z.line.f * p.x       # the figure itself stays put out of sight
						var rel: Vector3 = a.global_transform.affine_inverse() * at
						if absf(rel.x) < a.spec.W * 0.5 and absf(rel.z) < a.spec.L * 0.5 and absf(rel.y) < 2.0: note("drove into a pedestrian", "%s v=%.1f wants %.1f, road %d d=%.1f curve=%s next=%s; person s=%.1f of %.1f waits %.1f held=%s, zebra road %d d=%.1f light=%s, car-relative %s, t=%.1f" % [a.global_position, tr.cars[i].v, tr.cars[i]._target, tr.cars[i].road, tr.cars[i].d, tr.cars[i]._on_curve, tr.cars[i]._nj.get("ji", -1), p.s, z._side(), p.wait, p.held, z.line.road, z.line.d, z.light.get("state", "none"), rel, t], "%d-%d" % [i, int(t / 5.0)])
	print("TRAFFIC %d cars, %.0f min: %.1f km driven, average %.0f km/h, %d turns, longest standstill %.0f s" % [tr.cars.size(), T / 60.0, dist / 1000.0, dist / T / tr.cars.size() * 3.6, turns, longest])
	print("TRAFFIC problems: ", bad)
	get_tree().quit()

## any corner (slightly inside) of a within b
func _hit(a: Vehicle, b: Vehicle) -> bool:
	for c in a.corners(-0.12):
		var l: Vector3 = b.global_transform.affine_inverse() * c
		if absf(l.x) < b.spec.W * 0.5 - 0.1 and absf(l.z) < b.spec.L * 0.5 - 0.1 and absf(l.y) < 2.0: return true
	return false

func _who(c) -> String:
	return "road %d dir %d d=%.1f/%.1f v=%.1f target=%.1f %s ghost=%.1f junction %s holds %s exit %s waits for %s" % [c.road, c.dir, c.d, tr.roads[c.road].len, c.v, c._target, "turning" if c._on_curve else "in lane", c._ghost, c._nj.get("ji", -1), c._held, c._exit.get("road", -1), c.blocker.car_id if c.blocker else "-"]
