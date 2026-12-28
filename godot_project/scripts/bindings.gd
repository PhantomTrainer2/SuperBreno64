class_name Bindings
## Que tecla, botao do mouse ou do controle faz cada acao, e o que o jogador mudou.
## Cada entrada e um texto: "key:87" (tecla fisica), "mouse:1", "pad:0" ou "axis:4"
## (gatilho).

enum Action {
	FORWARD, BACKWARD, LEFT, RIGHT, JUMP, ATTACK, CROUCH, CAMERA_UP, CAMERA_DOWN, CAMERA_LEFT, CAMERA_RIGHT,
	CAMERA_CENTER, FIRST_PERSON, PAUSE, TRANSFORM, CAP_UP, CAP_DOWN, FREE_CAMERA, SPECIAL,
}

## Como as acoes se chamam no arquivo de preferencias, na ordem do enum
const KEYS: Array[String] = [
	"forward", "backward", "left", "right", "jump", "attack", "crouch", "camera_up", "camera_down", "camera_left",
	"camera_right", "camera_center", "first_person", "pause", "transform", "cap_up", "cap_down", "free_camera",
	"special",
]
const NAMES: Array[String] = [
	"Andar para frente", "Andar para trás", "Andar para a esquerda", "Andar para a direita", "Pular / Confirmar", "Atacar",
	"Agachar", "Câmera para cima", "Câmera para baixo", "Câmera para a esquerda", "Câmera para a direita",
	"Centralizar a câmera", "Primeira pessoa", "Pausar", "Transformar / Socar", "Cappy para cima", "Cappy para baixo",
	"Câmera livre (escondido)", "Botão L (hackroms)",
]
## Na camera classica, o R do N64 alterna entre a de longe e a do Mario.
const CLASSIC_CENTER_NAME := "Trocar a câmera (R)"

## No movimento moderno, atacar e jogar o Cappy.
const MODERN_ATTACK_NAME := "Jogar o Cappy"
## O que so existe no movimento moderno
const CAP_ACTIONS: Array[Action] = [Action.CAP_UP, Action.CAP_DOWN]

## No controle, o analogico esquerdo sempre anda e o direito sempre move a camera. No movimento
## classico, o direcional tambem anda.
const MOVES: Array[Action] = [Action.FORWARD, Action.BACKWARD, Action.LEFT, Action.RIGHT]

## Os botoes do controle vao pela posicao, que o Godot normaliza entre as marcas.
const DEFAULT_KEYBOARD: Dictionary[Action, Array] = {
	Action.FORWARD: ["key:87"], Action.BACKWARD: ["key:83"], Action.LEFT: ["key:65"], Action.RIGHT: ["key:68"],
	Action.JUMP: ["key:32"], Action.ATTACK: ["key:4194325", "mouse:1"], Action.CROUCH: ["key:4194326"],
	Action.CAMERA_UP: ["key:4194320"], Action.CAMERA_DOWN: ["key:4194322"],
	Action.CAMERA_LEFT: ["key:4194319"], Action.CAMERA_RIGHT: ["key:4194321"],
	Action.CAMERA_CENTER: ["key:69"], Action.FIRST_PERSON: ["key:70"], Action.PAUSE: ["key:4194305"],
	Action.TRANSFORM: ["key:81"], Action.CAP_UP: ["key:82"], Action.CAP_DOWN: ["key:67"],
	Action.FREE_CAMERA: ["key:86"], Action.SPECIAL: ["key:88"],
}
const DEFAULT_PAD: Dictionary[Action, Array] = {
	Action.JUMP: ["pad:0"], Action.ATTACK: ["pad:2", "pad:1"], Action.CROUCH: ["axis:4", "axis:5"],
	Action.CAMERA_UP: [], Action.CAMERA_DOWN: [], Action.CAMERA_LEFT: ["pad:13"], Action.CAMERA_RIGHT: ["pad:14"],
	Action.CAMERA_CENTER: ["pad:8"], Action.FIRST_PERSON: ["pad:3"], Action.PAUSE: ["pad:6"],
	Action.TRANSFORM: ["pad:10"], Action.CAP_UP: ["pad:11"], Action.CAP_DOWN: ["pad:12"],
	Action.FREE_CAMERA: ["pad:4"], Action.SPECIAL: ["pad:9"],
}

const DPAD: Array[String] = ["pad:11", "pad:12", "pad:13", "pad:14"]

const KEY_NAMES: Dictionary[int, String] = {
	KEY_SPACE: "Espaço", KEY_SHIFT: "Shift", KEY_CTRL: "Ctrl", KEY_ALT: "Alt", KEY_META: "Windows", KEY_ESCAPE: "Esc",
	KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter (num.)", KEY_UP: "↑", KEY_DOWN: "↓", KEY_LEFT: "←", KEY_RIGHT: "→",
	KEY_BACKSPACE: "Backspace", KEY_CAPSLOCK: "Caps Lock", KEY_TAB: "Tab",
}
const MOUSE_NAMES: Array[String] = [
	"", "Mouse esq.", "Mouse dir.", "Mouse meio", "Roda ↑", "Roda ↓", "Roda ←", "Roda →", "Mouse 4", "Mouse 5",
]
const XBOX_NAMES: Array[String] = [
	"A", "B", "X", "Y", "View", "Xbox", "Start", "LS", "RS", "LB", "RB", "D-pad ↑", "D-pad ↓", "D-pad ←", "D-pad →", "Share",
	"P1", "P2", "P3", "P4", "Touchpad",
]
const PLAYSTATION_NAMES: Array[String] = [
	"✕", "○", "□", "△", "Create", "PS", "Options", "L3", "R3", "L1", "R1", "D-pad ↑", "D-pad ↓", "D-pad ←", "D-pad →", "Mudo",
	"P1", "P2", "P3", "P4", "Touchpad",
]
const TRIGGER_PRESSED := 0.6

static var keyboard: Dictionary[Action, Array] = DEFAULT_KEYBOARD.duplicate(true)
static var pad: Dictionary[Action, Array] = DEFAULT_PAD.duplicate(true)


## A entrada de um evento que acabou de ser apertado, ou "".
static func get_code(event: InputEvent) -> String:
	if event is InputEventJoypadMotion:
		var trigger: bool = event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT] and event.axis_value >= TRIGGER_PRESSED
		return "axis:%d" % event.axis if trigger else ""
	if not event.is_pressed() or event.is_echo():
		return ""
	if event is InputEventKey:
		return "key:%d" % event.physical_keycode if event.physical_keycode != KEY_NONE else ""
	if event is InputEventMouseButton:
		return "mouse:%d" % event.button_index
	if event is InputEventJoypadButton:
		return "pad:%d" % event.button_index
	return ""


static func is_pad_code(code: String) -> bool:
	return code.begins_with("pad:") or code.begins_with("axis:")


## A acao que a entrada faz, ou -1.
static func find_action(code: String) -> int:
	var table := pad if is_pad_code(code) else keyboard
	for action in table:
		if code in table[action]:
			return action
	return -1


## No movimento classico o direcional anda, a nao ser o lado que o jogador deu a outra acao.
static func is_walking(code: String) -> bool:
	if code not in DPAD or Settings.uses_modern_movement():
		return false
	var action := find_action(code)
	return action < 0 or code in DEFAULT_PAD[action]


## Troca a entrada de uma acao. Se outra acao usava a nova, as duas trocam entre si,
## para nenhuma ficar sem botao. Devolve o que dizer ao jogador se nao der, ou "".
static func rebind(action: Action, code: String) -> String:
	var table := pad if is_pad_code(code) else keyboard
	if code.begins_with("key:"):
		var key := code.get_slice(":", 1).to_int()
		# Esc sempre pausa, para o jogador nunca ficar preso
		if (key >= KEY_F1 and key <= KEY_F35) or (key == KEY_ESCAPE and action != Action.PAUSE):
			return "%s é uma tecla reservada." % get_code_name(code, false)
	var other := find_action(code)
	if other >= 0 and other != action and table[other].size() == 1:
		var old: String = table[action][0] if table[action] else ""
		if old == "" or old == "key:%d" % KEY_ESCAPE:
			return "%s já serve para \"%s\"." % [get_code_name(code, Controls.device == Controls.Device.PLAYSTATION), NAMES[other]]
		table[other] = [old]
	elif other >= 0 and other != action:
		table[other] = table[other].filter(func(used: String) -> bool: return used != code)
	table[action] = [code]
	return ""


static func reset() -> void:
	keyboard = DEFAULT_KEYBOARD.duplicate(true)
	pad = DEFAULT_PAD.duplicate(true)


## Os nomes de tudo que faz a acao: "LT / RT / LB / RB".
static func describe(action: Action, for_pad: bool, playstation: bool) -> String:
	var codes: Array = (pad if for_pad else keyboard).get(action, []).filter(func(code: String) -> bool: return not is_walking(code))
	return " / ".join(codes.map(func(code: String) -> String: return get_code_name(code, playstation))) if codes else "—"


static func get_code_name(code: String, playstation: bool) -> String:
	var index := code.get_slice(":", 1).to_int()
	if code.begins_with("mouse:"):
		return MOUSE_NAMES[index] if index < MOUSE_NAMES.size() else "Mouse %d" % index
	if code.begins_with("axis:"):
		var left := index == JOY_AXIS_TRIGGER_LEFT
		return ("L2" if left else "R2") if playstation else ("LT" if left else "RT")
	if code.begins_with("pad:"):
		var names := PLAYSTATION_NAMES if playstation else XBOX_NAMES
		return names[index] if index < names.size() else "Botão %d" % index
	if index in KEY_NAMES:
		return KEY_NAMES[index]
	# A letra que esta escrita na tecla, seja qual for o teclado
	return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(index))


static func save_to(file: ConfigFile) -> void:
	for section: Array in [["keyboard", keyboard, DEFAULT_KEYBOARD], ["pad", pad, DEFAULT_PAD]]:
		for action: Action in section[1]:
			if section[1][action] != section[2][action]:
				file.set_value(section[0], KEYS[action], section[1][action])


static func load_from(file: ConfigFile) -> void:
	reset()
	for section: Array in [["keyboard", keyboard, "key:", "mouse:"], ["pad", pad, "pad:", "axis:"]]:
		for action: Action in section[1]:
			var saved: Variant = file.get_value(section[0], KEYS[action], false)
			if saved is Array and saved.all(func(code: Variant) -> bool:
					return code is String and (code.begins_with(section[2]) or code.begins_with(section[3]))):
				section[1][action] = saved
		_drop_repeated(section[1], func(action: Action) -> bool: return file.has_section_key(section[0], KEYS[action]))


## Uma versao nova pode trazer uma acao em um botao que o jogador ja tinha dado a outra: a
## escolha dele vale mais.
static func _drop_repeated(table: Dictionary, is_chosen: Callable) -> void:
	for action: Action in table:
		if is_chosen.call(action):
			continue
		table[action] = table[action].filter(func(code: String) -> bool:
			return not table.keys().any(func(other: Action) -> bool:
				return other != action and is_chosen.call(other) and code in table[other]))
