class_name Questions
## Question banks (data/questions.json) + road-sign questions built from data/signs.json.

static var _d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/questions.json"))
static var SHOW_ME: Array = _d.show_me
static var THEORY: Array = _d.theory
static var SIGNS: Array = _sign_questions()

static func _sign_questions() -> Array:
	var out = []
	for k in SignArt.INFO:
		out.append({"sign": k, "q": "What does this sign mean?", "a": SignArt.INFO[k].meaning, "pool": "signs"})
	return out

static func pick(arr: Array, n: int) -> Array:
	var a = arr.duplicate()
	a.shuffle()
	return a.slice(0, mini(n, a.size()))

## 4 shuffled answers; wrong ones come from item.w or other answers in the same bank
static func options(item: Dictionary) -> Array:
	var wrong: Array = item.get("w", [])
	if wrong.is_empty():
		var bank: Array = SIGNS if item.get("pool", "") == "signs" else SHOW_ME
		for o in pick(bank, 6):
			if o.a != item.a and wrong.size() < 3: wrong.append(o.a)
	var opts = [item.a] + wrong.slice(0, 3)
	opts.shuffle()
	return opts

static func theory_exam(n := 30) -> Array:
	var signs = pick(SIGNS, n / 3)
	var all = pick(THEORY, n - signs.size()) + signs
	all.shuffle()
	return all

static func by_prefix(prefix: String) -> Dictionary:
	for q in THEORY:
		if q.q.begins_with(prefix): return q
	return THEORY[0]

static func sign_question(t: String) -> Dictionary:
	for q in SIGNS:
		if q.sign == t: return q
	return SIGNS[0]
