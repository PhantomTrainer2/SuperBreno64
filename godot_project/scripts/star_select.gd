class_name StarSelect
extends Control
## Selecao de estrela ao entrar numa fase. Cobre a cena 3D do SM64.

const STAR_SIZE := 176.0
const SELECTED_SCALE := 1.45

## Cor de fundo de cada fase
const COLORS: Array[Color] = [
	Color(0.22, 0.58, 0.24), Color(0.62, 0.52, 0.38), Color(0.1, 0.42, 0.62), Color(0.5, 0.68, 0.86),
	Color(0.24, 0.16, 0.4), Color(0.45, 0.35, 0.3), Color(0.72, 0.2, 0.08), Color(0.82, 0.58, 0.2),
	Color(0.08, 0.32, 0.6), Color(0.6, 0.76, 0.9), Color(0.2, 0.55, 0.62), Color(0.62, 0.4, 0.2),
	Color(0.24, 0.62, 0.4), Color(0.6, 0.45, 0.18), Color(0.55, 0.36, 0.72),
]

var _background := ColorRect.new()
var _material := ShaderMaterial.new()
var _title := UiStyle.column(6)
var _stars := UiStyle.row(26)
var _act := UiStyle.label("", 52)
var _score := UiStyle.row(14)
var _footer := UiStyle.row()
var _key := ""
var _selection := 0


func _ready() -> void:
	UiStyle.fill(self)
	_material.shader = load("res://shaders/star_select.gdshader")
	_background.material = _material
	add_child(UiStyle.fill(_background))
	var column := UiStyle.column(34)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(UiStyle.fill(column))
	column.add_child(_title)
	_stars.custom_minimum_size.y = STAR_SIZE * 1.6
	column.add_child(_stars)
	_act.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_act)
	column.add_child(_score)
	_footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 40)
	_footer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_footer)
	hide()


func tick(runtime: SM64Runtime, ui: Dictionary) -> void:
	visible = ui.menu == SM64Runtime.MENU_STAR_SELECT and ui.star_count > 0
	if not visible:
		_key = ""
		return
	_selection = ui.selection
	var key := str([ui.course, ui.star_count, ui.selection, Controls.using_pad])
	if key == _key:
		return
	_key = key
	var course: int = ui.course
	var progress := runtime.get_course_progress(course)
	_material.set_shader_parameter("color", COLORS[clampi(course, 1, COLORS.size()) - 1])

	UiStyle.clear(_title)
	for line: Array in [["%s %d" % [PauseMenu._menu_text(runtime, 10), course], 34, UiStyle.GOLD],
			[UiStyle.course_name(runtime, course), 76, UiStyle.WHITE]]:
		var label := UiStyle.label(line[0], line[1], line[2])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title.add_child(label)

	UiStyle.clear(_stars)
	for i: int in ui.star_count:
		var star := UiStyle.icon(UiStyle.STAR if progress.x & (1 << i) else UiStyle.STAR_EMPTY, STAR_SIZE)
		star.pivot_offset = Vector2.ONE * STAR_SIZE / 2.0
		_stars.add_child(star)
	_act.text = UiStyle.act_name(runtime, course, ui.selection + 1)

	UiStyle.clear(_score)
	_score.add_child(UiStyle.icon(UiStyle.COIN, 48))
	_score.add_child(UiStyle.label("%s  %d" % [PauseMenu._menu_text(runtime, 11), progress.y], 32))
	if progress.x & (1 << 6):
		_score.add_child(UiStyle.icon(UiStyle.STAR, 52))
		_score.add_child(UiStyle.label("100", 32))
	UiStyle.clear(_footer)
	_footer.add_child(UiStyle.hints([[SM64Runtime.BUTTON_A, "Confirmar"]]))


func _process(delta: float) -> void:
	if not visible:
		return
	var time := Time.get_ticks_msec() * 0.001
	for i in _stars.get_child_count():
		var star: Control = _stars.get_child(i)
		var selected := i == _selection
		var target := SELECTED_SCALE + sin(time * 4.0) * 0.05 if selected else 0.85
		star.scale = star.scale.lerp(Vector2.ONE * target, 1.0 - exp(-delta * 14.0))
		star.rotation = sin(time * 2.0) * 0.1 if selected else 0.0
		star.z_index = 1 if selected else 0
