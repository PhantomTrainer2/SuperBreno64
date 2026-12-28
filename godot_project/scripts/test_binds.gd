extends Node
## Pausa, pagina de binds e Konami code, como o jogador: teclas, mouse e controle.

const PAD := 6

var _test: Node
var _main: Main
var _runtime: SM64Runtime


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.input_override = Callable()
	_main.controls.set_focused(true)
	_main.controls.add_pad(PAD, "Xbox Wireless Controller", "")
	await _test.wait(1.5)
	await _check_konami()
	await _check_pause()
	await _check_binds()
	await _check_quit()


func _check_konami() -> void:
	const KEYS: Array[Key] = [KEY_UP, KEY_UP, KEY_DOWN, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_LEFT, KEY_RIGHT, KEY_B, KEY_A]
	for key in KEYS.slice(1):
		await _tap(key)
	_test.check(not _main.mario.retro, "falta um passo: nada acontece")
	for key in KEYS:
		await _tap(key)
	_test.check(_main.mario.retro and _main.mario._outfit[0] == Heroes.get_classic(Heroes.MARIO), "Konami code veste o Mario 64")
	await _test.wait(1.0)
	await _shoot("retro")
	var state := PlayerState.decode(PlayerState.encode(PlayerState.read(_runtime, {}), _runtime, 1, _main.mario.retro))
	_test.check(state.retro and not PlayerState.decode(PlayerState.encode(PlayerState.read(_runtime, {}), _runtime, 1)).retro, "o traje vai para os amigos")
	for last: JoyButton in [JOY_BUTTON_X, JOY_BUTTON_B]:
		var before := _main.mario.retro
		for button: JoyButton in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT,
				JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, last, JOY_BUTTON_A]:
			await _press(button)
		_test.check(_main.mario.retro != before, "no controle, terminando em %s" % ("X/quadrado" if last == JOY_BUTTON_X else "B"))
	for key in KEYS:
		await _tap(key)
	_test.check(not _main.mario.retro and _main.mario._outfit[0] == PlayerColors.MODELS[0], "de novo, volta ao traje de antes")
	await _test.wait(1.5)


func _check_pause() -> void:
	var pause := _main.hud.pause
	await _tap(KEY_ESCAPE)
	await _test.wait(0.6)
	_test.check(pause.is_modal() and _focused() == "Continuar", "Esc abre a pausa")
	_test.check(MenuSounds._current.played.is_empty() and not MenuSounds._current.is_music_playing(), "a pausa abre so com o som do SM64")
	await _tap(KEY_DOWN)
	await _tap(KEY_UP)
	_test.check(MenuSounds._current.played == [MenuSounds.Effect.SELECT, MenuSounds.Effect.SELECT], "e andar por ela toca o som de selecao")
	MenuSounds._current.played.clear()
	await _shoot("pause")
	var position: Vector3 = _runtime.get_mario().position
	await _tap(KEY_DOWN)
	_test.check(_focused() == "Controller Binds", "setas escolhem")
	await _tap(KEY_UP)
	await _tap(KEY_SPACE)
	await _test.wait(0.6)
	_test.check(not pause.is_open() and "JUMP" not in SM64Names.ACTIONS.get(_runtime.get_mario().action, ""), "Continuar fecha, sem pular")
	_test.check(_runtime.get_mario().position.distance_to(position) < 0.1, "o Mario nao se mexe na pausa")
	await _press(JOY_BUTTON_START)
	await _test.wait(0.6)
	_test.check(pause.is_modal(), "Start abre a pausa")
	await _press(JOY_BUTTON_B)
	await _test.wait(0.6)
	_test.check(MenuSounds._current.played.back() == MenuSounds.Effect.BACK, "B toca o som de voltar")
	_test.check(not pause.is_open() and "PUNCH" not in SM64Names.ACTIONS.get(_runtime.get_mario().action, ""), "B fecha, sem socar")


func _check_binds() -> void:
	var pause := _main.hud.pause
	await _tap(KEY_ESCAPE)
	await _test.wait(0.5)
	await _click(_find("Controller Binds"))
	await _test.wait(0.4)
	_test.check(pause._controls_page != null, "o mouse abre os binds")
	await _shoot("binds")
	var page := pause._controls_page
	var jump := [Bindings.Action.JUMP, false]
	await _click(page._binds[jump])
	_test.check(page.is_capturing(), "esperando a tecla")
	await _shoot("capture")
	await _tap(KEY_J)
	_test.check(not page.is_capturing() and page._binds[jump].text == "J" and Bindings.keyboard[Bindings.Action.JUMP] == ["key:74"], "J pula")
	await _click(page._binds[jump])
	await _tap(KEY_ESCAPE)
	_test.check(not page.is_capturing() and page._binds[jump].text == "J" and pause._controls_page != null, "Esc cancela, sem sair")
	await _click(page._binds[jump])
	await _tap(KEY_W)
	_test.check(page._binds[jump].text == "W" and page._binds[[Bindings.Action.FORWARD, false]].text == "J", "tecla repetida troca com a outra")
	await _click(page._binds[jump])
	await _tap(KEY_F5)
	_test.check(page._binds[jump].text == "W" and _runtime.is_running() and pause.is_modal(), "F5 e recusada")

	var attack := [Bindings.Action.ATTACK, true]
	await _click(page._binds[attack])
	await _press(JOY_BUTTON_RIGHT_SHOULDER)
	_test.check(Bindings.pad[Bindings.Action.ATTACK] == ["pad:10"] and "pad:10" not in Bindings.pad[Bindings.Action.TRANSFORM], "RB ataca, e deixa de transformar")
	await _click(page._binds[[Bindings.Action.PAUSE, true]])
	await _press(JOY_BUTTON_BACK)
	await _shoot("changed")

	var file := ConfigFile.new()
	Bindings.save_to(file)
	var changed := [Bindings.keyboard.duplicate(true), Bindings.pad.duplicate(true)]
	Bindings.reset()
	Bindings.load_from(file)
	_test.check([Bindings.keyboard, Bindings.pad] == changed and Bindings.pad != Bindings.DEFAULT_PAD, "os binds sobrevivem ao arquivo")
	# Um arquivo de antes da camera livre, em que o jogador deu LB, Select e V a outras acoes
	var old := ConfigFile.new()
	old.set_value("pad", "crouch", ["pad:9"])
	old.set_value("pad", "pause", ["pad:4"])
	old.set_value("keyboard", "attack", ["key:86"])
	Bindings.load_from(old)
	_test.check(Bindings.pad[Bindings.Action.FREE_CAMERA].is_empty() and Bindings.keyboard[Bindings.Action.FREE_CAMERA].is_empty()
			and Bindings.pad[Bindings.Action.SPECIAL].is_empty() and Bindings.find_action("pad:9") == Bindings.Action.CROUCH
			and Bindings.find_action("pad:4") == Bindings.Action.PAUSE, "a camera livre e o L nao tomam um botao que o jogador escolheu")
	Bindings.load_from(file)

	await _tap(KEY_ESCAPE)
	await _test.wait(0.2)
	_test.check(pause.is_modal() and pause._controls_page == null and _focused() == "Controller Binds", "Esc volta uma pagina")
	await _tap(KEY_ESCAPE)
	await _test.wait(0.6)
	_test.check(not pause.is_open(), "e depois fecha")
	_test.check(await _test._tap_until(KEY_W, "JUMP"), "o pulo novo funciona")
	await _test.wait(1.2)
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	_test.check(await _test._wait_for_action("PUNCHING"), "o ataque novo funciona")
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	await _test.wait(1.0)
	await _press(JOY_BUTTON_BACK)
	await _test.wait(0.5)
	_test.check(pause.is_modal(), "a pausa nova funciona")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	await _test.wait(0.3)
	page = pause._controls_page
	if not _test.check(page != null, "o controle abre os binds"):
		return
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_test.check(Settings.modern_movement, "a movimentacao moderna liga aqui")
	await _shoot("movement")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_test.check(not Settings.modern_movement, "e desliga")
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_test.check(Settings.modern_camera, "a camera moderna liga aqui")
	await _shoot("modern")
	await _press(JOY_BUTTON_DPAD_RIGHT)
	_test.check(not Settings.modern_camera, "e desliga")
	Bindings.reset()
	await _press(JOY_BUTTON_B)
	await _press(JOY_BUTTON_B)
	await _test.wait(0.6)
	_test.check(not pause.is_open() and "PUNCH" not in SM64Names.ACTIONS.get(_runtime.get_mario().action, ""), "B volta e fecha")


func _check_quit() -> void:
	await _tap(KEY_ESCAPE)
	await _test.wait(0.5)
	await _click(_find("Menu principal"))
	_test.check(_runtime.is_running() and _focused() == "Aperte de novo para confirmar", "sair pede confirmacao")
	await _tap(KEY_ENTER)
	await _test.wait(0.5)
	_test.check(not _runtime.is_running() and _main.menu.visible, "e volta ao menu principal")


func _focused() -> String:
	var button := get_viewport().gui_get_focus_owner() as Button
	return button.text if button != null else ""


func _find(text: String) -> Button:
	for button in _main.hud.pause._buttons:
		if button.text == text:
			return button
	return null


func _shoot(suffix: String) -> void:
	await _test.wait(0.3)
	await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % suffix))


func _tap(key: Key) -> void:
	_test._send_key(key, true)
	await _test.wait(0.08)
	_test._send_key(key, false)
	await _test.wait(0.08)


func _press(button: JoyButton) -> void:
	_button(button, true)
	await _test.wait(0.08)
	_button(button, false)
	await _test.wait(0.08)


func _button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = PAD
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)


func _click(control: Control) -> void:
	var place := control.get_viewport().get_screen_transform() * control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = place
		event.global_position = place
		Input.parse_input_event(event)
		await _test.wait(0.08)
