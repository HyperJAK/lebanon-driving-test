extends Node
## Registers all input actions at startup. Change keys here (or later from an options menu).

const BINDINGS := {
	"throttle": [KEY_W, KEY_UP],
	"brake": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT],
	"steer_right": [KEY_D, KEY_RIGHT],
	"handbrake": [KEY_SPACE],
	"gear_p": [KEY_1], "gear_r": [KEY_2], "gear_n": [KEY_3], "gear_d": [KEY_4],
	"ignition": [KEY_I],
	"ind_left": [KEY_Q], "ind_right": [KEY_E], "hazards": [KEY_H],
	"lights": [KEY_L], "high_beam": [KEY_K],
	"seatbelt": [KEY_B], "mirrors": [KEY_M],
	"look_left": [KEY_Z], "look_right": [KEY_X],
	"camera": [KEY_C], "horn": [KEY_J], "reset_car": [KEY_R],
	"pause": [KEY_ESCAPE],
}
# Gamepad: right trigger = gas, left trigger = brake, left stick = steer, A = handbrake.
const PAD_AXES := {"throttle": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "brake": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	"steer_left": [JOY_AXIS_LEFT_X, -1.0], "steer_right": [JOY_AXIS_LEFT_X, 1.0]}

func _ready() -> void:
	for action in BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.1)
		for key in BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action in PAD_AXES:
		var ev := InputEventJoypadMotion.new()
		ev.axis = PAD_AXES[action][0]
		ev.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, ev)
	var hb := InputEventJoypadButton.new()
	hb.button_index = JOY_BUTTON_A
	InputMap.action_add_event("handbrake", hb)
