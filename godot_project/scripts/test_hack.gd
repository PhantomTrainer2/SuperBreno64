extends Node
## Passeia por uma hackrom (--rom): o comeco dela, o Mario andando e todas as fases que ela
## tem, em folhas de fotos. --only=9,24 visita so essas; --only=start fica no comeco.
## --fps=1 mede o desempenho em cada uma.

const ACT_FIRST_PERSON := 0x0C000227
const SHEET := Vector2i(4, 3)
const PHOTO := Vector2i(480, 270)
const NODES: Array[int] = [10, 0, 1]

var _test: Node
var _main: Main
var _sheet := Image.create_empty(PHOTO.x * SHEET.x, PHOTO.y * SHEET.y, false, Image.FORMAT_RGB8)
var _photos := 0
var _gained := 0
var _sheets := 0


func run(test: Node) -> void:
	_test = test
	_main = test.main
	var runtime := _main.runtime
	_main.input_override = _play
	if not _test.check(runtime.is_running(), "a ROM comeca: %s" % runtime.get_last_error()):
		return
	print("  fases: %s" % [range(1, Roms.COURSES + 1).map(func(course: int) -> String: return UiStyle.course_title(runtime, course))])
	await _test.wait(1.0)
	await _photograph()
	var info := runtime.get_level_info()
	print("  comeca na fase %d, area %d" % [info.level_num, info.area_index])
	var start: Vector3 = runtime.get_mario().position if runtime.has_mario() else Vector3.ZERO
	_check_progress(runtime)
	await _test.wait(9.0)
	_test.check(runtime.has_mario() and runtime.get_mario().position.distance_to(start) > 1.0, "o Mario anda")
	_test.check(runtime.get_ui_state().stars == _gained, "o placar mostra %d estrelas" % _gained)
	await _photograph()
	var only: String = _test.get_option("only", "")
	var levels: Array = range(4, 37) if only == "" else Array(only.split(",")).filter(func(text: String) -> bool: return text != "start").map(func(text: String) -> int: return int(text))
	var missing: Array[int] = []
	for level: int in levels:
		if not await _visit(level):
			missing.append(level)
		if not runtime.is_running():
			_test.check(false, "a ROM parou na fase %d: %s" % [level, runtime.get_last_error()])
			_main.start_core()
			await _test.wait(1.0)
	print("  sem chegar: %s" % [missing])
	if _photos > 0:
		await _save_sheet()
	_test.check(missing.size() < maxi(levels.size(), 1), "chegou a %d fases" % (levels.size() - missing.size()))


## O que chega dos outros jogadores entra no save, seja ele do tamanho que for.
func _check_progress(runtime: SM64Runtime) -> void:
	var bytes := runtime.get_progress()
	var stars: int = runtime.get_ui_state().stars
	if not _test.check(bytes.size() >= Session.PROGRESS_SIZE, "o save tem lugar para %d fases" % Session._count_courses(bytes)):
		return
	for course: int in [1, 9]:
		bytes[Session.PROGRESS_STARS + course - 1] |= 5
	bytes[0] |= 1 # SAVE_FLAG_FILE_EXISTS
	_test.check(runtime.merge_progress(bytes) and runtime.get_progress() == bytes and not runtime.merge_progress(bytes),
			"as estrelas dos outros entram uma vez so")
	_test.check(runtime.get_course_progress(9).x & 5 == 5, "nas fases certas")
	_gained = stars + 4


## Anda em circulos largos; aperta A nos textos e para sair da primeira pessoa.
func _play(runtime: SM64Runtime) -> Dictionary:
	var ui := runtime.get_ui_state()
	var waiting: bool = ui.menu != SM64Runtime.MENU_NONE or ui.dialog_id >= 0 \
			or (runtime.has_mario() and runtime.get_mario().action == ACT_FIRST_PERSON)
	var angle := Time.get_ticks_msec() / 3000.0
	return {stick = Vector2.ZERO if waiting else Vector2(sin(angle), cos(angle)), buttons = SM64Runtime.BUTTON_A if waiting and Engine.get_physics_frames() % 20 < 3 else 0}


func _visit(level: int) -> bool:
	var runtime := _main.runtime
	Engine.physics_ticks_per_second = 90
	var arrived := false
	for node in NODES:
		if not runtime.is_running():
			break
		runtime.warp(level, 1, node)
		var deadline := Time.get_ticks_msec() + 2500
		while Time.get_ticks_msec() < deadline and runtime.is_running() and not arrived:
			arrived = runtime.get_level_info().level_num == level and runtime.has_mario()
			await get_tree().physics_frame
		if arrived:
			break
	if arrived:
		await _test.wait(0.9)
	Engine.physics_ticks_per_second = 30
	if arrived and runtime.is_running():
		var info := runtime.get_level_info()
		print("  fase %d.%d: %s" % [level, info.area_index, UiStyle.course_name(runtime, info.course_num) if info.get("course_num", 0) else ""])
		await _photograph()
		if _test.get_option("fps", "") != "":
			await _test.wait(2.0)
			_test.start_measuring()
			await _test.wait(5.0)
			_test.report_performance("fase %d" % level)
	return arrived


func _photograph() -> void:
	await RenderingServer.frame_post_draw
	var photo := get_viewport().get_texture().get_image()
	photo.convert(Image.FORMAT_RGB8)
	photo.resize(PHOTO.x, PHOTO.y, Image.INTERPOLATE_BILINEAR)
	_sheet.blit_rect(photo, Rect2i(Vector2i.ZERO, PHOTO), Vector2i(_photos % SHEET.x, _photos / SHEET.x) * PHOTO)
	_photos += 1
	if _photos == SHEET.x * SHEET.y:
		await _save_sheet()


func _save_sheet() -> void:
	var path: String = _test.get_shot_path().replace(".png", "_hack_%d.png" % _sheets)
	_sheet.save_png(path)
	print("  folha: %s" % path)
	_sheet.fill(Color.BLACK)
	_sheets += 1
	_photos = 0
