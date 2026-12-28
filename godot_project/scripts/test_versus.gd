extends MpTest
## Os modos de disputa neste PC, usados por tools/run_mp_test.ps1 -Mode race|hide|level|prop,
## e o Cappy entre amigos do co-op, com -Mode cap.

const GROUNDS := 16
const FORTRESS := 24
const DESERT := 8
const BATTLEFIELD := 9
const CLOCK := 14
const RAINBOW := 15
const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B
const Z := SM64Runtime.BUTTON_Z

var _versus: Versus


func run(test: Node) -> void:
	_prepare(test)
	_versus = _main.versus
	_versus.hide_seconds = 6.0
	_versus.round_seconds = 40.0
	if not await _connect_all():
		return
	for attempt in 40:
		if _session.get_me().color == _slot:
			break
		_session.request_color(_slot)
		await _test.wait(0.2)
	await _barrier("cores")
	var mode: String = _test.get_option("mode", "race")
	# Na corrida o piloto visita fases como quem joga; nos outros, a partida cuida das placas
	_test.pilot.closing_dialogs = mode == "race"
	match mode:
		"race": await _run_race()
		"hide": await _run_hide()
		"level": await _run_level()
		"courses": await _run_courses()
		"death": await _run_death()
		"prop": await _run_prop()
		"cap": await _run_cap()
		"castle": await _run_castle()
	# O ultimo aviso de cada um ainda precisa sair, e sem o host os dos clientes entre si nao chegam
	await _test.wait(1.5 if _slot == 0 else 0.5)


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
	_test.check(await _until(func() -> bool: return _main.remotes.views.size() == _count - 1, 10.0), "todos os outros aparecem")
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
			and _main.menu.page == StartMenu.Page.LOBBY and _session.players.size() == _count, "todos de volta ao lobby")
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
	var champion := mini(2, _count - 1)
	if _slot == champion:
		_versus._push_score.rpc_id(Session.HOST_ID, _versus.scores.get(_session.get_my_id(), 0), true)
		await _test.wait(0.5)
		_test.check(_versus.phase == Versus.Phase.RUNNING, "longe do Bowser final o aviso nao vale")
		runtime.warp(Versus.LEVEL_FINAL_BOWSER, 1, 10)
		_test.check(await _test.pilot.wait_for_level(Versus.LEVEL_FINAL_BOWSER, 15.0, A), "no Bowser final")
		await _test.wait(0.5)
		_versus._push_score.rpc_id(Session.HOST_ID, _versus.scores.get(_session.get_my_id(), 0), true)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _find_player(champion), "vence quem zera primeiro")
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


## O ultimo sai e volta com a corrida andando.
func _return_to_race() -> void:
	var last := _count - 1
	if _slot == last:
		await _test.wait(0.5) # O ultimo aviso ainda precisa sair
		_main.quit_to_menu()
		await _test.wait(1.0)
		var menu := _main.menu
		menu._show_page(StartMenu.Page.JOIN)
		menu.fill_fields(NAMES[last], int(_test.get_option("port", "27115")), "127.0.0.1", CODE)
		menu.join_room()
		await _until(_session.is_active, 9.0)
		_session.request_color(last)
		_test.check(await _until(func() -> bool: return not menu.primary.disabled, 5.0) and menu.primary.text == "Entrar na Partida",
				"o lobby deixa voltar a corrida")
		menu.primary.pressed.emit()
		await _wait_arrival(GROUNDS)
		_test.check(_versus.phase == Versus.Phase.RUNNING and not _versus.is_locked(), "e volta jogando")
	else:
		await _until(func() -> bool: return _session.players.size() == last, 5.0)
		_test.check(await _until(func() -> bool: return _versus.ids.size() == _count and _main.remotes.views.size() == last, 30.0),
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
		_test.report_performance("Tick Tock Clock, %d jogadores, todos neste PC" % _count)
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
	await _barrier("quase", _count, 60.0)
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
		_main.menu._pick_detail(0) # Esta fase recebe com uma placa
		_main.menu.primary.pressed.emit()
	await _wait_arrival(BATTLEFIELD)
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
			and _session.players.size() == _count, "o host encerra e todos voltam ao lobby")
	await _barrier("encerrada")


## O ultimo, sorteado, fecha o jogo durante a cacada.
func _lose_seeker() -> void:
	var last := _find_player(_count - 1)
	if _slot == 0:
		_main.menu._pick_mode(Versus.Mode.HIDE)
		_versus.start()
		_versus.seeker = last
		_versus._broadcast()
	await _until(func() -> bool: return _versus.phase == Versus.Phase.PICK and _versus.seeker == last, 5.0)
	await _barrier("ultimo sorteado")
	if _slot == _count - 1:
		_versus.pick_course(2)
	await _wait_arrival(FORTRESS)
	await _wait_phase(Versus.Phase.HIDING)
	await _barrier("ultimo sai")
	if _slot == _count - 1:
		await _test.wait(1.0) # O aviso da etapa precisa chegar aos outros antes
		_main.quit_to_menu()
		return
	await _wait_phase(Versus.Phase.RESULTS, 10.0)
	_test.check(await _until(func() -> bool: return _main.hud._versus._results.visible, 1.0) and _versus.winner == 0, "sem o cacador, a partida acaba")
	if _slot == 0:
		await _test.wait(2.0)
		await _press_until(A, func() -> bool: return _versus.phase == Versus.Phase.LOBBY, 3.0)
	_test.check(await _until(func() -> bool: return _main.menu.visible and _main.menu.page == StartMenu.Page.LOBBY, 6.0)
			and _session.players.size() == _count - 1, "e os outros voltam ao lobby")
	await _barrier("fim", _count - 1)


func _count_stars() -> int:
	return _main.runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar").size()


func _jump_to_stage(stage: int) -> void:
	var bytes := PackedByteArray()
	bytes.resize(_main.runtime.get_progress().size())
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


# Todas as fases

## Em cada um dos 17 lugares, todos chegam sozinhos e o cacador ve a contagem.
func _run_courses() -> void:
	await _start(Versus.Mode.HIDE, 0)
	var courses: Array = range(1, Versus.count_courses(_versus.mode) + 1)
	if _test.get_option("only", "") != "":
		courses = Array(_test.get_option("only", "").split(",")).map(func(number: String) -> int: return int(number))
	for course: int in courses:
		var key := "fase %d " % course
		if course != courses[0] and _slot == 0:
			_main.menu.primary.pressed.emit()
		await _until(func() -> bool: return _versus.phase == Versus.Phase.PICK, 5.0)
		await _barrier(key + "sorteio")
		if _versus.is_seeker():
			_versus.pick_course(course)
		var start := Time.get_ticks_msec()
		var ok := await _until(func() -> bool: return _versus.phase == Versus.Phase.HIDING, 45.0)
		var seconds := (Time.get_ticks_msec() - start) / 1000.0
		_test.check(ok and seconds < 12.0, "%s: todos chegaram em %.1f s" % [Versus.get_course_names(_versus.mode)[course - 1], seconds])
		await _test.wait(0.5)
		_test.check(_main.runtime.get_ui_state().dialog_id < 0, "sem placa aberta")
		if _versus.is_seeker():
			_check_blind_countdown()
		await _barrier(key + "vista")
		if _slot == 0:
			_versus.return_to_lobby()
		await _until(func() -> bool: return _versus.phase == Versus.Phase.LOBBY and not _main.runtime.is_running(), 5.0)
		await _barrier(key + "fim")


# Prop Hunt

## Um para cada escondido: arvore, placa e caixa
const PROPS: Array[StringName] = [&"bhvTree", &"bhvMessagePanel", &"bhvBreakableBoxSmall"]

var _heading := Vector2.ZERO
var _buttons := 0
var _transform := false
var _free := false
## Com a camera solta: para onde ela voa, e quanto sobe
var _fly := Vector3.ZERO


## Os escondidos copiam objetos, e o cacador precisa atacar o certo.
func _run_prop() -> void:
	var runtime := _main.runtime
	_versus.hide_seconds = 12.0
	_versus.round_seconds = 60.0
	await _start(Versus.Mode.PROP_HUNT, 0)
	_versus.round_seconds = 60.0
	await _pick_course(1)
	await _wait_arrival(BATTLEFIELD)
	await _wait_phase(Versus.Phase.HIDING, 12.0)
	_main.input_override = _get_input
	var hiders := _get_hiders()
	var me := _session.get_my_id()
	if me in hiders:
		_test.check(await _until(func() -> bool: return "objeto" in _main.hud._versus._subtitle.text, 1.0), "a dica do botao: %s" % _main.hud._versus._subtitle.text)
		await _disguise(PROPS[hiders.find(me)])
		await _check_free_camera("free_camera")
	_test.check(_versus._rules.flags & SM64Runtime.RULE_NO_COINS, "sem moedas na fase")
	_free = _versus.is_seeker()
	await _wait_phase(Versus.Phase.RUNNING)
	await _test.wait(0.5)
	for id in hiders:
		if id != me:
			var view := _main.remotes.views[id]
			_test.check(await _until(func() -> bool: return not view.mario._look.is_empty() and not view.mario.model.visible, 3.0),
					"%s aparece como objeto: %s" % [_session.players[id].name, view.mario._look])
	if me in hiders:
		await _shoot("disguised")
	await _barrier("disfarcados")
	await _check_whistles()
	_test.check(not _versus.is_camera_free, "o cacador nao solta a camera")
	if _versus.is_seeker():
		var view := _main.remotes.views[hiders[0]]
		runtime.place_mario(view.position + Vector3(1.0, 0.3, 0))
		await _test.wait(1.2)
		_test.check(_versus.caught.is_empty(), "encostar nao pega ninguem")
		await _shoot("near")
		await _attack_wrong_object()
		for id in hiders:
			await _attack(id)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _versus.seeker and _versus.caught.size() == _count - 1, "atacou todos: o cacador vence")
	_test.check(await _until(func() -> bool: return _versus.disguise.is_empty(), 1.0), "o disfarce acaba com a partida")
	_main.input_override = _test.pilot.get_input
	await _finish_match("prop_end")


func _get_input(runtime: SM64Runtime) -> Dictionary:
	if runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = A if Engine.get_physics_frames() % 12 == 0 else 0}
	var basis := runtime.get_camera_transform(1.0).basis
	var world := Vector3(_heading.x, 0, _heading.y)
	var input := {stick = Vector2(world.dot(basis.x), -world.dot(basis.z)).limit_length(1.0), buttons = _buttons, transform = _transform}
	if _versus.is_camera_free:
		input.stick = Vector2(_fly.x, _fly.y)
		input.lift = _fly.z
	input.free = _free
	_free = false
	_transform = false
	return input


## Quem se esconde solta a camera, voa e volta, sem sair do lugar.
func _check_free_camera(shot: String) -> void:
	var runtime := _main.runtime
	var before := _main.input_override
	_main.input_override = _get_input
	var place: Vector3 = runtime.get_mario().position
	_test.check("câmera livre" in _main.hud._versus._subtitle.text, "a dica da camera livre")
	_free = true
	_test.check(await _until(func() -> bool: return _versus.is_camera_free, 1.0), "a camera se solta")
	var from := _main.camera.position
	var forward := -_main.camera.basis.z
	_fly = Vector3(0, 1, 0)
	await _test.wait(0.7)
	_fly = Vector3(0, 0, 1)
	var ahead := (_main.camera.position - from).dot(forward)
	var height := _main.camera.position.y
	await _test.wait(0.7)
	_fly = Vector3.ZERO
	_test.check(ahead > 5.0 and _main.camera.position.y > height + 3.0, "voa para a frente (%.1f m) e sobe (%.1f m)" % [ahead, _main.camera.position.y - height])
	_test.check(runtime.get_mario().position.distance_to(place) < 0.3, "e o personagem nao sai do lugar")
	_test.check("voltar" in _main.hud._versus._subtitle.text, "a dica de voltar")
	await _shoot(shot)
	_free = true
	await _test.wait(0.3)
	_test.check(not _versus.is_camera_free and _main.camera.position.distance_to(place) < 25.0, "de novo, a camera volta")
	_main.input_override = before


## Cada escondido assobia, e todos ouvem de onde ele esta.
func _check_whistles() -> void:
	var heard: Dictionary[int, int] = {}
	var places: Dictionary[int, float] = {}
	var listen := func(id: int) -> void:
		heard[id] = heard.get(id, 0) + 1
		for sound: Node in _main.get_children():
			if sound is Whistle and id in _main.remotes.views:
				places[id] = minf(places.get(id, INF), sound.position.distance_to(_main.remotes.views[id].position))
	_versus.whistled.connect(listen, CONNECT_DEFERRED)
	_versus.whistle_scale = 0.08
	_versus._next_whistles.clear()
	var all := func() -> bool: return _get_hiders().all(func(id: int) -> bool: return heard.get(id, 0) >= 2)
	_test.check(await _until(all, 9.0), "todos os escondidos assobiam: %s" % heard)
	_test.check(_versus.seeker not in heard, "o cacador nao")
	_test.check(places.values().all(func(distance: float) -> bool: return distance < 2.5), "e o som sai de onde estao: %s" % places)
	_versus.whistled.disconnect(listen)
	_versus.whistle_scale = 1.0
	_versus._next_whistles.clear()
	await _barrier("assobios %s" % _versus.mode)


func _find_object(behavior: StringName) -> Dictionary:
	var here: Vector3 = _main.runtime.get_mario().position
	var best := {}
	for object: Dictionary in _main.runtime.get_objects():
		if object.behavior == behavior and (best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position)):
			best = object
	return best


func _disguise(behavior: StringName) -> void:
	var object := _find_object(behavior)
	if not _test.check(not object.is_empty(), "%s na fase" % behavior):
		return
	_main.runtime.place_mario(object.position + Vector3(1.6, 0.3, 0))
	await _test.wait(0.6)
	_transform = true
	_test.check(await _until(func() -> bool: return not _versus.disguise.is_empty(), 1.0), "copiou %s" % _versus.disguise)
	await _test.wait(0.3)
	_test.check(not _main.mario.model.visible and "disfarce" in _main.hud._versus._subtitle.text, "e o Mario some: %s" % _main.hud._versus._subtitle.text)
	_transform = true
	await _test.wait(0.3)
	_test.check(_versus.disguise.is_empty() and _main.mario.model.visible, "de novo, volta a ser o Mario")
	_transform = true
	await _test.wait(0.3)
	_test.check(not _versus.disguise.is_empty(), "e se disfarca outra vez")


## Socar um objeto de verdade custa uma fatia de energia.
func _attack_wrong_object() -> void:
	var health := _get_health()
	for attempt in 3:
		var object := _find_lonely_object()
		_main.runtime.place_mario(object.position + Vector3(0, 0.2, 1.1))
		await _punch_towards(func() -> Vector3: return object.position, func() -> bool: return _get_health() < health, 2.5)
		if _get_health() < health:
			break
	_test.check(_get_health() == health - 1, "atacar o objeto errado custa energia: %d de %d" % [_get_health(), health])
	_test.check(_versus.caught.is_empty(), "sem pegar ninguem")


## Uma arvore longe de todos os escondidos.
func _find_lonely_object() -> Dictionary:
	var best := {}
	var best_distance := 0.0
	for object: Dictionary in _main.runtime.get_objects():
		if object.behavior != &"bhvTree":
			continue
		var distance := INF
		for id in _get_hiders():
			distance = minf(distance, _main.remotes.views[id].position.distance_to(object.position))
		if distance > best_distance:
			best = object
			best_distance = distance
	return best


func _attack(id: int) -> void:
	var view := _main.remotes.views[id]
	# Um dos lados pode ser uma ladeira
	for side: Vector3 in [Vector3(0, 0.2, 1.2), Vector3(0, 0.2, -1.2), Vector3(1.2, 0.2, 0), Vector3(-1.2, 0.2, 0)]:
		_main.runtime.place_mario(view.position + side)
		await _punch_towards(func() -> Vector3: return view.position, func() -> bool: return id in _versus.caught, 3.5)
		if id in _versus.caught:
			break
	_test.check(id in _versus.caught, "atacou %s, que foi pego" % _session.players[id].name)


func _punch_towards(target: Callable, condition: Callable, seconds: float) -> void:
	await _test.wait(0.4)
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		var away: Vector3 = target.call() - _main.runtime.get_mario().position
		_heading = Vector2(away.x, away.z).normalized() * 0.5
		await _wait_ticks(4)
		_heading = Vector2.ZERO
		# Com a movimentacao classica, o botao de transformar tambem ataca
		_transform = true
		await _wait_ticks(12)
	_heading = Vector2.ZERO


func _wait_ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


# O Cappy entre amigos

const ACT_CAP_BOUNCE := 0x01000891

var _bounces := 0


func _run_cap() -> void:
	var runtime := _main.runtime
	_main.menu.primary.pressed.emit()
	_test.check(await _until(func() -> bool: return runtime.is_running() and runtime.has_mario() and _main.remotes.views.size() == _count - 1, 25.0),
			"todos no jardim")
	# Um de cada jeito: o host moderno, o seguinte classico...
	Settings.modern_movement = _slot % 2 == 0
	_main.input_override = _get_input
	# Em roda, ao alcance do Cappy uns dos outros
	var place := Vector2.from_angle(_slot * TAU / _count) * 1.9
	# O jardim de uma hackrom e outro: la, em volta de onde ela comeca
	var center: Vector3 = Vector3(-13.3, 3.0, 39.0) if _test.get_option("rom", "") == "" else runtime.get_mario().position + Vector3(0, 0.5, 0)
	runtime.place_mario(center + Vector3(place.x, 0, place.y))
	await _test.wait(1.5)
	await _barrier("lugares")
	for thrower in _count:
		if thrower % 2:
			continue
		var target := (thrower + 1) % _count
		_bounces = 0
		await _barrier("vez de %d" % thrower)
		if _slot == thrower:
			var view := _main.remotes.views[_find_player(target)]
			var away := view.position - (runtime.get_mario().position as Vector3)
			_heading = Vector2(away.x, away.z).normalized()
			await _wait_ticks(2)
			_buttons = B
			await _wait_ticks(4)
			_heading = Vector2.ZERO
			await _wait_ticks(10)
			_buttons = 0
			await _test.wait(1.5)
		elif _slot == target:
			_test.check(await _until(func() -> bool: return runtime.get_mario().action == ACT_CAP_BOUNCE, 4.0),
					"o Cappy de um amigo faz pular, no movimento %s" % ("moderno" if Settings.modern_movement else "classico"))
			await _test.wait(0.2)
			_test.check(_main.mario.get_clip() == &"JumpCapCatchCommon", "com a animacao: %s" % _main.mario.get_clip())
			await _shoot("bounce")
		else:
			var view := _main.remotes.views[_find_player(thrower)]
			_test.check(await _until(func() -> bool: return view.mario._cappy.visible, 4.0), "o Cappy dele aparece para os outros")
			await _test.wait(1.0)
			_test.check(runtime.get_mario().action != ACT_CAP_BOUNCE, "e nao mexe com quem nao foi acertado")
		await _barrier("fim da vez de %d" % thrower)
	_test.check(_get_health() == 8, "sem dano")


# Esconde-esconde

func _run_hide() -> void:
	await _start(Versus.Mode.HIDE, 0)
	await _pick_course(8)
	await _hide(DESERT)
	await _seek_with_audience()
	await _finish_match("escaped")
	await _barrier("segunda rodada")
	# De novo, agora com o cacador pegando todos
	if _slot == 0:
		_main.menu.primary.pressed.emit()
	await _pick_course(1)
	await _hide(BATTLEFIELD)
	if _versus.is_seeker():
		for id in _get_hiders():
			await _touch(id)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _versus.seeker and _versus.caught.size() == _count - 1, "o cacador vence quando pega todos")
	await _finish_match("caught")


## Quem morre nao volta para a fase: o cacador perde a partida e o escondido conta como pego.
func _run_death() -> void:
	var runtime := _main.runtime
	await _start(Versus.Mode.HIDE, 0)
	await _pick_course(2)
	await _hide(FORTRESS)
	await _check_no_exit()
	if _versus.is_seeker():
		runtime.receive_hit(runtime.get_mario().position, SM64Runtime.FATAL_DAMAGE)
	await _wait_phase(Versus.Phase.RESULTS, 5.0)
	_test.check(_versus.winner == 0 and _versus.dead == [_versus.seeker], "o cacador morreu: os escondidos vencem na hora")
	await _finish_match("hunter_died")
	await _barrier("segunda morte")

	if _slot == 0:
		_main.menu.primary.pressed.emit()
	await _pick_course(15)
	await _wait_arrival(RAINBOW)
	await _wait_phase(Versus.Phase.HIDING, 12.0)
	var hiders := _get_hiders()
	var me := _session.get_my_id()
	await _barrier("no arco-iris")
	if me == hiders[0]:
		runtime.place_mario(runtime.get_mario().position + Vector3(0, 0.5, 0) + Vector3(25, 0, 25))
	_test.check(await _until(func() -> bool: return hiders[0] in _versus.dead and hiders[0] in _versus.caught, 12.0),
			"quem cai no vazio conta como pego, mesmo antes da cacada")
	if hiders.size() > 1:
		if me == hiders[0]:
			_test.check(await _until(func() -> bool: return _versus.is_spectating() and runtime.has_mario() \
					and runtime.get_mario().action == Versus.ACT_DISAPPEARED, 6.0), "e passa a assistir")
		await _wait_phase(Versus.Phase.RUNNING)
		await _test.wait(1.0)
		_test.check(_versus.phase == Versus.Phase.RUNNING, "a partida segue para os outros")
		await _barrier("segue")
		if me in hiders.slice(1):
			runtime.receive_hit(runtime.get_mario().position, SM64Runtime.FATAL_DAMAGE)
	await _wait_phase(Versus.Phase.RESULTS, 8.0)
	_test.check(_versus.winner == _versus.seeker and _versus.dead.size() == hiders.size() and _versus.seeker not in _versus.dead,
			"morreram todos: o cacador vence")
	await _finish_match("hiders_died")


# O castelo e o jardim

const CASTLE := 6
const CASTLE_DOOR := Vector3(-10.23, 5.12, -10.74)


## Esconde-esconde dentro do castelo e Prop Hunt no jardim, dos dois sem saida.
func _run_castle() -> void:
	var runtime := _main.runtime
	await _start(Versus.Mode.HIDE, 0)
	await _pick_course(Versus.COURSE_LEVELS.size() + 1)
	_main.input_override = _get_input
	await _arrive_closed(CASTLE)
	var me := _session.get_my_id()
	if not _versus.is_seeker():
		await _shoot("castle")
		_test.check(await _go_upstairs(), "a porta com chave esta aberta, e la em cima ainda e a partida")
		_test.check(not _versus.has_died(), "trocar de andar nao conta como morte")
		await _shoot("upstairs")
	await _wait_phase(Versus.Phase.RUNNING)
	await _barrier("la em cima")
	if _versus.is_seeker():
		_test.check(await _go_upstairs(), "o cacador tambem sobe")
		await _shoot("castle_hunter")
		for id in _get_hiders():
			await _touch(id)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _versus.seeker and _versus.dead.is_empty(), "o cacador pega todos no castelo")
	_main.input_override = _test.pilot.get_input
	await _finish_match("castle_end")
	await _barrier("agora o jardim")

	if _slot == 0:
		_main.menu._pick_mode(Versus.Mode.PROP_HUNT)
	await _until(func() -> bool: return _versus.mode == Versus.Mode.PROP_HUNT, 3.0)
	await _barrier("prop hunt")
	if _slot == 0:
		_main.menu.primary.pressed.emit()
	await _pick_course(Versus.COURSE_LEVELS.size() + 2)
	_main.input_override = _get_input
	await _arrive_closed(GROUNDS)
	var hiders := _get_hiders()
	if me in hiders:
		await _disguise([&"bhvMessagePanel", &"bhvDoorWarp", &"bhvMessagePanel"][hiders.find(me)])
		await _shoot("garden_%d" % hiders.find(me))
	await _wait_phase(Versus.Phase.RUNNING)
	await _test.wait(0.5)
	await _barrier("escondidos no jardim")
	if _versus.is_seeker():
		for id in hiders:
			await _attack(id)
	await _wait_phase(Versus.Phase.RESULTS)
	_test.check(_versus.winner == _versus.seeker and _versus.dead.is_empty(), "e no jardim tambem")
	_main.input_override = _test.pilot.get_input
	await _finish_match("garden_end")


func _arrive_closed(level: int) -> void:
	await _wait_arrival(level)
	await _wait_phase(Versus.Phase.HIDING, 12.0)
	await _test.wait(0.3)
	_test.check(_versus._rules.flags & SM64Runtime.RULE_CLOSED and _count_stars() == 0, "sem saida e sem estrelas")
	_test.check(_main.runtime.get_ui_state().dialog_id < 0, "sem placa aberta")


func _go_upstairs() -> bool:
	var runtime := _main.runtime
	runtime.place_mario(CASTLE_DOOR + Vector3(0, 0.3, 3.0))
	await _test.wait(0.6)
	_heading = Vector2(0, -0.8)
	var ok := await _until(func() -> bool: return runtime.get_level_info().area_index == 2 and runtime.has_mario(), 8.0)
	_heading = Vector2.ZERO
	await _test.wait(2.5)
	return ok


func _check_no_exit() -> void:
	if not _versus.is_seeker():
		return
	_test.pilot.press = SM64Runtime.BUTTON_START
	_test.check(await _until(_main.hud.pause.is_open, 3.0), "pausa aberta")
	await _test.wait(0.4)
	_test.check(_test.find_pause_button("Continuar") != null and _test.find_pause_button("Sair da fase") == null, "sem Sair da fase")
	_main._close_pause(false)
	await _until(func() -> bool: return not _main.hud.pause.is_open(), 3.0)
	await _test.wait(0.3)


func _get_hiders() -> Array[int]:
	return _versus.ids.filter(func(id: int) -> bool: return id != _versus.seeker)


func _pick_course(course: int) -> void:
	await _wait_phase(Versus.Phase.PICK)
	await _until(func() -> bool: return _main.menu.page == StartMenu.Page.PICK, 2.0)
	_test.check(_versus.seeker in _versus.ids and _main.menu.page == StartMenu.Page.PICK, "cacador sorteado: %s%s" % [
		_session.players[_versus.seeker].name, " (eu)" if _versus.is_seeker() else ""])
	await _barrier("sorteio")
	await _shoot("pick_hunter" if _versus.is_seeker() else "pick_waiting")
	await _barrier("sorteio visto")
	if _versus.is_seeker():
		_versus.pick_course(course)
	await _until(func() -> bool: return _main.runtime.is_running(), 10.0)
	_test.check(_versus.course == course, "todos vao para a fase do cacador")


func _hide(level: int) -> void:
	var runtime := _main.runtime
	await _wait_arrival(level)
	await _wait_phase(Versus.Phase.HIDING, 12.0)
	_test.check(_count_stars() == 0, "sem estrelas na fase")
	await _test.wait(0.6)
	var start: Vector3 = runtime.get_mario().position
	if _versus.is_seeker():
		_test.check(_main.hud._versus._black.visible and _main.remotes.names_hidden, "tela preta para o cacador")
		_check_blind_countdown()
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
	if not _versus.is_seeker() and level == DESERT:
		await _check_free_camera("hide_camera")
	await _barrier("camera %d" % level)
	if level == DESERT:
		await _check_whistles()


func _touch(id: int) -> void:
	# So agora, de olhos abertos, o cacador recebe onde os outros estao
	await _until(func() -> bool: return id in _main.remotes.views and _main.remotes.views[id].position != Vector3.ZERO, 2.0)
	var view := _main.remotes.views[id]
	_main.runtime.place_mario(view.position + Vector3(0.5, 0.2, 0))
	_test.check(await _until(func() -> bool: return id in _versus.caught, 3.0), "pegou %s" % _session.players[id].name)


## O cacador ve quanto falta para poder sair.
func _check_blind_countdown() -> void:
	var hud := _main.hud._versus
	_test.check(hud._center.is_visible_in_tree() and hud._center_big.text == str(_versus.get_countdown()) and _versus.get_countdown() > 0,
			"e a contagem para sair (%s)" % hud._center_big.text)


## O primeiro pego assiste, inclusive quando o cacador entra na piramide; o ultimo escapa.
## Com so um escondido, ninguem e pego.
func _seek_with_audience() -> void:
	var runtime := _main.runtime
	var hiders := _get_hiders()
	var me := _session.get_my_id()
	if _versus.is_seeker():
		await _test.wait(0.5)
		if hiders.size() == 1:
			await _wait_phase(Versus.Phase.RESULTS)
			_test.check(_versus.caught.is_empty() and _versus.winner == 0, "o tempo acaba e quem se escondeu vence")
			return
		await _touch(hiders[0])
		await _barrier("plateia")
		_test.check(not _main.remotes.views[hiders[0]].visible, "quem foi pego some")
		runtime.warp(DESERT, 2, 10)
		await _until(func() -> bool: return runtime.get_level_info().area_index == 2 and runtime.has_mario(), 10.0)
		await _barrier("piramide")
		# Pela passagem do fosso: o ponto de chegada contaria como morte
		runtime.warp(DESERT, 1, 0x20)
		await _until(func() -> bool: return runtime.get_level_info().area_index == 1 and runtime.has_mario(), 10.0)
		await _test.wait(1.0)
		if hiders.size() > 2:
			await _touch(hiders[1])
	elif hiders.size() == 1:
		pass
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
	_test.check(_versus.caught.size() == hiders.size() - 1 and _versus.winner == 0, "o tempo acaba e os escondidos vencem")


## Distancia entre a camera desta tela e a de quem e assistido.
func _get_camera_error() -> float:
	var state: Dictionary = _session.states.get(_versus.watched, {})
	return _main.camera.position.distance_to(state.camera.origin) if state.get("has_camera", false) else INF
