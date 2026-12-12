class_name ExamSession
extends Node
## Runs one scenario: steps (Stages / Scenarios), continuous rules (Rules), scoring (Score) and HUD messages.

signal say(text: String, hint: String, stage: String)
signal timer_changed(sec: float)        # < 0 hides the timer
signal toast(text: String, kind: String)
signal finished(session: ExamSession)
signal cockpit_requested(show: bool)

var scn: Dictionary
var car: Vehicle
var world                         # CircuitWorld or OsmWorld
var traffic                       # TrafficSystem (town) or null
var score = Score.new()
var mem = {}
var passed = {}                  # stop lines the examiner has released
var time = 0.0
var dt = 0.0
var steps: Array = []
var si = -1
var step: Dictionary = {}
var stage_tag = ""
var ended = false
var hud_gap = -1.0
var place = {}                   # town scenarios: {road, d, dir, line?}
var camera: ChaseCamera
var _end_hooks: Array = []

func begin() -> void:
	score.changed.connect(func(e: Dictionary) -> void:
		toast.emit(("−%d  %s" % [e.pts, e.text]) if e.type == "mark" else "✖ " + e.text, e.type))
	car.crashed.connect(func(b: Node) -> void:
		if time < 1.5: return
		if b is Vehicle and absf(car.speed) < 1.0:
			toast.emit("Another car hit you while you were stopped", "info")
			return
		if b.is_in_group("pedestrian") and absf(car.speed) < 0.3: return      # they walked into a standing car
		fail("Hit a pedestrian" if b.is_in_group("pedestrian") else "Accident / collision"))
	car.driver_action.connect(_on_driver_action)
	if scn.has("setup"): scn.setup.call(self)
	steps = scn.steps.call(self)
	_next()

func _on_driver_action(a: String) -> void:
	match a:
		"wrongGear": score.add("wrongGear", stage_tag + str(int(time / 5.0)))
		"shiftLock": feedback("Hold the brake (S) to move the lever out of P")
		"noStart": feedback("Shift to P or N to start the engine")

func _next() -> void:
	if step.has("exit") and step.exit.is_valid(): step.exit.call(self)
	si += 1
	if si >= steps.size():
		step = {}
		_finish()
		return
	step = steps[si]
	stage_tag = step.get("stage", "")
	if step.has("pass"): passed[step.pass] = true
	if step.get("say", "") != "": say.emit(step.say, step.get("hint", ""), stage_tag)
	var enter: Callable = step.get("enter", Callable())
	if enter.is_valid(): enter.call(self)

func _physics_process(d: float) -> void:
	if ended or get_tree().paused or step.is_empty(): return
	dt = d
	time += d
	for r in scn.get("rules", []):
		Rules.run(r, self)
		if ended: return
	if step.check.call(self): _next()

# ---- helpers used by steps
func fail(reason: String) -> void:
	if ended: return
	score.fail(reason)
	_finish()

func feedback(msg: String) -> void: toast.emit(msg, "info")
func timer(sec: float) -> void: timer_changed.emit(sec)
func cockpit(show: bool) -> void: cockpit_requested.emit(show)
func on_end(f: Callable) -> void: _end_hooks.append(f)
func shake(sec: float) -> void:
	if camera: camera.shake = sec
func car_d() -> float: return traffic.dist_along(place.road, car.global_position) if traffic else 0.0

## Pause the drive, run a quiz, call done(results) when finished.
func ask(items: Array, opts: Dictionary, done: Callable) -> void:
	if time < 0.5:                           # just started: let the car settle on its wheels before everything freezes
		var had: bool = car.controls_enabled
		car.controls_enabled = false
		await get_tree().create_timer(0.8, false, true).timeout
		car.controls_enabled = had
	get_tree().paused = true
	var r: Array = await Quiz.run(get_parent(), items, opts)
	get_tree().paused = false
	done.call(r)

func _finish() -> void:
	if ended: return
	ended = true
	timer(-1)
	for f in _end_hooks: f.call()
	_end_hooks.clear()
	await get_tree().create_timer(1.0 if score.failed != "" else 0.4).timeout
	finished.emit(self)
