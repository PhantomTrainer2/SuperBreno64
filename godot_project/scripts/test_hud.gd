extends Node
## Abre cada tela do HUD pelo proprio jogo e fotografa: contadores, dialogo,
## energia, pausa na fase, selecao de estrela, fim de fase e pausa no castelo.

const FORTRESS := 24
const CASTLE := 6
const START := SM64Runtime.BUTTON_START
const A := SM64Runtime.BUTTON_A

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _buttons := 0
var _stick := Vector2.ZERO


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	# --only=castle roda a parte que comeca no castelo
	var parts := {grounds = _run_grounds, course = _run_course}
	var only: String = test.get_option("only", ",".join(parts.keys()))
	for part in only.split(","):
		await parts[StringName(part)].call()


func _get_input(_core: SM64Runtime) -> Dictionary:
	var pressed := _buttons
	_buttons = 0
	return {stick = _stick, buttons = pressed}


func _run_grounds() -> void:
	await _test.wait(1.5)
	await _shoot("hud")
	_main.input_override = _get_input
	var signs := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvMessagePanel")
	if _test.check(not signs.is_empty(), "placa em cena"):
		# A mais perto do inicio olha para +Z
		var here: Vector3 = _runtime.get_mario().position
		signs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return here.distance_to(a.position) < here.distance_to(b.position))
		_runtime.place_mario(signs[0].position + Vector3(0, 0.3, 1.6))
		await _test.wait(0.6)
		_stick = Vector2(0, 0.5)
		await _test.wait(0.35)
		_stick = Vector2.ZERO
		for attempt in 4:
			_buttons = SM64Runtime.BUTTON_B
			await _test.wait(0.5)
			if _runtime.get_ui_state().dialog_id >= 0:
				break
		if _test.check(_runtime.get_ui_state().dialog_id >= 0, "leu a placa"):
			await _test.wait(0.5)
			await _shoot("dialog")
	await _close_dialogs()
	# Uma queda alta machuca
	_runtime.place_mario(_runtime.get_mario().position + Vector3(0, 16, 2))
	for i in 90:
		await get_tree().physics_frame
		if _runtime.get_ui_state().health < 8:
			break
	_test.check(_runtime.get_ui_state().health < 8, "a queda tira energia")
	await _test.wait(0.6)
	await _shoot("power")
	# Pergunta como a da corrida com o Koopa, que so existe mais adiante no jogo
	var box := DialogBox.new()
	_main.hud.get_child(0).add_child(box)
	box.show_sample("Do you want to race?\n  Go    Don't go", 1)
	await _test.wait(0.5)
	await _shoot("choice")
	box.queue_free()


func _run_course() -> void:
	await _test.wait(1.0)
	_main.input_override = _test.pilot.get_input
	_runtime.warp(FORTRESS, 1, 10)
	if _test.check(await _wait_menu([SM64Runtime.MENU_STAR_SELECT], 6.0), "selecao de estrela"):
		await _test.wait(0.8)
		await _shoot("star_select")
	if not _test.check(await _test.pilot.wait_for_level(FORTRESS, 15.0, A), "chegou a WF"):
		return
	await _test.wait(2.0)
	await _shoot("banner")
	await _close_dialogs()
	_buttons = START
	if _test.check(await _wait_menu([SM64Runtime.MENU_PAUSE_COURSE], 2.0), "pausa na fase"):
		await _test.wait(0.6)
		await _shoot("pause")
		_buttons = START
		await _test.wait(0.5)
		_test.check(_runtime.get_ui_state().menu == SM64Runtime.MENU_NONE, "a pausa fecha")

	var stars := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar")
	stars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.position.y > b.position.y)
	if not _test.check(not stars.is_empty(), "estrela em cena"):
		return
	_main.input_override = _test.pilot.get_input
	_runtime.place_mario(stars[0].position + Vector3(0, 0.5, 0))
	if _test.check(await _wait_menu([SM64Runtime.MENU_SAVE], 20.0), "opcoes de salvar"):
		await _test.wait(1.0)
		await _shoot("save")
	_main.input_override = _get_input
	await _test.wait(3.0)
	_buttons = A
	await _test.wait(1.5)
	_test.check(_runtime.get_level_info().level_num == CASTLE and _runtime.get_ui_state().menu == SM64Runtime.MENU_NONE, "voltou ao castelo")
	await _close_dialogs()
	_buttons = START
	if _test.check(await _wait_menu([SM64Runtime.MENU_PAUSE_CASTLE], 2.0), "pausa no castelo"):
		await _test.wait(0.6)
		await _shoot("castle")


## O piloto le o que aparecer; depois so valem os botoes deste teste.
func _close_dialogs() -> void:
	_main.input_override = _test.pilot.get_input
	var quiet := 0
	for i in 300:
		await get_tree().physics_frame
		quiet = quiet + 1 if _runtime.get_ui_state().dialog_id < 0 else 0
		if quiet > 20:
			break
	_main.input_override = _get_input


func _wait_menu(menus: Array, seconds: float) -> bool:
	for i in int(seconds * 30.0):
		await get_tree().physics_frame
		if _runtime.get_ui_state().menu in menus:
			return true
	print("    estado: %s, acao %s" % [_runtime.get_ui_state(), SM64Names.ACTIONS.get(_runtime.get_mario().action)])
	return false


func _shoot(suffix: String) -> void:
	await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % suffix))
