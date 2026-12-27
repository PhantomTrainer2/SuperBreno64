extends Node
## Executa os golpes do Mario com os botoes de verdade, no Jardim do Castelo, e
## confere a animacao de cada um. Junta as poses em tools/last_frame_moves.png.

const TILE := Vector2i(300, 250)
const COLUMNS := 6

const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B
const Z := SM64Runtime.BUTTON_Z
const LAND := -1
const UP := SM64Runtime.EXTRA_THROW_UP
const DOWN := SM64Runtime.EXTRA_THROW_DOWN
const PUNCH := SM64Runtime.EXTRA_PUNCH
const FLAG_AIR := 1 << 11

## [nome, animacoes aceitas, roteiro de [ticks, analogico, botoes]]. Com LAND
## no lugar dos ticks, espera o Mario tocar o chao. A pose e
## capturada na primeira vez que a animacao tocar por tempo suficiente.
var _moves: Array[Array] = [
	["parado", [&"Wait"], [[20, 0, 0]]],
	["andar", [&"@move"], [[25, 0.35, 0]]],
	["correr", [&"@move"], [[45, 1, 0]]],
	["frear", [&"DashBrake"], [[45, 1, 0], [12, 0, 0]]],
	["meia-volta", [&"Turn"], [[45, 1, 0], [30, -1, 0]]],
	["pulo", [&"Jump"], [[12, 0, A], [30, 0, 0]]],
	["pulo duplo", [&"Jump2"], [[30, 1, 0], [6, 1, A], [LAND, 1, 0], [12, 1, A], [20, 1, 0]]],
	["pulo triplo", [&"Jump3"], [[30, 1, 0], [2, 1, A], [LAND, 1, 0], [2, 1, A], [LAND, 1, 0], [12, 1, A], [20, 1, 0]]],
	["agachar", [&"SquatWait"], [[25, 0, Z]]],
	["engatinhar", [&"SquatWalk"], [[15, 0, Z], [35, 0.7, Z]]],
	["mortal para tras", [&"JumpBack"], [[15, 0, Z], [4, 0, Z | A], [40, 0, 0]]],
	["pulo longo", [&"JumpBroad"], [[30, 1, 0], [2, 1, Z], [4, 1, Z | A], [35, 1, 0]]],
	["mortal lateral", [&"JumpTurn"], [[45, 1, 0], [5, -1, 0], [12, -1, A], [25, -1, 0]]],
	["bundada", [&"HipDropStart", &"HipDrop"], [[12, 0, A], [2, 0, 0], [3, 0, Z], [30, 0, 0]]],
	["soco", [&"KoopaCapPunchL"], [[2, 0, B], [30, 0, 0]]],
	["chute", [&"Sm64_102"], [[2, 0, B], [3, 0, 0], [2, 0, B], [3, 0, 0], [2, 0, B], [40, 0, 0]]],
	["mergulho", [&"Sm64_136"], [[45, 1, 0], [2, 1, B], [60, 1, 0]]],
	["voadora", [&"Kick"], [[8, 0, A], [2, 0, 0], [3, 0, B], [15, 0, 0]]],
	["cair", [&"Land"], [[2, 0, A], [35, 0, 0]]],
]

## Apertando sem parar
const ROLL_PRESSES := [[2, 1, Z | B], [2, 1, Z], [2, 1, Z | B], [2, 1, Z], [2, 1, Z | B], [2, 1, Z], [2, 1, Z | B], [2, 1, Z], [2, 1, Z | B], [2, 1, Z]]

## Os da movimentacao moderna: --only=modern. O quarto numero e o extra do input.
var _modern: Array[Array] = [
	["jogar o Cappy", [&"SpinCapStart"], [[2, 0, B], [35, 0, 0]]],
	["Cappy para cima", [&"SpinCapStartDoubleUp"], [[2, 0, 0, UP], [35, 0, 0]]],
	["Cappy para baixo", [&"SpinCapStartDoubleDown"], [[2, 0, 0, DOWN], [35, 0, 0]]],
	["Cappy no ar", [&"SpinCapAirStart"], [[10, 0, A], [2, 0, B], [LAND, 0, 0], [20, 0, 0]]],
	["Cappy para cima no ar", [&"SpinCapAirStartDoubleUp"], [[10, 0, A], [2, 0, 0, UP], [LAND, 0, 0], [20, 0, 0]]],
	["Cappy para baixo no ar", [&"SpinCapAirStartDoubleDown"], [[10, 0, A], [2, 0, 0, DOWN], [LAND, 0, 0], [20, 0, 0]]],
	["pulo no Cappy", [&"JumpCapCatchCommon"], [[4, 0, 0], [2, 1, B], [12, 0, B], [2, 1, A | B], [50, 1, B]]],
	["bundada e pulo", [&"JumpHipDrop"], [[12, 0, A], [2, 0, 0], [2, 0, Z], [LAND, 0, 0], [2, 0, 0], [3, 0, A], [40, 0, 0]]],
	["mergulho da bundada", [&"HeadSlidingStart"], [[12, 0, A], [2, 0, 0], [4, 0, Z], [2, 1, B], [50, 0, 0]]],
	["rolar", [&"Rolling", &"RollingStart"], [[12, 0, Z]] + ROLL_PRESSES + [[20, 1, Z], [20, 0, 0]]],
	["pulo longo", [&"JumpBroad"], [[30, 1, 0], [2, 1, Z], [4, 1, Z | A], [35, 1, 0]]],
	["soco", [&"KoopaCapPunchL"], [[2, 0, 0, PUNCH], [30, 0, 0]]],
	["parado", [&"Wait"], [[60, 0, 0]]],
]

var _script: Array = []
var _direction := Vector2.RIGHT
var _step := 0
var _ticks_left := 0
var _runtime: SM64Runtime
var _test: Node
var _main: Main
var _camera := Camera3D.new()
var _sheet := Image.create_empty(TILE.x * COLUMNS, TILE.y * 4, false, Image.FORMAT_RGB8)


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.hud.hide()
	_camera.fov = 40.0
	add_child(_camera)
	await test.wait(1.0)
	var part: String = test.get_option("only", "")
	if part == "modern" or test.get_option("modern", "") == "1":
		Settings.modern_movement = true
		_moves = _modern
	if part.begins_with("film:"):
		await _run_film(part.trim_prefix("film:"))
	elif part == "world":
		await _run_world()
	else:
		await _run_moves()
	_main.input_override = test.pilot.get_input
	var path: String = test.get_shot_path().replace(".png", "_moves%s.png" % ("_" + part.get_slice(":", 0) if part else ""))
	test.check(_sheet.save_png(path) == OK, "poses em %s" % path)


## Um golpe quadro a quadro: uma foto a cada --every ticks, em tools/last_frame_moves_film.png.
func _run_film(title: String) -> void:
	var found := _moves.filter(func(move: Array) -> bool: return move[0] == title.replace("_", " "))
	if not _test.check(not found.is_empty(), "golpe %s" % title):
		return
	_direction = Vector2.LEFT
	await _test.pilot.follow([Vector2(-13.3, 38.0)], 5.0)
	await _test.wait(0.7)
	var every := int(_test.get_option("every", "3"))
	var skip := int(_test.get_option("skip", "0"))
	_script = found[0][2] + [[40, 0, 0]]
	_step = -1
	_ticks_left = 0
	_main.input_override = _get_input
	var tick := 0
	var shot := 0
	while _step < _script.size() and shot < COLUMNS * 4:
		await get_tree().physics_frame
		tick += 1
		if tick > skip and tick % every == 0:
			var mario := _runtime.get_mario()
			print("    %d: %s anim %d quadro %d, %s" % [shot, SM64Names.ACTIONS.get(mario.action), mario.anim_id, mario.anim_frame, _main.mario.get_clip()])
			await _shoot(shot)
			shot += 1


## Arvore e agua, que dependem do lugar.
func _run_world() -> void:
	const MODEL_BUBBLY_TREE := 0x17
	var pilot: TestPilot = _test.pilot
	var trees := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.model_id == MODEL_BUBBLY_TREE)
	var here: Vector3 = _runtime.get_mario().position
	trees.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return here.distance_to(a.position) < here.distance_to(b.position))
	var tree: Vector3 = trees[0].position
	# A copa provisoria esconderia o Mario
	_main.objects.hide()
	pilot.jumping = true
	pilot.set_target(Vector2(tree.x, tree.z))
	_test.check(await _wait_clip([&"PoleWait", &"PoleClimb"], 12.0, 3), "agarrou a arvore em %s" % tree.round())
	pilot.jumping = false
	pilot.set_target(Vector2.INF)
	_test.check(await _wait_clip([&"PoleWait"], 3.0, 15), "segurando")
	await _shoot(0)
	# No poste vale o eixo Y puro. No topo, e preciso soltar e empurrar de novo
	_main.input_override = func(_core: SM64Runtime) -> Dictionary:
		return {stick = Vector2(0, 0 if Engine.get_physics_frames() % 40 == 0 else 1), buttons = 0}
	_test.check(await _wait_clip([&"PoleClimb"], 3.0, 15), "subindo")
	await _shoot(1)
	_test.check(await _wait_clip([&"PoleHandStandWait"], 8.0, 15), "parada de mao no topo")
	await _shoot(2)
	_main.input_override = pilot.get_input
	pilot.press = A
	await _test.wait(2.0)
	_main.objects.show()

	await pilot.follow([Vector2(-4, 12), Vector2(12, 8)], 8.0)
	# Pula a cerca do fosso
	pilot.jumping = true
	pilot.set_target(Vector2(18, -25))
	_test.check(await _wait_clip([&"SwimWait", &"SwimSurface"], 25.0, 1), "entrou na agua")
	pilot.jumping = false
	pilot.set_target(Vector2.INF)
	_test.check(await _wait_clip([&"SwimWait"], 4.0, 40), "boiando")
	await _shoot(3)
	_main.input_override = func(_core: SM64Runtime) -> Dictionary: return {stick = Vector2.ZERO, buttons = A}
	_test.check(await _wait_clip([&"SwimSurface"], 3.0, 12), "nadando")
	await _shoot(4)


func _wait_clip(clips: Array, seconds: float, hold: int) -> bool:
	var held := 0
	for i in int(seconds * 30.0):
		await get_tree().physics_frame
		held = held + 1 if _main.mario.get_clip() in clips else 0
		if held >= hold:
			return true
	print("    animacao atual: %s, acao %x" % [_main.mario.get_clip(), _runtime.get_mario().action])
	return false


## Fotografa o Mario de lado e guarda na folha de poses.
func _shoot(index: int) -> void:
	var center := _main.mario.position
	_camera.look_at_from_position(center + Vector3(0.6, 1.3, 4.2), center + Vector3(0, 0.75, 0))
	_camera.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var height := image.get_height()
	var width := height * TILE.x / TILE.y
	image = image.get_region(Rect2i((image.get_width() - width) / 2, 0, width, height))
	image.resize(TILE.x, TILE.y)
	_sheet.blit_rect(image, Rect2i(Vector2i.ZERO, TILE), Vector2i(index % COLUMNS, index / COLUMNS) * TILE)


func _run_moves() -> void:
	var test := _test
	var main := _main
	for i in _moves.size():
		var move := _moves[i]
		# Sempre do mesmo lugar, para nao sair da area plana
		main.input_override = test.pilot.get_input
		await test.pilot.follow([Vector2(-13.3, 42.0 if i % 2 == 0 else 38.0)], 5.0)
		await test.wait(0.7)
		_direction = Vector2.RIGHT if i % 2 == 0 else Vector2.LEFT
		_script = move[2]
		_step = -1
		_ticks_left = 0
		main.input_override = _get_input
		var held := 0
		var seen := {}
		var captured := false
		var restarts := 0
		var clip_time := 0.0
		while _step < _script.size():
			await get_tree().physics_frame
			var clip := main.mario.get_clip()
			seen[clip] = true
			if clip in move[1] and main.mario.get_clip_time() < clip_time:
				restarts += 1
			clip_time = main.mario.get_clip_time() if clip in move[1] else 0.0
			held = held + 1 if clip in move[1] else 0
			var last := _step == _script.size() - 1
			# As animacoes de locomocao precisam embalar; as outras, so da transicao
			if not captured and held >= (3 if move[0] in ["meia-volta", "soco"] else 6) and (move[1] != [&"@move"] or (last and _ticks_left < 5)):
				captured = true
				await _shoot(i)
		test.check(captured, "%s: %s" % [move[0], seen.keys()])
		if move[0] == "rolar":
			test.check(restarts <= 1, "o giro nao recomeca no meio: %d" % restarts)


func _get_input(_core: SM64Runtime) -> Dictionary:
	if _ticks_left == LAND and not _runtime.get_mario().action & FLAG_AIR:
		_ticks_left = 0
	if _ticks_left == 0:
		_step += 1
		if _step < _script.size():
			_ticks_left = _script[_step][0]
	if _step >= _script.size():
		return {stick = Vector2.ZERO, buttons = 0}
	if _ticks_left > 0:
		_ticks_left -= 1
	var now: Array = _script[_step]
	# Anda ao longo do eixo X do mundo, qualquer que seja a camera do jogo
	var basis := _runtime.get_camera_transform(1.0).basis
	var world := Vector3(_direction.x, 0, 0) * float(now[1])
	return {stick = Vector2(world.dot(basis.x), -world.dot(basis.z)).limit_length(absf(now[1])) , buttons = now[2], extra = now[3] if now.size() > 3 else 0}
