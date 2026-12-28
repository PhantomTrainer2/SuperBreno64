extends Node
## O Cappy de perto, as capturas de inimigos e os disfarces do Prop Hunt, no jogo de verdade.
## Fotografa cada um e junta tudo em tools/last_frame_modern.png. --only=cappy,bob,fortress,disguise

const TILE := Vector2i(480, 360)
const COLUMNS := 4
const BOB := 9
const FORTRESS := 24
const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B
const Z := SM64Runtime.BUTTON_Z
const ACT_CAPTURED := 0x0000045B
const ACT_CAPTURED_AIR := 0x000008B9
## Metros do inimigo de onde o Cappy e jogado
const THROW_FROM := 4.0

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _camera := Camera3D.new()
var _sheet := Image.create_empty(TILE.x * COLUMNS, TILE.y * 4, false, Image.FORMAT_RGB8)
var _count := 0
var _heading := Vector2.ZERO
var _buttons := 0
var _transform := false


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.hud.hide()
	_camera.fov = 42.0
	add_child(_camera)
	await test.wait(1.0)
	if int(test.get_option("start-seconds", "0")) > 0: # Um hack pode comecar com textos e em primeira pessoa
		_main.input_override = _get_input
		await test.wait(float(test.get_option("start-seconds", "0")))
		_buttons = A
		await _ticks(3)
		_buttons = 0
		await _ticks(40)
	Settings.modern_movement = true
	_main.input_override = _get_input
	var parts := {cappy = _check_cappy, bob = _check_bob, fortress = _check_fortress, disguise = _check_disguise}
	var only: String = test.get_option("only", ",".join(parts.keys()))
	for part in only.split(","):
		await parts[StringName(part)].call()
	var path: String = test.get_shot_path().replace(".png", "_modern_%s.png" % only.replace(",", "_"))
	_sheet = _sheet.get_region(Rect2i(0, 0, _sheet.get_width(), maxi(1, ceili(float(_count) / COLUMNS)) * TILE.y))
	_test.check(_sheet.save_png(path) == OK, "fotos em %s" % path)


func _get_input(runtime: SM64Runtime) -> Dictionary:
	if runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = A if Engine.get_physics_frames() % 12 == 0 else 0}
	var basis := runtime.get_camera_transform(1.0).basis
	var world := Vector3(_heading.x, 0, _heading.y)
	var input := {
		stick = Vector2(world.dot(basis.x), -world.dot(basis.z)).limit_length(1.0), buttons = _buttons, transform = _transform,
	}
	_transform = false
	return input


func _check_cappy() -> void:
	# Um hack pode abrir com uma cena e uma placa
	for i in 40:
		await _ticks(10)
		if i >= 1 and _runtime.get_ui_state().dialog_id < 0 and _runtime.get_mario().action & 0x1C0 != 0x100:
			break
	_buttons = B
	await _ticks(18)
	var cap := _runtime.get_thrown_cap(1.0)
	if not _test.check(not cap.is_empty() and _main.mario._cappy.visible, "segurando, o Cappy espera la fora: %s" % cap):
		return
	# De frente, parado, para ver os olhos
	_main.set_process(false)
	_main.mario._cappy.global_basis = Basis(Vector3.UP, 0.5).scaled(Vector3.ONE * MarioView.MODEL_SCALE)
	await _shoot(_main.mario._cappy.global_position + Vector3(0, 0.25, 0), 2.0)
	_main.set_process(true)
	await _shoot(_main.mario.position + Vector3(0, 0.7, 0), 6.0)
	_buttons = 0
	await _ticks(45)
	_test.check(_runtime.get_thrown_cap(1.0).is_empty() and not _main.mario._cappy.visible, "e volta para a cabeca")
	await _shoot(_main.mario.position + Vector3(0, 0.7, 0), 3.0)
	Settings.modern_movement = false
	_buttons = B
	await _ticks(2)
	_buttons = 0
	await _ticks(3)
	_test.check(_runtime.get_thrown_cap(1.0).is_empty() and "PUNCH" in SM64Names.ACTIONS.get(_runtime.get_mario().action, ""), "no movimento classico, B soca: %s" % SM64Names.ACTIONS.get(_runtime.get_mario().action, ""))
	Settings.modern_movement = true
	await _ticks(30)


func _check_bob() -> void:
	# --level: a fase do hack onde ha os dois
	await _go_to_level(int(_test.get_option("level", str(BOB))))
	for behavior: StringName in [&"bhvGoomba", &"bhvBobomb"]:
		if not await _capture(behavior):
			continue
		await _shoot(_main.mario.position + Vector3(0, 0.7, 0), 4.5)
		var from: Vector3 = _runtime.get_mario().position
		_heading = Vector2.RIGHT
		await _ticks(25)
		_test.check(from.distance_to(_runtime.get_mario().position) > 1.0, "ele anda: %.1f m" % from.distance_to(_runtime.get_mario().position))
		await _shoot(_main.mario.position + Vector3(0, 0.7, 0), 4.5)
		await _release(behavior)


func _check_fortress() -> void:
	await _go_to_level(FORTRESS)
	for behavior: StringName in [&"bhvSmallWhomp", &"bhvThwomp"]:
		if not await _capture(behavior):
			continue
		await _shoot(_main.mario.position + Vector3(0, 1.5, 0), 10.0)
		_buttons = B if behavior == &"bhvSmallWhomp" else A
		await _ticks(12)
		_buttons = 0
		await _shoot(_main.mario.position + Vector3(0, 1.5, 0), 10.0)
		await _ticks(40)
		await _release(behavior)


func _check_disguise() -> void:
	await _go_to_level(BOB)
	_main.versus.mode = Versus.Mode.PROP_HUNT
	for behavior: StringName in [&"bhvMessagePanel", &"bhvTree", &"bhvGoomba"]:
		var found := _find(behavior)
		if not _test.check(not found.is_empty(), "%s na fase" % behavior):
			continue
		_runtime.place_mario(found.position + Vector3(1.8, 0.3, 0))
		await _ticks(12)
		_main.versus._change_disguise(_runtime)
		var disguise := _main.versus.disguise
		# Fora de uma partida ele se perderia no proximo tick
		await get_tree().physics_frame
		_test.check(not disguise.is_empty(), "copia %s: %s" % [behavior, disguise])
		await _ticks(6)
		_test.check(not _main.mario.model.visible, "e o Mario some")
		await _shoot(_main.mario.position + Vector3(-0.8, 0.8, 0), 6.0)
		_main.versus.disguise = {}
		await _ticks(4)
		_test.check(_main.mario.model.visible, "e volta")


func _capture(behavior: StringName) -> bool:
	for attempt in 6:
		var target := _find(behavior)
		if target.is_empty():
			break
		var on_pillar := behavior == &"bhvThwomp"
		if on_pillar:
			# Embaixo, e do ar: em volta dele nao ha onde pisar
			for i in 150:
				await get_tree().physics_frame
				var height: float = _find(behavior).position.y
				if height < target.position.y - 0.1:
					target = _find(behavior)
				elif height > target.position.y + 0.05:
					break
		_runtime.place_mario(target.position + Vector3(THROW_FROM, 1.5 if on_pillar else 0.3, 0))
		_heading = Vector2.LEFT
		await _ticks(2 if on_pillar else 5)
		_heading = Vector2.ZERO
		await _ticks(1 if on_pillar else 8)
		target = _find(behavior)
		var away: Vector3 = target.position - _runtime.get_mario().position
		_heading = Vector2(away.x, away.z).normalized()
		_buttons = B
		await _ticks(3)
		_heading = Vector2.ZERO
		_buttons = 0
		for i in 45:
			await get_tree().physics_frame
			if _runtime.get_mario().action in [ACT_CAPTURED, ACT_CAPTURED_AIR]:
				await _ticks(8)
				var look := _runtime.get_capture()
				return _test.check(not look.is_empty() and not _main.mario.model.visible, "capturou %s: %s" % [behavior, look])
	return _test.check(false, "capturou %s" % behavior)


func _release(behavior: StringName) -> void:
	_heading = Vector2.ZERO
	_buttons = 0
	await _ticks(5)
	_buttons = Z
	await _ticks(3)
	_buttons = 0
	await _ticks(4)
	_test.check(_runtime.get_capture().is_empty() and _main.mario._look.is_empty(), "e sai de %s" % behavior)
	await _ticks(40)
	_test.check(_runtime.get_thrown_cap(1.0).is_empty(), "com o Cappy na cabeca")


func _find(behavior: StringName) -> Dictionary:
	var here: Vector3 = _runtime.get_mario().position
	var best := {}
	for object: Dictionary in _runtime.get_objects():
		if object.behavior == behavior and (best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position)):
			best = object
	return best


func _go_to_level(level: int) -> void:
	_main.input_override = _test.pilot.get_input
	_runtime.warp(level, 1, 10)
	_test.check(await _test.pilot.wait_for_level(level, 15.0, A), "chegou a fase %d" % level)
	_main.input_override = _get_input
	await _ticks(45)


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _shoot(center: Vector3, distance: float) -> void:
	_camera.look_at_from_position(center + Vector3(0.45, 0.25, 0.85).normalized() * distance, center)
	_camera.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var width := image.get_height() * TILE.x / TILE.y
	image = image.get_region(Rect2i((image.get_width() - width) / 2, 0, width, image.get_height()))
	image.resize(TILE.x, TILE.y)
	_sheet.blit_rect(image, Rect2i(Vector2i.ZERO, TILE), Vector2i(_count % COLUMNS, _count / COLUMNS) * TILE)
	_count += 1
