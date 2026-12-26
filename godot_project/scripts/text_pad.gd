class_name TextPad
extends Control
## Teclado na tela, para preencher os campos do menu so com o controle.

signal closed

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
const DIGITS := "0123456789"

var _field: LineEdit
var _preview := UiStyle.label("", 44)
var _grid := GridContainer.new()


func _ready() -> void:
	UiStyle.fill(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	add_child(UiStyle.fill(dim))
	var center := CenterContainer.new()
	add_child(UiStyle.fill(center))
	var panel := UiStyle.panel(UiStyle.DARK, 28, 44, 34)
	center.add_child(panel)
	var column := UiStyle.column(22)
	panel.add_child(column)
	_preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_preview)
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	column.add_child(_grid)
	hide()


func open(field: LineEdit, characters: String) -> void:
	_field = field
	UiStyle.clear(_grid)
	_grid.columns = 10 if characters.length() > 12 else 4
	for character in characters:
		_add_key(character, func() -> void: _set_text(_field.text + character))
	_add_key("←", func() -> void: _set_text(_field.text.left(-1)))
	_add_key("OK", close)
	_set_text(field.text)
	show()
	(_grid.get_child(0) as Button).grab_focus()


func close() -> void:
	hide()
	_field.grab_focus()
	closed.emit()


func _add_key(text: String, action: Callable) -> void:
	var key := UiStyle.button(text, 30)
	key.custom_minimum_size = Vector2(78, 64)
	key.pressed.connect(action)
	_grid.add_child(key)


func _set_text(text: String) -> void:
	_field.text = text.left(_field.max_length) if _field.max_length > 0 else text
	_preview.text = _field.text if _field.text != "" else " "
