class_name HUD
extends CanvasLayer
## Contadores, energia, dialogos, menus, fade entre areas e, com F3, o painel de
## debug. Tudo mostra o estado do core, que tambem decide o que aparece.

const FADE_TIME := 0.35
const BANNER_TIME := 3.5
const TOAST_TIME := 4.0
const MARGIN := 40

# HUD_DISPLAY_FLAG_* (src/game/level_update.h)
const FLAG_LIVES := 0x01
const FLAG_COINS := 0x02
const FLAG_STARS := 0x04
const FLAG_POWER := 0x08
const FLAG_KEYS := 0x10
const FLAG_TIMER := 0x40
const ACT_IN_CANNON := 0x00001371

## Um icone e um numero, que salta quando muda.
class Counter extends HBoxContainer:
	var _label: Label
	var _value := -1
	var _format := ""

	func _init(texture: Texture2D, icon_size: float, font_size: int, format: String) -> void:
		_format = format
		add_theme_constant_override("separation", 14)
		add_child(UiStyle.icon(texture, icon_size))
		_label = UiStyle.label("", font_size)
		add_child(_label)

	func show_icon(texture: Texture2D) -> void:
		(get_child(0) as TextureRect).texture = texture

	func show_value(value: int) -> void:
		if value == _value:
			return
		if value > _value and _value >= 0:
			var icon: Control = get_child(0)
			icon.pivot_offset = icon.size / 2.0
			icon.scale = Vector2.ONE * 1.35
			create_tween().tween_property(icon, "scale", Vector2.ONE, 0.25)
		_value = value
		_label.text = _format % value


var pause := PauseMenu.new()
## Um menu ou dialogo do SM64 espera resposta
var in_menu := false
## A opcao marcada na ultima vez que o jogo perguntou se era para salvar
var save_option := 0

var _fade := ColorRect.new()
var _play := Control.new()
var _coins := Counter.new(UiStyle.COIN, 62, 50, "%03d")
var _stars := Counter.new(UiStyle.STAR, 62, 42, "× %d")
var _lives := Counter.new(UiStyle.CAP, 72, 42, "× %d")
var _red_coins := Counter.new(UiStyle.RED_COIN, 48, 36, "%d / 8")
var _keys := Counter.new(UiStyle.KEY, 48, 36, "× %d")
var _power := PowerMeter.new()
var _timer := UiStyle.label("", 56)
var _run_box := UiStyle.column(-6)
var _run_time := UiStyle.label("", 48)
var _run_style := UiStyle.label("", 22, UiStyle.DIM)
var _crosshair := Crosshair.new()
var _banner := UiStyle.column(4)
var _banner_tween: Tween
var _dialog := DialogBox.new()
var _star_select := StarSelect.new()
var _notice := UiStyle.label("", 32)
var _notice_panel := UiStyle.panel(UiStyle.DARK, 24, 40, 28)
var _players := PlayersPanel.new()
var _toasts := UiStyle.column(10)
var _versus := VersusHud.new()
var _debug := UiStyle.label("", 18)
var _debug_panel := UiStyle.panel(Color(0, 0, 0, 0.6), 8, 16, 14)
var _mario := {}
var _hero_key := []
var _info := {}
var _place := Vector2i.ZERO


func _ready() -> void:
	var root := UiStyle.fill(Control.new())
	root.theme = UiStyle.get_theme()
	add_child(root)

	root.add_child(UiStyle.fill(_play))
	_play.add_child(UiStyle.fill(_crosshair))
	var counters := UiStyle.column(6)
	counters.position = Vector2(MARGIN, MARGIN - 8)
	_play.add_child(counters)
	for counter: Counter in [_coins, _stars, _lives, _red_coins, _keys]:
		counters.add_child(counter)
	_power.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, MARGIN)
	_play.add_child(_power)
	_timer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, MARGIN)
	_timer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_play.add_child(_timer)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 90)
	_banner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_banner.modulate.a = 0.0
	_play.add_child(_banner)

	for screen: Control in [_star_select, pause, _dialog]:
		root.add_child(screen)
	_fade.color = Color.BLACK
	root.add_child(UiStyle.fill(_fade))

	root.add_child(_versus)
	_run_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 24)
	_run_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_run_box.offset_left = MARGIN
	_run_box.add_child(_run_style)
	_run_box.add_child(_run_time)
	_run_box.hide()
	root.add_child(_run_box)

	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_panel.add_child(_notice)
	_notice_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_notice_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_notice_panel.hide()
	root.add_child(_notice_panel)

	_players.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, MARGIN)
	_players.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_players.offset_top = 270
	_play.add_child(_players)
	_toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 120)
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	root.add_child(_toasts)

	_debug_panel.add_child(_debug)
	_debug_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_debug_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_debug_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_debug_panel.hide()
	root.add_child(_debug_panel)

	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


## Aviso curto no alto da tela.
func toast(text: String, color := UiStyle.WHITE) -> void:
	var panel := UiStyle.panel(Color(0.035, 0.04, 0.06, 0.8), 18, 26, 10)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_child(UiStyle.label(text, 26, color, false))
	_toasts.add_child(panel)
	var tween := panel.create_tween()
	tween.tween_interval(TOAST_TIME)
	tween.tween_property(panel, "modulate:a", 0.0, 0.5)
	tween.tween_callback(panel.queue_free)


## O cronometro do modo speedrun, em ticks de 30 Hz; negativo para esconder.
func show_run_time(ticks: int, finished: bool, style := "") -> void:
	_run_box.visible = ticks >= 0
	if ticks < 0:
		return
	var seconds := ticks / 30
	_run_time.text = "%d:%02d:%02d.%02d" % [seconds / 3600, seconds / 60 % 60, seconds % 60, ticks % 30 * 100 / 30]
	_run_style.text = style
	_run_time.modulate = UiStyle.GOLD if finished else Color.WHITE


func toggle_debug() -> void:
	_debug_panel.visible = not _debug_panel.visible


func fade_in() -> void:
	_fade.modulate.a = 1.0
	create_tween().tween_property(_fade, "modulate:a", 0.0, FADE_TIME)


func black_out() -> void:
	_fade.modulate.a = 1.0


## Aviso do programa, como uma falha do core; vazio para esconder.
func show_message(text: String) -> void:
	_notice.text = text
	_notice_panel.visible = text != ""


## O rosto de quem se joga, no traje de agora, ao lado das vidas.
func show_hero(view: MarioView) -> void:
	var key := HeadIcon.get_key(view)
	if key == _hero_key or not view.is_plain():
		return
	_hero_key = key
	if HeadIcon.find(key) == null:
		await HeadIcon.draw(view, self)
	if key == _hero_key:
		_lives.show_icon(HeadIcon.find(key))


func tick(runtime: SM64Runtime, session: Session, versus: Versus) -> void:
	_mario = runtime.get_mario()
	_info = runtime.get_level_info()
	var ui := runtime.get_ui_state()
	if versus.is_skipping_dialog(runtime):
		ui.dialog_id = -1
	pause.can_leave = not versus.is_playing() or not versus.has_seeker()

	in_menu = ui.menu != SM64Runtime.MENU_NONE or ui.dialog_id >= 0
	if ui.menu == SM64Runtime.MENU_SAVE:
		save_option = ui.selection
	_dialog.tick(runtime, ui)
	pause.tick(runtime, ui)
	_star_select.tick(runtime, ui)
	_versus.tick(runtime, session, versus, in_menu)
	# O tempo e o objetivo da partida ocupam o alto da tela
	_toasts.offset_top = 170.0 if versus.is_playing() else 120.0
	_timer.offset_top = 150.0 if versus.is_playing() else float(MARGIN)

	var flags: int = ui.hud_flags
	_play.visible = _mario.valid and flags != 0 and ui.menu == SM64Runtime.MENU_NONE \
			and not versus.is_spectating() and not versus.is_blind() and versus.phase != Versus.Phase.RESULTS
	if not _play.visible:
		return
	_banner.visible = ui.dialog_id < 0
	_crosshair.visible = _mario.action == ACT_IN_CANNON and _mario.action_state == 2
	_players.tick(runtime, session, versus)
	_coins.visible = flags & FLAG_COINS != 0
	_coins.show_value(ui.coins)
	# Escondido ou cacando, ninguem junta estrelas
	_stars.visible = flags & FLAG_STARS != 0 and not (versus.is_playing() and versus.has_seeker())
	_stars.show_value(ui.stars)
	_lives.visible = flags & FLAG_LIVES != 0
	_lives.show_value(ui.lives)
	_red_coins.visible = ui.red_coins > 0
	_red_coins.show_value(ui.red_coins)
	_keys.visible = flags & FLAG_KEYS != 0 and ui.keys > 0
	_keys.show_value(ui.keys)
	const GROUP_MASK := 0x1C0
	const GROUP_SUBMERGED := 0x0C0
	if flags & FLAG_POWER:
		_power.set_health(ui.health, _mario.action & GROUP_MASK == GROUP_SUBMERGED)
	_timer.visible = flags & FLAG_TIMER != 0
	if _timer.visible:
		_timer.text = "%d' %04.1f\"" % [int(ui.timer / 60.0), fmod(ui.timer, 60.0)]

	var place := Vector2i(ui.course, ui.act)
	if place != _place:
		_place = place
		_show_banner(runtime, not versus.has_seeker())


## Nome da fase e da estrela, na chegada.
func _show_banner(runtime: SM64Runtime, with_star: bool) -> void:
	if _banner_tween != null:
		_banner_tween.kill()
	_banner.modulate.a = 0.0
	if _place.x == 0:
		return
	UiStyle.clear(_banner)
	_banner.add_child(UiStyle.label(UiStyle.course_name(runtime, _place.x), 54))
	var act := UiStyle.act_name(runtime, _place.x, _place.y)
	if act != "" and with_star:
		var line := UiStyle.row(12)
		line.alignment = BoxContainer.ALIGNMENT_BEGIN
		line.add_child(UiStyle.icon(UiStyle.STAR, 44))
		line.add_child(UiStyle.label(act, 32, UiStyle.GOLD))
		_banner.add_child(line)
	_banner_tween = create_tween()
	_banner_tween.tween_interval(0.5)
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.4)
	_banner_tween.tween_interval(BANNER_TIME)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.6)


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
