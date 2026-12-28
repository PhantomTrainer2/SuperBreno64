class_name MpTest
extends Node
## O que os testes com varios processos tem em comum: um host (--slot=0) e os clientes
## (--slot=1 a 3), pelo caminho de quem joga, que se esperam em cada etapa.
## --players diz quantos sao, de 2 a 4.

const CODE := "ABC234"
const NAMES: Array[String] = ["Breno", "Luisa", "Walter", "Wanda"]

var _test: Node
var _main: Main
var _session: Session
var _slot := 0
var _count := 4
var _reached: Dictionary[String, int] = {}


func _prepare(test: Node) -> void:
	# O caminho precisa ser o mesmo nos quatro processos
	name = "TestMp"
	test.name = "Test"
	_test = test
	_main = test.main
	_session = _main.session
	_slot = int(test.get_option("slot", "0"))
	_count = int(test.get_option("players", "4"))
	# A porta tambem separa dois testes ao mesmo tempo
	_main.save_dir = "user://sm64_save_test_mp" + str(test.get_option("port", ""))
	_main.guest_save_dir = _main.save_dir + "_%d"
	for slot in SaveSlots.COUNT:
		SaveSlots.erase(SaveSlots.get_dir(Roms.get_save_dir(_main.save_dir), slot))
	_main.controls.set_focused(false)
	_session.test_code = CODE
	_session.star_seconds = 0.2 # Os testes pulam estrelas
	if _slot > 0:
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(480, 270)
		get_window().position = Vector2i(20 + (_slot - 1) * 500, 60)
		Engine.max_fps = 40


## Espera todos, ou os que ainda jogam, chegarem a esta etapa.
func _barrier(stage: String, count := _count, seconds := 40.0) -> bool:
	_reach.rpc(stage)
	var ok := await _until(func() -> bool: return _reached.get(stage, 0) >= count, seconds)
	return ok or _test.check(false, "todos em \"%s\" (%d de %d)" % [stage, _reached.get(stage, 0), count])


@rpc("any_peer", "call_local", "reliable")
func _reach(stage: String) -> void:
	_reached[stage] = _reached.get(stage, 0) + 1
	# Um cliente so alcanca o host, que avisa os demais
	var from := multiplayer.get_remote_sender_id()
	if _slot == 0 and from != multiplayer.get_unique_id():
		for id in multiplayer.get_peers():
			if id != from:
				_reach.rpc_id(id, stage)


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _connect_all() -> bool:
	var port := int(_test.get_option("port", "27115"))
	var menu := _main.menu
	if _slot == 0:
		menu._show_page(StartMenu.Page.HOST)
		menu.fill_fields(NAMES[0], port)
		menu._pick_host_color(PlayerColors.RED)
		menu.create_room()
	else:
		await _test.wait(1.0 + _slot * 0.2)
		for attempt in 4:
			menu._show_page(StartMenu.Page.JOIN)
			menu.fill_fields(NAMES[_slot], port, "127.0.0.1", CODE)
			menu.join_room()
			if await _until(_session.is_active, 9.0):
				break
	if not _test.check(await _until(func() -> bool: return _session.players.size() == _count, 40.0), "%d jogadores na sala" % _count):
		return false
	_test.check(menu.page == StartMenu.Page.LOBBY and menu.primary.disabled == (_slot > 0),
			"lobby aberto; so entra no jogo quem ja tem cor")
	# --hero=N poe todos no mesmo personagem; no co-op, sem ele, cada um e um
	var hero := int(_test.get_option("hero", str(_slot) if _test.get_option("scenario", "") == "mp" else "0"))
	menu._hero_row.picked.emit(hero)
	_test.check(await _until(func() -> bool: return _session.get_me().hero == hero and menu.picker._previews[0].mario.hero == hero, 3.0),
			"personagem: %s" % Heroes.NAMES[hero])
	return await _barrier("conectados")


func _find_player(slot: int) -> int:
	for id: int in _session.players:
		if _session.players[id].name.begins_with(NAMES[slot]):
			return id
	return 0


func _send_key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)


func _shoot(suffix: String) -> void:
	await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % suffix))
