extends Node
## Jogar sozinho, so com o controle: a cor, o jogo novo, sair da fase, salvar e sair, continuar
## e o modo speedrun.

const PAD := 0
const A := SM64Runtime.BUTTON_A
const FORTRESS := 24
const CASTLE := 6

var _test: Node
var _main: Main
var _runtime: SM64Runtime


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.controls.set_focused(true)
	_main.controls.add_pad(PAD, "Xbox Wireless Controller", "")
	var base := Roms.get_save_dir(_main.save_dir)
	for suffix: String in ["", "_speedrun", "_room"]:
		SaveSlots.erase(base + suffix)
	for slot in SaveSlots.COUNT:
		for suffix: String in ["", "_old"]:
			SaveSlots.erase(SaveSlots.get_dir(base, slot) + suffix)
	await _test.wait(0.5)
	# --only=game,speedrun roda so essas partes
	var only: String = _test.get_option("only", "game,speedrun")
	if "game" in only:
		await _check_new_game()
		await _check_exit_course()
		await _check_save_and_quit()
		await _check_saves()
	if "speedrun" in only:
		await _check_speedrun()


func _check_new_game() -> void:
	var menu := _main.menu
	await _tap(JOY_BUTTON_A)
	_test.check(menu.page == StartMenu.Page.SOLO and _focused() == "Novo Jogo", "sem save, Jogar Solo oferece o jogo novo")
	_test.check(menu._save_row._values == ["Save 1  ·  vazio", "Save 2  ·  vazio", "Save 3  ·  vazio", "Save 4  ·  vazio"], "com 4 saves vazios")
	await _tap(JOY_BUTTON_DPAD_UP)
	_test.check(get_viewport().gui_get_focus_owner() == menu._save_row, "o save fica logo acima")
	await _tap(JOY_BUTTON_DPAD_UP)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_A)
	_test.check(Settings.color == PlayerColors.GREEN, "a cor do Mario e escolhida ali")
	await _tap(JOY_BUTTON_DPAD_UP)
	for hero in [Heroes.LUIGI, Heroes.PEACH, Heroes.YOSHI]:
		await _tap(JOY_BUTTON_DPAD_RIGHT)
		await _test.wait(0.5)
		_test.check(Settings.hero == hero and menu.picker._previews[0].mario.hero == hero, "e o personagem: %s" % Heroes.NAMES[hero])
		await _shoot("menu_%s" % Heroes.MODELS[hero])
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	menu.picker.cards[PlayerColors.GREEN].grab_focus()
	await _tap(JOY_BUTTON_A)
	await _shoot("menu")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_test.check(_focused() == "Novo Jogo", "e o foco volta aos botoes")
	await _tap(JOY_BUTTON_A)
	await _test.wait(1.5)
	_test.check(_runtime.has_mario() and _main.mario._outfit[0] == PlayerColors.MODELS[PlayerColors.GREEN], "o jogo comeca com a cor escolhida")
	_test.check(_runtime.get_ui_state().stars == 0, "sem estrelas")


func _check_exit_course() -> void:
	var pause := _main.hud.pause
	if not await _enter_fortress():
		return
	# Andando, o jogo original tambem nao deixa sair
	_main.input_override = func(_core: SM64Runtime) -> Dictionary: return {stick = Vector2(0, 1), buttons = 0}
	await _test.wait(0.5)
	_main.input_override = func(_core: SM64Runtime) -> Dictionary: return {stick = Vector2(0, 1), buttons = SM64Runtime.BUTTON_START}
	await _wait_menu(SM64Runtime.MENU_PAUSE_COURSE)
	_main.input_override = _test.pilot.get_input
	await _test.wait(0.5)
	var button: Button = _test.find_pause_button("Sair da fase")
	_test.check(button != null and button.disabled, "correndo, Sair da fase aparece, mas bloqueado")
	await _shoot("exit_blocked")
	_main._close_pause(false)
	await _test.wait(1.5)
	_test.pilot.press = SM64Runtime.BUTTON_START
	await _wait_menu(SM64Runtime.MENU_PAUSE_COURSE)
	await _test.wait(0.5)
	button = _test.find_pause_button("Sair da fase")
	if not _test.check(button != null and not button.disabled, "parado, Sair da fase funciona"):
		return
	button.pressed.emit()
	_test.check(await _test.pilot.wait_for_level(CASTLE, 10.0), "e leva ao castelo")
	await _test.wait(3.0)
	var info := _runtime.get_level_info()
	var place: Vector3 = _runtime.get_mario().position
	_test.check(info.area_index == 1 and Vector2(place.x, place.z).length() < 14.0 and not pause.is_open(), "ao salao principal, em %s" % place)
	await _shoot("hall")


func _check_save_and_quit() -> void:
	await _collect_star()
	if not _test.check(await _wait_menu(SM64Runtime.MENU_SAVE, 20.0), "pergunta se e para salvar"):
		return
	await _test.wait(1.0)
	# Desce ate "salvar e sair"
	_main.input_override = func(runtime: SM64Runtime) -> Dictionary:
		return {stick = Vector2(0, -1) if runtime.get_ui_state().selection < 2 else Vector2.ZERO, buttons = 0}
	await _test.wait(0.6)
	_main.input_override = _test.pilot.get_input
	_test.check(_runtime.get_ui_state().selection == 2, "opcao salvar e sair")
	_test.pilot.press = A
	for i in 300:
		await get_tree().physics_frame
		if _main.menu.visible:
			break
	_test.check(_main.menu.visible and _main.menu.page == StartMenu.Page.TITLE and not _runtime.is_running(), "volta ao nosso menu")
	_test.check(not _main.hud._notice_panel.visible, "sem mensagem de erro")
	await _shoot("quit")


func _check_saves() -> void:
	var menu := _main.menu
	var base := Roms.get_save_dir(_main.save_dir)
	var first := SaveSlots.get_dir(base, 0)
	var second := SaveSlots.get_dir(base, 1)
	await _tap(JOY_BUTTON_A)
	_test.check(_focused() == "Continuar" and menu._save_row._label.text == "Save 1  ·  ★ 1", "agora ha um save para continuar: %s" % menu._save_row._label.text)
	await _tap(JOY_BUTTON_A)
	await _test.wait(1.5)
	_test.check(_runtime.get_ui_state().stars == 1, "com a estrela guardada")
	_main.quit_to_menu()
	await _test.wait(0.3)

	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_test.check(_focused() == "Clonar / Apagar", "botao dos saves")
	await _tap(JOY_BUTTON_A)
	_test.check(menu.page == StartMenu.Page.SAVES and _focused() == "Clonar", "a tela dos saves")
	await _shoot("saves")
	await _tap(JOY_BUTTON_A)
	_test.check(menu._cloning == 0 and _focused() == "Clonar Aqui", "clonar pergunta para onde")
	await _shoot("clone")
	await _tap(JOY_BUTTON_B)
	_test.check(menu.page == StartMenu.Page.SAVES and menu._cloning < 0 and not SaveSlots.has_progress(second), "B desiste")
	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_A)
	_test.check(SaveSlots.count_stars(second) == 1 and _read_save(first) == _read_save(second), "o Save 2 e uma copia do Save 1")

	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_A)
	_test.check(_focused() == "Confirmar" and SaveSlots.has_progress(first), "apagar pede confirmacao")
	await _shoot("erase")
	await _tap(JOY_BUTTON_DPAD_LEFT)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_test.check(_focused() == "Apagar" and menu._message.text == "", "sair do botao cancela")
	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_A)
	_test.check(not SaveSlots.has_progress(first) and SaveSlots.has_progress(first + "_old") and SaveSlots.has_progress(second),
			"so o Save 1 e apagado, e o ultimo apagado fica ao lado")

	await _tap(JOY_BUTTON_B)
	_test.check(menu.page == StartMenu.Page.SOLO and _focused() == "Novo Jogo", "o Save 1 volta a ser um jogo novo")
	await _tap(JOY_BUTTON_DPAD_UP)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_test.check(Settings.get_slot() == 1 and menu.primary.text == "Continuar", "e o Save 2 continua")
	await _shoot("slot")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	await _test.wait(1.5)
	_test.check(_runtime.get_ui_state().stars == 1 and _main.get_meta(&"save_dir") == second, "o Save 2 tem a estrela")
	_main.quit_to_menu()
	await _test.wait(0.3)

	# O co-op do zero de antes dos 4 saves
	SaveSlots.copy(second, base + "_room")
	menu.get_save_base.call()
	_test.check(SaveSlots.count_stars(first) == 1 and not SaveSlots.has_progress(base + "_room"), "o co-op antigo vira o primeiro save vazio")

	# Clonar por cima de um save usado
	SaveSlots.erase(second + "_old")
	menu._show_saves(0)
	await _tap(JOY_BUTTON_A)
	_test.check(_focused() == "Confirmar" and not SaveSlots.has_progress(second + "_old"), "clonar por cima de outro save pede confirmacao")
	await _tap(JOY_BUTTON_A)
	_test.check(SaveSlots.has_progress(second + "_old") and _read_save(first) == _read_save(second) and menu._cloning < 0,
			"e guarda ao lado o que foi trocado: %s" % menu._message.text)
	await _tap(JOY_BUTTON_B)
	await _tap(JOY_BUTTON_B)
	Settings.set_slot(0)


func _read_save(directory: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(directory.path_join(SaveSlots.ROM_FILE if Roms.is_hack() else SaveSlots.FILE))


func _check_speedrun() -> void:
	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	_test.check(_focused() == "Modo Speedrun", "botao do modo speedrun")
	await _tap(JOY_BUTTON_A)
	_test.check(_main.menu.page == StartMenu.Page.SPEEDRUN and not _runtime.is_running(), "pergunta o movimento e a camera")
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_DPAD_LEFT)
	await _shoot("speedrun_choice")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_test.check(_focused() == "Começar", "e comeca: %s" % _focused())
	await _tap(JOY_BUTTON_A)
	await _test.wait(3.0)
	_test.check(Settings.uses_modern_movement() and not Settings.uses_modern_camera() and not Settings.modern_movement, "movimento moderno e camera classica, so na corrida")
	Settings.modern_camera = true
	_test.check(not Settings.uses_modern_camera(), "travados ate o fim")
	Settings.modern_camera = false
	_test.check(_main.hud._run_style.text == "Mario · Movimento moderno · Câmera clássica", "escrito na tela: %s" % _main.hud._run_style.text)
	_test.check(_main.hud._run_box.visible and _main._run_ticks > 60 and _runtime.get_ui_state().stars == 0, "cronometro correndo: %s" % _main.hud._run_time.text)
	_test.check(not _main.can_debug(), "sem Debug no speedrun")
	await _shoot("speedrun")
	await _collect_star()
	var asked := false
	var returned := false
	for i in 900:
		await get_tree().physics_frame
		asked = asked or _runtime.get_ui_state().menu == SM64Runtime.MENU_SAVE
		if _runtime.get_level_info().level_num == CASTLE and _runtime.has_mario() and _runtime.get_ui_state().menu == SM64Runtime.MENU_NONE \
				and _runtime.get_mario().action & Main.GROUP_MASK != Main.GROUP_CUTSCENE:
			returned = true
			break
	_test.check(returned and not asked, "depois da estrela o jogo segue sem perguntar")
	_test.check(_runtime.get_ui_state().stars == 1, "e a estrela vale")
	_test.check(not SaveSlots.has_progress(Roms.get_save_dir(_main.save_dir) + "_speedrun"), "sem salvar nada")
	var ticks := _main._run_ticks
	_main.start_core()
	await _test.wait(1.0)
	_test.check(_main._run_ticks < ticks and _runtime.get_ui_state().stars == 0 and Settings.locked == [true, false], "F5 recomeca do zero, com as mesmas escolhas")
	_main.quit_to_menu()
	await _test.wait(0.5)
	_test.check(Settings.locked.is_empty(), "e destrava ao sair")
	_test.check(not _main.hud._run_box.visible and not _main._speedrun, "o cronometro some com o modo")


func _enter_fortress() -> bool:
	_main.input_override = _test.pilot.get_input
	await _test.wait(1.0)
	_runtime.warp(FORTRESS, 1, 10)
	var ok: bool = _test.check(await _test.pilot.wait_for_level(FORTRESS, 15.0, A), "chegou a WF")
	# Os textos de chegada, que o piloto fecha
	var quiet := 0
	while quiet < 45:
		await get_tree().physics_frame
		quiet = quiet + 1 if _runtime.get_ui_state().dialog_id < 0 else 0
	return ok


func _collect_star() -> void:
	if not await _enter_fortress():
		return
	var stars := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar")
	stars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.position.y > b.position.y)
	if _test.check(not stars.is_empty(), "estrela em cena"):
		_runtime.place_mario(stars[0].position + Vector3(0, 0.5, 0))


func _wait_menu(menu: int, seconds := 3.0) -> bool:
	for i in int(seconds * 30.0):
		await get_tree().physics_frame
		if _runtime.get_ui_state().menu == menu:
			return true
	return false


func _focused() -> String:
	var button := get_viewport().gui_get_focus_owner() as Button
	return button.text if button != null else ""


func _tap(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = PAD
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		await _test.wait(0.08)


func _shoot(suffix: String) -> void:
	await _test.wait(0.4)
	await _test.capture(_test.get_shot_path().replace(".png", "_solo_%s.png" % suffix))
