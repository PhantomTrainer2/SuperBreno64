extends Node
## Situacoes em que a animacao depende do lugar: teto, canhao, morte e portas. Cada uma vira
## uma folha de fotos em tools/last_frame_poses_<parte>.png. --only=ceiling,cannon roda so essas.

const TILE := Vector2i(400, 300)
const COLUMNS := 6
const GROUNDS := 16
const PICKING_UP_BOWSER := 0x00000390
const CASTLE := 6
const BOB := 9
const CCM := 5
const A := SM64Runtime.BUTTON_A
const B := SM64Runtime.BUTTON_B

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _camera := Camera3D.new()
var _sheet: Image
var _count := 0
var _heading := Vector2.ZERO
var _buttons := 0


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_camera.fov = 42.0
	add_child(_camera)
	await test.wait(1.0)
	_main.input_override = _get_input
	var parts := {ceiling = _ceiling, cannon = _cannon, zones = _zones, death = _death, door = _door, slope = _slope,
			bowser = _bowser, dorrie = _dorrie, mips = _mips, piranha = _piranha, objects = _objects,
			fight = _fight, cast = _cast, scenery = _scenery, bubble = _bubble, shaders = _shaders}
	for part in (test.get_option("only", "ceiling,cannon,death,door,slope") as String).split(","):
		_sheet = Image.create_empty(TILE.x * COLUMNS, TILE.y * 4, false, Image.FORMAT_RGB8)
		_count = 0
		_main.hud.hide()
		await parts[StringName(part)].call()
		_heading = Vector2.ZERO
		_buttons = 0
		_main.camera.make_current()
		var path: String = test.get_shot_path().replace(".png", "_poses_%s%s.png" % [part, test.get_option("object", "")])
		_sheet = _sheet.get_region(Rect2i(0, 0, _sheet.get_width(), maxi(1, ceili(float(_count) / COLUMNS)) * TILE.y))
		test.check(_sheet.save_png(path) == OK, "poses em %s" % path)


## Embaixo da rampa de madeira, que e um teto inclinado.
func _ceiling() -> void:
	if await _go(BOB, 1):
		await _hang(Vector3(-4.5, 0.3, 56.3), "teto inclinado")


func _hang(below: Vector3, title: String) -> void:
	_runtime.place_mario(below)
	_buttons = 0
	_heading = Vector2.ZERO
	await _test.wait(1.2)
	_buttons = A
	_test.check(await _wait_action("HANGING", 3.0), "%s: agarrou" % title)
	for i in 3:
		await _shoot()
		await _test.wait(0.15)
	_heading = Vector2(1, 0)
	await _test.wait(0.2)
	for i in 6:
		await _shoot()
		await _test.wait(0.1)
	_test.check(_main.mario.get_clip() == &"GrabCeilSwing", "%s: anda pendurado, %s" % [title, _main.mario.get_clip()])
	_heading = Vector2.ZERO
	await _test.wait(0.6)
	await _shoot()
	_buttons = 0
	await _test.wait(1.0)


func _cannon() -> void:
	if not await _go(BOB, 2):
		return
	var buddy := _find(&"bhvBobombBuddyOpensCannon")
	if not _test.check(not buddy.is_empty(), "o bob-omb rosa esta em cena"):
		return
	_runtime.place_mario(buddy.position + Vector3(0, 0.2, 1.4))
	await _test.wait(0.6)
	_heading = Vector2(0, -0.4)
	for i in 60:
		await get_tree().physics_frame
		_buttons = B if i % 10 == 0 else 0
		if _runtime.get_ui_state().dialog_id >= 0:
			break
	_heading = Vector2.ZERO
	_buttons = 0
	# A conversa e a cena da tampa abrindo
	var cannon := {}
	for i in 900:
		await get_tree().physics_frame
		cannon = _find(&"bhvCannon")
		if cannon and _find(&"bhvCannonClosed").is_empty() or i > 500 and cannon:
			break
	if not _test.check(not cannon.is_empty(), "canhao aberto"):
		return
	await _test.wait(1.0)
	_runtime.place_mario(cannon.position + Vector3(0, 4.0, 0))
	_test.check(await _wait_action("IN_CANNON", 4.0), "entrou no canhao")
	await _test.wait(0.3)
	_test.check(not _main.mario.visible, "Mario some dentro do canhao")
	for i in 300:
		await get_tree().physics_frame
		if _runtime.get_mario().action_state == 2:
			break
	_heading = Vector2(0.6, 0)
	await _test.wait(0.5)
	_heading = Vector2.ZERO
	_main.hud.show()
	_main.camera.make_current()
	_test.check(_main.hud._crosshair.is_visible_in_tree(), "mira na tela")
	await _test.capture(_test.get_shot_path().replace(".png", "_poses_crosshair.png"))
	_main.hud.hide()
	_buttons = A
	_test.check(await _wait_action("SHOT_FROM_CANNON", 2.0), "disparou")
	_buttons = 0
	for i in 5:
		await _shoot()
		await _test.wait(0.1)
	_test.check(_main.mario.visible, "Mario volta a aparecer")
	_test.check(_main.hud._crosshair.visible == false or not _main.hud.visible, "a mira some")
	await _test.wait(2.0)


## Monta as pecas de todos os modelos de cada fase, tambem os que so aparecem em certas
## estrelas, e acrescenta a level_variants.txt os shaders que faltarem: um que falte la trava
## o jogo na primeira vez em que aparece. --object=<n> roda so um terco das fases.
func _shaders() -> void:
	var third := int(_test.get_option("object", "0"))
	var levels: Array = Places.ENTRIES.keys()
	var factory := MaterialFactory.new()
	for i in levels.size():
		if third > 0 and i % 3 != third - 1:
			continue
		_main.input_override = _test.pilot.get_input
		_runtime.warp(levels[i], 1, Places.ENTRIES[levels[i]][1])
		if not _test.check(await _test.pilot.wait_for_level(levels[i], 15.0, A), "chegou a %s" % Places.ENTRIES[levels[i]][0]):
			continue
		var count: int = _runtime.add_model_parts()
		for id in count:
			var geometry := _runtime.get_part_geometry(id)
			if geometry.rooms.is_empty():
				continue
			var room: Dictionary = geometry.rooms[0]
			factory.apply(room.mesh, room.materials, geometry.materials)
			# Quais ficam sempre de frente para a camera, so o objeto sabe
			if geometry.materials.all(func(material: Dictionary) -> bool: return material.layer >= MaterialFactory.Layer.ALPHA):
				factory.apply(room.mesh, room.materials, geometry.materials, true)
		print("    %s: %d pecas, %d shaders" % [Places.ENTRIES[levels[i]][0], count, MaterialFactory.get_shader_count()])


## O canhao de bolhas da estrela 1: o primeiro tiro nao pode travar o jogo.
func _bubble() -> void:
	if not await _go(BOB, 1):
		return
	# O do alto do morro; o do comeco da fase nunca atira
	_runtime.place_mario(Vector3(13.88, 29.6, -23.83) + Vector3(4, 1, 3))
	await _test.wait(0.2)
	var cannon := _find(&"bhvWaterBombCannon")
	if not _test.check(not cannon.is_empty(), "o canhao de bolhas esta em cena"):
		return
	_main.camera.make_current()
	_test.mark()
	var shots := 0
	var had_bomb := false
	for tick in 600:
		await get_tree().physics_frame
		var bomb := not _find(&"bhvWaterBomb").is_empty()
		shots += int(bomb and not had_bomb)
		had_bomb = bomb
		if shots == 2 and tick % 5 == 0:
			break
	_test.check(shots > 0 and _test.get_worst_frame() < 40.0, "%d tiros de bolha, pior quadro: %.1f ms" % [shots, _test.get_worst_frame()])
	var target := _find(&"bhvWaterBomb")
	await _shoot(target.get("position", cannon.position), Vector3(5, 2, 5))


## Cai de muito alto ate a energia acabar.
func _death() -> void:
	if not await _go(BOB, 1):
		return
	var died := false
	for attempt in 4:
		_runtime.place_mario(Vector3(-66, 45, 60))
		await _test.wait(0.3)
		if await _wait_action("DEATH", 5.0):
			died = true
			break
	_test.check(died, "morreu: %s" % SM64Names.ACTIONS.get(_runtime.get_mario().action))
	for i in 10:
		await _shoot()
		await _test.wait(0.25)


## Escorrega sentado e de barriga: o corpo tem de acompanhar a ladeira.
func _slope() -> void:
	if not await _go(CCM, 1):
		return
	var random := RandomNumberGenerator.new()
	random.seed = 64
	var sat := false
	# So para as quedas nao machucarem nem prenderem o Mario na neve
	_runtime.set_moon_jump(true)
	for attempt in 30:
		_runtime.place_mario(Vector3(random.randf_range(-45, 45), 40, random.randf_range(-45, 45)))
		if await _wait_quiet("BUTT_SLIDE", 1.6):
			sat = true
			break
	_runtime.set_moon_jump(false)
	_test.check(sat, "sentado na ladeira")
	for i in 6:
		await _shoot()
		await _test.wait(0.08)
	_check_slope("sentado")
	_buttons = A
	await _test.wait(0.2)
	_buttons = 0
	await _test.wait(0.1)
	_buttons = B
	_test.check(await _wait_action("STOMACH_SLIDE", 3.0), "de barriga na ladeira")
	_buttons = 0
	for i in 8:
		await _shoot(Vector3.INF, _main.mario.basis.x * 2.5 + Vector3.UP * 3.0)
		await _test.wait(0.08)
	_check_slope("de barriga")


func _check_slope(title: String) -> void:
	var mario := _runtime.get_mario()
	var angle := rad_to_deg(_main.mario.basis.y.angle_to(mario.floor_normal))
	_test.check(angle < 12.0, "%s: %.0f graus entre o corpo e a ladeira (%.0f graus)" % [
		title, angle, rad_to_deg(Vector3.UP.angle_to(mario.floor_normal))])


func _door() -> void:
	_main.input_override = _test.pilot.get_input
	# A morte da parte anterior ainda pode estar levando o Mario ao castelo
	for i in 600:
		await get_tree().physics_frame
		if _runtime.has_mario() and _runtime.get_mario().action & Main.GROUP_MASK != Main.GROUP_CUTSCENE and _runtime.warp(CASTLE, 1, 0):
			break
	await _test.wait(1.0)
	if not _test.check(await _test.pilot.wait_for_level(CASTLE), "chegou ao Castelo"):
		return
	await _test.wait(1.5)
	_main.input_override = _get_input
	_runtime.place_mario(Vector3(-10.2, 1.0, 6.0))
	await _test.wait(1.5)
	var door := {}
	var here: Vector3 = _runtime.get_mario().position
	for object: Dictionary in _runtime.get_objects():
		if object.behavior == &"bhvDoor" and object.visible \
				and (door.is_empty() or here.distance_to(object.position) < here.distance_to(door.position)):
			door = object
	var toward: Vector3 = (here - door.position) * Vector3(1, 0, 1)
	toward = Vector3(signf(toward.x), 0, 0) if absf(toward.x) > absf(toward.z) else Vector3(0, 0, signf(toward.z))
	_runtime.place_mario(door.position + toward * 2.2 + Vector3.UP * 0.3)
	await _test.wait(0.8)
	_heading = Vector2(-toward.x, -toward.z) * 0.6
	_test.check(await _wait_action("DOOR", 4.0), "abre a porta")
	_heading = Vector2.ZERO
	var last: Vector3 = _main.mario.position
	var jump := 0.0
	var side := toward.cross(Vector3.UP)
	for i in 110:
		await get_tree().physics_frame
		var hip := _get_hip()
		if i > 0:
			jump = maxf(jump, last.distance_to(hip))
		last = hip
		if i % 7 == 0 and _count < COLUMNS * 3:
			await _shoot(door.position + Vector3.UP, side * 4.0 + toward * 2.5 + Vector3.UP * 1.0)
			last = _get_hip()
	_test.check(jump < 0.35, "o corpo atravessa a porta sem saltar (%.2f m no maior passo)" % jump)


func _bowser() -> void:
	if not await _go(30, 1):
		return
	await _film(&"bhvBowser", 7.0, 24, 14, Vector3(6, 0.5, 0))


## Vence o Bowser: agarra a cauda, gira, arremessa na bomba e espera a chave.
func _fight() -> void:
	if not await _go(30, 1):
		return
	for tick in 600: # A conversa do comeco
		await get_tree().physics_frame
		if tick > 60 and _runtime.get_ui_state().dialog_id < 0 \
				and not str(SM64Names.ACTIONS.get(_runtime.get_mario().action)).contains("DIALOG"):
			break
	var hit := false
	for throw in 5:
		if not await _grab_bowser():
			_test.check(false, "agarra a cauda do Bowser")
			return
		await _throw_bowser()
		hit = await _watch_explosion()
		if hit:
			break
	_test.check(hit, "o Bowser acerta a bomba")
	for i in 50: # Ele so fala, e solta a chave, com o Mario perto e olhando para ele
		var bowser := _find(&"bhvBowser")
		if i % 8 == 0 and not bowser.is_empty() and _runtime.get_ui_state().dialog_id < 0:
			_runtime.place_mario(bowser.position + Vector3(0, 0.1, 4.8))
			_heading = Vector2(0, -0.2)
		await _test.wait(0.25)
		if not _find(&"bhvBowserKey").is_empty():
			break
	_buttons = 0
	if not _test.check(not _find(&"bhvBowserKey").is_empty(), "a chave aparece"):
		return
	for i in 6:
		await _test.wait(0.5)
		var key := _find(&"bhvBowserKey")
		if not key.is_empty():
			await _shoot(key.position + Vector3.UP * 1.2, Vector3(0.3, 0.4, 1.0).normalized() * 5.0)


func _grab_bowser() -> bool:
	var view: CharacterView = _main.objects.characters[&"bowser"]
	for attempt in 40:
		var bowser := _find(&"bhvBowser")
		_runtime.place_mario(bowser.position - view.get_facing(bowser.slot).z * (2.6 + attempt % 3 * 0.4) + Vector3.UP * 0.05)
		_heading = Vector2(view.get_facing(bowser.slot).z.x, view.get_facing(bowser.slot).z.z) * 0.3
		await _test.wait(0.2)
		_buttons = SM64Runtime.BUTTON_B
		for tick in 10:
			await get_tree().physics_frame
			if _runtime.get_mario().action == PICKING_UP_BOWSER:
				_buttons = 0
				_heading = Vector2.ZERO
				await _test.wait(0.6)
				return true
		_buttons = 0
		await _test.wait(0.1)
	return false


func _throw_bowser() -> void:
	var here: Vector3 = _runtime.get_mario().position
	var frames := {}
	var yaw: float = _runtime.get_mario().face_angle.y
	for tick in 300:
		_heading = Vector2.from_angle(-tick * deg_to_rad(80.0))
		await get_tree().physics_frame
		frames[_find(&"bhvBowser").get("anim_frame", -1)] = true
		if tick % 13 == 0 and _count < 12:
			await _shoot(here + Vector3.UP, Vector3(0.3, 0.6, 1.0).normalized() * 9.0)
		var now: float = _runtime.get_mario().face_angle.y
		var turn := angle_difference(yaw, now)
		yaw = now
		var aimed := false
		for object: Dictionary in _runtime.get_objects():
			if object.behavior == &"bhvBowserBomb":
				var aim: Vector3 = object.position - here
				aimed = aimed or absf(angle_difference(yaw, atan2(aim.x, aim.z))) < 0.2
		if absf(turn) > 0.38 and aimed:
			break
	_buttons = SM64Runtime.BUTTON_B
	await get_tree().physics_frame
	await get_tree().physics_frame
	_buttons = 0
	_heading = Vector2.ZERO
	print("    arremesso apos %d quadros de animacao diferentes" % frames.size())


## A explosao, com o pior quadro do caminho.
func _watch_explosion() -> bool:
	var worst := 0.0
	var before := Time.get_ticks_usec()
	var since := -1
	_clock = 0.0
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		if since < 0 and not _find(&"bhvBowserBombExplosion").is_empty():
			since = now
		if since >= 0:
			worst = maxf(worst, (now - before) / 1000.0)
			if now - since > 1500000:
				break
		before = now
		_clock += get_process_delta_time()
		if since < 0 and _clock > 3.5:
			_clock = 0.0
			return false
	_test.check(worst < 60.0, "a explosao nao trava o jogo (pior quadro: %.1f ms)" % worst)
	return true


func _dorrie() -> void:
	if not await _go(7, 1):
		return
	# Sobe nela e bate com a bundada, para ela baixar o pescoco
	var dorrie := _find(&"bhvDorrie")
	_runtime.place_mario(dorrie.position + Vector3(0, 5.5, 0))
	await _test.wait(0.9)
	_buttons = A
	await _test.wait(0.3)
	_buttons = SM64Runtime.BUTTON_Z
	await _test.wait(0.3)
	_buttons = 0
	await _film(&"bhvDorrie", 24.0, 7, 8, Vector3.INF)
	# Vai pelo pescoco ate a cabeca, que o ergue
	_film_pilot = func(_tick: int) -> void:
		var ahead: Vector3 = _main.objects.characters[&"dorrie"].get_facing(_find(&"bhvDorrie").slot).z
		var from: Vector3 = _main.mario.position - _find(&"bhvDorrie").position
		var toward := ahead * minf(from.dot(ahead) + 1.2, 8.9) - from
		_heading = Vector2(toward.x, toward.z).normalized() * 0.5 if from.dot(ahead) < 8.6 else Vector2.ZERO
	await _film(&"bhvDorrie", 24.0, 17, 12, Vector3.INF)
	_film_pilot = Callable()


## O MIPS so aparece com 15 estrelas.
func _mips() -> void:
	var progress := _runtime.get_progress()
	for course in 3:
		progress[4 + course] = 0x7F
	_runtime.merge_progress(progress)
	_main.input_override = _test.pilot.get_input
	_runtime.warp(CASTLE, 3, 0)
	if not _test.check(await _test.pilot.wait_for_level(CASTLE), "chegou ao porao"):
		return
	await _test.wait(1.5)
	_main.input_override = _get_input
	await _film(&"bhvMips", 2.6, 18, 4, Vector3(3, 0.3, 0))


func _piranha() -> void:
	if not await _go(24, 1):
		return
	# Pula por perto para acordar a planta
	_film_pilot = func(tick: int) -> void: _buttons = SM64Runtime.BUTTON_A if tick % 20 < 5 else 0
	await _film(&"bhvPiranhaPlant", 5.0, 24, 5, Vector3(3.4, 0.3, 0))
	_test.check(_seen.has(&"Bite"), "a piranha morde")
	_film_pilot = Callable()


## Um retrato de cada objeto feito das pecas originais, e dos itens: [fase, area, behavior, distancia]
const PORTRAITS: Array[Array] = [
	[5, 1, &"bhvTuxiesMother", 7.0], [5, 1, &"bhvSmallPenguin", 2.5], [10, 1, &"bhvStar", 4.0],
	[29, 1, &"bhvCapSwitch", 9.0], [18, 1, &"bhvCapSwitch", 9.0], [28, 1, &"bhvCapSwitch", 9.0],
	[22, 1, &"bhvLllRotatingHexagonalPlatform", 12.0], [22, 1, &"bhvLllBowserPuzzlePiece", 16.0],
	[24, 1, &"bhvStar", 4.0, -1.0], [24, 1, &"bhvMessagePanel", 3.0], [9, 1, &"bhvMessagePanel", 3.0, -1.0],
	[14, 1, &"bhvTTCTreadmill", 14.0], [15, 1, &"bhvPlatformOnTrack", 9.0],
]


func _objects() -> void:
	var level := 0
	var wanted: String = _test.get_option("object", "")
	for portrait: Array in PORTRAITS:
		if not String(portrait[2]).contains(wanted):
			continue
		if portrait[0] != level:
			level = portrait[0]
			if not await _go(level, 1):
				continue
		var target := _find(portrait[2])
		if target.is_empty():
			print("    %s: nao ha na fase %d" % [portrait[2], level])
			continue
		# O jogo so desenha o que a camera dele ve
		for side: Vector3 in [Vector3(-3.5, 0.5, -3.5), Vector3(3.5, 0.5, 3.5), Vector3(-3.5, 0.5, 3.5), Vector3(3.5, 0.5, -3.5)]:
			_runtime.place_mario(target.position + side)
			await _test.wait(0.7)
			if _find(portrait[2]).get("visible", false):
				break
		var distance: float = portrait[3]
		print("    %d: %s da fase %d, %s" % [_count, portrait[2], level, _find(portrait[2])])
		await _shoot(_find(portrait[2]).get("position", target.position) + Vector3.UP * distance * 0.15,
				Vector3(0.45, 0.45, portrait[4] if portrait.size() > 4 else 1.0).normalized() * distance)


## O elenco em acao: [fase, area, estrela, behavior, distancia, ticks entre as fotos, onde por o Mario
## em relacao a ele, por onde o Mario chega]
const CAST: Array[Array] = [
	[9, 1, 1, &"bhvGoomba", 3.0, 5, Vector3(3.5, 0.3, 0)], [13, 1, 1, &"bhvKoopa", 3.2, 6, Vector3(3.0, 0.3, 0)],
	[9, 1, 1, &"bhvChainChomp", 8.0, 6, Vector3(5.0, 0.3, 3.0)], [9, 1, 2, &"bhvKoopa", 6.0, 6, Vector3(2.0, 0.3, 0)],
	[13, 1, 1, &"bhvFirePiranhaPlant", 9.0, 5, Vector3(5.0, 0.5, 0)], [13, 1, 1, &"bhvEnemyLakitu", 5.0, 8, Vector3(4.0, 0.3, 0)],
	[24, 1, 2, &"bhvBulletBill", 8.0, 6, Vector3(0, 0.3, 9.0)],
	[6, 1, 1, &"bhvToadMessage", 3.0, 8, Vector3(1.2, 0.2, 1.2), Vector3(-15.0, 0.3, 12.0)],
]


func _cast() -> void:
	var wanted: String = _test.get_option("object", "")
	for role: Array in CAST:
		if wanted != "%d_%d_%d_%s" % [role[0], role[1], role[2], String(role[3]).trim_prefix("bhv")]:
			continue
		if await _go(role[0], role[2], role[1], role[7] if role.size() > 7 else Vector3(-63, 1, 62)):
			await _film(role[3], role[4], 24, role[5], role[6])


## Chamada a cada tick de uma filmagem, e as animacoes que apareceram nela
var _film_pilot := Callable()
var _clock := 0.0
var _seen: Dictionary[StringName, int] = {}


## Fotografa um personagem de lado a cada tantos ticks. near: onde por o Mario, a partir dele.
func _film(behavior: StringName, distance: float, shots: int, every: int, near: Vector3) -> void:
	var target := _find(behavior)
	if not _test.check(not target.is_empty(), "%s em cena" % behavior):
		return
	if near != Vector3.INF:
		_runtime.place_mario(target.position + near)
	for i in shots:
		for tick in every:
			if _film_pilot.is_valid():
				_film_pilot.call(i * every + tick)
			await get_tree().physics_frame
		target = _find(behavior)
		if target.is_empty():
			break
		var view: CharacterView = _main.objects.characters[Characters.find(behavior, 0)]
		print("    %d: acao %d, animacao %d quadro %d, %s" % [_count, target.action, target.get("anim_id", -1),
			target.get("anim_frame", -1), view.get_clip(target.slot)])
		_seen[view.get_clip(target.slot)] = i
		var center: Vector3 = target.position + Vector3.UP * distance * 0.17
		await _shoot(center, view.get_facing(target.slot) * Vector3(-1.0 if behavior == &"bhvEnemyLakitu" else 1.0, 0.25, 0.4).normalized() * distance)


## Troca de fase varias vezes e mede o pior quadro de cada troca, da entrada ate o jogo andar.
func _zones() -> void:
	_main.input_override = _test.pilot.get_input
	var hitches: Array[String] = []
	for step: Array in [[6, 1, 0], [6, 3, 0], [6, 1, 0], [6, 2, 0], [16, 1, 0], [9, 1, 10], [6, 1, 0], [16, 1, 0], [22, 1, 10], [6, 1, 0]]:
		var generation: int = _runtime.get_level_info().generation
		_test.mark()
		_runtime.warp(step[0], step[1], step[2])
		var arrived: bool = await _test.pilot.wait_for_level(step[0], 15.0, A)
		while _runtime.get_level_info().generation == generation:
			await get_tree().physics_frame
		await _test.wait(2.0)
		var worst: float = _test.get_worst_frame()
		print("    fase %d.%d: pior quadro de %.0f ms" % [step[0], step[1], worst])
		if not arrived or worst > 50.0:
			hitches.append("%d.%d" % [step[0], step[1]])
	_test.check(hitches.is_empty(), "as trocas de fase nao travam: %s" % [hitches])
	await _go(BOB, 1)
	_test.mark()
	_buttons = A
	await _test.wait(0.35)
	_buttons = SM64Runtime.BUTTON_Z
	var pounded: bool = await _wait_action("GROUND_POUND", 1.0)
	_buttons = 0
	await _test.wait(1.2)
	_test.check(pounded and _test.get_worst_frame() < 50.0, "o primeiro ground pound nao trava (pior quadro: %.0f ms)" % _test.get_worst_frame())


## [fase, area, onde fica o Mario (e a sala visivel), para onde a camera olha, de onde]
const SCENERY: Array[Array] = [
	[22, 1, Vector3(-38, 3, 62), Vector3(0, 0, 0), Vector3(10, 9, 60)],
	[22, 1, Vector3(-38, 3, 62), Vector3(-25, 3, 40), Vector3(6, 4, 12)],
	[22, 2, Vector3(-3, 2, 22), Vector3(0, 0, 0), Vector3(20, 12, 16)],
	[19, 1, Vector3(-73, -25, 0), Vector3(-60, -20, 0), Vector3(20, 22, 30)],
	[8, 1, Vector3(6, 2, 65), Vector3(-20, 0, -10), Vector3(20, 40, 60)],
	[8, 1, Vector3(6, 2, 65), Vector3(-20, -2, 9), Vector3(24, 12, 12)],
	[8, 1, Vector3(6, 2, 65), Vector3(-20, -2, 78), Vector3(3, 6, 12)],
	[8, 1, Vector3(6, 2, 65), Vector3(40, 0, -40), Vector3(3, 4, 9)],
	[8, 2, Vector3(0, 2, 40), Vector3(0, 2, 0), Vector3(12, 18, 30)],
	[8, 2, Vector3(0, 2, 40), Vector3(0, 0, 20), Vector3(2, 5, 9)],
	[7, 1, Vector3(31, -40, 55), Vector3(33.7, -44.8, 47.5), Vector3(2, 5, 9)],
	[6, 3, Vector3(20, -11, -20), Vector3(24.8, -14.8, -26.6), Vector3(-6, 5, 7)],
	[6, 3, Vector3(29, -10, 19.7), Vector3(34.6, -7.7, 19.7), Vector3(-8, 0.5, 1)],
]


## Lava, areia movedica, metal liquido e os quadros que andam. --object=<fase> roda so uma.
func _scenery() -> void:
	var here := Vector2i.ZERO
	var wanted := int(_test.get_option("object", "0"))
	for view: Array in SCENERY:
		if wanted != 0 and view[0] != wanted:
			continue
		if here != Vector2i(view[0], view[1]):
			here = Vector2i(view[0], view[1])
			if not await _go(view[0], 1, view[1], view[2]):
				continue
		if _runtime.get_mario().position.distance_to(view[2]) > 3.0:
			_runtime.place_mario(view[2])
			await _test.wait(0.6)
		print("    %d: fase %d.%d, sala %d, Mario em %s" % [_count, view[0], view[1], _runtime.get_visible_room(),
				_runtime.get_mario().position])
		await _shoot(view[3], view[4])
	if wanted in [0, CASTLE]:
		await _castle_changes()


## O que muda no castelo conforme o save: a parede de Dire, Dire Docks e a luz do saguao.
func _castle_changes() -> void:
	var wall := Vector3(34.6, -7.7, 19.7)
	if not await _go(CASTLE, 1, 3, Vector3(29, -10, 19.7)):
		return
	_runtime.place_mario(Vector3(29, -10, 19.7))
	await _test.wait(0.6)
	var before: Vector3 = _runtime.get_paintings()[_find_painting(wall)].transform.origin
	var index := _find_painting(wall)
	var progress := _runtime.get_progress()
	progress[4 + 8] |= 1 # A primeira estrela de Dire, Dire Docks
	for course in [0, 1]:
		progress[4 + course] |= 0x7F
	_runtime.merge_progress(progress)
	for i in 600:
		await get_tree().physics_frame
		if _runtime.get_paintings()[index].transform.origin.x > 55.0:
			break
	await _test.wait(0.5)
	var after: Vector3 = _runtime.get_paintings()[index].transform.origin
	_test.check(after.x > 55.0, "a parede de Dire, Dire Docks recuou %.1f m" % (after.x - before.x))
	await _shoot(wall, Vector3(-8, 0.5, 1))
	_runtime.place_mario(Vector3(45, -10, 19.7))
	await _test.wait(0.6)
	await _shoot(wall + Vector3(after.x - before.x, 0, 0), Vector3(-10, 0.5, 1))
	if await _go(CASTLE, 1, 1, Vector3(-10.2, 1, 5)):
		await _shoot(Vector3(-10.2, 3, -4), Vector3(0, 2, 16))
		await _shoot(Vector3(-10.2, 10, -8), Vector3(0, -6, 12))


func _find_painting(point: Vector3) -> int:
	var best := 0
	var paintings := _runtime.get_paintings()
	for i in paintings.size():
		if point.distance_to(paintings[i].transform.origin) < point.distance_to(paintings[best].transform.origin):
			best = i
	return best


func _get_hip() -> Vector3:
	var skeleton: Skeleton3D = _main.mario.model.find_children("*", "Skeleton3D")[0]
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Hip")).origin


func _get_input(runtime: SM64Runtime) -> Dictionary:
	if runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = A if Engine.get_physics_frames() % 12 == 0 else 0}
	var basis := runtime.get_camera_transform(1.0).basis
	var world := Vector3(_heading.x, 0, _heading.y)
	return {stick = Vector2(world.dot(basis.x), -world.dot(basis.z)).limit_length(1.0), buttons = _buttons}


func _go(level: int, act: int, area := 1, at := Vector3(-63, 1, 62)) -> bool:
	_main.input_override = _test.pilot.get_input
	if _runtime.get_level_info().level_num == level and area == 1:
		# Ja estando na fase, join() so moveria o Mario, sem trocar a estrela
		_runtime.warp(GROUNDS, 1, 0)
		await _test.pilot.wait_for_level(GROUNDS)
		await _test.wait(1.0)
	_runtime.join({level_num = level, area_index = area, act = act, entry_area = 1, entry_node = 10}, at)
	var arrived: bool = await _test.pilot.wait_for_level(level, 15.0, A)
	for i in 300:
		if _runtime.get_level_info().area_index == area:
			break
		await get_tree().physics_frame
	arrived = arrived and _runtime.get_level_info().area_index == area
	_test.check(arrived, "chegou a %s, estrela %d" % [SM64Names.LEVELS.get(level, level), act])
	_main.input_override = _get_input
	await _test.wait(1.5)
	return arrived


func _find(behavior: StringName) -> Dictionary:
	var here: Vector3 = _runtime.get_mario().position
	var best := {}
	for object: Dictionary in _runtime.get_objects():
		if object.behavior == behavior and (best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position)):
			best = object
	return best


func _wait_quiet(part: String, seconds: float) -> bool:
	for i in int(seconds * 30.0):
		await get_tree().physics_frame
		if str(SM64Names.ACTIONS.get(_runtime.get_mario().action)).contains(part):
			return true
	return false


func _wait_action(part: String, seconds: float) -> bool:
	for i in int(seconds * 30.0):
		await get_tree().physics_frame
		if str(SM64Names.ACTIONS.get(_runtime.get_mario().action)).contains(part):
			return true
	print("    acao atual: %s em %s" % [SM64Names.ACTIONS.get(_runtime.get_mario().action), _runtime.get_mario().position])
	return false


func _shoot(center := Vector3.INF, from := Vector3.INF) -> void:
	if _count >= COLUMNS * 4:
		return
	if center == Vector3.INF:
		center = _main.mario.position + Vector3.UP * 0.8
	if from == Vector3.INF:
		from = _main.mario.basis * Vector3(3.6, 0.5, 1.8)
		from.y = 0.7
	_camera.look_at_from_position(center + from, center)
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
