class_name OptionRow
extends PanelContainer
## Uma opcao de menu que troca de valor com esquerda e direita, A ou o mouse.

signal picked(index: int)

var index := 0

var _title := UiStyle.label("", 22, UiStyle.DIM, false)
var _values: Array[String] = []
var _editable := true
var _label := UiStyle.label("", 26, UiStyle.WHITE, false)
var _arrows: Array[Label] = []


func _init(title: String) -> void:
	custom_minimum_size = Vector2(480, 56)
	var line := UiStyle.row(10)
	add_child(line)
	_title.text = title
	_title.custom_minimum_size.x = 90
	line.add_child(_title)
	for arrow: String in ["◀", "▶"]:
		var label := UiStyle.label(arrow, 22, UiStyle.WHITE, false)
		_arrows.append(label)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(_arrows[0])
	line.add_child(_label)
	line.add_child(_arrows[1])
	focus_entered.connect(_restyle)
	focus_exited.connect(_restyle)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_restyle()


func set_title_width(width: float) -> void:
	_title.custom_minimum_size.x = width


func set_title(title: String) -> void:
	_title.text = title


func show_values(values: Array[String], new_index: int, editable: bool) -> void:
	_values = values
	index = clampi(new_index, 0, values.size() - 1)
	_label.text = values[index]
	_editable = editable and values.size() > 1
	focus_mode = Control.FOCUS_ALL if _editable else Control.FOCUS_NONE
	for arrow in _arrows:
		arrow.modulate.a = 1.0 if _editable else 0.0
	_restyle()


func _gui_input(event: InputEvent) -> void:
	if not _editable:
		return
	if event.is_action_pressed(&"ui_left", true):
		_step(-1)
	elif event.is_action_pressed(&"ui_right", true) or event.is_action_pressed(&"ui_accept"):
		_step(1)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		_step(-1 if event.position.x < size.x * 0.4 else 1)
	else:
		return
	accept_event()


func _step(direction: int) -> void:
	MenuSounds.play(MenuSounds.Effect.SELECT)
	picked.emit(posmod(index + direction, _values.size()))


func _restyle() -> void:
	var focused := has_focus()
	add_theme_stylebox_override("panel", UiStyle.box(UiStyle.WHITE if focused else Color(0.02, 0.02, 0.04, 0.38), 16, 20, 8))
	_title.add_theme_color_override("font_color", Color(UiStyle.RED, 0.7) if focused else UiStyle.DIM)
	for label: Label in [_label, _arrows[0], _arrows[1]]:
		label.add_theme_color_override("font_color", UiStyle.RED if focused else UiStyle.WHITE)
