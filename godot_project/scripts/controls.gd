class_name Controls
extends RefCounted
## Teclado e controle -> controle do N64.

const STICK_DEADZONE := 0.12
const C_STICK_THRESHOLD := 0.55
const TRIGGER_THRESHOLD := 0.4

const KEYS: Dictionary[Key, int] = {
	KEY_SPACE: SM64Runtime.BUTTON_A,
	KEY_SHIFT: SM64Runtime.BUTTON_B,
	KEY_CTRL: SM64Runtime.BUTTON_Z,
	KEY_ENTER: SM64Runtime.BUTTON_START,
	KEY_KP_ENTER: SM64Runtime.BUTTON_START,
	KEY_Q: SM64Runtime.BUTTON_L,
	KEY_E: SM64Runtime.BUTTON_R,
	KEY_UP: SM64Runtime.BUTTON_C_UP,
	KEY_DOWN: SM64Runtime.BUTTON_C_DOWN,
	KEY_LEFT: SM64Runtime.BUTTON_C_LEFT,
	KEY_RIGHT: SM64Runtime.BUTTON_C_RIGHT,
}

## Pela posicao dos botoes, que o Godot normaliza entre Xbox, Switch e GameCube.
const PAD_BUTTONS: Dictionary[JoyButton, int] = {
	JOY_BUTTON_A: SM64Runtime.BUTTON_A,
	JOY_BUTTON_B: SM64Runtime.BUTTON_B,
	JOY_BUTTON_X: SM64Runtime.BUTTON_B,
	JOY_BUTTON_LEFT_SHOULDER: SM64Runtime.BUTTON_Z,
	JOY_BUTTON_RIGHT_SHOULDER: SM64Runtime.BUTTON_R,
	JOY_BUTTON_START: SM64Runtime.BUTTON_START,
	JOY_BUTTON_DPAD_UP: SM64Runtime.BUTTON_C_UP,
	JOY_BUTTON_DPAD_DOWN: SM64Runtime.BUTTON_C_DOWN,
	JOY_BUTTON_DPAD_LEFT: SM64Runtime.BUTTON_C_LEFT,
	JOY_BUTTON_DPAD_RIGHT: SM64Runtime.BUTTON_C_RIGHT,
}

## Nomes mostrados na tela: [teclado, controle]
const NAMES: Dictionary[int, Array] = {
	SM64Runtime.BUTTON_A: ["Espaço", "A"],
	SM64Runtime.BUTTON_B: ["Shift", "X"],
	SM64Runtime.BUTTON_Z: ["Ctrl", "LT"],
	SM64Runtime.BUTTON_R: ["E", "RB"],
	SM64Runtime.BUTTON_START: ["Enter", "Start"],
	SM64Runtime.BUTTON_C_UP: ["Setas", "Analógico D"],
}

## O jogador esta usando um controle, e nao o teclado
static var using_pad := false

## Botoes apertados desde o ultimo tick: um toque mais curto que 1/30 s ainda conta.
var _latched := 0


static func get_button_name(button: int) -> String:
	return NAMES[button][1 if using_pad else 0]


func handle_event(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		using_pad = false
		_latched |= KEYS.get(event.physical_keycode, 0)
	elif event is InputEventJoypadButton and event.pressed:
		using_pad = true
		_latched |= PAD_BUTTONS.get(event.button_index, 0)


func get_stick() -> Vector2:
	var stick := Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
	for pad in Input.get_connected_joypads():
		var axis := Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), -Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
		if axis.length() > STICK_DEADZONE:
			stick += axis
	return stick.limit_length(1.0)


## Estado dos botoes para o proximo tick. Consome os toques acumulados.
func take_buttons() -> int:
	var buttons := _latched
	_latched = 0
	for key in KEYS:
		if Input.is_physical_key_pressed(key):
			buttons |= KEYS[key]
	for pad in Input.get_connected_joypads():
		for button in PAD_BUTTONS:
			if Input.is_joy_button_pressed(pad, button):
				buttons |= PAD_BUTTONS[button]
		if Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) > TRIGGER_THRESHOLD \
				or Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > TRIGGER_THRESHOLD:
			buttons |= SM64Runtime.BUTTON_Z
		var c_stick := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
		if c_stick.x < -C_STICK_THRESHOLD:
			buttons |= SM64Runtime.BUTTON_C_LEFT
		elif c_stick.x > C_STICK_THRESHOLD:
			buttons |= SM64Runtime.BUTTON_C_RIGHT
		if c_stick.y < -C_STICK_THRESHOLD:
			buttons |= SM64Runtime.BUTTON_C_UP
		elif c_stick.y > C_STICK_THRESHOLD:
			buttons |= SM64Runtime.BUTTON_C_DOWN
	return buttons
