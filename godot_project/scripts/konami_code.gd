class_name KonamiCode
extends RefCounted
## Cima, cima, baixo, baixo, esquerda, direita, esquerda, direita, B, A. Vale pelas
## teclas de verdade, seja qual for o mapeamento dos controles.

const CODE := "UUDDLRLRBA"
## Tempo entre um passo e outro
const MAX_GAP_MSEC := 2000

const KEYS: Dictionary[Key, String] = {
	KEY_UP: "U", KEY_DOWN: "D", KEY_LEFT: "L", KEY_RIGHT: "R", KEY_B: "B", KEY_A: "A",
}
## No DualSense a sequencia termina em quadrado e X, que ficam no lugar do X e do A do Xbox.
const BUTTONS: Dictionary[JoyButton, String] = {
	JOY_BUTTON_DPAD_UP: "U", JOY_BUTTON_DPAD_DOWN: "D", JOY_BUTTON_DPAD_LEFT: "L", JOY_BUTTON_DPAD_RIGHT: "R",
	JOY_BUTTON_B: "B", JOY_BUTTON_X: "B", JOY_BUTTON_A: "A",
}

var _typed := ""
var _last := 0


## Devolve true no evento que completa a sequencia.
func handle_event(event: InputEvent) -> bool:
	if not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey:
		_typed += KEYS.get(event.physical_keycode, "-")
	elif event is InputEventJoypadButton:
		_typed += BUTTONS.get(event.button_index, "-")
	else:
		return false
	var now := Time.get_ticks_msec()
	if now - _last > MAX_GAP_MSEC:
		_typed = _typed.right(1)
	_last = now
	_typed = _typed.right(CODE.length())
	if _typed != CODE:
		return false
	_typed = ""
	return true
