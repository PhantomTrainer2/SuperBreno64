extends Node
## Castelo por dentro: abre uma porta e entra no quadro de Bob-omb Battlefield,
## conferindo se a porta gira, se o quadro ondula e se a selecao de estrela abre.

const CASTLE := 6
const LOBBY := Vector3(-10.2, 1.0, 6.0)
## Em frente ao quadro, cujo centro fica em (-52.2, 7.2, -4.6)
const PAINTING_FRONT := Vector3(-45.5, 4.5, -4.6)
const PAINTING_CENTER := Vector3(-52.2, 7.2, -4.6)

var _test: Node
var _main: Main


func run(test: Node) -> void:
	_test = test
	_main = test.main
	var runtime := _main.runtime
	await _test.wait(1.0)
	runtime.warp(CASTLE, 1, 0)
	if not _test.check(await _test.pilot.wait_for_level(CASTLE), "chegou ao Castelo"):
		return
	await _test.wait(1.0)
	runtime.place_mario(LOBBY)
	await _test.wait(2.0)
	await _test.capture(_shot("lobby"))
	await _open_door()
	await _enter_painting()


func _open_door() -> void:
	var runtime := _main.runtime
	var here: Vector3 = runtime.get_mario().position
	var door := {}
	for object: Dictionary in runtime.get_objects():
		if object.behavior == &"bhvDoor" and object.visible:
			if door.is_empty() or here.distance_to(object.position) < here.distance_to(door.position):
				door = object
	if not _test.check(not door.is_empty(), "porta em cena"):
		return
	print("  porta em %s, params %x" % [door.position, door.params])
	var toward: Vector3 = (here - door.position) * Vector3(1, 0, 1)
	# A porta olha para um dos eixos do mapa
	toward = toward.normalized() if absf(toward.x) < 0.5 or absf(toward.z) < 0.5 else (
			Vector3(signf(toward.x), 0, 0) if absf(toward.x) > absf(toward.z) else Vector3(0, 0, signf(toward.z)))
	runtime.place_mario(door.position + toward * 2.2 + Vector3.UP * 0.3)
	await _test.wait(0.8)
	var through: Vector3 = door.position - toward * 4.0
	_test.pilot.set_target(Vector2(through.x, through.z))
	var opened := false
	for i in 90:
		await get_tree().physics_frame
		var action := str(SM64Names.ACTIONS.get(runtime.get_mario().action))
		if action.contains("DOOR"):
			opened = true
			break
	_test.check(opened, "Mario abre a porta")
	_test.pilot.set_target(Vector2.INF)
	# Camera propria: a do jogo passa para o outro lado da porta
	var camera := Camera3D.new()
	add_child(camera)
	camera.look_at_from_position(door.position + toward * 4.5 + Vector3(1.6, 1.8, 1.6), door.position + Vector3.UP * 1.1)
	camera.make_current()
	await _test.wait(0.45)
	await _test.capture(_shot("door"))
	await _test.wait(0.5)
	await _test.capture(_shot("door_open"))
	_main.camera.make_current()
	camera.queue_free()
	await _test.wait(2.5)


func _enter_painting() -> void:
	var runtime := _main.runtime
	runtime.place_mario(PAINTING_FRONT)
	await _test.wait(1.5)
	await _test.capture(_shot("painting"))
	_test.pilot.set_target(Vector2(PAINTING_CENTER.x - 3.0, PAINTING_CENTER.z))
	_test.pilot.jumping = true
	var ripple := 0.0
	for i in 150:
		await get_tree().physics_frame
		for painting: Dictionary in runtime.get_paintings():
			ripple = maxf(ripple, painting.magnitude)
		if ripple > 0.5:
			break
	_test.check(ripple > 0.5, "o quadro ondula na entrada (%.2f m)" % ripple)
	_test.pilot.set_target(Vector2.INF)
	_test.pilot.jumping = false
	await _test.wait(0.35)
	await _test.capture(_shot("ripple"))
	var deadline := Time.get_ticks_msec() + 8000
	while runtime.get_ui_state().menu != SM64Runtime.MENU_STAR_SELECT and Time.get_ticks_msec() < deadline:
		await get_tree().physics_frame
	_test.check(runtime.get_ui_state().menu == SM64Runtime.MENU_STAR_SELECT, "abre a selecao de estrela")
	await _test.wait(0.6)
	await _test.capture(_shot("star_select"))


func _shot(suffix: String) -> String:
	return _test.get_shot_path().replace(".png", "_%s.png" % suffix)
