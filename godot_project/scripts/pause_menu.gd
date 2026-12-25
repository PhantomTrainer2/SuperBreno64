class_name PauseMenu
extends Control
## Pausa na fase, pausa no castelo e fim de fase. As opcoes e a marcada vem do
## core; aqui so se desenha.

const COURSES := 15
const COLUMNS := 3
const SECRET_STARS := 26
const OPEN_SPEED := 7.0

var _dim := ColorRect.new()
var _center := CenterContainer.new()
var _content := UiStyle.column(14)
var _footer := UiStyle.row()
var _key := ""
var _open := 0.0
var _wanted := false


func _ready() -> void:
	UiStyle.fill(self)
	_dim.color = Color(0.02, 0.03, 0.07, 0.68)
	add_child(UiStyle.fill(_dim))
	add_child(UiStyle.fill(_center))
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_center.add_child(_content)
	_footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 36)
	_footer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_footer)
	hide()


func tick(runtime: SM64Runtime, ui: Dictionary) -> void:
	_wanted = ui.menu != SM64Runtime.MENU_NONE and ui.menu != SM64Runtime.MENU_STAR_SELECT
	if not _wanted:
		return
	var key := str([ui.menu, ui.selection, ui.option_count, ui.camera_option, ui.course, ui.act, ui.coins, ui.stars, Controls.using_pad])
	if key == _key:
		return
	_key = key
	UiStyle.clear(_content)
	UiStyle.clear(_footer)
	match ui.menu:
		SM64Runtime.MENU_PAUSE_COURSE: _build_course(runtime, ui)
		SM64Runtime.MENU_PAUSE_CASTLE: _build_castle(runtime, ui)
		SM64Runtime.MENU_COURSE_COMPLETE, SM64Runtime.MENU_SAVE: _build_complete(runtime, ui)


func _process(delta: float) -> void:
	_open = move_toward(_open, 1.0 if _wanted else 0.0, delta * OPEN_SPEED)
	visible = _open > 0.0
	if not visible:
		_key = ""
		return
	modulate.a = _open
	_center.position.y = (1.0 - ease(_open, 0.35)) * 40.0


func _build_course(runtime: SM64Runtime, ui: Dictionary) -> void:
	_add_title(_menu_text(runtime, 9))
	if ui.course > 0:
		_add_course(runtime, ui.course, ui.act)
	_content.add_child(UiStyle.spacer(10))
	var options := _list()
	if ui.option_count == 0:
		options.add_child(UiStyle.option(_menu_text(runtime, 0), true))
	for i: int in ui.option_count:
		options.add_child(UiStyle.option(_menu_text(runtime, i), ui.selection == i + 1))
	if ui.option_count > 0 and ui.selection == 3:
		var cameras := UiStyle.row(18)
		cameras.add_child(UiStyle.option(_menu_text(runtime, 3), ui.camera_option == 1, 26))
		cameras.add_child(UiStyle.option(_menu_text(runtime, 4), ui.camera_option == 2, 26))
		options.add_child(cameras)
	_add_controls()


## Todas as fases de uma vez, com a que o jogo tem marcada em destaque.
func _build_castle(runtime: SM64Runtime, ui: Dictionary) -> void:
	_add_title(_menu_text(runtime, 9))
	var total := UiStyle.row(14)
	total.add_child(UiStyle.icon(UiStyle.STAR, 56))
	total.add_child(UiStyle.label("× %d" % ui.stars, 44))
	_content.add_child(total)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	_content.add_child(grid)
	var in_courses := 0
	for course in range(1, COURSES + 1):
		var progress := runtime.get_course_progress(course)
		in_courses += UiStyle.count_stars(progress.x)
		grid.add_child(_course_card(str(course), UiStyle.course_name(runtime, course), progress, ui.selection == course - 1))
	var secret := _course_card("★", UiStyle.course_name(runtime, SECRET_STARS), Vector2i.ZERO, ui.selection == COURSES, ui.stars - in_courses)
	secret.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(secret)
	_add_controls()


func _course_card(number: String, title: String, progress: Vector2i, selected: bool, secret_stars := -1) -> Control:
	var known := progress.x != 0 or progress.y != 0 or secret_stars > 0
	var card := UiStyle.panel(UiStyle.RED if selected else UiStyle.DARK, 16, 20, 10)
	card.custom_minimum_size = Vector2(500, 98)
	card.modulate.a = 1.0 if known or selected else 0.6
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


func _add_controls() -> void:
	var stick := "Analógico" if Controls.using_pad else "WASD"
	_footer.add_child(UiStyle.hints([
		[stick, "Mover"], [SM64Runtime.BUTTON_A, "Pular / Confirmar"], [SM64Runtime.BUTTON_B, "Atacar"],
		[SM64Runtime.BUTTON_Z, "Agachar"], [SM64Runtime.BUTTON_C_UP, "Câmera"], [SM64Runtime.BUTTON_START, "Continuar"],
	]))


static func _menu_text(runtime: SM64Runtime, index: int) -> String:
	return runtime.get_text(SM64Runtime.TEXT_MENU, index).strip_edges()
