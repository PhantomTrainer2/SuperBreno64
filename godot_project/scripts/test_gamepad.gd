extends Node
## Parte do cenario "controls": um controle XInput e um DualSense simulados.

const XBOX := 6
const SONY := 7
## Onde o jogo comeca, em terreno plano
const FLAT := Vector3(-13.28, 3.0, 44.0)

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _pad := XBOX


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.controls.set_focused(true)
	_main.controls.add_pad(XBOX, "Xbox Wireless Controller", "")
	_main.controls.add_pad(SONY, "DualSense Wireless Controller", "")
	_check_names()
	_check_curve()
	await _check_walking()
	await _check_camera()
	await _check_triggers()
	await _check_buttons()
	await _check_focus()
	await _check_pause()
	await _check_hot_plug()
	_pad = XBOX
	Settings.vibration = true


func _check_names() -> void:
	var ok := true
	for known: Array in [["Xbox Series X Controller", "", Controls.Device.XBOX], ["8BitDo Ultimate Wireless", "", Controls.Device.XBOX],
			["GameSir G7 SE", "", Controls.Device.XBOX], ["XInput Gamepad #1", "__XINPUT_DEVICE__", Controls.Device.XBOX],
			["DualSense Edge", "", Controls.Device.PLAYSTATION], ["PS5 Controller", "", Controls.Device.PLAYSTATION],
			["Wireless Controller", "030000004c050000e60c000000006800", Controls.Device.PLAYSTATION]]:
		ok = ok and Controls.identify(known[0], known[1]) == known[2]
	_test.check(ok, "Xbox, 8BitDo, GameSir e DualSense reconhecidos pelo nome ou fabricante")


func _check_curve() -> void:
	var ok := Controls.shape_stick(Vector2(0.1, 0.1), 0.15) == Vector2.ZERO
	for i in 32:
		var direction := Vector2.from_angle(TAU * i / 32.0)
		var last := 0.0
		for step in range(16, 101):
			var stick := Controls.shape_stick(direction * step / 100.0, 0.15)
			ok = ok and stick.length() >= last - 0.0001 and stick.length() <= 1.0001 and absf(stick.angle_to(direction)) < 0.001
			last = stick.length()
		ok = ok and last > 0.999 and Controls.shape_stick(direction * 0.16, 0.15).length() < 0.2
	_test.check(ok, "analogico: zona morta radial, curva continua e curso cheio em 360 graus")


func _check_walking() -> void:
	_stick(Vector2(0.1, 0.05))
	await _test.wait(0.5)
	_test.check(_speed() < 0.05, "dentro da zona morta o Mario nao anda")
	_stick(Vector2(0, 0.4))
	await _test.wait(1.0)
	var slow := _speed()
	_stick(Vector2.ZERO)
	await _test.wait(0.6)
	var fastest := 0.0
	var ok := true
	for degrees: int in [45, 135, 225, 315]:
		var direction := Vector2.from_angle(deg_to_rad(degrees))
		_stick(direction)
		await _test.wait(1.0)
		var basis := _runtime.get_camera_transform(1.0).basis
		var expected := basis.x * direction.x - basis.z * direction.y
		var velocity: Vector3 = _runtime.get_mario().velocity
		var angle := rad_to_deg(Vector2(velocity.x, velocity.z).angle_to(Vector2(expected.x, expected.z)))
		fastest = maxf(fastest, _speed())
		ok = ok and absf(angle) < 25.0
		_stick(Vector2.ZERO)
		await _test.wait(0.6)
	_test.check(ok, "as 4 diagonais andam na direcao certa")
	_test.check(slow > 0.05 and slow < fastest * 0.6, "pouco inclinado anda devagar (%.2f contra %.2f)" % [slow, fastest])

	# Uma volta completa com o analogico no fim do curso
	await _return_to_flat()
	var slowest := INF
	for i in 90:
		_stick(Vector2.from_angle(TAU * i / 90.0))
		await get_tree().physics_frame
		if i > 30:
			slowest = minf(slowest, _speed())
			if _speed() < fastest * 0.5:
				print("    %d: %.2f %s %s" % [i, _speed(), SM64Names.ACTIONS.get(_runtime.get_mario().action), _runtime.get_mario().position])
	_stick(Vector2.ZERO)
	_test.check(slowest > fastest * 0.5, "girar o analogico faz curva sem parar (minimo %.2f)" % slowest)
	await _test.wait(0.6)


func _check_camera() -> void:
	var before := _runtime.get_camera_transform(1.0).basis.z
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	await _test.wait(0.8)
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	await _test.wait(0.5)
	var turned := before.angle_to(_runtime.get_camera_transform(1.0).basis.z)
	_test.check(turned > 0.5, "analogico direito gira a camera sem parar (%.0f graus)" % rad_to_deg(turned))
	await _check_dpad()


## No movimento classico o direcional anda; no moderno, nao: ele joga o Cappy e move a camera.
func _check_dpad() -> void:
	const SIDES: Array[JoyButton] = [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
	const WAYS: Array[Vector2] = [Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0)]
	var probe := Controls.new()
	probe.add_pad(_pad, "Xbox Wireless Controller", "")
	for i in SIDES.size():
		_button(SIDES[i], true)
		await _test.wait(0.1)
		probe._latch("pad:%d" % SIDES[i])
		_test.check(probe.get_stick() == WAYS[i] and probe.take_buttons() == 0, "direcional %d anda, e nao mexe na camera" % SIDES[i])
		Settings.modern_movement = true
		probe._latch("pad:%d" % SIDES[i])
		var stick := probe.get_stick()
		var buttons := probe.take_buttons()
		_test.check(stick == Vector2.ZERO and (buttons != 0 or probe.extra != 0), "no moderno, ele faz o de antes")
		Settings.modern_movement = false
		_button(SIDES[i], false)
		await _test.wait(0.1)
	Bindings.rebind(Bindings.Action.SPECIAL, "pad:11")
	_button(JOY_BUTTON_DPAD_UP, true)
	await _test.wait(0.1)
	_test.check(probe.get_stick() == Vector2.ZERO and probe.take_buttons() == SM64Runtime.BUTTON_L, "com outro bind, o lado do direcional faz o que o jogador escolheu")
	_button(JOY_BUTTON_DPAD_UP, false)
	Bindings.reset()
	await _return_to_flat()
	_button(JOY_BUTTON_DPAD_UP, true)
	await _test.wait(1.0)
	_test.check(_speed() > 3.0, "e o Mario corre com ele (%.1f)" % _speed())
	_button(JOY_BUTTON_DPAD_UP, false)
	await _test.wait(0.6)


func _check_triggers() -> void:
	for axis: JoyAxis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		var side := "esquerdo" if axis == JOY_AXIS_TRIGGER_LEFT else "direito"
		_axis(axis, 0.2)
		await _test.wait(0.3)
		var early := _is_doing("CROUCH")
		_axis(axis, 0.27)
		var pressed: bool = await _test._wait_for_action("CROUCH")
		_axis(axis, 0.2)
		await _test.wait(0.3)
		var held := _is_doing("CROUCH")
		_axis(axis, 0.0)
		await _test.wait(0.6)
		_test.check(not early and pressed and held and not _is_doing("CROUCH"), "gatilho %s: Z a partir de 0.25, solta sem tremer" % side)
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	await _test.wait(0.3)
	var probe := Controls.new()
	probe.add_pad(_pad, "Xbox Wireless Controller", "")
	var buttons := probe.take_buttons()
	_test.check(buttons == SM64Runtime.BUTTON_L and not _is_doing("CROUCH"), "LB e o L do N64, e o Mario nao agacha (%x)" % buttons)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	await _test.wait(0.2)
	var select := InputEventJoypadButton.new()
	select.device = 0
	select.button_index = JOY_BUTTON_BACK
	select.pressed = true
	for allowed: bool in [false, true]:
		probe.can_free_camera = allowed
		probe.handle_event(select)
		buttons = probe.take_buttons()
		_test.check(probe.freeing == allowed and buttons == 0, "Select %s a camera, e nao faz mais nada" % ["solta" if allowed else "fora do esconderijo nao solta"])
	await _test.wait(0.6)


func _return_to_flat() -> void:
	_runtime.place_mario(FLAT)
	await _test.wait(0.8)


func _check_buttons() -> void:
	await _return_to_flat()
	_button(JOY_BUTTON_A, true)
	_test.check(await _test._wait_for_action("JUMP"), "A pula")
	_button(JOY_BUTTON_A, false)
	await _test.wait(0.15)
	_main.rumble.last = []
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_test.check(await _test._wait_for_action("GROUND_POUND"), "gatilho no ar faz ground pound")
	_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _test.wait(1.8)
	_test.check(_main.rumble.last == Rumble.POUND, "ground pound vibra")
	for button: JoyButton in [JOY_BUTTON_X, JOY_BUTTON_B]:
		_button(button, true)
		_test.check(await _test._wait_for_action("PUNCHING"), "%s ataca" % ("X" if button == JOY_BUTTON_X else "B"))
		_button(button, false)
		await _test.wait(0.8)
	# Uma queda alta machuca
	_runtime.place_mario(_runtime.get_mario().position + Vector3(0, 32, 0))
	await _test.wait(3.5)
	_test.check(_main.rumble.last == Rumble.HIT, "dano vibra")
	var rumble := Rumble.new()
	for action: int in SM64Names.ACTIONS:
		if SM64Names.ACTIONS[action].ends_with("STAR_DANCE_EXIT"):
			rumble.tick({valid = true, action = action, health = 8})
	_test.check(rumble.last == Rumble.STAR, "estrela vibra")


func _check_focus() -> void:
	_main.controls.set_focused(false)
	Controls.device = Controls.Device.KEYBOARD
	_stick(Vector2(0, 1))
	_button(JOY_BUTTON_A, true)
	await _test.wait(0.5)
	_test.check(_speed() < 0.05 and not _is_doing("JUMP") and Controls.device == Controls.Device.KEYBOARD,
			"sem foco na janela, o controle e ignorado")
	_button(JOY_BUTTON_A, false)
	_stick(Vector2.ZERO)
	_main.controls.set_focused(true)
	await _test.wait(0.3)


func _check_pause() -> void:
	var pause := _main.hud.pause
	await _tap(JOY_BUTTON_START)
	await _test.wait(0.5)
	_test.check(pause.is_open(), "Start pausa")
	_test.check(_labels() == ["A", "LT", "Start"], "rotulos de XInput: %s" % [_labels()])
	await _test.capture(_test.get_shot_path().replace(".png", "_xbox.png"))
	_pad = SONY
	for i in 4:
		await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_UP)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	_test.check(_labels() == ["✕", "L2", "Options"], "rotulos de DualSense: %s" % [_labels()])
	await _test.wait(0.3)
	await _test.capture(_test.get_shot_path().replace(".png", "_dualsense.png"))
	_test.check(pause.is_open() and _runtime.is_running(), "sair pede para apertar de novo")
	await _tap(JOY_BUTTON_START)
	await _test.wait(0.5)
	_test.check(not pause.is_open(), "Options despausa")

	_test._send_key(KEY_SHIFT, true)
	await _test.wait(0.1)
	_test._send_key(KEY_SHIFT, false)
	_test.check(_labels() == ["Espaço", "Ctrl", "Esc"], "rotulos de teclado: %s" % [_labels()])


func _check_hot_plug() -> void:
	Input.joy_connection_changed.emit(9, true)
	_test.check(9 in _main.controls._pads, "controle ligado com o jogo aberto")
	_pad = 9
	await _tap(JOY_BUTTON_X)
	_test.check(Controls.active_pad == 9 and Controls.device == Controls.Device.XBOX, "e ja funciona")
	Input.joy_connection_changed.emit(9, false)
	_test.check(Controls.device == Controls.Device.KEYBOARD and 9 not in _main.controls._pads,
			"desligado, a tela volta ao teclado")
	await _test.wait(0.5)


func _labels() -> Array:
	return [SM64Runtime.BUTTON_A, SM64Runtime.BUTTON_Z, SM64Runtime.BUTTON_START].map(Controls.get_button_name)


func _speed() -> float:
	return _runtime.get_mario().velocity.length()


func _is_doing(action: String) -> bool:
	return action in SM64Names.ACTIONS.get(_runtime.get_mario().action, "")


## y positivo e para cima, ao contrario do eixo do Godot.
func _stick(value: Vector2) -> void:
	_axis(JOY_AXIS_LEFT_X, value.x)
	_axis(JOY_AXIS_LEFT_Y, -value.y)


func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = _pad
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)


func _button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = _pad
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)


func _tap(button: JoyButton) -> void:
	_button(button, true)
	await _test.wait(0.12)
	_button(button, false)
	await _test.wait(0.12)
