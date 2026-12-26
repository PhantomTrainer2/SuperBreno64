extends Node
## Menu Debug da pausa, para quem joga sozinho: abre pelo controle, leva a cada lugar da
## lista e marca posicoes. E some em qualquer partida de disputa.

const PARTS := 3

var _test: Node
var _main: Main
var _runtime: SM64Runtime


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	await _test.wait(1.5)
	# --part=1 a 3 visita um terco dos lugares: da para rodar as partes ao mesmo tempo
	var part := int(_test.get_option("part", "0"))
	if part == 0:
		await _open_page()
		await _check_spots()
		await _check_powers()
		await _check_core()
		_check_gate()
	if part > 0 or _test.get_option("part", "") == "":
		await _visit_all(part)


func _open_page() -> void:
	var pause := _main.hud.pause
	_test.pilot.press = SM64Runtime.BUTTON_START
	await _test.wait(0.6)
	if not _test.check(pause.is_open() and _test.find_pause_button("Debug") != null, "sozinho, a pausa tem o Debug"):
		return
	_test.find_pause_button("Debug").grab_focus()
	_test.find_pause_button("Debug").pressed.emit()
	await _test.wait(0.4)
	var focus := get_viewport().gui_get_focus_owner() as Button
	_test.check(focus != null and focus.text == Places.ENTRIES.values()[0][0], "a pagina abre com o foco na primeira fase")
	await _test.capture(_test.get_shot_path().replace(".png", "_debug.png"))
	pause.go_back()
	await _test.wait(0.3)
	focus = get_viewport().gui_get_focus_owner() as Button
	_test.check(pause.is_open() and focus != null and focus.text == "Debug", "voltar fica na pausa")
	_main._close_pause(false)
	await _test.wait(0.5)


func _check_spots() -> void:
	var start: Vector3 = _runtime.get_mario().position
	_main.go_to_spot(DebugPage.Spot.RETURN)
	await _test.wait(0.3)
	_test.check(_runtime.get_mario().position.distance_to(start) < 0.5, "sem lugar marcado, nada acontece")
	_main.go_to_spot(DebugPage.Spot.MARK)
	_runtime.place_mario(start + Vector3(4, 1, -4))
	await _test.wait(0.6)
	_main.go_to_spot(DebugPage.Spot.RETURN)
	await _test.wait(0.6)
	_test.check(_runtime.get_mario().position.distance_to(start) < 1.0, "volta ao lugar marcado")


func _check_powers() -> void:
	# MARIO_*_CAP (include/sm64.h)
	for cap: Array in [[SM64Runtime.CAP_WING, 0x08, "asas"], [SM64Runtime.CAP_METAL, 0x04, "metal"], [SM64Runtime.CAP_VANISH, 0x02, "invisivel"]]:
		_test.pilot.press = SM64Runtime.BUTTON_START
		await _test.wait(0.6)
		_main.hud.pause.cap_chosen.emit(cap[0])
		await _test.wait(2.0)
		_test.check(_runtime.get_mario().flags & 0x0E == cap[1] and not _main.hud.pause.is_open(), "chapeu: %s" % cap[2])
	var ground: float = _runtime.get_mario().position.y
	var jump := func(_core: SM64Runtime) -> Dictionary:
		return {stick = Vector2.ZERO, buttons = SM64Runtime.BUTTON_A if Engine.get_physics_frames() % 70 > 5 else 0}
	var heights: Array[float] = []
	for enabled: bool in [false, true]:
		_main.set_moon_jump(enabled)
		var top := ground
		_main.input_override = jump
		for i in 75:
			await get_tree().physics_frame
			top = maxf(top, _runtime.get_mario().position.y)
		heights.append(top - ground)
		_main.input_override = _test.pilot.get_input
		await _test.wait(4.0)
	_test.check(heights[0] < 5.0 and heights[1] > heights[0] + 5.0, "moon jump: %.1f m em vez de %.1f m" % [heights[1], heights[0]])
	_test.check(_runtime.get_ui_state().health == 8, "e a queda depois dele nao machuca")
	_main.set_moon_jump(false)


## Escolhe a primeira estrela e fecha os textos de entrada.
func _answer_screens(runtime: SM64Runtime) -> Dictionary:
	var ui := runtime.get_ui_state()
	var waiting: bool = ui.menu == SM64Runtime.MENU_STAR_SELECT or ui.dialog_id >= 0
	return {stick = Vector2.ZERO, buttons = SM64Runtime.BUTTON_A if waiting and Engine.get_physics_frames() % 20 < 3 else 0}


func _visit_all(part: int) -> void:
	_main.input_override = _answer_screens
	Engine.physics_ticks_per_second = 240
	var failed: Array[String] = []
	var count := 0
	var index := 0
	for level: int in Places.ENTRIES:
		index += 1
		if part > 0 and index % PARTS != part - 1:
			continue
		count += 1
		if not await _go(func() -> void: _main.go_to_level(level), level, 1):
			failed.append(Places.ENTRIES[level][0])
	_test.check(failed.is_empty(), "os %d lugares da lista funcionam %s" % [count, failed])
	failed.clear()
	count = 0
	for level: int in Places.AREAS:
		for area: int in Places.AREAS[level]:
			index += 1
			if part > 0 and index % PARTS != part - 1:
				continue
			count += 1
			# Um lugar no vazio: so importa chegar a area sem derrubar o core
			var travel := func() -> void: _runtime.join(Places.get_location(level, area, 1), Vector3.ZERO)
			if not await _go(travel, level, area):
				failed.append("%s, area %d" % [Places.ENTRIES[level][0], area])
	_test.check(failed.is_empty(), "e as %d outras areas, para encontrar um amigo %s" % [count, failed])
	Engine.physics_ticks_per_second = 30


func _check_core() -> void:
	_main.input_override = _answer_screens
	_test.check(Places.get_location(9, 2, 1).is_empty() and Places.get_location(1, 1, 0).is_empty() and Places.get_location(-5, 1, 0).is_empty(),
			"lugares que nao existem sao recusados")
	# O core tambem se defende sozinho de uma area que a fase nao tem
	await _go(func() -> void: _runtime.warp(9, 1, 10), 9, 1)
	_runtime.join({level_num = 9, area_index = 5, act = 1, entry_area = 1, entry_node = 10}, Vector3(0, 10, 0))
	await _test.wait(3.0)
	_test.check(_runtime.is_running() and _runtime.has_mario() and _runtime.get_level_info().area_index == 1, "area inexistente nao derruba o core")
	_test.check(not _runtime.join(Places.get_location(9, 1, 1), Vector3(INF, 0, 0)),
			"nem uma posicao infinita")
	_test.check(not _runtime.join(Places.get_location(9, 1, 1), Vector3(9999, 0, 0)),
			"nem uma posicao absurda")


func _go(travel: Callable, level: int, area: int) -> bool:
	travel.call()
	for i in 600:
		await get_tree().physics_frame
		var info := _runtime.get_level_info()
		if info.level_num == level and info.area_index == area and _runtime.has_mario() and i > 40:
			# Uns quadros a mais, para o que so quebra depois de chegar
			for j in 30:
				await get_tree().physics_frame
			return _runtime.is_running()
		if i % 120 == 119 and _runtime.get_ui_state().dialog_id < 0:
			travel.call()
	var ui := _runtime.get_ui_state()
	print("    parado em %s: acao %s, menu %d, dialogo %d, Mario %s" % [_runtime.get_level_info().level_num,
		SM64Names.ACTIONS.get(_runtime.get_mario().action, "?"), ui.menu, ui.dialog_id, _runtime.has_mario()])
	return false


func _check_gate() -> void:
	_test.check(_main.can_debug(), "liberado para quem joga sozinho")
	for role: Session.Role in [Session.Role.HOST, Session.Role.CLIENT]:
		for mode: Versus.Mode in Versus.Mode.values():
			_main.session.role = role
			_main.versus.mode = mode
			var expected := role == Session.Role.HOST and mode == Versus.Mode.COOP
			_test.check(_main.can_debug() == expected, "%s em %s: %s" % [
				Session.Role.find_key(role), Versus.Mode.find_key(mode), "liberado" if expected else "bloqueado"])
	_main.session.role = Session.Role.NONE
	_main.versus.mode = Versus.Mode.COOP
