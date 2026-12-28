extends Node
## Pega os bones de metal e invisivel nas caixas do jogo, com e sem cor escolhida, e ve
## o traje entrar e sair.

const A := SM64Runtime.BUTTON_A
## SAVE_FLAG_HAVE_WING_CAP, METAL_CAP e VANISH_CAP: as caixas ja abertas
const CAP_FLAGS := 0x0E

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _camera := Camera3D.new()


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	_camera.fov = 30.0
	add_child(_camera)
	_main._load_costumes(Heroes.get_files(_main.mario.hero, PlayerColors.YELLOW))
	_main.mario.costume = PlayerColors.YELLOW
	await _test.wait(1.0)
	var progress := PackedByteArray()
	progress.resize(_runtime.get_progress().size())
	progress.encode_u32(0, CAP_FLAGS)
	_runtime.merge_progress(progress)
	for flag: int in [MarioView.FLAG_METAL_CAP, MarioView.FLAG_VANISH_CAP].slice(int(_test.get_option("from", "0"))):
		await _take_cap(flag)
	await _check_teleport()


## O Mario some e reaparece aos poucos no teleporte dentro da fase, com a roupa de volta no fim.
func _check_teleport() -> void:
	const BATTLEFIELD := 9
	_main.mario.retro = false
	_main.input_override = _test.pilot.get_input
	_runtime.warp(BATTLEFIELD, 1, 10)
	if not _test.check(await _test.pilot.wait_for_level(BATTLEFIELD, 15.0, A), "chegou a fase do teleporte"):
		return
	await _test.wait(2.0)
	var warps := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvFadingWarp")
	warps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.position.y < b.position.y)
	if not _test.check(not warps.is_empty(), "a fase tem teleportes"):
		return
	var from: Vector3 = warps[0].position
	_runtime.place_mario(from + Vector3(0, 0.3, 0))
	var seen: Dictionary[int, Array] = {MarioView.ACTION_FADE_OUT: [], MarioView.ACTION_FADE_IN: []}
	var body: MeshInstance3D = _main.mario._meshes[&"Body"]
	var shots := {MarioView.ACTION_FADE_OUT: "teleport_out", MarioView.ACTION_FADE_IN: "teleport_in"}
	var deadline := Time.get_ticks_msec() + 9000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var action: int = _runtime.get_mario().get("action", 0)
		if action in seen:
			seen[action].append(_main.mario._solid)
			if action in shots and _main.mario._solid > 0.4 and _main.mario._solid < 0.6:
				await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % shots[action]))
				shots.erase(action)
		elif seen[MarioView.ACTION_FADE_IN]:
			break
	var out: Array = seen[MarioView.ACTION_FADE_OUT]
	var back: Array = seen[MarioView.ACTION_FADE_IN]
	if not _test.check(not out.is_empty() and not back.is_empty(), "o teleporte funciona"):
		return
	_test.check(out[0] > 0.8 and out[-1] < 0.4, "o Mario some aos poucos (%.2f a %.2f)" % [out[0], out[-1]])
	_test.check(back[0] < 0.2 and back[-1] > 0.8, "e reaparece (%.2f a %.2f)" % [back[0], back[-1]])
	await _test.wait(0.3)
	_test.check(_main.mario._solid == 1.0 and body.material_override == null and _runtime.get_mario().position.distance_to(from) > 5.0,
			"no destino, com a roupa de sempre")


func _take_cap(flag: int) -> void:
	var metal := flag == MarioView.FLAG_METAL_CAP
	var what := "metal" if metal else "invisivel"
	_main.mario.retro = not metal
	var is_mario := _main.mario.hero == Heroes.MARIO
	var own := Heroes.get_outfit(_main.mario.hero, PlayerColors.YELLOW)
	var normal := own if metal or not is_mario else PlayerColors.RETRO_MODEL
	var level: int = int(_test.get_option("metal" if metal else "vanish", "17" if metal else "4"))
	_main.input_override = _test.pilot.get_input
	_runtime.warp(level, 1, 10)
	if not _test.check(await _test.pilot.wait_for_level(level, 15.0, A), "chegou a fase do bone %s" % what):
		return
	await _test.wait(2.0)
	_test.check(_main.mario._outfit[0] == normal, "comeca com o proprio traje")
	var boxes := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvExclamationBox")
	boxes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var from: Vector3 = _runtime.get_mario().position
		return a.position.distance_to(from) < b.position.distance_to(from))
	for box: Dictionary in boxes:
		_runtime.place_mario(box.position - Vector3(0, 2.6, 0))
		await _test.wait(0.6)
		_test.pilot.press = A
		_test.mark()
		for i in 60:
			await get_tree().physics_frame
			var caps := _runtime.get_objects().filter(func(object: Dictionary) -> bool: return "Cap" in object.behavior and object.behavior != &"bhvCapSwitch")
			if caps and i > 20:
				_runtime.place_mario(caps[0].position)
			if _test.get_worst_frame() > 50.0:
				print("    tick %d: quadro de %.0f ms, %s" % [i, _test.get_worst_frame(), _main.mario._outfit])
				_test.mark()
			if _runtime.get_mario().flags & flag:
				break
		if _runtime.get_mario().flags & flag:
			break
	if not _test.check(_runtime.get_mario().flags & flag != 0, "pegou o bone %s" % what):
		print("    caixas: %s" % [boxes.map(func(box: Dictionary) -> Vector3: return box.position)])
		return
	await _test.wait(0.5)
	_test.check(_test.get_worst_frame() < 50.0, "sem travar (pior quadro %.1f ms)" % _test.get_worst_frame())
	_test.check(_main.mario._outfit[0] == (own if not is_mario else PlayerColors.METAL_MODEL if metal else "") and _main.mario._outfit[2] != metal, "vestiu")
	await _test.wait(2.5)
	await _photograph(what)
	var seconds := 0.0
	while _runtime.get_mario().flags & flag and seconds < 40.0:
		await _test.wait(0.5)
		seconds += 0.5
	await _test.wait(0.2)
	_test.check(_main.mario._outfit[0] == normal and _main.mario._meshes[&"Body"].material_override == null, "acabou: volta ao traje de antes")
	await _photograph(what + "_depois")


func _photograph(suffix: String) -> void:
	var there := _main.mario.global_transform
	_main.hud.hide()
	_camera.look_at_from_position(there * Vector3(1.2, 1.5, 4.2), there * Vector3(0, 0.85, 0))
	_camera.make_current()
	await _test.wait(0.2)
	await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % suffix))
	_main.camera.make_current()
	_main.hud.show()
