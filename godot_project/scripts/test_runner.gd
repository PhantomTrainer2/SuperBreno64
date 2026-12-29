extends Node
## Validacao automatica, usada por tools/run_godot_test.ps1:
##   godot --path godot_project -- --test [--scenario=garden|tour|restart|controls|showcase|moves|levels|doors|actions|hud|menu|solo|mp|versus|binds|caps|camera|update|poses|modern|heroes] [--shot=arquivo.png]
## Imprime as metricas, salva uma captura e sai com 0 se tudo passar.

const WARMUP_SECONDS := 2.0
const MIN_FPS_1_PERCENT_LOW := 60.0
const LEVEL_CASTLE_GROUNDS := 16
const MAX_STILL_SECONDS := 0.35


## Um erro de script interrompe a funcao em que ocorre, e com ela o resto das
## verificacoes; sem isto o teste passaria por nao ter verificado nada.
class ScriptErrors extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1


var main: Main
var failures := 0
var pilot := TestPilot.new()

var _frame_times := PackedFloat64Array()
var _measuring := false
var _last_frame := 0
var _worst_frame := 0.0
var _marked_underruns := 0
var _checks := 0
var _script_errors := ScriptErrors.new()
var _flicker: FlickerWatch
## Pose do Mario no ultimo quadro, ha quanto tempo ela nao muda e o que ja congelou
var _pose: Array[Transform3D] = []
var _still := 0.0
var _frozen := {}


func _enter_tree() -> void:
	OS.add_logger(_script_errors)
	main = get_parent()
	# O de poses ganha estrelas, o que mudaria os outros testes
	# Cada execucao com --object tem o proprio save, para rodarem juntas
	# --mute=1 toca na placa de som de verdade, para medir o audio, sem ninguem ouvir
	AudioServer.set_bus_mute(0, get_option("mute", "") != "")
	main.save_dir = "user://sm64_save_%s%s" % ["poses" if get_option("scenario", "") == "poses" else "test", get_option("object", "")]
	main.follow_focus = false
	Settings.persistent = false
	Roms.persistent = false
	# --hero=N joga com outro personagem
	Settings.hero = clampi(int(get_option("hero", "0")), 0, Heroes.COUNT - 1)
	# --rom roda uma hackrom, ou a propria original no motor das hackroms
	var rom := get_option("rom", "")
	if rom != "":
		var id := rom.get_file().sha1_text()
		Roms.hacks[id] = {name = Roms.clean_name(rom.get_file().get_basename()), path = rom, courses = []}
		Roms.selected = id
		if get_option("scenario", "") == "hack":
			SaveSlots.erase(Roms.get_save_dir(main.save_dir))


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_window().mode = Window.MODE_FULLSCREEN
	add_child(pilot)
	pilot.main = main
	_flicker = FlickerWatch.new(main)
	add_child(_flicker)
	main.input_override = pilot.get_input
	var scenario: String = get_option("scenario", "garden")
	print("== Teste: %s" % scenario)
	if not main.is_prepared:
		await main.prepared
	await get_tree().process_frame
	match scenario:
		"garden": await _run_garden()
		"tour", "showcase", "moves", "levels", "doors", "actions", "hud", "menu", "solo", "mp", "versus", "binds", "caps", "camera", "debug", "modern", "heroes", "security", "poses", "update", "roms", "hack":
			await _run_script("test_%s.gd" % scenario)
		"restart": await _run_restart()
		"controls": await _run_controls()
		_: check(false, "cenario desconhecido")
	check(_frozen.is_empty(), "nenhuma pose do Mario congelada: %s" % _frozen)
	check(_flicker.found.is_empty(), "nenhum personagem tremendo entre duas poses: %s" % _flicker.found)
	if _checks == 0 or _script_errors.count > 0:
		check(false, "%d verificacoes, %d erros de script" % [_checks, _script_errors.count])
	var variants := MaterialFactory.remember_variants()
	if variants > 0:
		print("  %d combinacoes novas em level_variants.txt" % variants)
	print("RESULTADO: %s" % ("PASSOU" if failures == 0 else "FALHOU (%d)" % failures))
	get_tree().quit(0 if failures == 0 else 1)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	_flicker.set_process(not _measuring) # Ele pesaria na medida
	if _measuring:
		_frame_times.append((now - _last_frame) / 1000.0)
	_worst_frame = maxf(_worst_frame, (now - _last_frame) / 1000.0)
	_last_frame = now
	_watch_pose(_delta)


## As animacoes do SM64 nunca param por muito tempo: uma pose imovel e uma animacao que
## acabou antes da hora. Fora ficam as que o proprio jogo segura no ultimo quadro.
func _watch_pose(delta: float) -> void:
	if not main.mario.visible or main.mario.model == null or not main.runtime.is_running():
		_still = 0.0
		return
	var skeleton: Skeleton3D = main.mario.model.find_children("*", "Skeleton3D")[0]
	var pose: Array[Transform3D] = []
	for bone in skeleton.get_bone_count():
		pose.append(skeleton.get_bone_pose(bone))
	_still = _still + delta if pose == _pose else 0.0
	_pose = pose
	var clip := main.mario.get_clip()
	# A queda da bundada e a derrapagem sao uma pose so, por mais que durem
	if _still > MAX_STILL_SECONDS and clip not in [&"HipDrop", &"DashBrake"] and not String(clip).begins_with(MarioAnimations.SM64_PREFIX):
		var mario := main.runtime.get_mario()
		var key := "%s anim %d %s" % [SM64Names.ACTIONS.get(mario.action), mario.anim_id, clip]
		_frozen[key] = maxf(_frozen.get(key, 0.0), snappedf(_still, 0.01))


## O menu e a partida em grupo comecam na tela inicial.
func starts_playing() -> bool:
	return get_option("scenario", "garden") not in ["menu", "solo", "mp", "versus", "security", "update", "roms"]


func check(ok: bool, what: String) -> bool:
	_checks += 1
	print("  [%s] %s" % [" OK " if ok else "FALHOU", what])
	if not ok:
		failures += 1
	return ok


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func start_measuring() -> void:
	_frame_times.clear()
	_measuring = true


func report_performance(where: String) -> void:
	_measuring = false
	var sorted := _frame_times.duplicate()
	sorted.sort()
	var total := 0.0
	for time in sorted:
		total += time
	var average := total / sorted.size()
	var low := sorted[int(sorted.size() * 0.99)]
	var info := RenderingServer.get_rendering_info
	print("  Desempenho em %s (%s, %s, V-Sync desligado, %d quadros)" % [
		where, get_window().size, RenderingServer.get_video_adapter_name(), sorted.size()])
	print("  FPS medio: %.0f   1%% low: %.0f   pior quadro: %.2f ms" % [1000.0 / average, 1000.0 / low, sorted[-1]])
	print("  GPU: %.2f ms" % RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
	print("  RENDER_TOTAL_DRAW_CALLS_IN_FRAME: %d" % info.call(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	print("  RENDER_TOTAL_PRIMITIVES_IN_FRAME: %d" % info.call(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	print("  RENDER_VIDEO_MEM_USED: %.1f MB" % (info.call(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0))
	check(1000.0 / low >= MIN_FPS_1_PERCENT_LOW, "1%% low de pelo menos %.0f FPS" % MIN_FPS_1_PERCENT_LOW)


## Comeca um trecho em que se medem engasgos e falhas de audio.
func mark() -> void:
	_worst_frame = 0.0
	_marked_underruns = main.audio.get_underruns()


func get_worst_frame() -> float:
	return _worst_frame


func report_hitches(where: String) -> void:
	print("  %s: pior quadro %.1f ms, %d falhas de audio" % [
		where, _worst_frame, main.audio.get_underruns() - _marked_underruns])


## Um botao da pausa pelo nome, ou null.
func find_pause_button(text: String) -> Button:
	for button: Button in main.hud.pause._buttons:
		if button.get_meta(&"id", "") == text:
			return button
	return null


func capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	check(image.save_png(path) == OK, "captura salva em %s" % path)


func get_shot_path() -> String:
	return get_option("shot", ProjectSettings.globalize_path("res://").path_join("../tools/last_frame.png").simplify_path())


func get_option(option: String, default: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--%s=" % option) and argument.get_slice("=", 1) != "":
			return argument.get_slice("=", 1)
	return default


func _run_garden() -> void:
	var runtime := main.runtime
	check(runtime.is_running(), "core iniciado")
	await wait(WARMUP_SECONDS)
	var start: Vector3 = runtime.get_mario().position
	var underruns := main.audio.get_underruns()
	start_measuring()
	pilot.jumping = true
	check(await pilot.follow([Vector2(-13.3, 30), Vector2(-4, 12), Vector2(0, 0)]), "Mario seguiu o caminho ate a ponte")
	main.hud.toggle_debug()
	check(await pilot.follow([Vector2(0, -14)]), "Mario atravessou a ponte")
	report_performance("Jardim do Castelo")
	# Antes da captura, que trava o jogo enquanto grava o arquivo
	check(main.audio.get_underruns() == underruns, "audio sem falhas (buffer de %.0f ms)" % main.audio.get_latency_ms())
	await capture(get_shot_path())

	var info := runtime.get_level_info()
	check(info.level_num == LEVEL_CASTLE_GROUNDS and info.area_index == 1, "fase 16 (Jardim do Castelo), area 1")
	check(start.distance_to(runtime.get_mario().position) > 5.0, "Mario andou")
	check(main.level.get_child_count() >= 3, "malha da fase e agua criadas")
	check(main.objects.get_child_count() >= 3, "%d objetos em %d lotes" % [
		runtime.get_object_count(), main.objects.get_child_count()])


## Eventos de teclado de verdade, pelo mesmo caminho de quem joga.
func _run_script(file: String) -> void:
	var script: GDScript = load("res://scripts/" + file)
	# Sem isto, um erro de sintaxe deixaria a janela aberta ate o limite de tempo
	if not check(script != null and script.can_instantiate(), "%s carregado" % file):
		return
	var bot: Node = script.new()
	add_child(bot)
	await bot.run(self)


func _run_controls() -> void:
	var runtime := main.runtime
	main.input_override = Callable()
	await wait(1.5)

	for direction: Array in [[KEY_W, "W"], [KEY_S, "S"], [KEY_A, "A"], [KEY_D, "D"]]:
		_send_key(direction[0], true)
		await wait(0.8)
		# No mesmo instante, porque a camera acompanha o Mario e ele faz meia-volta em curva
		var velocity: Vector3 = runtime.get_mario().velocity
		var camera := runtime.get_camera_transform(1.0).basis
		_send_key(direction[0], false)
		var expected: Vector3 = {KEY_W: -camera.z, KEY_S: camera.z, KEY_A: -camera.x, KEY_D: camera.x}[direction[0]]
		var angle := rad_to_deg(Vector2(velocity.x, velocity.z).angle_to(Vector2(expected.x, expected.z)))
		check(velocity.length() > 0.1 and absf(angle) < 25.0, "%s anda na direcao certa (desvio de %.0f graus)" % [direction[1], angle])
		await wait(0.6)

	check(await _tap_until(KEY_SPACE, "JUMP"), "Espaco pula")
	await wait(1.0)
	check(await _tap_until(KEY_SHIFT, "PUNCHING"), "Shift soca")
	await wait(1.0)
	check(await _tap_until(KEY_CTRL, "CROUCH"), "Ctrl agacha")
	await wait(0.8)
	var yaw := runtime.get_camera_transform(1.0).basis.z
	_send_key(KEY_RIGHT, true)
	await wait(0.2)
	_send_key(KEY_RIGHT, false)
	await wait(1.0)
	check(yaw.angle_to(runtime.get_camera_transform(1.0).basis.z) > 0.2, "seta gira a camera")

	_send_key(KEY_ESCAPE, true)
	await wait(0.2)
	_send_key(KEY_ESCAPE, false)
	await wait(0.5)
	check(runtime.get_ui_state().menu != SM64Runtime.MENU_NONE, "Esc pausa")
	_send_key(KEY_ESCAPE, true)
	await wait(0.2)
	_send_key(KEY_ESCAPE, false)
	await wait(0.5)
	check(runtime.get_ui_state().menu == SM64Runtime.MENU_NONE, "Esc despausa")

	await _run_script("test_gamepad.gd")

	# A agua, vista da margem do fosso
	main.input_override = pilot.get_input
	await pilot.follow([Vector2(-13.3, 30), Vector2(0, 14), Vector2(12, 8), Vector2(14, -8)], 5.0)
	await wait(1.0)
	check(runtime.get_water_boxes().size() > 0, "fosso com agua")
	await capture(get_shot_path().replace(".png", "_water.png"))


func _send_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _tap_until(key: Key, action: String) -> bool:
	_send_key(key, true)
	var ok := await _wait_for_action(action)
	_send_key(key, false)
	return ok


func _wait_for_action(action: String) -> bool:
	for i in 15:
		await get_tree().physics_frame
		if action in str(SM64Names.ACTIONS.get(main.runtime.get_mario().action)):
			return true
	print("    acao atual: %s" % SM64Names.ACTIONS.get(main.runtime.get_mario().action))
	return false


func _run_restart() -> void:
	for attempt in 5:
		await wait(1.0)
		await pilot.follow([Vector2(-13.3, 40)], 4.0)
		var before: Vector3 = main.runtime.get_mario().position
		main.start_core()
		await wait(0.25)
		var after: Vector3 = main.runtime.get_mario().position
		check(main.runtime.is_running() and main.runtime.has_mario() and before.distance_to(after) > 1.0,
				"reinicio %d: Mario voltou de %s para %s" % [attempt + 1, before.round(), after.round()])
	var second := SM64Runtime.new()
	DirAccess.make_dir_recursive_absolute(main.save_dir)
	check(not second.init_core(true, main.save_dir, 16.0 / 9.0), "segundo runtime simultaneo e recusado")
	second.free()
	await wait(0.5)
	check(main.runtime.is_running() and main.runtime.has_mario(), "o primeiro continua funcionando")
