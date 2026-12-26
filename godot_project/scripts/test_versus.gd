extends MpTest
## Os modos de disputa neste PC, usados por tools/run_mp_test.ps1 -Mode race|hide|level.

const GROUNDS := 16
const FORTRESS := 24
const DESERT := 8
const CLOCK := 14
const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B
const Z := SM64Runtime.BUTTON_Z

var _versus: Versus


func run(test: Node) -> void:
	_prepare(test)
	_versus = _main.versus
	_versus.hide_seconds = 6.0
	_versus.round_seconds = 26.0
	if not await _connect_all():
		return
	for attempt in 40:
		if _session.get_me().color == _slot:
			break
		_session.request_color(_slot)
		await _test.wait(0.2)
	await _barrier("cores")
	match _test.get_option("mode", "race"):
		"race": await _run_race()
		"hide": await _run_hide()
		"level": await _run_level()
	if _slot == 0:
		# Sem o host, os avisos dos clientes entre si nao chegam
		await _test.wait(1.0)


# Pecas

## O host escolhe o modo no lobby e todos comecam juntos.
func _start(mode: Versus.Mode, detail := -1) -> void:
	var menu := _main.menu
	if _slot == 0:
		menu._pick_mode(mode)
		if detail >= 0:
			menu._pick_detail(detail)
	_test.check(await _until(func() -> bool: return _versus.mode == mode, 3.0) and menu._mode_row.index == mode,
			"todos veem o modo %s" % Versus.MODE_NAMES[mode])
	_test.check(menu.primary.disabled == (_slot > 0) and menu._mode_row._editable == (_slot == 0), "so o host escolhe e comeca")
	await _barrier("modo")
	if _slot == 0:
		await _shoot("lobby")
	await _barrier("lobby visto")
	if _slot == 0:
		menu.primary.pressed.emit()


func _wait_arrival(level: int) -> bool:
	var runtime := _main.runtime
	var ok := await _until(func() -> bool: return runtime.is_running() and runtime.has_mario() \
			and runtime.get_level_info().level_num == level and _versus._arrival == Versus.Arrival.DONE, 40.0)
	return _test.check(ok, "todos na fase %d" % level)


func _wait_phase(phase: Versus.Phase, seconds := 40.0) -> bool:
	return _test.check(await _until(func() -> bool: return _versus.phase == phase, seconds),
			"etapa %s" % Versus.Phase.keys()[phase])


func _check_apart() -> void:
	_test.check(await _until(func() -> bool: return _main.remotes.views.size() == 3, 10.0), "os outros 3 aparecem")
	await _test.wait(0.6)
	var closest := INF
	var here: int = _main.runtime.get_level_info().level_num
	for id: int in _main.remotes.views:
		var view := _main.remotes.views[id]
		if _session.states[id].level_num == here:
			_test.check(view.visible, "%s visivel" % _session.players[id].name)
			closest = minf(closest, view.position.distance_to(_main.mario.position))
	_test.check(closest > 0.8, "ninguem em cima de ninguem (%.1f m)" % closest)


func _get_health() -> int:
	return _main.runtime.get_ui_state().health


## Aperta os botoes ate a condicao valer.
func _press_until(buttons: int, condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		_test.pilot.press = buttons
		await _test.wait(0.15)
	return condition.call()


## O resultado aparece para todos, e o host leva a sala de volta ao lobby.
func _finish_match(shot: String) -> void:
	await _wait_phase(Versus.Phase.RESULTS)
	await _test.wait(0.5)
	_test.check(_main.hud._versus._results.visible, "resultado na tela")
	await _barrier("resultado " + shot)
	if _slot == 0:
		await _shoot("results_" + shot)
		await _test.wait(1.2)
		await _press_until(A, func() -> bool: return _versus.phase == Versus.Phase.LOBBY, 3.0)
	_test.check(await _until(func() -> bool: return _main.menu.visible and not _main.runtime.is_running(), 5.0)
			and _main.menu.page == StartMenu.Page.LOBBY and _session.players.size() == 4, "todos de volta ao lobby")
	await _test.wait(0.2)
	_test.check(MenuSounds._current.is_music_playing(), "com a musica do menu")
	await _barrier("lobby " + shot)


# Corrida

func _run_race() -> void:
	var runtime := _main.runtime
	await _start(Versus.Mode.RACE, 0)
	await _wait_arrival(GROUNDS)
	await _check_apart()
	if _versus.phase < Versus.Phase.RUNNING:
		var before: Vector3 = runtime.get_mario().position
		_test.pilot.press = A
		await _test.wait(0.4)
		_test.check(runtime.get_mario().position.distance_to(before) < 0.3 or _versus.phase == Versus.Phase.RUNNING,
				"parados ate a largada")
	var before := await _measure_volume(0.4)
	if _versus.phase == Versus.Phase.COUNTDOWN:
		await _wait_phase(Versus.Phase.RUNNING)
		var after := await _measure_volume(0.4)
		_test.check(after > before + 6.0, "o tiro de largada soa (de %.0f para %.0f dB)" % [before, after])
	await _wait_phase(Versus.Phase.RUNNING)
	_test.check(runtime.get_ui_state().stars == 0, "cada um comeca sem estrelas")
	await _barrier("largada")
	await _fight()
	await _collect_own_star()
	await _return_to_race()
	# Zerar o jogo leva horas: daqui em diante vale so o aviso de quem zerou
	if _slot == 2:
		_versus._push_score.rpc_id(Session.HOST_ID, _versus.scores.get(_session.get_my_id(), 0), true)
		await _test.wait(0.5)
		_test.check(_versus.phase == Versus.Phase.RUNNING, "longe do Bowser final o aviso nao vale")
		runtime.warp(Versus.LEVEL_FINAL_BOWSER, 1, 10)
		_test.check(await _test.pilot.wait_for_level(Versus.LEVEL_FINAL_BOWSER, 15.0, A), "no Bowser final")
		await _test.wait(0.5)
		_versus._push_score.rpc_id(Session.HOST_ID, _versus.scores.get(_session.get_my_id(), 0), true)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _find_player(2), "vence quem zera primeiro")
	await _finish_match("race")
	_test.check(not DirAccess.dir_exists_absolute(_main.save_dir), "o save de verdade nao foi tocado")
	if _slot == 0:
		_test.check(not _main.menu._detail_row.visible, "a proxima corrida tambem comeca do zero")


## O volume mais alto que sai para as caixas de som neste tempo, em dB.
func _measure_volume(seconds: float) -> float:
	var loudest := -80.0
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		loudest = maxf(loudest, AudioServer.get_bus_peak_volume_left_db(0, 0))
	return loudest


## Breno ataca Luisa: soco, pulo na cabeca e bundada.
func _fight() -> void:
	var runtime := _main.runtime
	var home: Vector3 = runtime.get_mario().position + Vector3.UP * 0.1
	if _slot > 1:
		await _barrier("lutou")
		return
	if _slot == 1:
		var health := _get_health()
		await _barrier("ringue", 2)
		for blow: Array in [["soco", 1], ["pulo na cabeca", 1], ["bundada", 3]]:
			var start: Vector3 = runtime.get_mario().position
			health = _get_health()
			await _barrier("pronta " + blow[0], 2)
			var hit := await _until(func() -> bool: return _get_health() < health, 8.0)
			await _test.wait(0.8)
			_test.check(hit and health - _get_health() == blow[1], "%s: perdeu %d de energia (era %d)" % [blow[0], health - _get_health(), blow[1]])
			_test.check(runtime.get_mario().position.distance_to(start) > 0.4, "e foi empurrada")
			# Espera a protecao depois do golpe passar e volta ao lugar
			await _test.wait(2.0)
			runtime.place_mario(home)
			await _test.wait(1.0)
			await _barrier("levou " + blow[0], 2)
		await _barrier("lutou")
		return
	await _barrier("ringue", 2)
	var rival := _find_player(1)
	for blow: String in ["soco", "pulo na cabeca", "bundada"]:
		await _barrier("pronta " + blow, 2)
		await _test.wait(0.4)
		var view := _main.remotes.views[rival]
		var health: int = _session.states[rival].health
		var struck := func() -> bool: return _session.states[rival].health < health
		if blow == "soco":
			# De frente para ela, a um passo
			var forward := _main.mario.basis.z * Vector3(1, 0, 1)
			runtime.place_mario(view.position - forward.normalized() * 0.9 + Vector3.UP * 0.1)
			await _test.wait(0.6)
			await _shoot("fight")
			_test.check(await _press_until(B, struck, 4.0), "soco acertou")
		else:
			runtime.place_mario(view.position + Vector3.UP * 4.0)
			if blow == "bundada":
				await _test.wait(0.1)
				_test.pilot.press = Z
			_test.check(await _until(struck, 3.0), "%s acertou" % blow)
		await _test.wait(0.5)
		runtime.place_mario(home)
		await _barrier("levou " + blow, 2)
	_test.check(_get_health() == 8, "quem ataca nao se machuca")
	await _barrier("lutou")


func _collect_own_star() -> void:
	var runtime := _main.runtime
	if _slot == 1:
		runtime.warp(FORTRESS, 1, 10)
		await _test.pilot.wait_for_level(FORTRESS, 15.0, A)
		await _test.wait(1.0)
		var stars := runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar")
		stars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.position.y > b.position.y)
		if _test.check(not stars.is_empty(), "estrela em cena"):
			runtime.place_mario(stars[0].position + Vector3(0, 0.5, 0))
	var luisa := _find_player(1)
	_test.check(await _until(func() -> bool: return _versus.scores.get(luisa, 0) == 1, 25.0), "placar: 1 estrela para Luisa")
	_test.check(runtime.get_ui_state().stars == int(_slot == 1), "e so para ela")
	await _test.wait(0.5)
	if _slot == 0:
		await _shoot("score")
	await _barrier("estrela")


## Wanda sai e volta com a corrida andando.
func _return_to_race() -> void:
	if _slot == 3:
		_main.quit_to_menu()
		await _test.wait(1.0)
		var menu := _main.menu
		menu._show_page(StartMenu.Page.JOIN)
		menu.fill_fields(NAMES[3], int(_test.get_option("port", "27115")), "127.0.0.1", CODE)
		menu.join_room()
		await _until(_session.is_active, 9.0)
		_session.request_color(3)
		_test.check(await _until(func() -> bool: return not menu.primary.disabled, 5.0) and menu.primary.text == "Entrar na Partida",
				"o lobby deixa voltar a corrida")
		menu.primary.pressed.emit()
		await _wait_arrival(GROUNDS)
		_test.check(_versus.phase == Versus.Phase.RUNNING and not _versus.is_locked(), "e ela volta jogando")
	else:
		await _until(func() -> bool: return _session.players.size() == 3, 5.0)
		_test.check(await _until(func() -> bool: return _versus.ids.size() == 4 and _main.remotes.views.size() == 3, 30.0),
				"quem saiu volta a corrida")
	await _test.wait(1.0)
	await _check_apart()
	await _barrier("volta")


# Corrida na fase

func _run_level() -> void:
	var runtime := _main.runtime
	# Tick Tock Clock: as cinco primeiras estrelas ja estao na fase
	await _start(Versus.Mode.LEVEL_RACE, 13)
	await _wait_arrival(CLOCK)
	await _check_apart()
	await _wait_phase(Versus.Phase.RUNNING)
	_test.check(runtime.get_location().act == 1 and _count_stars() == 1, "ato 1, com uma so estrela em cena")
	_test.check(_main.hud._versus._title.text == "Estrela 1 de 7", "objetivo na tela")
	if _slot == 0:
		await _shoot("start")
		_test.start_measuring()
		await _test.wait(4.0)
		_test.report_performance("Tick Tock Clock, 4 jogadores (e mais 3 instancias neste PC)")
	await _barrier("largada")
	if _slot == 1:
		for i in 2:
			await _take_star(i)
		# O resto do caminho e igual: pula para a de 100 moedas
		_jump_to_stage(6)
		await _test.wait(0.5)
		runtime.receive_hit(runtime.get_mario().position, SM64Runtime.FATAL_DAMAGE)
		await _test.wait(5.0)
		_test.check(await _until(func() -> bool: return runtime.has_mario() and _get_health() == 8 and _count_stars() == 0, 15.0),
				"ultima etapa: nenhuma estrela ate juntar 100 moedas")
		_test.check("100 moedas" in _main.hud._versus._subtitle.text and "100 moedas" in _main.hud._versus._notice.text, "e o jogo avisa")
		await _shoot("coins")
	var luisa := _find_player(1)
	_test.check(await _until(func() -> bool: return _versus.scores.get(luisa, 0) == 6, 60.0), "placar: Luisa com 6")
	if _slot != 1:
		_test.check(_versus.stage == 0 and _count_stars() == 1 and runtime.get_location().act == 1, "os outros seguem na primeira")
	await _barrier("quase", 4, 60.0)
	if _slot == 1:
		_jump_to_stage(7)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == luisa and _versus.scores[luisa] == 7, "vence quem pega as 7 primeiro")
	await _finish_match("level")
	await _end_from_pause()
	await _lose_seeker()


## O host encerra a partida pela pausa.
func _end_from_pause() -> void:
	if _slot == 0:
		_main.menu.primary.pressed.emit()
	await _wait_arrival(CLOCK)
	await _wait_phase(Versus.Phase.RUNNING)
	_test.check(_versus.stage == 0 and _versus.scores.values().all(func(score: int) -> bool: return score == 0), "nova partida, do zero")
	await _barrier("pausa")
	if _slot == 0:
		_test.pilot.press = SM64Runtime.BUTTON_START
		_test.check(await _until(_main.hud.pause.is_open, 3.0), "pausa aberta")
		_test.check(not _main.hud._versus._center.visible, "nada por cima da pausa")
		await _test.wait(0.5)
		await _shoot("pause")
		_test.check(_test.find_pause_button("Encerrar a partida") != null and _test.find_pause_button("Debug") == null and not _main.can_debug(),
				"a pausa da partida encerra, mas nao teleporta")
		_test.find_pause_button("Encerrar a partida").pressed.emit()
		await _test.wait(0.3)
		_test.check(_versus.phase == Versus.Phase.RUNNING, "encerrar pede confirmacao")
		_test.find_pause_button("Encerrar a partida").pressed.emit()
	_test.check(await _until(func() -> bool: return _versus.phase == Versus.Phase.LOBBY and _main.menu.visible, 5.0)
			and _session.players.size() == 4, "o host encerra e todos voltam ao lobby")
	await _barrier("encerrada")


## Wanda, sorteada, fecha o jogo durante a cacada.
func _lose_seeker() -> void:
	var wanda := _find_player(3)
	if _slot == 0:
		_main.menu._pick_mode(Versus.Mode.HIDE)
		_versus.start()
		_versus.seeker = wanda
		_versus._broadcast()
	await _until(func() -> bool: return _versus.phase == Versus.Phase.PICK and _versus.seeker == wanda, 5.0)
	await _barrier("wanda sorteada")
	if _slot == 3:
		_versus.pick_course(2)
	await _wait_arrival(FORTRESS)
	await _wait_phase(Versus.Phase.HIDING)
	await _barrier("wanda sai")
	if _slot == 3:
		await _test.wait(1.0) # O aviso da etapa precisa chegar aos outros antes
		_main.quit_to_menu()
		return
	await _wait_phase(Versus.Phase.RESULTS, 10.0)
	_test.check(await _until(func() -> bool: return _main.hud._versus._results.visible, 1.0) and _versus.winner == 0, "sem o cacador, a partida acaba")
	if _slot == 0:
		await _test.wait(2.0)
		await _press_until(A, func() -> bool: return _versus.phase == Versus.Phase.LOBBY, 3.0)
	_test.check(await _until(func() -> bool: return _main.menu.visible and _main.menu.page == StartMenu.Page.LOBBY, 6.0)
			and _session.players.size() == 3, "e os outros voltam ao lobby")
	await _barrier("fim", 3)


func _count_stars() -> int:
	return _main.runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar").size()


func _jump_to_stage(stage: int) -> void:
	var bytes := PackedByteArray()
	bytes.resize(Session.PROGRESS_SIZE)
	bytes[Session.PROGRESS_STARS + _versus.course - 1] = (1 << stage) - 1
	_main.runtime.merge_progress(bytes)


func _take_star(index: int) -> void:
	var runtime := _main.runtime
	var start: Vector3 = runtime.get_mario().position
	var stars := runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar")
	if not _test.check(stars.size() == 1, "estrela %d em cena" % (index + 1)):
		return
	runtime.place_mario(stars[0].position + Vector3(0, 0.3, 0))
	_test.check(await _until(func() -> bool: return _versus.stage == index + 1, 5.0), "pegou a estrela %d" % (index + 1))
	_test.check(await _until(func() -> bool: return runtime.has_mario() and runtime.get_location().act == index + 2 \
			and runtime.get_mario().action & Main.GROUP_MASK != Main.GROUP_CUTSCENE, 15.0), "e voltou com a proxima carregada")
	_test.check(runtime.get_level_info().level_num == CLOCK and runtime.get_ui_state().menu == SM64Runtime.MENU_NONE
			and runtime.get_mario().position.distance_to(start) < 6.0, "no comeco da mesma fase")
	await _test.wait(0.6)


# Esconde-esconde

func _run_hide() -> void:
	await _start(Versus.Mode.HIDE, 0)
	await _pick_course()
	await _hide()
	await _seek_with_audience()
	await _finish_match("escaped")
	await _barrier("segunda rodada")
	# De novo, agora com o cacador pegando todos
	if _slot == 0:
		_main.menu.primary.pressed.emit()
	await _pick_course()
	await _hide()
	if _versus.is_seeker():
		for id in _get_hiders():
			await _touch(id)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _versus.seeker and _versus.caught.size() == 3, "o cacador vence quando pega todos")
	await _finish_match("caught")


func _get_hiders() -> Array[int]:
	return _versus.ids.filter(func(id: int) -> bool: return id != _versus.seeker)


func _pick_course() -> void:
	await _wait_phase(Versus.Phase.PICK)
	await _until(func() -> bool: return _main.menu.page == StartMenu.Page.PICK, 2.0)
	_test.check(_versus.seeker in _versus.ids and _main.menu.page == StartMenu.Page.PICK, "cacador sorteado: %s%s" % [
		_session.players[_versus.seeker].name, " (eu)" if _versus.is_seeker() else ""])
	await _barrier("sorteio")
	await _shoot("pick_hunter" if _versus.is_seeker() else "pick_waiting")
	await _barrier("sorteio visto")
	if _versus.is_seeker():
		_versus.pick_course(8)
	await _until(func() -> bool: return _main.runtime.is_running(), 10.0)
	_test.check(_versus.course == 8, "todos vao para a fase do cacador")


func _hide() -> void:
	var runtime := _main.runtime
	await _wait_arrival(DESERT)
	await _wait_phase(Versus.Phase.HIDING)
	_test.check(_count_stars() == 0, "sem estrelas na fase")
	await _test.wait(0.6)
	var start: Vector3 = runtime.get_mario().position
	if _versus.is_seeker():
		_test.check(_main.hud._versus._black.visible and _main.remotes.names_hidden, "tela preta para o cacador")
		_test.pilot.press = A
		await _test.wait(0.5)
		_test.check(runtime.get_mario().position.distance_to(start) < 0.3, "e ele esta congelado")
		await _shoot("blind")
	else:
		_test.check(not _main.hud._versus._black.visible, "os outros veem a fase")
		var index := _get_hiders().find(_session.get_my_id())
		await _test.pilot.follow([Vector2(start.x - 6.0 + index * 6.0, start.z - 6.0)], 3.0)
		var walked: float = runtime.get_mario().position.distance_to(start)
		_test.check(walked > 4.0, "e podem se mexer (%.1f m)" % walked)
		await _shoot("hider")
	await _wait_phase(Versus.Phase.RUNNING)


func _touch(id: int) -> void:
	# So agora, de olhos abertos, o cacador recebe onde os outros estao
	await _until(func() -> bool: return id in _main.remotes.views and _main.remotes.views[id].position != Vector3.ZERO, 2.0)
	var view := _main.remotes.views[id]
	_main.runtime.place_mario(view.position + Vector3(0.5, 0.2, 0))
	_test.check(await _until(func() -> bool: return id in _versus.caught, 3.0), "pegou %s" % _session.players[id].name)


## O primeiro pego assiste, inclusive quando o cacador entra na piramide; o ultimo escapa.
func _seek_with_audience() -> void:
	var runtime := _main.runtime
	var hiders := _get_hiders()
	var me := _session.get_my_id()
	if _versus.is_seeker():
		await _test.wait(0.5)
		await _touch(hiders[0])
		await _barrier("plateia")
		_test.check(not _main.remotes.views[hiders[0]].visible, "quem foi pego some")
		runtime.warp(DESERT, 2, 10)
		await _until(func() -> bool: return runtime.get_level_info().area_index == 2 and runtime.has_mario(), 10.0)
		await _barrier("piramide")
		runtime.warp(DESERT, 1, 10)
		await _until(func() -> bool: return runtime.get_level_info().area_index == 1 and runtime.has_mario(), 10.0)
		await _test.wait(1.0)
		await _touch(hiders[1])
	elif me == hiders[0]:
		_test.check(await _until(func() -> bool: return _versus.is_caught(), 10.0), "fui pego")
		_test.check(await _until(func() -> bool: return runtime.has_mario() and runtime.get_mario().action == Versus.ACT_DISAPPEARED, 8.0),
				"o Mario morre e sai de cena")
		await _test.wait(0.5)
		_test.check(_versus.watched == _versus.seeker and _get_camera_error() < 3.0, "assistindo ao cacador, pela camera dele")
		await _shoot("watching")
		await _barrier("plateia")
		_test.check(await _until(func() -> bool: return runtime.get_level_info().area_index == 2 and _get_camera_error() < 3.0, 12.0),
				"a plateia vai junto para dentro da piramide")
		await _shoot("pyramid")
		await _press_until(A, func() -> bool: return _versus.watched != _versus.seeker, 3.0)
		_test.check(_versus.watched in hiders and _versus.watched != me, "A troca de jogador")
		await _barrier("piramide")
		_test.check(await _until(func() -> bool: return runtime.get_level_info().area_index == 1 and _get_camera_error() < 3.0, 12.0),
				"e volta para quem ficou fora")
	else:
		await _barrier("plateia")
		_test.check(await _until(func() -> bool: return not _main.remotes.views[hiders[0]].visible, 4.0), "quem foi pego some")
		await _barrier("piramide")
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.caught.size() == 2 and _versus.winner == 0, "o tempo acaba e os escondidos vencem")


## Distancia entre a camera desta tela e a de quem e assistido.
func _get_camera_error() -> float:
	var state: Dictionary = _session.states.get(_versus.watched, {})
	return _main.camera.position.distance_to(state.camera.origin) if state.get("has_camera", false) else INF
