class_name DialogBox
extends Control
## Caixa de dialogo com o texto da pagina atual do SM64. O jogo decide quando
## virar a pagina, qual opcao esta marcada e quando fechar.

const MAX_LINES_SMALL := 6
const OPEN_SPEED := 9.0

var _panel := UiStyle.panel(UiStyle.DARK, 34, 56, 34)
var _column := UiStyle.column(20)
var _text := RichTextLabel.new()
var _choices := UiStyle.row(28)
var _next := Label.new()
var _key := ""
var _open := 0.0
var _wanted := false


func _ready() -> void:
	UiStyle.fill(self)
	var border: StyleBoxFlat = _panel.get_theme_stylebox("panel")
	border.border_color = Color(1, 1, 1, 0.9)
	border.set_border_width_all(4)
	border.shadow_color = Color(0, 0, 0, 0.35)
	border.shadow_size = 14
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 72)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_panel)
	_panel.add_child(_column)

	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_constant_override("line_separation", 6)
	_column.add_child(_text)
	_column.add_child(_choices)

	_next.text = "▼"
	_next.add_theme_font_size_override("font_size", 30)
	_next.add_theme_color_override("font_color", UiStyle.RED)
	_next.add_theme_constant_override("outline_size", 8)
	_next.add_theme_color_override("font_outline_color", UiStyle.WHITE)
	_panel.add_child(_next)
	_next.size_flags_horizontal = Control.SIZE_SHRINK_END
	_next.size_flags_vertical = Control.SIZE_SHRINK_END
	hide()


func tick(runtime: SM64Runtime, ui: Dictionary) -> void:
	_wanted = ui.dialog_id >= 0
	if not _wanted:
		return
	var text := runtime.get_text(SM64Runtime.TEXT_DIALOG_PAGE).strip_edges(false)
	var key := "%s|%d|%s" % [text, ui.dialog_choice, Controls.using_pad]
	_next.visible = ui.dialog_has_more
	if key != _key:
		_key = key
		_show_page(text, ui.dialog_choice)


## Mostra um texto que nao vem do core, para conferir a aparencia.
func show_sample(text: String, choice: int) -> void:
	_wanted = true
	_next.hide()
	_show_page(text, choice)


func _process(delta: float) -> void:
	_open = move_toward(_open, 1.0 if _wanted else 0.0, delta * OPEN_SPEED)
	visible = _open > 0.0
	if not visible:
		_key = ""
		return
	_panel.pivot_offset = _panel.size / 2.0
	_panel.scale = Vector2.ONE * lerpf(0.85, 1.0, ease(_open, 0.4))
	_panel.modulate.a = _open
	_next.position.y = _panel.size.y - 44.0 + absf(sin(Time.get_ticks_msec() * 0.005)) * 8.0
	_next.position.x = _panel.size.x - 60.0


func _show_page(text: String, choice: int) -> void:
	UiStyle.clear(_choices)
	_choices.visible = choice > 0
	if choice > 0:
		# As duas opcoes ficam lado a lado na ultima linha
		var last := text.rfind("\n")
		var options := _split_choices(text.substr(last + 1))
		if options.size() >= 2:
			text = text.substr(0, maxi(last, 0)).strip_edges(false)
		for i in options.size():
			_choices.add_child(UiStyle.option(options[i], choice == i + 1))
	var lines := text.count("\n") + 1
	_text.add_theme_font_size_override("normal_font_size", 36 if lines <= MAX_LINES_SMALL else 28)
	_text.text = _to_bbcode(text)
	_text.visible = text != ""
	_panel.reset_size()


static func _split_choices(line: String) -> PackedStringArray:
	var options := PackedStringArray()
	for part in line.split("  ", false):
		if part.strip_edges() != "":
			options.append(part.strip_edges())
	return options


## Troca [A], [B]... pela tecla ou botao em uso.
static func _to_bbcode(text: String) -> String:
	const BUTTONS := {
		"[A]": SM64Runtime.BUTTON_A, "[B]": SM64Runtime.BUTTON_B, "[Z]": SM64Runtime.BUTTON_Z,
		"[R]": SM64Runtime.BUTTON_R, "[C]": SM64Runtime.BUTTON_C_UP,
	}
	for tag: String in BUTTONS:
		text = text.replace(tag, "[bgcolor=#f4f4f4][color=#15161c]\u00a0%s\u00a0[/color][/bgcolor]" % Controls.get_button_name(BUTTONS[tag]))
	return text.replace("★", "[color=#ffcf3f]★[/color]")
