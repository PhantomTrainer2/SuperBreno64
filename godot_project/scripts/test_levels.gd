extends Node
## Visita fases pelo warp do core, fotografa e mede. Com --only=9:bhvChainChomp,16
## visita so essas fases; depois dos dois-pontos, o behavior a fotografar de perto.
## --act=N entra pela estrela N; --photos pula a medicao; --list mostra os objetos em cena.

const TIMEOUT := 25.0

## fase, area, no de entrada, objetos a fotografar de perto
const STOPS: Array[Array] = [
	[16, 1, 0, []],
	[6, 1, 0, []],
	[9, 1, 10, []],
	[24, 1, 10, []],
	[5, 1, 10, []],
	[12, 1, 10, []],
]
## Os corredores do Castelo sao warps proprios; as outras fases entram pelo no 10.
const DEFAULT_NODES: Dictionary[int, int] = {6: 0, 16: 0, 26: 1}

var _test: Node
var _main: Main
var _camera := Camera3D.new()


func run(test: Node) -> void:
	_test = test
	_main = test.main
	add_child(_camera)
	_test.main.input_override = _answer_screens
	var only: String = _test.get_option("only", "")
	var stops: Array = STOPS
	if only != "":
		stops = []
		for entry in only.split(","):
			var fields := entry.split(":")
			var place := fields[0].split(".")
			var level := int(place[0])
			stops.append([level, int(place[1]) if place.size() > 1 else 1,
				int(place[2]) if place.size() > 2 else DEFAULT_NODES.get(level, 10), Array(fields.slice(1))])
	await _test.wait(1.0)
	for stop: Array in stops:
		await _visit(stop)


## Escolhe a primeira estrela e fecha os textos de entrada.
func _answer_screens(runtime: SM64Runtime) -> Dictionary:
	var ui := runtime.get_ui_state()
	var waiting: bool = ui.menu == SM64Runtime.MENU_STAR_SELECT or ui.dialog_id >= 0
	return {stick = Vector2.ZERO, buttons = SM64Runtime.BUTTON_A if waiting and Engine.get_physics_frames() % 20 < 3 else 0}


func _visit(stop: Array) -> void:
	var runtime := _main.runtime
	var level_name: String = SM64Names.LEVELS.get(stop[0], str(stop[0]))
	var info := runtime.get_level_info()
	var act := int(_test.get_option("act", "0"))
	if act > 0:
		runtime.set_rules({level_num = stop[0], act = act, star = SM64Runtime.STAR_ANY, flags = 0})
	if info.level_num != stop[0] or info.area_index != stop[1]:
		runtime.warp(stop[0], stop[1], stop[2])
	# So a espera e acelerada; a foto e a medicao saem no tempo normal
	Engine.physics_ticks_per_second = 120
	var deadline := Time.get_ticks_msec() + TIMEOUT * 1000.0
	while Time.get_ticks_msec() < deadline:
		info = runtime.get_level_info()
		if info.level_num == stop[0] and info.area_index == stop[1] and runtime.has_mario():
			break
		# O core ignora o warp enquanto o Mario le ou entra na fase
		if Engine.get_physics_frames() % 40 == 0 and info.level_num != stop[0] and runtime.has_mario() \
				and runtime.get_ui_state().dialog_id < 0:
			runtime.warp(stop[0], stop[1], stop[2])
		await get_tree().physics_frame
	await _test.wait(1.0)
	Engine.physics_ticks_per_second = 30
	if not _test.check(info.level_num == stop[0] and runtime.has_mario(), "chegou em %s (%.0f s)" % [level_name, Time.get_ticks_msec() / 1000.0]):
		return
	await _test.wait(0.5)
	await _test.capture(_shot("%s" % level_name.to_lower()))
	for behavior: String in stop[3]:
		await _shoot_object(level_name, behavior)
	if not SurfaceKinds.unknown.is_empty():
		print("  %d texturas fora da tabela de SurfaceKinds" % SurfaceKinds.unknown.size())
		var folder: String = _test.get_option("unknown", "")
		for id: int in SurfaceKinds.unknown:
			if folder != "":
				SurfaceKinds.unknown[id].save_png("%s/%d.png" % [folder, id])
		SurfaceKinds.unknown.clear()
	_main.camera.make_current()
	if not OS.get_cmdline_user_args().has("--photos"):
		await _test.wait(0.3)
		_test.start_measuring()
		await _test.wait(3.0)
		_test.report_performance(level_name)
	if OS.get_cmdline_user_args().has("--list"):
		print("  fase: %s" % runtime.get_level_info())
		var count := {}
		for object: Dictionary in runtime.get_objects():
			if object.visible:
				var key := "%s m%x b%d" % [object.behavior, object.model_id, object.batch]
				count[key] = count.get(key, 0) + 1
		print("  objetos: %s" % count)


func _shoot_object(level_name: String, spec: String) -> void:
	# behavior[@distancia[@x/y/z onde por o Mario]], em metros
	# ou view@x/y/z da camera@x/y/z do alvo[@x/y/z do Mario]
	var behavior := spec.get_slice("@", 0)
	if behavior == "view":
		await _shoot_view(level_name, spec.split("@"))
		return
	var distance := float(spec.get_slice("@", 1)) if spec.contains("@") else 5.0
	# Os objetos so existem de fato perto do Mario
	if spec.count("@") >= 2:
		var place := spec.get_slice("@", 2).split("/")
		_main.runtime.place_mario(Vector3(float(place[0]), float(place[1]), float(place[2])))
		await _test.wait(1.5)
	var here: Vector3 = _main.runtime.get_mario().position
	var best := {}
	for object: Dictionary in _main.runtime.get_objects():
		if object.behavior == behavior and object.visible:
			if best.is_empty() or here.distance_to(object.position) < here.distance_to(best.position):
				best = object
	if best.is_empty():
		_test.check(false, "%s em cena" % behavior)
		return
	var center: Vector3 = best.position + Vector3.UP * distance * 0.12
	_camera.fov = 45.0
	_camera.look_at_from_position(center + Vector3(0.55, 0.35, 0.8).normalized() * distance, center)
	_camera.make_current()
	await _test.wait(0.25)
	await _test.capture(_shot("%s_%s" % [level_name.to_lower(), behavior.trim_prefix("bhv")]))


func _shoot_view(level_name: String, spec: PackedStringArray) -> void:
	if spec.size() > 3:
		_main.runtime.place_mario(_to_position(spec[3]))
		await _test.wait(0.6)
	_camera.fov = 60.0
	_camera.look_at_from_position(_to_position(spec[1]), _to_position(spec[2]))
	_camera.make_current()
	await _test.wait(0.25)
	await _test.capture(_shot("%s_%s" % [level_name.to_lower(), "_".join(spec).validate_filename()]))


static func _to_position(text: String) -> Vector3:
	var place := text.split_floats("/")
	return Vector3(place[0], place[1], place[2])


func _shot(suffix: String) -> String:
	return _test.get_shot_path().replace(".png", "_%s.png" % suffix)
