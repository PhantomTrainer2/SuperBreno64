class_name TextPad
extends Control
## Teclado na tela, para preencher os campos do menu so com o controle.

signal closed

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
const DIGITS := "0123456789"

var _field: LineEdit
var _behind: Control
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


## behind: o que esta atras do teclado e nao pode receber o foco enquanto ele estiver aberto
func open(field: LineEdit, characters: String, behind: Control) -> void:
	_field = field
	_behind = behind
	_behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	UiStyle.clear(_grid)
	_grid.columns = 10 if characters.length() > 12 else 4
	for character in characters:
		_add_key(character, func() -> void: _set_text(_field.text + character))
	_add_key("←", func() -> void: _set_text(_field.text.left(-1)))
	_add_key("OK", close)
	_set_text(field.text)
	show()
	_link_keys()
	(_grid.get_child(0) as Button).grab_focus()


func close() -> void:
	MenuSounds.play(MenuSounds.Effect.BACK)
	hide()
	_behind.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	_field.grab_focus()
	closed.emit()


## O foco da a volta dentro do teclado: por uma borda ele sairia para o menu de tras.
func _link_keys() -> void:
	var count := _grid.get_child_count()
	var columns := _grid.columns
	for i in count:
		var key := _grid.get_child(i) as Button
		var row := i - i % columns
		var last_row := (count - 1) - (count - 1) % columns
		var row_end := mini(row + columns, count) - 1
		_link(key, SIDE_LEFT, i - 1 if i > row else row_end)
		_link(key, SIDE_RIGHT, i + 1 if i < row_end else row)
		_link(key, SIDE_TOP, i - columns if i >= columns else mini(last_row + i, count - 1))
		_link(key, SIDE_BOTTOM, i % columns if row == last_row else mini(i + columns, count - 1))
		key.focus_previous = key.get_path_to(_grid.get_child(posmod(i - 1, count)))
		key.focus_next = key.get_path_to(_grid.get_child((i + 1) % count))


func _link(key: Button, side: Side, index: int) -> void:
	key.set_focus_neighbor(side, key.get_path_to(_grid.get_child(index)))


func _add_key(text: String, action: Callable) -> void:
	var key := UiStyle.button(text, 30)
	key.custom_minimum_size = Vector2(78, 64)
	key.pressed.connect(action)
	_grid.add_child(key)


func _set_text(text: String) -> void:
	_field.text = text.left(_field.max_length) if _field.max_length > 0 else text
	_preview.text = _field.text if _field.text != "" else " "
