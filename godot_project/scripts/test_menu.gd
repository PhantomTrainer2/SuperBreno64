extends Node
## Tela inicial e lobby, percorridos so com um controle simulado.

const PAD := 0

var _test: Node
var _main: Main


func run(test: Node) -> void:
	_test = test
	_main = test.main
	var menu := _main.menu
	_main.controls.set_focused(true)
	_main.controls.add_pad(PAD, "Xbox Wireless Controller", "")
	Settings.nickname = "Breno"
	await _test.wait(1.0)
	_test.check(menu.visible and not _main.runtime.is_running(), "o jogo abre no menu, sem rodar o core")
	var sounds := MenuSounds._current
	_test.check(sounds.is_loaded() and sounds.is_music_playing(), "a musica do titulo toca no menu")
	_test.check(sounds.played.is_empty(), "abrir o menu nao toca efeito nenhum")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_test.check(_take_sounds() == [MenuSounds.Effect.SELECT], "mudar de opcao toca o som de selecao")
	await _tap(JOY_BUTTON_DPAD_UP)
	_test.check(_focus() == menu.primary, "o direcional anda pelas opcoes")
	await _shoot("title")

	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	_test.check(menu.page == StartMenu.Page.HOST, "A abre Criar Sala")
	_test.check(_take_sounds() == [MenuSounds.Effect.SELECT, MenuSounds.Effect.SELECT, MenuSounds.Effect.DECIDE], "A toca so o som de confirmar")
	await _tap(JOY_BUTTON_A)
	_test.check(menu._text_pad.visible, "A em um campo abre o teclado na tela")
	await _shoot("text_pad")
	await _tap(JOY_BUTTON_A)
	var strays := 0
	for direction: JoyButton in [JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_LEFT]:
		for i in 12:
			await _tap(direction)
			strays += int(not menu._text_pad.is_ancestor_of(_focus()))
	_test.check(strays == 0, "o direcional nunca sai do teclado (%d vezes)" % strays)
	await _tap(JOY_BUTTON_B)
	_test.check(not menu._text_pad.visible and menu._name_field.text == "BrenoA" and _focus() == menu._name_field, "letra digitada e teclado fechado")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_test.check(_focus() == menu._hero_row, "o foco desce para o personagem")
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _test.wait(0.4)
	_test.check(Settings.hero == Heroes.LUIGI and menu._host_color == PlayerColors.GREEN and menu.picker._previews[0].mario.hero == Heroes.LUIGI,
			"e a direita troca o Mario pelo Luigi, na cor dele")
	await _tap(JOY_BUTTON_DPAD_LEFT)
	_test.check(Settings.hero == Heroes.MARIO and menu._host_color == PlayerColors.RED, "e a esquerda volta")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_test.check(_focus() in menu.picker.cards, "o foco desce para as cores")
	menu.picker.cards[PlayerColors.RED].grab_focus()
	await _tap(JOY_BUTTON_DPAD_RIGHT)
	await _tap(JOY_BUTTON_A)
	await _shoot("host")
	_test.check(menu._host_color == PlayerColors.GREEN, "cor escolhida pelo controle")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	_test.check(_focus() == menu.primary, "o foco chega a Criar Sala")
	await _tap(JOY_BUTTON_A)
	await _test.wait(0.3)
	_test.check(menu.page == StartMenu.Page.LOBBY and _main.session.role == Session.Role.HOST, "sala criada")
	# Dois convidados de mentira, para ver as cores bloqueadas
	_main.session.players[77] = {name = "Wario Fã", color = PlayerColors.YELLOW, hero = Heroes.PEACH, playing = false}
	_main.session.players[78] = {name = "Amigo", color = PlayerColors.NONE, hero = Heroes.YOSHI, playing = false}
	_main.session.players_changed.emit()
	await _test.wait(0.3)
	_test.check(menu.picker.cards[PlayerColors.YELLOW].disabled and not menu.picker.cards[PlayerColors.RED].disabled,
			"a cor de outro jogador fica bloqueada")
	_main.session.request_color(PlayerColors.YELLOW)
	_test.check(_main.session.get_me().color == PlayerColors.GREEN, "nem o host toma a cor de outro")
	await _shoot("lobby")
	_test.check(_main.versus.save == 0 and menu._detail_row._label.text.begins_with("Save 1") and menu._detail_row._values.size() == 5,
			"o host escolhe um dos 4 saves: %s" % menu._detail_row._label.text)
	menu._detail_row.picked.emit(Versus.UNSAVED)
	_test.check(_main.versus.save == Versus.UNSAVED and menu._detail_row._label.text == "Novo, sem salvar", "ou comeca o co-op do zero")
	await _shoot("lobby_unsaved")
	menu.primary.pressed.emit()
	await _test.wait(1.5)
	_test.check(_main.runtime.has_mario() and _main.runtime.get_ui_state().stars == 0 and _main.get_meta(&"save_dir") == _main.save_dir + "_unsaved",
			"e joga fora dos saves")
	_test.check(_main.versus._rules.flags & SM64Runtime.RULE_SKIP_SAVE != 0, "sem perguntar se e para salvar")
	_main.quit_to_menu()
	await _test.wait(0.3)
	_test.check(menu.page == StartMenu.Page.TITLE and not _main.session.is_active(), "B sai da sala")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_A)
	_test.check(menu.page == StartMenu.Page.JOIN, "A abre Entrar na Sala")
	await _shoot("join")
	menu.fill_fields("Breno", 80, "127.0.0.1")
	menu.join_room()
	_test.check(not _main.session.is_active() and "1024" in menu._message.text, "porta invalida e recusada")
	_take_sounds()
	await _tap(JOY_BUTTON_B)
	_test.check(_take_sounds() == [MenuSounds.Effect.BACK], "B toca so o som de voltar")
	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_A)
	await _test.wait(1.5)
	_test.check(not MenuSounds._current.is_music_playing(), "a musica do menu para quando o jogo comeca")
	_test.check(not menu.visible and _main.runtime.is_running() and _main.runtime.has_mario(), "Jogar Solo comeca o jogo")
	_main.quit_to_menu()
	await _test.wait(0.5)
	_test.check(menu.visible and not _main.runtime.is_running(), "volta ao menu principal")
	_test.check(MenuSounds._current.is_music_playing(), "e a musica do titulo recomeca")
	menu.solo_chosen.emit()
	await _test.wait(1.0)
	_test.check(_main.runtime.is_running() and _main.runtime.has_mario(), "e comeca de novo")
	await _check_arrival()
	await _shoot("arrival")


func _take_sounds() -> Array:
	var played := MenuSounds._current.played.duplicate()
	MenuSounds._current.played.clear()
	return Array(played)


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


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
	await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % suffix))


## Um amigo entrando com o jogo em andamento nao pode travar quem ja joga.
func _check_arrival() -> void:
	_main._load_costumes(PlayerColors.MODELS)
	await _test.wait(2.0)
	for color in range(1, PlayerColors.COUNT):
		_test.mark()
		var start := Time.get_ticks_usec()
		var friend := RemotePlayer.new()
		_main.remotes.add_child(friend)
		friend.setup("Amigo", color)
		var spent := (Time.get_ticks_usec() - start) / 1000.0
		var info := _main.runtime.get_level_info()
		var state := PlayerState.decode(PlayerState.encode(PlayerState.read(_main.runtime, {}), _main.runtime, 1))
		state.model_position += Vector3(color * 1.5 - 3.0, 0.0, -1.5)
		friend.add_state(state)
		for i in 60:
			friend.animate(1.0 / 60.0, info)
			await get_tree().process_frame
		_test.check(_test.get_worst_frame() < 100.0, "%s chega sem travar (criado em %.1f ms, pior quadro %.1f ms)" % [
			PlayerColors.COSTUMES[color], spent, _test.get_worst_frame()])
