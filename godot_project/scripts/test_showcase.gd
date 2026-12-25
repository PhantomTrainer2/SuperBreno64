extends Node
## Confere os modelos do Odyssey e tira as tres fotos do Milestone 3, com uma
## camera propria e o jogo rodando normalmente.

const LEVEL_CASTLE := 6
const LEVEL_BOB := 9
const Tour := preload("res://scripts/test_tour.gd")

const ACT_IDLE := 0x0C400201
const FLAG_AIR := 1 << 11

var _test: Node
var _main: Main
var _pilot: TestPilot
var _camera := Camera3D.new()
## Posicao da camera e do alvo em relacao ao Mario, girando com ele.
var _from := Vector3.ZERO
var _look := Vector3.ZERO


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_pilot = test.pilot
	add_child(_camera)
	process_priority = 100
	_main.hud.hide()
	_check_assets()
	await _shoot_portrait()
	await _shoot_jump()
	if _test.get_option("only", "") != "garden":
		await _shoot_goomba()


func _process(_delta: float) -> void:
	if _camera.current and _main.runtime.has_mario():
		var mario := Transform3D(Basis(Vector3.UP, _main.mario.rotation.y), _main.mario.position)
		_camera.look_at_from_position(mario * _from, mario * _look)


func _check_assets() -> void:
	_test.check(_main.mario.model != null, "mario.glb carregado")
	var missing := MarioAnimations.get_clips().filter(func(clip: StringName) -> bool: return not _main.mario.has_clip(clip))
	_test.check(missing.is_empty(), "todas as %d animacoes da tabela existem %s" % [MarioAnimations.get_clips().size(), missing])
	var unmapped := []
	for id in 209:
		if not MarioAnimations.BY_ANIM.has(id):
			unmapped.append(id)
	_test.check(unmapped.is_empty(), "as 209 animacoes do SM64 estao na tabela %s" % [unmapped])
	_test.check(_main.objects.characters.has(&"goomba"), "goomba.glb carregado")


func _frame(from: Vector3, look: Vector3, fov: float) -> void:
	_from = from
	_look = look
	_camera.fov = fov
	_camera.make_current()


func _shoot_portrait() -> void:
	# De costas para o castelo, com o sol no rosto
	await _pilot.follow([Vector2(-13.3, 38), Vector2(-13.3, 41.5)], 5.0)
	while _main.runtime.get_mario().action != ACT_IDLE:
		await get_tree().physics_frame
	_frame(Vector3(0.75, 1.3, 1.75), Vector3(0, 1.12, 0), 34.0)
	await _test.wait(1.2)
	var floor_gap: float = _main.runtime.get_mario().position.y - _main.runtime.get_mario().floor_height
	_test.check(_main.mario.get_clip() == &"Wait" and absf(floor_gap) < 0.02, "parado no chao, animacao Wait")
	await _test.capture(_shot("1_idle"))
	_frame(Vector3(1.5, 0.9, 3.4), Vector3(0, 0.75, 0), 34.0)
	await _test.wait(0.2)
	await _test.capture(_shot("1_body"))


func _shoot_jump() -> void:
	_frame(Vector3(3.0, 1.9, 3.3), Vector3(0, 0.0, 0), 55.0)
	_pilot.set_target(Vector2(-13.3, 26))
	await _test.wait(0.9)
	await _test.capture(_shot("2_run"))
	_pilot.jumping = true
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var mario := _main.runtime.get_mario()
		if mario.action & FLAG_AIR and mario.position.y - mario.floor_height > 1.0 and mario.velocity.y < 3.0:
			break
		await get_tree().physics_frame
	_test.check(_main.mario.get_clip() == &"Jump", "pulando, animacao %s" % _main.mario.get_clip())
	await _test.capture(_shot("2_jump"))
	_pilot.jumping = false
	_pilot.set_target(Vector2.INF)


func _shoot_goomba() -> void:
	var runtime := _main.runtime
	await _pilot.follow(Tour.TO_CASTLE_DOOR)
	if not _test.check(await _pilot.wait_for_level(LEVEL_CASTLE), "entrou no Castelo"):
		return
	await _test.wait(1.5)
	_pilot.jumping = true
	await _pilot.follow(Tour.TO_BOB_ROOM)
	await _pilot.follow([Vector2(-42, -4.6), Vector2(-56, -4.6)])
	_pilot.jumping = false
	if not _test.check(await _pilot.wait_for_level(LEVEL_BOB, 20.0, SM64Runtime.BUTTON_A), "entrou em Bob-omb Battlefield"):
		return
	await _test.wait(1.5)
	# Vai ate o goomba mais proximo e fotografa quando ele notar o Mario
	var deadline := Time.get_ticks_msec() + 25000
	var clips := {}
	while Time.get_ticks_msec() < deadline:
		var goomba := _find_goomba()
		if goomba.is_empty():
			break
		clips[_main.objects.characters[&"goomba"].get_clip(goomba.slot)] = true
		var here: Vector3 = runtime.get_mario().position
		if here.distance_to(goomba.position) < 4.5:
			break
		_pilot.set_target(Vector2(goomba.position.x, goomba.position.z))
		await get_tree().physics_frame
	_pilot.set_target(Vector2.INF)
	var found := _find_goomba()
	if not _test.check(not found.is_empty(), "%d goombas do Odyssey em cena" % _main.objects.characters[&"goomba"].get_count()):
		return
	await _test.wait(0.25)
	# De lado, com os dois no quadro
	found = _find_goomba()
	var middle: Vector3 = (found.position + runtime.get_mario().position) / 2.0
	var side: Vector3 = (found.position - runtime.get_mario().position).cross(Vector3.UP).normalized()
	_camera.fov = 50.0
	set_process(false)
	_camera.look_at_from_position(middle + side * 4.6 + Vector3.UP * 1.7, middle + Vector3.UP * 0.6)
	_camera.make_current()
	await _test.capture(_shot("3_bob"))
	for i in 20:
		await _test.wait(0.05)
		for slot: int in _main.objects.characters[&"goomba"].get_slots():
			clips[_main.objects.characters[&"goomba"].get_clip(slot)] = true
	print("  animacoes dos goombas: %s" % [clips.keys()])
	_test.check(clips.has(&"Find") or clips.has(&"Run"), "goomba reagiu ao Mario")
	_test.start_measuring()
	await _test.wait(4.0)
	_test.report_performance("Bob-omb Battlefield, perto dos goombas")


func _find_goomba() -> Dictionary:
	var here: Vector3 = _main.runtime.get_mario().position
	var best := {}
	for object: Dictionary in _main.runtime.get_objects():
		if object.behavior == &"bhvGoomba" and object.visible:
			if best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position):
				best = object
	return best


func _shot(suffix: String) -> String:
	return _test.get_shot_path().replace(".png", "_%s.png" % suffix)
