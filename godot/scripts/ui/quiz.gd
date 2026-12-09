class_name Quiz
extends Node
## Timed multiple-choice quiz. `var results = await Quiz.run(parent, items, {...})`
## opts: per_question (s), total (s), title, sprint (wrong answers cost 3 s, no end until time runs out)
## Answer with the mouse or keys 1-4. Each result: {q, sign, a, given, ok}

signal finished(results: Array)

var items: Array
var per_question = 0.0
var total = 0.0
var title = "Quiz"
var sprint = false
var results: Array = []
var _i = 0
var _q_left = 0.0
var _locked = false
var _opts: Array = []
var _layer: CanvasLayer
var _box: VBoxContainer
var _head: Label
var _time: Label
var _bar: ProgressBar
var _body: VBoxContainer
var _buttons: Array = []

static func run(parent: Node, items_: Array, opts := {}) -> Array:
	var q = Quiz.new()
	q.items = items_
	q.per_question = opts.get("per_question", 0.0)
	q.total = opts.get("total", 0.0)
	q.title = opts.get("title", "Quiz")
	q.sprint = opts.get("sprint", false)
	q.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(q)
	var r: Array = await q.finished
	q.queue_free()
	return r

func _ready() -> void:
	var m = UiKit.modal(self, 720, 30)
	_layer = m[0]; _box = m[1]
	var top = HBoxContainer.new()
	_head = UiKit.label(title, 16, UiKit.DIM); _head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time = UiKit.label("", 18)
	top.add_child(_head); top.add_child(_time); _box.add_child(top)
	_bar = ProgressBar.new(); _bar.show_percentage = false; _bar.custom_minimum_size.y = 6; _bar.max_value = 1.0
	_box.add_child(_bar)
	_body = VBoxContainer.new(); _body.add_theme_constant_override("separation", 8); _box.add_child(_body)
	_t0 = total
	_show()

func _show() -> void:
	if _i >= items.size(): return _done()
	for c in _body.get_children(): c.queue_free()
	var it: Dictionary = items[_i]
	_opts = Questions.options(it)
	_locked = false
	_q_left = per_question
	var correct = 0
	for r in results: if r.ok: correct += 1
	_head.text = "%s   •   %s" % [title, ("Score %d" % correct) if sprint else "%d / %d" % [_i + 1, items.size()]]
	if it.has("sign"):
		var art = SignArt.new(); art.type = it.sign; art.custom_minimum_size = Vector2(120, 120)
		art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_body.add_child(art)
	_body.add_child(UiKit.label(it.q, 22, UiKit.TEXT, true))
	_buttons.clear()
	for k in _opts.size():
		var b = UiKit.button("%d   %s" % [k + 1, _opts[k]], _answer.bind(k))
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(b); _buttons.append(b)
	if Game.autotest: _autoanswer()

func _autoanswer() -> void:   # test runs: pick an answer automatically
	await get_tree().create_timer(0.3, true, false, true).timeout
	if not _locked: _answer(randi() % _opts.size())

func _answer(k: int) -> void:
	if _locked: return
	_locked = true
	var it: Dictionary = items[_i]
	var given: String = _opts[k] if k >= 0 else "(no answer)"
	var ok = given == it.a
	results.append({"q": it.q, "sign": it.get("sign", ""), "a": it.a, "given": given, "ok": ok})
	for j in _buttons.size():
		var good: bool = _opts[j] == it.a
		if good or j == k:
			var sb = StyleBoxFlat.new(); sb.set_corner_radius_all(10)
			sb.bg_color = Color("2a9d5c") if good else Color("b3262f")
			sb.content_margin_left = 14; sb.content_margin_top = 9; sb.content_margin_bottom = 9
			_buttons[j].add_theme_stylebox_override("normal", sb)
	if sprint and not ok: total -= 3.0
	await get_tree().create_timer(0.35 if sprint else (0.6 if ok else 1.5), true, false, true).timeout
	_i += 1
	_show()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode >= KEY_1 and e.keycode <= KEY_4:
		var k: int = e.keycode - KEY_1
		if k < _opts.size():
			get_viewport().set_input_as_handled()
			_answer(k)

func _process(dt: float) -> void:
	if not _locked:
		if total > 0.0: total -= dt
		if per_question > 0.0: _q_left -= dt
	var frac = 1.0
	if total > 0.0 or sprint:
		_time.text = "%d:%02d" % [int(maxf(total, 0.0)) / 60, int(maxf(total, 0.0)) % 60]
		frac = maxf(total, 0.0) / maxf(_total0(), 1.0)
		if total <= 0.0: return _done()
	elif per_question > 0.0:
		_time.text = "%d s" % ceili(maxf(_q_left, 0.0))
		frac = _q_left / per_question
		if _q_left <= 0.0 and not _locked: _answer(-1)
	_bar.value = frac

var _t0 = -1.0
func _total0() -> float:
	if _t0 < 0: _t0 = total
	return _t0

var _finished = false
func _done() -> void:
	if _finished: return
	_finished = true
	set_process(false)
	_layer.queue_free()
	finished.emit(results)
