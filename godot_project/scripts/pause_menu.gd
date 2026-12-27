class_name PauseMenu
extends Control
## Pausa na fase, pausa no castelo e fim de fase. No fim de fase o core conduz o menu e
## aqui so se desenha; na pausa os botoes sao do programa, e o core so fica sabendo da
## escolha.

## Fechar a pausa; leaving: saindo da fase
signal resume_chosen(leaving: bool)
signal camera_chosen(option: int)
signal end_chosen
signal quit_chosen
signal level_chosen(level_num: int)
signal player_chosen(id: int)
signal spot_chosen(spot: DebugPage.Spot)
signal cap_chosen(cap: int)
signal moon_jump_chosen(enabled: bool)

enum Page { MAIN, CONTROLS, DEBUG }

const COURSES := 15
const COLUMNS := 3
const CARD_SIZE := Vector2(400, 96)
const SECRET_STARS := 26
const OPEN_SPEED := 7.0

## Quem joga sozinho ou e o host do co-op pode se teleportar
var can_debug := false
var moon_jump := false
## Os outros em jogo, que o host pode encontrar: id -> apelido
var players: Dictionary = {}
## O host pode encerrar a partida e levar todos ao lobby
var can_end := false
## No esconde-esconde ninguem sai da fase
var can_leave := true

var controls: Controls

var _dim := ColorRect.new()
var _center := CenterContainer.new()
var _content := UiStyle.column(14)
var _footer := UiStyle.row()
var _key := ""
var _open := 0.0
var _wanted := false
var _modal := false
var _page := Page.MAIN
var _controls_page: ControlsPage
var _buttons: Array[Button] = []
## O botao que espera o segundo toque
var _armed := ""
var _last_button := ""


func _ready() -> void:
	UiStyle.fill(self)
	_dim.color = Color(0.02, 0.03, 0.07, 0.68)
	add_child(UiStyle.fill(_dim))
	add_child(UiStyle.fill(_center))
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_center.add_child(_content)
	_footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 30)
	_footer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_footer)
	hide()


func tick(runtime: SM64Runtime, ui: Dictionary) -> void:
	_wanted = ui.menu != SM64Runtime.MENU_NONE and ui.menu != SM64Runtime.MENU_STAR_SELECT
	_modal = ui.menu in [SM64Runtime.MENU_PAUSE_COURSE, SM64Runtime.MENU_PAUSE_CASTLE]
	if not _modal:
		_page = Page.MAIN
		_armed = ""
		# Sumindo, os botoes nao podem mais ser apertados
		for button in _buttons:
			button.disabled = true
			button.focus_mode = Control.FOCUS_NONE
	if not _wanted:
		return
	if _page == Page.DEBUG and not can_debug:
		_page = Page.MAIN
	var state := [ui.menu, ui.option_count, ui.course, ui.act, ui.stars, Controls.device, _page]
	if not _modal:
		state.append_array([ui.selection, ui.coins])
	elif _page == Page.MAIN:
		state.append_array([ui.camera_option, _armed, can_debug, can_end])
	elif _page == Page.DEBUG:
		state.append(players)
	else:
		state.append(controls.has_playstation())
	var key := str(state)
	if key == _key:
		return
	var same_page := _key != "" and _page == Page.CONTROLS and _controls_page != null
	_key = key
	UiStyle.clear(_footer)
	if same_page:
		_controls_page.refresh()
		_add_navigation()
		return
	var focused := _get_focused_button()
	UiStyle.clear(_content)
	_buttons.clear()
	_controls_page = null
	if _page == Page.DEBUG:
		var debug := DebugPage.new(players, moon_jump)
		debug.level_chosen.connect(level_chosen.emit)
		debug.player_chosen.connect(player_chosen.emit)
		debug.spot_chosen.connect(spot_chosen.emit)
		debug.cap_chosen.connect(cap_chosen.emit)
		debug.moon_jump_chosen.connect(moon_jump_chosen.emit)
		debug.closed.connect(go_back)
		_content.add_child(debug)
		debug.focus_first()
		_add_navigation()
		return
	if _page == Page.CONTROLS:
		_controls_page = ControlsPage.new(controls)
		_controls_page.closed.connect(go_back)
		_content.add_child(_controls_page)
		_controls_page.focus_first()
		_add_navigation()
		return
	match ui.menu:
		SM64Runtime.MENU_PAUSE_COURSE: _build_course(runtime, ui)
		SM64Runtime.MENU_PAUSE_CASTLE: _build_castle(runtime, ui)
		SM64Runtime.MENU_COURSE_COMPLETE, SM64Runtime.MENU_SAVE: _build_complete(runtime, ui)
	if _modal:
		_add_navigation()
		_focus_button(focused)


func is_open() -> bool:
	return _wanted


## A pausa toma os controles para si: nada do que se aperta chega ao jogo.
func is_modal() -> bool:
	return _modal


## Esc, B ou o botao de pausa: volta uma pagina ou fecha.
func go_back() -> void:
	MenuSounds.play(MenuSounds.Effect.BACK)
	if _page != Page.MAIN:
		_last_button = "Controller Binds" if _page == Page.CONTROLS else "Debug"
		_page = Page.MAIN
	else:
		resume_chosen.emit(false)


## Esperando o botao novo de um bind: nada mais pode ver os eventos.
func is_capturing() -> bool:
	return _controls_page != null and _controls_page.is_capturing()


## Chame com cada evento enquanto is_modal(). Devolve true se ele foi usado.
func handle_event(event: InputEvent) -> bool:
	if _controls_page != null and _controls_page.capture(event):
		return true
	var pausing := controls.is_pressing(event, Bindings.Action.PAUSE) and not event is InputEventMouseButton \
			and not event.is_action(&"ui_accept")
	if pausing or event.is_action_pressed(&"ui_cancel"):
		go_back()
		return true
	return false


func _process(delta: float) -> void:
	_open = move_toward(_open, 1.0 if _wanted else 0.0, delta * OPEN_SPEED)
	visible = _open > 0.0
	if not visible:
		if _key != "":
			_key = ""
			_last_button = ""
			UiStyle.clear(_content)
			UiStyle.clear(_footer)
			_buttons.clear()
			_controls_page = null
		return
	modulate.a = _open
	_center.position.y = (1.0 - ease(_open, 0.35)) * 40.0


func _build_course(runtime: SM64Runtime, ui: Dictionary) -> void:
	_add_title(_menu_text(runtime, 9))
	if ui.course > 0:
		_add_course(runtime, ui.course, ui.act)
	_content.add_child(UiStyle.spacer(8))
	var list := _list()
	_add_button(list, "Continuar", resume_chosen.emit.bind(false))
	if can_leave:
		_add_button(list, "Sair da fase", resume_chosen.emit.bind(true))
	if can_leave and ui.option_count == 0:
		# A regra e do jogo: so sai quem esta parado
		_buttons[-1].disabled = true
		_buttons[-1].focus_mode = Control.FOCUS_NONE
		var reason := UiStyle.label("Para sair da fase, pare o Mario no chão antes de pausar.", 22, UiStyle.DIM)
		reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(reason)
	if ui.option_count >= 3 and not Settings.uses_modern_camera():
		var option: int = ui.camera_option
		_add_button(list, "Botão da câmera: %s" % ["Mario", "Parada"][clampi(option - 1, 0, 1)], camera_chosen.emit.bind(3 - option), "camera")
	_add_program_buttons(list)


## Todas as fases de uma vez, com os botoes ao lado.
func _build_castle(runtime: SM64Runtime, ui: Dictionary) -> void:
	var columns := UiStyle.row(56)
	_content.add_child(columns)
	var courses := UiStyle.column(14)
	columns.add_child(courses)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	courses.add_child(grid)
	var in_courses := 0
	for course in range(1, COURSES + 1):
		var progress := runtime.get_course_progress(course)
		in_courses += UiStyle.count_stars(progress.x)
		grid.add_child(_course_card(str(course), UiStyle.course_title(runtime, course), progress))
	var secret := _course_card("★", UiStyle.course_title(runtime, SECRET_STARS), Vector2i.ZERO, ui.stars - in_courses)
	secret.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	courses.add_child(secret)

	var side := UiStyle.column(16)
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.add_child(side)
	var title := UiStyle.label(_menu_text(runtime, 9), 72)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	side.add_child(title)
	var total := UiStyle.row(14)
	total.add_child(UiStyle.icon(UiStyle.STAR, 56))
	total.add_child(UiStyle.label("× %d" % ui.stars, 44))
	side.add_child(total)
	side.add_child(UiStyle.spacer(8))
	var list := UiStyle.column(12)
	list.custom_minimum_size.x = 440
	side.add_child(list)
	_add_button(list, "Continuar", resume_chosen.emit.bind(false))
	_add_program_buttons(list)


func _course_card(number: String, title: String, progress: Vector2i, secret_stars := -1) -> Control:
	var known := progress.x != 0 or progress.y != 0 or secret_stars > 0
	var card := UiStyle.panel(UiStyle.DARK, 16, 16, 10)
	card.custom_minimum_size = CARD_SIZE
	card.modulate.a = 1.0 if known else 0.6
	var line := UiStyle.row(18)
	line.alignment = BoxContainer.ALIGNMENT_BEGIN
	card.add_child(line)
	var number_label := UiStyle.label(number, 36, UiStyle.GOLD, false)
	number_label.custom_minimum_size.x = 48
	number_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(number_label)
	var details := UiStyle.column(2)
	details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(details)
	details.add_child(UiStyle.label(title, 23, UiStyle.WHITE, false))
	var score := UiStyle.row(8)
	score.alignment = BoxContainer.ALIGNMENT_BEGIN
	if secret_stars >= 0:
		score.add_child(UiStyle.icon(UiStyle.STAR, 32))
		score.add_child(UiStyle.label("× %d" % secret_stars, 24, UiStyle.WHITE, false))
	else:
		score.add_child(UiStyle.stars(progress.x, 32))
		score.add_child(UiStyle.icon(UiStyle.COIN, 28))
		score.add_child(UiStyle.label(str(progress.y), 24, UiStyle.WHITE, false))
	details.add_child(score)
	return card


func _build_complete(runtime: SM64Runtime, ui: Dictionary) -> void:
	var star := UiStyle.row()
	star.add_child(UiStyle.icon(UiStyle.STAR, 200))
	_content.add_child(star)
	if ui.course > 0:
		_add_course(runtime, ui.course, ui.act)
	var coins := UiStyle.row(14)
	coins.add_child(UiStyle.icon(UiStyle.COIN, 52))
	coins.add_child(UiStyle.label("× %d" % ui.coins, 42))
	_content.add_child(coins)
	if ui.menu == SM64Runtime.MENU_SAVE:
		_content.add_child(UiStyle.spacer(10))
		var options := _list()
		# Salvar e continuar, salvar e sair, salvar e fechar o jogo, continuar sem salvar
		var texts := [5, 6, 7, 8]
		for i in texts.size():
			options.add_child(UiStyle.option(_menu_text(runtime, texts[i]), ui.selection == i + 1))
		_footer.add_child(UiStyle.hints([[SM64Runtime.BUTTON_A, "Confirmar"]]))


func _add_title(text: String) -> void:
	var title := UiStyle.label(text, 72)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(title)


func _add_course(runtime: SM64Runtime, course: int, act: int) -> void:
	if course <= COURSES:
		_add_line("%s %d" % [_menu_text(runtime, 10), course], 28, UiStyle.GOLD)
	_add_line(UiStyle.course_name(runtime, course), 46)
	if course > COURSES:
		return
	var progress := runtime.get_course_progress(course)
	_add_line(UiStyle.act_name(runtime, course, act), 30, UiStyle.DIM)
	var score := UiStyle.row(30)
	score.add_child(UiStyle.stars(progress.x, 58))
	var coins := UiStyle.row(10)
	coins.add_child(UiStyle.icon(UiStyle.COIN, 46))
	coins.add_child(UiStyle.label("%s  %d" % [_menu_text(runtime, 11), progress.y], 28))
	score.add_child(coins)
	_content.add_child(score)


func _add_line(text: String, size: int, color := UiStyle.WHITE) -> void:
	if text == "":
		return
	var line := UiStyle.label(text, size, color)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(line)


func _list() -> VBoxContainer:
	var list := UiStyle.column(12)
	list.custom_minimum_size.x = 620
	list.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(list)
	return list


## O que o menu do SM64 nao tem.
func _add_program_buttons(list: Control) -> void:
	if can_end:
		_add_button(list, "Encerrar a partida", _confirm.bind("Encerrar a partida", end_chosen))
	_add_button(list, "Controller Binds", func() -> void: _page = Page.CONTROLS)
	if can_debug:
		_add_button(list, "Debug", func() -> void: _page = Page.DEBUG)
	_add_button(list, "Menu principal", _confirm.bind("Menu principal", quit_chosen))


## id: o que identifica o botao quando o texto dele muda
func _add_button(list: Control, text: String, action: Callable, id := "") -> void:
	id = text if id == "" else id
	var button := UiStyle.button("Aperte de novo para confirmar" if _armed == id else text, 32)
	button.set_meta(&"id", id)
	button.pressed.connect(func() -> void:
		_last_button = id
		if _armed != id:
			_armed = ""
		action.call())
	_buttons.append(button)
	list.add_child(button)


## Sair e encerrar pedem um segundo toque.
func _confirm(id: String, chosen: Signal) -> void:
	if _armed == id:
		chosen.emit()
	else:
		_armed = id


func _get_focused_button() -> String:
	for button in _buttons:
		if button.has_focus():
			return button.get_meta(&"id")
	return _last_button


func _focus_button(id: String) -> void:
	for button in _buttons:
		if button.get_meta(&"id") == id:
			button.grab_focus()
			return
	_buttons[0].grab_focus()


func _add_navigation() -> void:
	var stick := "Setas" if Controls.device == Controls.Device.KEYBOARD else "Analógico"
	_footer.add_child(UiStyle.hints([[stick, "Mover"], [Controls.ACCEPT, "Escolher"], [Controls.BACK, "Voltar"]]))


static func _menu_text(runtime: SM64Runtime, index: int) -> String:
	return runtime.get_text(SM64Runtime.TEXT_MENU, index).strip_edges()
