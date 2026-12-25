class_name HUD
extends CanvasLayer
## Contadores, dialogos, fade entre areas e, com F3, o painel de debug.

const HELP := "WASD mover   Espaço pular   Shift atacar   Ctrl agachar   Setas câmera   Enter pausa   F3 debug   F5 reiniciar   F11 tela cheia"
const FADE_TIME := 0.35
const HELP_TIME := 12.0

var _fade := ColorRect.new()
var _counters := Label.new()
var _message := Label.new()
var _message_panel := PanelContainer.new()
var _help := Label.new()
var _debug := Label.new()
var _debug_panel := PanelContainer.new()
var _mario := {}
var _info := {}


func _ready() -> void:
	_fade.color = Color.BLACK
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)

	_style(_counters, 26)
	_counters.position = Vector2(24, 16)
	add_child(_counters)

	_style(_message, 24)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_panel.add_theme_stylebox_override("panel", _panel_style())
	_message_panel.add_child(_message)
	_message_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 70)
	_message_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_message_panel.hide()
	add_child(_message_panel)

	_style(_help, 16)
	_help.text = HELP
	_help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 20)
	_help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_help)
	var tween := create_tween()
	tween.tween_interval(HELP_TIME)
	tween.tween_property(_help, "modulate:a", 0.0, 1.0)

	_style(_debug, 15)
	_debug_panel.add_theme_stylebox_override("panel", _panel_style())
	_debug_panel.add_child(_debug)
	_debug_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_debug_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_debug_panel.hide()
	add_child(_debug_panel)

	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func toggle_debug() -> void:
	_debug_panel.visible = not _debug_panel.visible


func fade_in() -> void:
	_fade.modulate.a = 1.0
	create_tween().tween_property(_fade, "modulate:a", 0.0, FADE_TIME)


func black_out() -> void:
	_fade.modulate.a = 1.0


func show_message(text: String) -> void:
	_message.text = text
	_message_panel.visible = text != ""


func tick(runtime: SM64Runtime) -> void:
	_mario = runtime.get_mario()
	_info = runtime.get_level_info()

	_counters.visible = _mario.valid
	_counters.text = "Vida %d/8     Moedas %d     Estrelas %d     Vidas %d" % [
		_mario.health, _mario.coins, _mario.stars, _mario.lives]

	# O jogo espera uma resposta a estas telas, que o core nao desenha
	var dialog := runtime.get_dialog_text()
	if dialog != "":
		show_message(dialog.strip_edges() + "\n\n[Espaço / A] continuar")
	elif runtime.get_menu_mode() == 0:
		show_message("PAUSA\n\n[Enter / Start] continuar")
	elif runtime.get_menu_mode() > 0:
		show_message("Estrela conquistada!\n\n[Espaço / A] salvar e continuar")
	elif not _mario.valid and _info.area_index >= 0:
		show_message("Escolha da estrela\n\n[A / D] mudar     [Espaço / A] entrar")
	else:
		show_message("")


func update_debug(runtime: SM64Runtime, audio: CoreAudio) -> void:
	if not _debug_panel.visible or _mario.is_empty():
		return
	var viewport := get_viewport().get_viewport_rid()
	var action: int = _mario.action
	_debug.text = "\n".join([
		"FPS %d   frame %.2f ms" % [Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0)],
		"CPU %.2f ms   GPU %.2f ms" % [
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_gpu(viewport)],
		"Draw calls %d   primitivas %d" % [
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)],
		"VRAM %.0f MB" % (RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0),
		"",
		"Fase %d (%s)   área %d   sala %d" % [
			_info.level_num, SM64Names.LEVELS.get(_info.level_num, "?"), _info.area_index, _info.visible_room],
		"Objetos %d" % runtime.get_object_count(),
		"Ação %s (0x%08X)" % [SM64Names.ACTIONS.get(action, "?"), action],
		"Animação %d   quadro %d" % [_mario.anim_id, _mario.anim_frame],
		"Posição (%.1f, %.1f, %.1f) m" % [_mario.position.x, _mario.position.y, _mario.position.z],
		"Velocidade %.1f m/s" % _mario.forward_velocity,
		"Moedas %d   estrelas %d" % [_mario.coins, _mario.stars],
		"",
		"Áudio: buffer %.0f ms, %d falhas" % [audio.get_latency_ms(), audio.get_underruns()],
	])


func _style(label: Label, size: int) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_constant_override("outline_size", size / 4)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.6)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(14)
	return style
