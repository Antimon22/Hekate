extends Node
## Registers all input actions in code so the bindings live in one readable place.
## Keyboard + mouse, plus gamepad (left stick move, right stick look, A jump).

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"jump": [KEY_SPACE],
	"crouch": [KEY_CTRL, KEY_C],
	"toggle_camera": [KEY_V],
	"free_camera": [KEY_F6],
	"inspect_hands": [KEY_F3],
	"toggle_debug": [KEY_F5],
	"cycle_aa": [KEY_F7],
	"upscale": [KEY_F9],
	"toggle_fullscreen": [KEY_F11],
	"meteor": [KEY_F1],
	"beetles": [KEY_F2],
	"crow": [KEY_F4],
	"bird": [KEY_1],
	"net_menu": [KEY_N],
	"profile": [KEY_P],
	"home_key": [KEY_K],
	"web_climb": [KEY_E],
	"wink": [KEY_B],
	"web_shoot": [],
}

const MOUSE_BUTTONS := {
	"web_shoot": [MOUSE_BUTTON_LEFT],
}

const PAD_BUTTONS := {
	"jump": [JOY_BUTTON_A],
	"crouch": [JOY_BUTTON_B],
	"sprint": [JOY_BUTTON_LEFT_STICK],
	"toggle_camera": [JOY_BUTTON_Y],
	"inspect_hands": [JOY_BUTTON_X],
	"web_shoot": [JOY_BUTTON_RIGHT_SHOULDER],
	"web_climb": [JOY_BUTTON_LEFT_SHOULDER],
}

const PAD_AXES := {
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0],
	"move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0],
	"look_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0],
	"look_right": [JOY_AXIS_RIGHT_X, 1.0],
}


func _enter_tree() -> void:
	for action in KEYS:
		_ensure(action)
		for key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action in MOUSE_BUTTONS:
		_ensure(action)
		for button in MOUSE_BUTTONS[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)
	for action in PAD_BUTTONS:
		_ensure(action)
		for button in PAD_BUTTONS[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)
	for action in PAD_AXES:
		_ensure(action)
		var ev := InputEventJoypadMotion.new()
		ev.axis = PAD_AXES[action][0]
		ev.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, ev)


func _ensure(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
