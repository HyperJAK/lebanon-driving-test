class_name Score
extends RefCounted
## Point-deduction scorecard (values in data/marks.json, from the YallaDrive deduction sheet).
## Score = 20 - marks. Pass when >= 10 and no eliminating fault.

signal changed(event: Dictionary)   # {type: "mark"|"fail", pts, text}

static var MARKS: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/marks.json"))
const PASS := 10

var marks: Array = []
var failed = ""
var _seen = {}

func add(key: String, tag := "", extra := "") -> bool:
	var id = key + "|" + str(tag)
	if failed != "" or _seen.has(id): return false
	_seen[id] = true
	var m: Dictionary = MARKS[key]
	var text: String = m.text + ((" (%s)" % extra) if extra != "" else "")
	marks.append({"key": key, "pts": int(m.pts), "text": text})
	changed.emit({"type": "mark", "pts": int(m.pts), "text": text})
	return true

func fail(reason: String) -> void:
	if failed != "": return
	failed = reason
	changed.emit({"type": "fail", "text": reason})

func lost() -> int:
	var s = 0
	for m in marks: s += m.pts
	return s

func value() -> int: return maxi(0, 20 - lost())
func passed() -> bool: return failed == "" and value() >= PASS
