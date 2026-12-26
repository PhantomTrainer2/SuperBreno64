extends Node
## Provoca, no jogo de verdade, os estados do Mario que dependem do lugar: dano,
## pisao, carregar e arremessar, beirada, chute na parede e voo. Fotografa cada
## um de lado e junta tudo em tools/last_frame_actions.png.

const TILE := Vector2i(640, 480)
const COLUMNS := 4
const ROWS := 3
const BOB := 9
const GROUNDS := 16
const WING_CAP_TOWER := 29

const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B
const HURT: Array[StringName] = [&"Damage", &"Sm64_116", &"Sm64_117", &"Sm64_121", &"Sm64_122"]

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _camera := Camera3D.new()
var _sheet := Image.create_empty(TILE.x * COLUMNS, TILE.y * ROWS, false, Image.FORMAT_RGB8)
var _count := 0
## Analogico na direcao do mundo (x, z) e botoes do proximo tick
var _heading := Vector2.ZERO
var _buttons := 0


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.hud.hide()
	_camera.fov = 42.0
	add_child(_camera)
	await test.wait(1.0)
	_main.input_override = _get_input
	# --only=carry,fly roda so essas partes
	var parts := {hurt = _hurt_and_stomp, carry = _carry, ledge = _ledge, wall = _wall_kick, fly = _fly}
	var only: String = test.get_option("only", ",".join(parts.keys()))
	for part in only.split(","):
		await parts[StringName(part)].call()
	_sheet = _sheet.get_region(Rect2i(0, 0, _sheet.get_width(), ceili(float(_count) / COLUMNS) * TILE.y))
	var path: String = test.get_shot_path().replace(".png", "_actions.png")
	test.check(_sheet.save_png(path) == OK, "poses em %s" % path)


func _get_input(runtime: SM64Runtime) -> Dictionary:
	if runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = A if Engine.get_physics_frames() % 12 == 0 else 0}
	var basis := runtime.get_camera_transform(1.0).basis
	var world := Vector3(_heading.x, 0, _heading.y)
	return {stick = Vector2(world.dot(basis.x), -world.dot(basis.z)).limit_length(1.0), buttons = _buttons}


func _hurt_and_stomp() -> void:
	if not await _go_to_level(BOB, 10):
		return
	var goomba := await _go_near(&"bhvGoomba", Vector3(8, 1, 0))
	if goomba.is_empty():
		return
	# Fica parado na frente dele ate apanhar
	var clip := &""
	for attempt in 6:
		goomba = _find(&"bhvGoomba", goomba.slot)
		if goomba.is_empty():
			break
		_runtime.place_mario(goomba.position + Vector3(1.3, 0.1, 0))
		if await _wait_clip(HURT, 2.0, 4):
			clip = &"Damage"
			break
	await _shoot("dano", clip != &"")
	await _test.wait(3.5)

	goomba = await _go_near(&"bhvGoomba", Vector3(4, 1, 0))
	if goomba.is_empty():
		return
	var squashed := false
	for attempt in 4:
		goomba = _find(&"bhvGoomba", goomba.slot)
		if goomba.is_empty():
			break
		_runtime.place_mario(goomba.position + Vector3.UP * 3.0)
		for i in 40:
			await get_tree().physics_frame
			var now := _find(&"bhvGoomba", goomba.slot)
			if not now.is_empty() and now.action == 102:
				squashed = true
				await _test.wait(0.13)
				await _shoot("goomba pisado", true, now.position)
				break
		if squashed:
			break
	if not squashed:
		await _shoot("goomba pisado", false)


func _carry() -> void:
	if not await _go_to_level(BOB, 10):
		return
	const BOX := &"bhvBreakableBoxSmall"
	var box := _find(BOX)
	if not _test.check(not box.is_empty(), "caixa pequena em cena"):
		return
	# Anda contra ela e agarra
	_runtime.place_mario(box.position + Vector3(2.2, 0.3, 0))
	await _test.wait(1.0)
	_heading = Vector2(-0.6, 0)
	var held := false
	for i in 60:
		await get_tree().physics_frame
		_buttons = B if _runtime.get_mario().position.distance_to(box.position) < 1.25 and i % 8 == 0 else 0
		if str(SM64Names.ACTIONS.get(_runtime.get_mario().action)).contains("PICKING"):
			held = true
			break
	_heading = Vector2.ZERO
	_buttons = 0
	_test.check(held, "agarrou a caixa")
	await _test.wait(1.2)
	await _shoot("segurando parado", _main.mario.get_clip() == &"CarryFront")
	_heading = Vector2(0, 1)
	await _test.wait(0.6)
	await _shoot("andando com a caixa", _main.mario.get_clip() == MarioAnimations.MOVE)
	_heading = Vector2.ZERO
	await _test.wait(0.6)
	_buttons = B
	var threw := await _wait_clip([&"CarryFrontThrow", &"Sm64_101", &"Sm64_64", &"Sm64_65"], 1.5, 3)
	_buttons = 0
	await _shoot("arremessando", threw)
	await _test.wait(1.5)


func _ledge() -> void:
	if not await _go_to_level(BOB, 10):
		return
	const BOX := &"bhvBreakableBox"
	var box := _find(BOX)
	if not _test.check(not box.is_empty(), "caixa grande em cena"):
		return
	_runtime.place_mario(box.position + Vector3(1.75, 2.1, 0))
	_heading = Vector2(-1, 0)
	var hung := await _wait_clip([&"WallCatch"], 2.0, 4)
	_heading = Vector2.ZERO
	await _shoot("pendurado na beirada", hung)
	_buttons = A
	var up := await _wait_clip([&"WallCatchEndFast", &"WallCatchEnd"], 1.5, 4)
	_buttons = 0
	await _shoot("subindo da beirada", up)
	await _test.wait(1.0)


func _wall_kick() -> void:
	# Fachada do castelo, ao lado da porta
	if not await _go_to_level(GROUNDS, 0):
		return
	var kicked := false
	for x: float in [2.8, -2.8, 4.0]:
		_runtime.place_mario(Vector3(x, 9.0, -20.0 if absf(x) > 3.0 else -12.0))
		_heading = Vector2.ZERO
		await _test.wait(1.0)
		_heading = Vector2(0, -1)
		for i in 90:
			await get_tree().physics_frame
			var mario := _runtime.get_mario()
			var action := str(SM64Names.ACTIONS.get(mario.action))
			_buttons = A if mario.position.z < -27.0 and mario.forward_velocity > 6.0 else 0
			if action == "AIR_HIT_WALL":
				# So ha 5 ticks para chutar
				_buttons = 0 if _buttons == A else A
				await get_tree().physics_frame
				_buttons = A
				kicked = await _wait_clip([&"WallJump"], 0.6, 3)
				break
		if kicked:
			break
		print("    x %.0f: parou em %s, %s" % [x, _runtime.get_mario().position, SM64Names.ACTIONS.get(_runtime.get_mario().action)])
	_buttons = 0
	_heading = Vector2.ZERO
	await _shoot("chute na parede", kicked)
	await _test.wait(1.0)


func _fly() -> void:
	if not await _go_to_level(WING_CAP_TOWER, 10):
		return
	await _test.wait(1.0)
	# A mensagem da torre congela o jogo ate ser lida
	while _runtime.get_ui_state().dialog_id >= 0:
		await _test.wait(0.1)
	var is_flying := func() -> bool: return _runtime.get_mario().action == MarioView.ACTION_FLYING
	await _shoot("mergulhando no voo", is_flying.call(), _main.mario.position)
	# Puxa o analogico para subir, e depois faz uma curva
	_main.input_override = func(_core: SM64Runtime) -> Dictionary: return {stick = Vector2(0, -1), buttons = 0}
	await _test.wait(0.9)
	await _shoot("subindo no voo", is_flying.call(), _main.mario.position)
	_main.input_override = func(_core: SM64Runtime) -> Dictionary: return {stick = Vector2(0.8, 0), buttons = 0}
	await _test.wait(0.6)
	await _shoot("curva no voo", is_flying.call(), _main.mario.position)


func _go_to_level(level: int, node: int) -> bool:
	if _runtime.get_level_info().get("level_num", 0) == level:
		return true
	_main.input_override = _test.pilot.get_input
	_runtime.warp(level, 1, node)
	var arrived: bool = await _test.pilot.wait_for_level(level, 15.0, A)
	_test.check(arrived, "chegou a %s" % SM64Names.LEVELS.get(level, level))
	_main.input_override = _get_input
	await _test.wait(1.5)
	return arrived


## Leva o Mario para perto de um objeto do tipo, que so entao acorda.
func _go_near(behavior: StringName, offset: Vector3) -> Dictionary:
	var object := _find(behavior)
	if _test.check(not object.is_empty(), "%s em cena" % behavior):
		_runtime.place_mario(object.position + offset)
		await _test.wait(1.0)
	return object


func _find(behavior: StringName, slot := -1) -> Dictionary:
	var here: Vector3 = _runtime.get_mario().position
	var best := {}
	for object: Dictionary in _runtime.get_objects():
		if object.behavior != behavior or (slot >= 0 and object.slot != slot):
			continue
		if best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position):
			best = object
	return best


func _wait_clip(clips: Array, seconds: float, hold: int) -> bool:
	var held := 0
	for i in int(seconds * 30.0):
		await get_tree().physics_frame
		held = held + 1 if _main.mario.get_clip() in clips else 0
		if held >= hold:
			return true
	print("    animacao atual: %s, acao %s" % [_main.mario.get_clip(), SM64Names.ACTIONS.get(_runtime.get_mario().action)])
	return false


## Tres quartos de frente, para ver as maos e o rosto.
func _shoot(title: String, ok: bool, center := Vector3.INF) -> void:
	_test.check(ok, title)
	if center == Vector3.INF:
		center = _main.mario.position + Vector3.UP * 0.8
	var side := _main.mario.basis * Vector3(0.75, 0.3, 0.6)
	_camera.look_at_from_position(center + side.normalized() * 4.2, center)
	_camera.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var height := image.get_height()
	var width := height * TILE.x / TILE.y
	image = image.get_region(Rect2i((image.get_width() - width) / 2, 0, width, height))
	image.resize(TILE.x, TILE.y)
	_sheet.blit_rect(image, Rect2i(Vector2i.ZERO, TILE), Vector2i(_count % COLUMNS, _count / COLUMNS) * TILE)
	_count += 1
