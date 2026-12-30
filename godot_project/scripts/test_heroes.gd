extends Node
## Luigi, Peach e Yoshi no jogo de verdade: parados, correndo, com a habilidade de cada um e com
## o que eles jogam. Fotografa em tools/last_frame_heroes_*.png. --only=luigi,peach,yoshi,meal,colors,voices,classic,pound

const TILE := Vector2i(400, 360)
const COLUMNS := 6
const BOB := 9
const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B
const ACT_FLAG_AIR := 1 << 11
const ACT_SIDE_FLIP := 0x01000887
const ACT_GROUND_POUND := 0x008008A9

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _camera := Camera3D.new()
var _sheet := Image.create_empty(TILE.x * COLUMNS, TILE.y * 8, false, Image.FORMAT_RGB8)
var _count := 0
var _heading := Vector2.ZERO
var _buttons := 0
var _start := Vector3.ZERO
var _turn := 0.8


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_main.hud.hide()
	_camera.fov = 42.0
	add_child(_camera)
	_main.input_override = _get_input
	await test.wait(1.0)
	await _go_to_level(BOB)
	_start = _runtime.get_mario().position
	var only: String = test.get_option("only", "luigi,peach,yoshi,meal,colors,voices,classic,pound")
	for part in only.split(","):
		match part:
			"luigi": await _check_hero(Heroes.LUIGI)
			"peach": await _check_hero(Heroes.PEACH)
			"yoshi": await _check_hero(Heroes.YOSHI)
			"meal": await _check_meal()
			"colors": await _check_colors()
			"voices": await _check_voices()
			"classic": await _check_classics()
			"pound": await _check_pound()
	var path: String = test.get_shot_path().replace(".png", "_heroes_%s.png" % only.replace(",", "_"))
	_sheet = _sheet.get_region(Rect2i(0, 0, _sheet.get_width(), maxi(1, ceili(float(_count) / COLUMNS)) * TILE.y))
	_test.check(_sheet.save_png(path) == OK, "fotos em %s" % path)


func _get_input(runtime: SM64Runtime) -> Dictionary:
	if runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = A if Engine.get_physics_frames() % 12 == 0 else 0}
	var basis := runtime.get_camera_transform(1.0).basis
	var world := Vector3(_heading.x, 0, _heading.y)
	return {stick = Vector2(world.dot(basis.x), -world.dot(basis.z)).limit_length(1.0), buttons = _buttons}


func _check_hero(hero: int) -> void:
	var view := _main.mario
	var before := Time.get_ticks_usec()
	view.hero = hero
	view.costume = Heroes.DEFAULT_COLORS[hero]
	print("  %s montado em %.0f ms" % [Heroes.NAMES[hero], (Time.get_ticks_usec() - before) / 1000.0])
	for modern: bool in [false, true]:
		Settings.modern_movement = modern
		await _return_to_start()
		await _shoot(3.2)
		_heading = Vector2(0.7, 0.7)
		await _ticks(12)
		await _shoot(3.6)
		_heading = Vector2.ZERO
		await _ticks(35)
		# A habilidade: o A preso do comeco ao fim do pulo
		var seen := {}
		_buttons = A
		for i in 70:
			await _ticks(1)
			var mario := _runtime.get_mario()
			seen[mario.ability] = seen.get(mario.ability, 0) + 1
			if i == (20 if hero != Heroes.LUIGI else 12):
				await _shoot(3.6)
			if i > 5 and mario.action & MarioAnimations.FLAG_AIR == 0:
				break
		_buttons = 0
		await _ticks(25)
		_test.check(seen.get([0, 0, 1, 2][hero], 0) > 12, "%s, movimento %s: habilidade em uso por %s ticks" % [
				Heroes.NAMES[hero], "moderno" if modern else "classico", seen])
	await _return_to_start()
	_turn = 1.5
	_buttons = B
	await _ticks(4)
	for i in 3:
		await _shoot(5.0)
		await _ticks(4 if hero == Heroes.YOSHI else 6)
	var thrown: Node3D = view._tongue if hero == Heroes.YOSHI else view._cappy
	_turn = 0.8
	_buttons = 0
	await _ticks(50)
	_test.check(_runtime.get_thrown_cap(1.0).is_empty() and not thrown.visible, "o que ele joga volta")
	if hero != Heroes.YOSHI:
		_buttons = B
		await _ticks(18)
		_main.set_process(false)
		_test.check(thrown.visible, "e espera la fora com o botao preso")
		thrown.global_basis = Basis(Vector3.UP, 0.5).scaled(thrown.global_basis.get_scale())
		await _shoot(2.0, thrown.global_position + Vector3(0, 0.2, 0))
		_main.set_process(true)
		_buttons = 0
		await _ticks(45)
	for flag: int in [1, 2, 3]: # asas, metal e invisivel
		if _runtime.give_cap(flag):
			await _ticks(45)
			await _shoot(3.2)
	await _ticks(10)


## A lingua alcanca um Goomba, e ele vira moeda
func _check_meal() -> void:
	_main.mario.hero = Heroes.YOSHI
	_main.mario.costume = PlayerColors.GREEN
	Settings.modern_movement = true
	for attempt in 6:
		var target := _find(&"bhvGoomba")
		if not _test.check(not target.is_empty(), "um Goomba por perto"):
			return
		_runtime.place_mario(target.position + Vector3(3.5, 0.3, 0))
		_heading = Vector2.LEFT
		await _ticks(5)
		_heading = Vector2.ZERO
		await _ticks(8)
		var away: Vector3 = _find(&"bhvGoomba").position - _runtime.get_mario().position
		_heading = Vector2(away.x, away.z).normalized()
		_buttons = B
		await _ticks(3)
		_heading = Vector2.ZERO
		_buttons = 0
		_turn = 1.5
		await _shoot(5.0)
		await _ticks(3)
		await _shoot(5.0)
		await _ticks(3)
		await _shoot(5.0)
		await _ticks(4)
		await _shoot(5.0)
		var coin := false
		var coins: int = _runtime.get_ui_state().coins
		for i in 60:
			await _ticks(1)
			# Ela pode cair na mao do Yoshi antes de alguem a ver
			var near := _find(&"bhvYellowCoin")
			coin = coin or _runtime.get_ui_state().coins > coins \
					or not near.is_empty() and near.position.distance_to(_runtime.get_mario().position) < 4.0
			if i in [12, 30]:
				await _shoot(5.0)
		if coin:
			_test.check(true, "engoliu, e ele virou moeda")
			return
	_test.check(false, "a lingua engole um Goomba")


## O traje de Mario 64 de cada um, com o que ele joga, as asas e os outros bones
func _check_classics() -> void:
	var view := _main.mario
	Settings.modern_movement = true
	for hero: int in [Heroes.LUIGI, Heroes.PEACH, Heroes.YOSHI]:
		view.hero = hero
		view.retro = true
		_turn = 0.8
		await _return_to_start()
		_test.check(view._outfit[0] == Heroes.get_classic(hero) and view._classic, "%s de Mario 64" % Heroes.NAMES[hero])
		var odd := view.get_parts().filter(func(part: MeshInstance3D) -> bool: return "_64" not in part.mesh.resource_path)
		_test.check(odd.is_empty(), "nenhuma peca do Odyssey sobrou: %s" % [odd])
		await _shoot(3.2)
		_turn = 1.5
		_buttons = B
		await _ticks(12)
		await _shoot(5.0)
		await _ticks(14)
		if hero != Heroes.YOSHI:
			_main.set_process(false)
			view._cappy.global_basis = Basis(Vector3.UP, 0.5).scaled(view._cappy.global_basis.get_scale())
			await _shoot(2.0, view._cappy.global_position + Vector3(0, 0.2, 0))
			_main.set_process(true)
		_buttons = 0
		_turn = 0.8
		await _ticks(50)
		for flag: int in [1, 2, 3]:
			if _runtime.give_cap(flag):
				await _ticks(45)
				await _shoot(3.2)
		view.retro = false
		await _ticks(5)
		_test.check(view._outfit[0] == Heroes.get_outfit(hero, view.costume) and not view._classic \
				and view.get_parts().all(func(part: MeshInstance3D) -> bool: return "_64" not in part.mesh.resource_path), "e volta ao de sempre")


func _check_voices() -> void:
	var view := _main.mario
	var voice := _main.voice
	for hero: int in [Heroes.LUIGI, Heroes.PEACH, Heroes.YOSHI, Heroes.MARIO]:
		var name := Heroes.NAMES[hero]
		view.hero = hero
		await _return_to_start()
		if hero != Heroes.MARIO:
			# Como quem pula assim que a fase abre
			for i in 300:
				if hero not in HeroVoice._tasks:
					break
				await _ticks(1)
			HeroVoice._lines.erase(hero)
			voice.said.clear()
			_buttons = A
			await _ticks(3)
			_buttons = 0
			_test.check(HeroVoice.Kind.NONE in voice.said, "%s nao fala com a voz do Mario enquanto a dele e lida: %s" % [name, voice.said])
			await _return_to_start()
		for i in 300:
			if hero == Heroes.MARIO or voice.has_voice(hero):
				break
			await _ticks(1)
		await _ticks(5)
		voice.said.clear()
		_buttons = A
		await _ticks(12)
		_buttons = 0
		await _ticks(20)
		if hero == Heroes.MARIO:
			_test.check(voice.said.is_empty(), "o Mario segue com a voz do jogo")
			return
		_test.check(voice.has_voice(hero) and HeroVoice.Kind.JUMP in voice.said and HeroVoice.Kind.HURT not in voice.said, "%s fala ao pular: %s (voz %s, acao 0x%08X)" % [name, voice.said, voice.has_voice(hero), _runtime.get_mario().action])
		var known: Dictionary = voice._lines[hero]
		_test.check(known[0x00].size() > 1, "%s fala com as proprias gravacoes, e nao com as do Mario" % name)
		for id: int in HeroVoice.KINDS:
			if id not in known:
				_test.check(id >= 0xF0 and hero != Heroes.YOSHI, "%s nao tem o que dizer no som 0x%02X" % [name, id])
				continue
			for line: AudioStreamWAV in known[id]:
				if line.get_length() < 0.05 or line.get_length() > 2.5:
					_test.check(false, "%s: som 0x%02X de %.2f s" % [name, id, line.get_length()])
	voice.stop()


## A bundada saindo do mortal lateral, com o analogico para tras: o modelo olha sempre para onde vai
func _check_pound() -> void:
	const RUNNING := Vector2.RIGHT
	const LAWN := Vector3(-13.3, 4.0, 40.0)
	_runtime.warp(16, 1, 0)
	_test.check(await _test.pilot.wait_for_level(16, 15.0, A), "chegou ao gramado do castelo")
	_main.input_override = _get_input
	await _ticks(45)
	for hero in Heroes.COUNT:
		if not str(hero) in _test.get_option("heroes", "0,1,2,3"):
			continue
		_main.mario.hero = hero
		_main.mario.costume = Heroes.DEFAULT_COLORS[hero]
		for modern: bool in [false, true]:
			Settings.modern_movement = modern
			var worst := 0.0
			var ticks := 0
			var flips := 0
			for wait: int in [3, 8, 14]:
				_runtime.place_mario(LAWN)
				await _ticks(40)
				_heading = RUNNING
				await _ticks(35)
				_heading = -RUNNING
				await _ticks(5)
				_buttons = A
				await _ticks(wait)
				flips += int(_runtime.get_mario().action == ACT_SIDE_FLIP)
				_buttons = SM64Runtime.BUTTON_Z
				for i in 40:
					await _ticks(1)
					var mario := _runtime.get_mario()
					if mario.action == ACT_GROUND_POUND:
						ticks += 1
						var forward := _runtime.get_mario_transform(1.0).basis.z
						worst = maxf(worst, absf(angle_difference(atan2(forward.x, forward.z), mario.face_angle.y)))
						if wait == 8 and ticks % 8 == 4:
							await _shoot(3.6)
					elif ticks > 0 and mario.action & ACT_FLAG_AIR == 0:
						break
				_buttons = 0
				_heading = Vector2.ZERO
				await _ticks(30)
			_test.check(flips == 3 and ticks > 30 and worst < 0.1, "%s, movimento %s: em %d mortais e %d ticks de bundada, virado no maximo %.0f graus" % [
					Heroes.NAMES[hero], "moderno" if modern else "classico", flips, ticks, rad_to_deg(worst)])


func _find(behavior: StringName) -> Dictionary:
	var here: Vector3 = _runtime.get_mario().position
	var best := {}
	for object: Dictionary in _runtime.get_objects():
		if object.behavior == behavior and (best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position)):
			best = object
	return best


## Longe do Bob-omb rosa, que puxa conversa com quem aperta A ou B perto dele
func _return_to_start() -> void:
	_runtime.place_mario(_start + Vector3(-5, 0.3, 5))
	await _ticks(30)
	for i in 60:
		if not _runtime.get_mario().action & ACT_FLAG_AIR:
			break
		await _ticks(1)


func _check_colors() -> void:
	for hero in range(1, Heroes.COUNT):
		_main.mario.hero = hero
		for color in PlayerColors.COUNT:
			_main.mario.costume = color
			await _ticks(3)
			await _shoot(3.2)
	_test.check(true, "cores fotografadas")


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _shoot(distance: float, target := Vector3.INF) -> void:
	if target == Vector3.INF:
		target = _main.mario.global_position + Vector3(0, 0.85, 0)
	# De tres quartos, de frente para ele
	var side := _main.mario.global_basis.z.rotated(Vector3.UP, _turn).normalized()
	_camera.look_at_from_position(target + side * distance + Vector3(0, distance * 0.12, 0), target)
	_camera.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var height := image.get_height()
	var width := height * TILE.x / TILE.y
	image = image.get_region(Rect2i((image.get_width() - width) / 2, 0, width, height))
	image.resize(TILE.x, TILE.y)
	_sheet.blit_rect(image, Rect2i(Vector2i.ZERO, TILE), Vector2i(_count % COLUMNS * TILE.x, _count / COLUMNS * TILE.y))
	_count += 1


func _go_to_level(level: int) -> void:
	_main.input_override = _test.pilot.get_input
	_runtime.warp(level, 1, 10)
	_test.check(await _test.pilot.wait_for_level(level, 15.0, A), "chegou a fase %d" % level)
	_main.input_override = _get_input
	await _ticks(45)
