extends MpTest
## Co-op em grupo neste PC, usado por tools/run_mp_test.ps1.

const FORTRESS := 24
const BATTLEFIELD := 9
const GROUNDS := 16
const A := SM64Runtime.BUTTON_A
## Fila na grama diante da ponte, de costas para o castelo: x de cada um.
const ROW: Array[float] = [-3.9, -1.3, 1.3, 3.9]
const ROW_Z := 15.0

## O caminho ate a ponte so existe no jardim da ROM original
var _knows_map := not Roms.is_hack() or "baserom" in str(Roms.hacks[Roms.selected].path)
## Quem entra por ultimo, sai e volta, e quem trava no fim
var _last := 3
var _crasher := 2
var _refused: Array[int] = []
var _camera := Camera3D.new()
## Por jogador: animacoes vistas, quadros na tela e o maior salto entre dois quadros
var _seen: Dictionary[int, Dictionary] = {}
var _watching := false
## Segundos desde o ultimo engasgo desta janela, depois do qual um salto e esperado
var _calm := 0.0


func run(test: Node) -> void:
	_prepare(test)
	_last = _count - 1
	_crasher = mini(2, _last)
	_session.color_refused.connect(func(color: int) -> void: _refused.append(color))
	add_child(_camera)
	if not await _connect_all():
		return
	await _pick_colors()
	await _enter_game()
	await _walk_together()
	await _line_up()
	await _collect_star()
	await _meet_host()
	await _leave_and_return()
	await _crash_and_close()


func _process(delta: float) -> void:
	_calm = 0.0 if delta > 0.2 else _calm + delta
	if not _watching:
		return
	for id: int in _main.remotes.views:
		var view := _main.remotes.views[id]
		var seen: Dictionary = _seen.get_or_add(id, {clips = {}, frames = 0, shown = 0, worst = 0.0, last = view.position, was_shown = false})
		seen.clips[view.mario.get_clip()] = true
		seen.frames += 1
		seen.shown += int(view.is_visible_in_tree())
		# Escondido, ele ainda pode estar onde nasceu, longe do primeiro lugar em que aparece
		if _calm > 2.0 and seen.was_shown and view.is_visible_in_tree():
			# Em m/s, descontado o tempo do quadro
			seen.worst = maxf(seen.worst, view.position.distance_to(seen.last) / maxf(delta, 0.004))
		seen.last = view.position
		seen.was_shown = view.is_visible_in_tree()


# Etapas

func _pick_colors() -> void:
	var picker := _main.menu.picker
	if _slot == 0:
		if _count == Session.MAX_PLAYERS:
			await _refuse_fifth()
	else:
		_test.check(picker.cards[PlayerColors.RED].disabled, "a cor do host aparece bloqueada")
		_session.request_color(PlayerColors.RED)
		_test.check(await _until(func() -> bool: return PlayerColors.RED in _refused, 3.0)
				and _session.get_me().color == PlayerColors.NONE, "host recusa a cor ja ocupada")
	await _barrier("vermelho recusado")

	# Os tres clientes pedem a mesma cor ao mesmo tempo
	if _slot > 0:
		_session.request_color(PlayerColors.GREEN)
		await _until(func() -> bool: return PlayerColors.GREEN in _refused or _session.get_me().color == PlayerColors.GREEN, 3.0)
		_test.check((PlayerColors.GREEN in _refused) != (_session.get_me().color == PlayerColors.GREEN),
				"disputa pelo verde: %s" % ("ganhou" if _session.get_me().color == PlayerColors.GREEN else "recusado"))
	await _barrier("disputa")
	var greens := _session.players.values().filter(func(player: Dictionary) -> bool: return player.color == PlayerColors.GREEN)
	_test.check(greens.size() == 1, "so um ficou com o verde")
	await _barrier("disputa conferida")

	for attempt in 40:
		if _session.get_me().color == _slot:
			break
		_session.request_color(_slot)
		await _test.wait(0.2)
	_test.check(await _until(_has_all_colors, 5.0), "cada um com uma cor")
	_test.check(not _main.menu.primary.disabled, "Entrar no Jogo liberado")
	await _barrier("cores")
	if _slot == 0:
		await _test.wait(0.3)
		_main.versus.configure(Versus.Mode.COOP, 1, 3, _get_save())
		await _shoot("lobby")
	_test.check(await _until(func() -> bool: return _main.versus.save == _get_save(), 3.0), "todos veem o save do host: %s" % _main.menu._detail_row._label.text)
	await _barrier("save escolhido")


## Em dois, o jogo do zero que nao fica guardado; em mais, o segundo save do host.
func _get_save() -> int:
	return Versus.UNSAVED if _count == 2 else 1


## Nada muda nos saves que o host nao escolheu.
func _check_host_saves() -> void:
	var base := Roms.get_save_dir(_main.save_dir)
	for slot in SaveSlots.COUNT:
		var stars := SaveSlots.count_stars(SaveSlots.get_dir(base, slot))
		_test.check(stars == int(slot == _get_save()), "Save %d do host: %d estrelas" % [slot + 1, stars])


func _has_all_colors() -> bool:
	var colors := _session.players.values().map(func(player: Dictionary) -> int: return player.color)
	colors.sort()
	return colors == range(_count)


## Um quinto jogador, em outra arvore multiplayer deste processo.
func _refuse_fifth() -> void:
	var root := Node.new()
	var parent := Node.new()
	var fifth := Session.new()
	parent.name = "Main"
	fifth.name = "Session"
	parent.add_child(fifth)
	root.name = "Fifth"
	get_tree().set_multiplayer(SceneMultiplayer.new(), "/root/Fifth")
	get_tree().root.add_child(root)
	root.add_child(parent)
	var reasons: Array[String] = []
	fifth.ended.connect(func(reason: String) -> void: reasons.append(reason))
	fifth.join("127.0.0.1", int(_test.get_option("port", "27115")), "Penetra", CODE)
	await _until(func() -> bool: return not reasons.is_empty(), 5.0)
	_test.check(reasons.size() == 1 and "4 jogadores" in reasons[0] and _session.players.size() == 4,
			"o quinto e recusado: %s" % [reasons])
	root.queue_free()
	await get_tree().process_frame
	get_tree().set_multiplayer(null, "/root/Fifth")


func _enter_game() -> void:
	# O ultimo entra com o jogo ja em andamento
	if _slot == _last:
		await _until(func() -> bool: return _count_playing() == _count - 1, 20.0)
		await _test.wait(1.5)
	_main.menu.primary.pressed.emit()
	if _slot == 0:
		await _until(func() -> bool: return _main.runtime.has_mario(), 15.0)
		_test.mark()
	_test.check(await _until(func() -> bool: return _main.runtime.is_running() and _main.runtime.has_mario(), 15.0),
			"entrou no jogo%s" % (" ja em andamento" if _slot == _last else ""))
	_test.check(_main.mario.costume == _slot and _main.mario.hero == _session.get_me().hero, "%s, traje %s" % [
			Heroes.NAMES[_main.mario.hero], PlayerColors.COSTUMES[_slot]])
	_test.check(await _until(func() -> bool: return _main.remotes.views.size() == _count - 1, 20.0), "todos os outros aparecem")
	if _slot == 0:
		_test.report_hitches("chegada dos amigos")
	await _barrier("no jardim")


func _count_playing() -> int:
	return _session.players.values().filter(func(player: Dictionary) -> bool: return player.playing).size()


func _walk_together() -> void:
	_watching = true
	_test.pilot.jumping = true
	if _knows_map:
		_test.check(await _test.pilot.follow([Vector2(-13.3, 34 - _slot), Vector2(-6, 14), Vector2(ROW[_slot], ROW_Z - 4.0)]),
				"Mario chegou a ponte")
	else:
		var start := _main.mario.position
		for i in 6:
			await _test.pilot.follow([Vector2(start.x, start.z) + Vector2.from_angle(i * TAU / 3.0 + _slot) * 4.0], 2.5)
	_test.pilot.jumping = false
	await _barrier("andaram")
	_watching = false
	_check_views(_count - 1)


## Confere o que esta tela mostrou dos outros desde o ultimo exame.
func _check_views(count: int) -> void:
	var good := 0
	for id: int in _seen:
		var seen := _seen[id]
		var player: Dictionary = _session.players.get(id, {})
		var clips: Array = seen.clips.keys()
		var jumped := clips.any(func(clip: StringName) -> bool: return "Jump" in clip)
		var view: RemotePlayer = _main.remotes.views.get(id)
		var ok: bool = MarioAnimations.MOVE in clips and jumped and seen.shown > seen.frames * 0.9 \
				and view != null and view.mario.costume == player.color and view.mario.hero == player.hero and view._name.text == player.name
		good += int(ok)
		print("    %s: %s, visivel em %d%% dos quadros, ate %.0f m/s, animacoes %s" % [player.get("name"),
			PlayerColors.COSTUMES[view.mario.costume] if view != null else "?", 100 * seen.shown / maxi(seen.frames, 1), seen.worst, clips])
		_test.check(seen.worst < 60.0, "movimento sem saltos")
	_test.check(good == count, "%d de %d com personagem, traje, apelido, corrida e pulo certos" % [good, count])
	_seen.clear()


func _line_up() -> void:
	# Andar para a camera termina de frente para ela
	if _knows_map:
		await _test.pilot.follow([Vector2(ROW[_slot], ROW_Z)])
	await _test.wait(1.5)
	var offset := _get_drift()
	_test.check(offset < 0.3, "parados, todos estao onde dizem estar (%.2f m)" % offset)
	await _barrier("fila")
	if _slot == 0:
		_camera.fov = 40.0
		_camera.look_at_from_position(Vector3(0, 10.6, ROW_Z + 9.5), Vector3(0, 10.0, ROW_Z))
		_camera.position.y = _main.mario.position.y + 1.9
		_camera.look_at(Vector3(0, _main.mario.position.y + 1.15, ROW_Z))
		_camera.make_current()
		await _test.wait(0.5)
		await _test.capture(_test.get_shot_path())
		await _test.wait(0.5) # Gravar a foto trava alguns quadros
		_test.start_measuring()
		await _test.wait(6.0)
		_test.report_performance("Jardim do Castelo, %d jogadores, todos neste PC" % _count)
		_main.camera.make_current()
	else:
		await _shoot("client%d" % _slot)
	await _barrier("medido")


## Maior distancia entre onde um boneco aparece e o ultimo estado recebido.
func _get_drift() -> float:
	var worst := 0.0
	for id: int in _main.remotes.views:
		worst = maxf(worst, _main.remotes.views[id].position.distance_to(_session.states[id].model_position))
	return worst


## Luisa pega uma estrela de verdade em Whomp's Fortress.
func _collect_star() -> void:
	var runtime := _main.runtime
	var before: int = runtime.get_ui_state().stars
	await _barrier("antes da estrela")
	if _slot == 1:
		runtime.warp(FORTRESS, 1, 10)
		await _test.pilot.wait_for_level(FORTRESS, 15.0, A)
		await _test.wait(1.0)
		await _barrier("na fortaleza")
		var stars := runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar")
		stars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.position.y > b.position.y)
		if stars.is_empty() and Roms.is_hack():
			# Nao ha estrela a mao nesta fase do hack: entra direto no save, como se ela a pegasse
			var bytes := runtime.get_progress()
			bytes[Session.PROGRESS_STARS + 1] |= 1
			runtime.merge_progress(bytes)
		elif _test.check(not stars.is_empty(), "estrela em cena"):
			runtime.place_mario(stars[0].position + Vector3(0, 0.5, 0))
	else:
		await _barrier("na fortaleza")
		var luisa := _find_player(1)
		_test.check(await _until(func() -> bool: return not _main.remotes.views[luisa].visible, 2.0),
				"quem esta em outra fase nao aparece")
		if _slot == 0:
			await _shoot("list")
	_test.check(await _until(func() -> bool: return runtime.get_ui_state().stars == before + 1, 20.0),
			"estrela somada para todos (%d -> %d)" % [before, runtime.get_ui_state().stars])
	_test.check(runtime.get_course_progress(2).x != 0, "e gravada na fase certa")
	if _slot == 1:
		# Deixa a comemoracao e o menu de salvar passarem
		var asked := false
		for i in 40:
			asked = asked or runtime.get_ui_state().menu == SM64Runtime.MENU_SAVE
			await _test.wait(0.4)
			if runtime.get_level_info().level_num != FORTRESS and runtime.has_mario() \
					and runtime.get_ui_state().menu == SM64Runtime.MENU_NONE \
					and runtime.get_mario().action & Main.GROUP_MASK != Main.GROUP_CUTSCENE:
				break
			_test.pilot.press = A
		_test.check(asked == (_get_save() != Versus.UNSAVED), "so pergunta se e para salvar quando ha onde: %s" % asked)
	await _barrier("estrela")
	if _slot == 0:
		_check_host_saves()


func _get_walk_target() -> Vector2:
	var here := _main.mario.position
	return Vector2(here.x, here.z) + Vector2.from_angle(_slot * TAU / 3.0) * 2.0


func _is_near(id: int) -> bool:
	var other: Dictionary = _session.states.get(id, {})
	var here := _main.runtime.get_level_info()
	return _main.runtime.has_mario() and not other.is_empty() and other.valid and here.level_num == other.level_num \
			and here.area_index == other.area_index \
			and _main.runtime.get_mario().position.distance_to(other.model_position) < 6.0


## So o host vai ate os outros, pelo menu Debug da pausa.
func _meet_host() -> void:
	var luisa := _find_player(1)
	if _slot == 0:
		_test.check(not _knows_map or _session.states[luisa].level_num != GROUNDS, "Luisa ficou no castelo")
		_test.pilot.press = SM64Runtime.BUTTON_START
		await _until(_main.hud.pause.is_open, 3.0)
		await _test.wait(0.3)
		_test.check(_test.find_pause_button("Debug") != null, "a pausa do host tem o Debug")
		_test.find_pause_button("Debug").pressed.emit()
		await _test.wait(0.3)
		await _shoot("debug")
		_main.hud.pause.player_chosen.emit(luisa)
		_test.check(await _until(_is_near.bind(luisa), 10.0), "o host vai ate Luisa, no castelo")
		await _test.wait(0.5)
		var distance: float = _main.runtime.get_mario().position.distance_to(_session.states[luisa].model_position)
		_test.check(distance > 0.8, "ao lado dela, e nao em cima (%.1f m)" % distance)
	else:
		_test.pilot.press = SM64Runtime.BUTTON_START
		await _until(_main.hud.pause.is_open, 3.0)
		await _test.wait(0.3)
		_test.check(_main.hud.pause.is_open() and _test.find_pause_button("Debug") == null, "a pausa do convidado nao tem Debug")
		var before := _main.runtime.get_level_info()
		_main.go_to_level(BATTLEFIELD)
		_main.go_to_player(Session.HOST_ID)
		_main.go_to_spot(DebugPage.Spot.START)
		await _test.wait(1.0)
		_test.check(_main.runtime.get_level_info().level_num == before.level_num, "e nem chamando direto ele se teleporta")
		_main._close_pause(false)
		await _until(func() -> bool: return not _main.hud.pause.is_open(), 3.0)
	await _barrier("reuniao 1")

	# Daqui em diante, todos na mesma fase por conta do teste
	if _slot == 0:
		_main.go_to_level(BATTLEFIELD)
	else:
		_main.runtime.warp(BATTLEFIELD, 1, 10)
	_test.check(await _test.pilot.wait_for_level(BATTLEFIELD, 15.0, A), "foi para Bob-omb Battlefield")
	await _test.wait(1.0 + _slot * 0.3)
	if _slot > 0:
		await _test.pilot.follow([_get_walk_target()], 4.0)
	await _barrier("reuniao 2")
	_test.check(await _until(func() -> bool: return _main.remotes.views.values().all(
			func(view: RemotePlayer) -> bool: return view.is_visible_in_tree()), 5.0), "todos se veem na nova fase")
	if _slot == 0:
		await _test.wait(0.5)
		await _shoot("bob")
	await _barrier("foto da fase")


## O ultimo sai, a cor dele fica livre, e ele volta com o jogo andando.
func _leave_and_return() -> void:
	if _slot == _last:
		_main.quit_to_menu()
		_test.check(_main.menu.visible and not _main.runtime.is_running(), "saiu para o menu")
		await _test.wait(2.0)
		var menu := _main.menu
		menu._show_page(StartMenu.Page.JOIN)
		menu.fill_fields(NAMES[_last], int(_test.get_option("port", "27115")), "127.0.0.1", CODE)
		menu.join_room()
		_test.check(await _until(_session.is_active, 9.0), "voltou a sala")
		_test.check(range(_last).all(func(color: int) -> bool: return menu.picker.cards[color].disabled)
				and not menu.picker.cards[_last].disabled, "so a cor livre pode ser escolhida")
		_session.request_color(_last)
		await _until(func() -> bool: return not menu.primary.disabled, 3.0)
		menu.primary.pressed.emit()
		await _until(func() -> bool: return _main.runtime.is_running() and _main.runtime.has_mario(), 15.0)
		_test.check(await _until(func() -> bool: return _main.runtime.get_ui_state().stars == 1, 5.0),
				"o progresso da partida chegou a quem entrou agora")
	else:
		_test.check(await _until(func() -> bool: return _session.players.size() == _count - 1, 3.0), "a saida chega na hora")
		_test.check(_session.get_owner_of(_last) == 0 and _main.remotes.views.size() == _count - 2, "cor liberada e boneco removido")
		_test.check(await _until(func() -> bool: return _main.remotes.views.size() == _count - 1, 25.0), "e volta quando ele retorna")
	# Quem saiu perdeu a contagem de etapas dos outros, mas nao a desta
	await _barrier("retorno")


## Um cliente trava sem se despedir; depois o host fecha a sala.
func _crash_and_close() -> void:
	if _slot == _crasher:
		print("RESULTADO: %s" % ("PASSOU" if _test.failures == 0 else "FALHOU (%d)" % _test.failures))
		await _test.wait(0.5)
		OS.kill(OS.get_process_id())
		return
	var start := Time.get_ticks_msec()
	_test.check(await _until(func() -> bool: return _session.get_owner_of(_crasher) == 0, 25.0),
			"quem trava sai da sala (%.1f s)" % ((Time.get_ticks_msec() - start) / 1000.0))
	_test.check(_main.runtime.is_running() and await _until(func() -> bool: return _main.remotes.views.size() == _count - 2, 1.0), "os outros seguem jogando")
	await _barrier("fim", _count - 1)
	if _slot == 0:
		await _test.wait(0.3)
		_session.leave()
		await _test.wait(0.5)
	else:
		_test.check(await _until(func() -> bool: return not _session.is_active(), 5.0) and _main.runtime.is_running()
				and _main.remotes.views.is_empty(), "sem o host, o jogo continua sozinho")
