class_name Controls
extends RefCounted
## Teclado, mouse e controles (XInput, DualSense e o que mais o Godot reconhecer) ->
## controle do N64, conforme Bindings. Reconhece aparelhos ligados e desligados com o
## jogo aberto.

signal pad_changed(pad_name: String, connected: bool)

enum Device { KEYBOARD, XBOX, PLAYSTATION }

## Nos menus do programa os botoes sao fixos
const ACCEPT := -1
const BACK := -2

## O jogo ignora os primeiros 8 dos 80 passos do analogico do N64; o curso util
## comeca logo depois deles, para o menor toque ja andar.
const STICK_START := 0.15
## Nem todo analogico chega a 1.0 nas diagonais.
const STICK_FULL := 0.95
const TRIGGER_PRESSED := 0.25
const TRIGGER_RELEASED := 0.18
const C_STICK_THRESHOLD := 0.4
## Segurar o analogico direito repete o botao C: ticks entre um giro e outro, com
## o analogico pouco inclinado e no fim do curso.
const C_REPEAT := Vector2(15, 8)
## Movimento de analogico que conta como usar o controle
const NOTICEABLE := 0.5
const SONY_VENDOR := "4c05"
const TICK := 1.0 / 30.0
## Camera moderna: radianos por segundo com o analogico no fim do curso, e por pixel do mouse
const LOOK_SPEED := Vector2(3.4, 2.1)
const KEY_LOOK := 0.65
const MOUSE_LOOK := 0.0028
## Quanto a cabeca do Mario gira por tick com o analogico no fim do curso
const HEAD_SPEED := 0.06

const BUTTONS: Dictionary[Bindings.Action, int] = {
	Bindings.Action.JUMP: SM64Runtime.BUTTON_A,
	Bindings.Action.ATTACK: SM64Runtime.BUTTON_B,
	Bindings.Action.CROUCH: SM64Runtime.BUTTON_Z,
	Bindings.Action.PAUSE: SM64Runtime.BUTTON_START,
	Bindings.Action.CAMERA_CENTER: SM64Runtime.BUTTON_R,
	Bindings.Action.CAMERA_UP: SM64Runtime.BUTTON_C_UP,
	Bindings.Action.CAMERA_DOWN: SM64Runtime.BUTTON_C_DOWN,
	Bindings.Action.CAMERA_LEFT: SM64Runtime.BUTTON_C_LEFT,
	Bindings.Action.CAMERA_RIGHT: SM64Runtime.BUTTON_C_RIGHT,
	# O jogo original nao usa o L; muitas hackroms usam
	Bindings.Action.SPECIAL: SM64Runtime.BUTTON_L,
}
const DIRECTIONS: Dictionary[Bindings.Action, Vector2] = {
	Bindings.Action.FORWARD: Vector2(0, 1), Bindings.Action.BACKWARD: Vector2(0, -1),
	Bindings.Action.LEFT: Vector2(-1, 0), Bindings.Action.RIGHT: Vector2(1, 0),
}
const LOOKS: Dictionary[Bindings.Action, Vector2] = {
	Bindings.Action.CAMERA_UP: Vector2(0, 1), Bindings.Action.CAMERA_DOWN: Vector2(0, -1),
	Bindings.Action.CAMERA_LEFT: Vector2(-1, 0), Bindings.Action.CAMERA_RIGHT: Vector2(1, 0),
}
## So do movimento moderno. No classico o direcional anda, e estes botoes movem a camera se o
## jogador os puser em outro lugar.
const THROWS: Dictionary[Bindings.Action, int] = {
	Bindings.Action.CAP_UP: SM64Runtime.EXTRA_THROW_UP, Bindings.Action.CAP_DOWN: SM64Runtime.EXTRA_THROW_DOWN,
}
const CLASSIC_THROWS: Dictionary[Bindings.Action, Bindings.Action] = {
	Bindings.Action.CAP_UP: Bindings.Action.CAMERA_UP, Bindings.Action.CAP_DOWN: Bindings.Action.CAMERA_DOWN,
}
const DPAD: Dictionary[JoyButton, Vector2] = {
	JOY_BUTTON_DPAD_UP: Vector2(0, 1), JOY_BUTTON_DPAD_DOWN: Vector2(0, -1),
	JOY_BUTTON_DPAD_LEFT: Vector2(-1, 0), JOY_BUTTON_DPAD_RIGHT: Vector2(1, 0),
}
const MENU_NAMES: Dictionary[int, Array] = {ACCEPT: ["Enter", "A", "✕"], BACK: ["Esc", "B", "○"]}

## O ultimo aparelho usado, que decide os nomes na tela
static var device := Device.KEYBOARD
## O controle em uso, para a vibracao; -1 com o teclado.
static var active_pad := -1

## Nos menus do jogo, o direcional e as setas movem a selecao em vez da camera.
var in_menu := false
## O Mario esta olhando em volta: o que move a camera vira a cabeca dele
var first_person := false
## SM64Runtime.EXTRA_* do proximo tick, e se o botao de transformar foi apertado agora;
## quem os atualiza e take_buttons().
var extra := 0
var transforming := false
## O jogador pode soltar a camera agora
var can_free_camera := false
## O botao da camera livre foi apertado agora, e para onde os botoes a levam: -1 a 1
var freeing := false
var lift := 0.0

var _focused := true
var _pads: Dictionary[int, Device] = {}
## Acoes apertadas desde o ultimo tick: um toque mais curto que 1/30 s ainda conta.
var _latched: Dictionary[int, bool] = {}
## Entradas que so voltam a valer depois de soltas
var _blocked: Dictionary[String, bool] = {}
var _held_triggers: Dictionary[Vector2i, bool] = {}
var _mouse := Vector2.ZERO
var _c_ticks := 0


func _init() -> void:
	for pad in Input.get_connected_joypads():
		add_pad(pad, Input.get_joy_name(pad), Input.get_joy_guid(pad))
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


## Nome na tela de um botao do N64, de ACCEPT ou de BACK.
static func get_button_name(button: int) -> String:
	if button in MENU_NAMES:
		return MENU_NAMES[button][device]
	var for_pad := device != Device.KEYBOARD
	if button == SM64Runtime.BUTTON_C_UP:
		if for_pad:
			return "Analógico D"
		if Bindings.keyboard[Bindings.Action.CAMERA_UP] == Bindings.DEFAULT_KEYBOARD[Bindings.Action.CAMERA_UP]:
			return "Setas"
	return get_action_name(BUTTONS.find_key(button))


static func get_action_name(action: Bindings.Action) -> String:
	return Bindings.describe(action, device != Device.KEYBOARD, device == Device.PLAYSTATION).get_slice(" / ", 0)


## A marca do controle, pelo nome ou pelo fabricante no GUID.
static func identify(pad_name: String, guid: String) -> Device:
	var lower := pad_name.to_lower()
	for word: String in ["dualsense", "dualshock", "playstation", "sony", "ps5", "ps4"]:
		if word in lower:
			return Device.PLAYSTATION
	return Device.PLAYSTATION if guid.substr(8, 4) == SONY_VENDOR else Device.XBOX


## Zona morta radial e curso reescalado, sem prender o analogico aos eixos.
static func shape_stick(raw: Vector2, deadzone: float) -> Vector2:
	var length := raw.length()
	if length <= deadzone:
		return Vector2.ZERO
	var travel := minf((length - deadzone) / (STICK_FULL - deadzone), 1.0)
	return raw / length * lerpf(STICK_START, 1.0, travel)


func add_pad(pad: int, pad_name: String, guid: String) -> void:
	_pads[pad] = identify(pad_name, guid)
	if pad == active_pad:
		device = _pads[pad]


func remove_pad(pad: int) -> void:
	_pads.erase(pad)
	for trigger: Vector2i in _held_triggers.keys():
		if trigger.x == pad:
			_held_triggers.erase(trigger)
	if pad == active_pad:
		_latched.clear()
		active_pad = -1
		device = Device.KEYBOARD


## Se o controle usado por ultimo, ou o primeiro ligado, e um PlayStation.
func has_playstation() -> bool:
	var brand: Device = _pads.get(active_pad, _pads.values()[0] if _pads else Device.XBOX)
	return brand == Device.PLAYSTATION


## O Windows entrega o controle a todas as janelas; so a que esta em uso responde.
func set_focused(focused: bool) -> void:
	_focused = focused
	clear()


func is_focused() -> bool:
	return _focused


func clear() -> void:
	_latched.clear()
	_c_ticks = 0
	_mouse = Vector2.ZERO
	_held_triggers.clear()


## Ao sair de um menu, o botao que o fechou nao pode fazer o Mario pular.
func block_held() -> void:
	clear()
	for table: Dictionary in [Bindings.keyboard, Bindings.pad]:
		for codes: Array in table.values():
			for code: String in codes:
				if _is_down(code):
					_blocked[code] = true


## Diz se o evento veio de um controle com a janela sem foco e deve ser descartado.
func handle_event(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_mouse += event.screen_relative
	elif event is InputEventKey or event is InputEventMouseButton:
		if event.pressed and not event.is_echo():
			device = Device.KEYBOARD
			active_pad = -1
			_latch(Bindings.get_code(event))
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if not _focused:
			return true
		if event.device not in _pads:
			add_pad(event.device, Input.get_joy_name(event.device), Input.get_joy_guid(event.device))
		if event is InputEventJoypadButton:
			if event.pressed:
				_use_pad(event.device)
				_latch(Bindings.get_code(event))
		elif event.axis == JOY_AXIS_TRIGGER_LEFT or event.axis == JOY_AXIS_TRIGGER_RIGHT:
			if _is_trigger_held(event.device, event.axis, event.axis_value):
				_use_pad(event.device)
				_latch("axis:%d" % event.axis)
		elif absf(event.axis_value) > NOTICEABLE:
			_use_pad(event.device)
	return false


## Se o evento aperta a acao agora.
func is_pressing(event: InputEvent, action: Bindings.Action) -> bool:
	var code := Bindings.get_code(event)
	if code == "" or (Bindings.is_pad_code(code) and not _focused):
		return false
	return Bindings.find_action(code) == action or (action == Bindings.Action.PAUSE and code == "key:%d" % KEY_ESCAPE)


func get_stick() -> Vector2:
	var stick := Vector2.ZERO
	for action in DIRECTIONS:
		if _is_held(action):
			stick += DIRECTIONS[action]
	if in_menu:
		for action in LOOKS:
			if _is_held(action):
				stick += LOOKS[action]
		stick += _get_dpad(false)
	elif not Settings.uses_modern_movement():
		stick += _get_dpad(true)
	if _focused:
		for pad in _pads:
			stick += shape_stick(_get_axes(pad, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y), Settings.stick_deadzone)
	if first_person and Settings.uses_modern_camera():
		stick += _get_look() / HEAD_SPEED
	return stick.limit_length(1.0)


## Quanto girar a camera moderna neste tick, em radianos: direita e cima. Consome o
## movimento do mouse.
func take_look() -> Vector2:
	var look := Vector2.ZERO if in_menu or first_person else _get_look()
	_mouse = Vector2.ZERO
	return look


func _get_look() -> Vector2:
	var look := Vector2.ZERO
	for action in LOOKS:
		if _is_moving_camera(action):
			look += LOOKS[action] * KEY_LOOK
	if _focused:
		for pad in _pads:
			var tilt := _get_axes(pad, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
			var travel := clampf(inverse_lerp(Settings.stick_deadzone, STICK_FULL, tilt.length()), 0.0, 1.0)
			# Devagar no comeco, para mirar com calma
			look += tilt.normalized() * travel * lerpf(0.35, 1.0, travel)
	look = look.limit_length(1.0) * LOOK_SPEED * TICK + Vector2(_mouse.x, -_mouse.y) * MOUSE_LOOK
	if Settings.invert_camera:
		look.y = -look.y
	return look * Settings.camera_speed


## Se a camera deve voltar para tras do Mario. Chame antes de take_buttons().
func is_recentering() -> bool:
	return Bindings.Action.CAMERA_CENTER in _latched and not in_menu


## Estado dos botoes para o proximo tick. Consome os toques acumulados.
func take_buttons() -> int:
	var buttons := 0
	for action in BUTTONS:
		if action in _latched or _is_moving_camera(action):
			buttons |= BUTTONS[action]
	extra = 0
	transforming = Bindings.Action.TRANSFORM in _latched and not in_menu
	freeing = can_free_camera and Bindings.Action.FREE_CAMERA in _latched and not in_menu
	lift = float(_is_held(Bindings.Action.JUMP)) - float(_is_held(Bindings.Action.CROUCH))
	if Settings.uses_modern_movement() and not in_menu:
		for action in THROWS:
			if action in _latched or _is_held(action):
				extra |= THROWS[action]
	else:
		for action in CLASSIC_THROWS:
			if action in _latched:
				buttons |= BUTTONS[CLASSIC_THROWS[action]]
	if in_menu:
		for action in LOOKS:
			buttons &= ~BUTTONS[action]
		if Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER):
			buttons |= SM64Runtime.BUTTON_A
	elif Settings.uses_modern_camera():
		# Aqui esses botoes movem a camera moderna, em take_look()
		for action: Bindings.Action in LOOKS.keys() + [Bindings.Action.CAMERA_CENTER]:
			buttons &= ~BUTTONS[action]
	else:
		buttons |= _get_camera_buttons()
	if Bindings.Action.FIRST_PERSON in _latched and not in_menu:
		buttons |= SM64Runtime.BUTTON_C_DOWN if first_person else SM64Runtime.BUTTON_C_UP
	_latched.clear()
	return buttons


## Se a acao esta apertada, contando os botoes do Cappy que no movimento classico sao da camera.
func _is_moving_camera(action: Bindings.Action) -> bool:
	if _is_held(action):
		return true
	var other: Variant = CLASSIC_THROWS.find_key(action)
	return other != null and not Settings.uses_modern_movement() and _is_held(other)


## Nos menus o direcional sempre move a selecao, seja qual for o bind dele; fora deles, so anda
## o lado que nao faz outra coisa.
func _get_dpad(only_walking: bool) -> Vector2:
	var stick := Vector2.ZERO
	for button in DPAD:
		var code := "pad:%d" % button
		if not _is_down(code):
			_blocked.erase(code)
		elif not only_walking or (code not in _blocked and Bindings.is_walking(code)):
			stick += DPAD[button]
	return stick


func _latch(code: String) -> void:
	if Bindings.is_walking(code):
		return
	var action := Bindings.find_action(code)
	if action < 0 and code == "key:%d" % KEY_ESCAPE:
		action = Bindings.Action.PAUSE
	if action >= 0:
		_blocked.erase(code)
		_latched[action] = true


func _is_held(action: Bindings.Action) -> bool:
	for table: Dictionary in [Bindings.keyboard, Bindings.pad]:
		for code: String in table.get(action, []):
			if Bindings.is_walking(code):
				continue
			var down := _is_down(code)
			if not down:
				_blocked.erase(code)
			elif code not in _blocked:
				return true
	return false


func _is_down(code: String) -> bool:
	var index := code.get_slice(":", 1).to_int()
	if code.begins_with("key:"):
		return Input.is_physical_key_pressed(index)
	if code.begins_with("mouse:"):
		return Input.is_mouse_button_pressed(index)
	if not _focused:
		return false
	for pad in _pads:
		if code.begins_with("axis:"):
			if _is_trigger_held(pad, index, Input.get_joy_axis(pad, index)):
				return true
		elif Input.is_joy_button_pressed(pad, index):
			return true
	return false


## Para cima e positivo, ao contrario do eixo do Godot.
static func _get_axes(pad: int, x: JoyAxis, y: JoyAxis) -> Vector2:
	return Vector2(Input.get_joy_axis(pad, x), -Input.get_joy_axis(pad, y))


## Solta um pouco depois de onde aperta, para um gatilho tremulo nao repetir.
func _is_trigger_held(pad: int, axis: JoyAxis, value: float) -> bool:
	var trigger := Vector2i(pad, axis)
	var held := value >= (TRIGGER_RELEASED if _held_triggers.get(trigger, false) else TRIGGER_PRESSED)
	_held_triggers[trigger] = held
	return held


## Camera classica: analogico direito -> botoes C. Os lados repetem enquanto inclinado,
## para a camera girar sem parar; cima e baixo trocam de modo, e valem uma vez.
func _get_camera_buttons() -> int:
	var stick := Vector2.ZERO
	if _focused:
		for pad in _pads:
			var axis := _get_axes(pad, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
			if axis.length() > stick.length():
				stick = axis
	if stick.length() < C_STICK_THRESHOLD:
		_c_ticks = 0
		return 0
	if absf(stick.y) > absf(stick.x):
		_c_ticks = 0
		return SM64Runtime.BUTTON_C_UP if stick.y > 0.0 else SM64Runtime.BUTTON_C_DOWN
	var travel := clampf(inverse_lerp(C_STICK_THRESHOLD, 1.0, stick.length()), 0.0, 1.0)
	_c_ticks += 1
	if _c_ticks >= roundi(lerpf(C_REPEAT.x, C_REPEAT.y, travel)):
		_c_ticks = 0
		return 0 # O jogo so percebe outro toque depois de ver o botao solto
	return SM64Runtime.BUTTON_C_RIGHT if stick.x > 0.0 else SM64Runtime.BUTTON_C_LEFT


func _use_pad(pad: int) -> void:
	active_pad = pad
	device = _pads[pad]


func _on_joy_connection_changed(pad: int, connected: bool) -> void:
	if connected:
		add_pad(pad, Input.get_joy_name(pad), Input.get_joy_guid(pad))
	else:
		remove_pad(pad)
	pad_changed.emit(Input.get_joy_name(pad) if connected else "", connected)
