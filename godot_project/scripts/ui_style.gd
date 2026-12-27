class_name UiStyle
## Aparencia comum do HUD e dos menus. As medidas valem para uma tela de 1080
## linhas; o Godot escala o resto.

const WHITE := Color(1, 1, 1)
const DIM := Color(1, 1, 1, 0.55)
const RED := Color(0.89, 0.07, 0.12)
const GOLD := Color(1.0, 0.82, 0.25)
const DARK := Color(0.035, 0.04, 0.06, 0.86)

const COIN := preload("res://ui/coin.svg")
const RED_COIN := preload("res://ui/red_coin.svg")
const STAR := preload("res://ui/star.svg")
const STAR_EMPTY := preload("res://ui/star_empty.svg")
const HEART := preload("res://ui/heart.svg")
const CAP := preload("res://ui/cap.svg")
const KEY := preload("res://ui/key.svg")

static var _theme: Theme


## Fonte arredondada do sistema; nenhuma fonte e distribuida com o projeto.
static func get_theme() -> Theme:
	if _theme == null:
		var font := SystemFont.new()
		font.font_names = PackedStringArray(["Arial Rounded MT", "Arial Rounded MT Bold", "Nunito", "Segoe UI", "sans-serif"])
		font.font_weight = 700
		font.generate_mipmaps = true
		_theme = Theme.new()
		_theme.default_font = font
		_theme.default_font_size = 30
	return _theme


static func label(text: String, size: int, color := WHITE, outline := true) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	if outline:
		node.add_theme_constant_override("outline_size", maxi(size / 5, 4))
		node.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.75))
	return node


static func icon(texture: Texture2D, size: float) -> TextureRect:
	var node := TextureRect.new()
	node.texture = texture
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	node.custom_minimum_size = Vector2(size, size)
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return node


static func box(color: Color, radius: int, margin_x: int, margin_y: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.corner_detail = 12
	style.content_margin_left = margin_x
	style.content_margin_right = margin_x
	style.content_margin_top = margin_y
	style.content_margin_bottom = margin_y
	return style


static func panel(color: Color, radius: int, margin_x: int, margin_y: int) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", box(color, radius, margin_x, margin_y))
	return node


static func row(separation := 12) -> HBoxContainer:
	var node := HBoxContainer.new()
	node.alignment = BoxContainer.ALIGNMENT_CENTER
	node.add_theme_constant_override("separation", separation)
	return node


static func column(separation := 12) -> VBoxContainer:
	var node := VBoxContainer.new()
	node.add_theme_constant_override("separation", separation)
	return node


static func spacer(height: float) -> Control:
	var node := Control.new()
	node.custom_minimum_size.y = height
	return node


static func fill(node: Control) -> Control:
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


## Opcao de menu: a marcada vira uma faixa vermelha.
static func option(text: String, selected: bool, size := 34) -> PanelContainer:
	var node := panel(RED if selected else Color(1, 1, 1, 0.07), 14, 34, 9)
	var text_label := label(text, size, WHITE if selected else Color(1, 1, 1, 0.8), false)
	text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.add_child(text_label)
	return node


## Botao de verdade, para os menus do programa, com a aparencia de option().
static func button(text: String, size := 34) -> Button:
	var node := Button.new()
	MenuSounds.attach(node)
	node.text = text
	node.add_theme_font_size_override("font_size", size)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var alpha: float = {"normal": 0.38, "disabled": 0.18}.get(state, 0.0)
		var style := box(Color(0.02, 0.02, 0.04, alpha) if alpha > 0.0 else WHITE, 16, 30, 10)
		if state == "hover":
			style.bg_color = Color(0.02, 0.02, 0.04, 0.6)
		node.add_theme_stylebox_override(state, style)
	# O foco e desenhado por baixo do texto, que escurece junto
	node.get_theme_stylebox("focus").draw_center = false
	node.focus_entered.connect(func() -> void:
		node.add_theme_stylebox_override("normal", node.get_theme_stylebox("pressed"))
		node.add_theme_stylebox_override("hover", node.get_theme_stylebox("pressed"))
		node.add_theme_color_override("font_color", RED)
		node.add_theme_color_override("font_hover_color", RED))
	node.focus_exited.connect(func() -> void:
		node.add_theme_stylebox_override("normal", box(Color(0.02, 0.02, 0.04, 0.38), 16, 30, 10))
		node.add_theme_stylebox_override("hover", box(Color(0.02, 0.02, 0.04, 0.6), 16, 30, 10))
		node.add_theme_color_override("font_color", WHITE)
		node.add_theme_color_override("font_hover_color", WHITE))
	node.add_theme_color_override("font_color", WHITE)
	node.add_theme_color_override("font_hover_color", WHITE)
	for name: String in ["font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		node.add_theme_color_override(name, RED)
	node.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
	return node


static func line_edit(text: String, size: int) -> LineEdit:
	var node := LineEdit.new()
	node.text = text
	node.select_all_on_focus = true
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_stylebox_override("normal", box(Color(0.02, 0.02, 0.04, 0.5), 14, 22, 8))
	var focus := box(Color.TRANSPARENT, 14, 22, 8)
	focus.draw_center = false
	focus.border_color = WHITE
	focus.set_border_width_all(4)
	node.add_theme_stylebox_override("focus", focus)
	return node


static func dot(color: Color, size: float) -> Panel:
	var node := Panel.new()
	node.custom_minimum_size = Vector2.ONE * size
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := box(color, int(size / 2.0), 0, 0)
	style.set_border_width_all(2)
	style.border_color = Color(1, 1, 1, 0.8)
	node.add_theme_stylebox_override("panel", style)
	return node


## Tecla ou botao, seguido do que ele faz: [[SM64Runtime.BUTTON_A, "Confirmar"], ...]
static func hints(entries: Array) -> HBoxContainer:
	var node := row(28)
	for entry: Array in entries:
		var pair := row(10)
		var chip := panel(Color(1, 1, 1, 0.92), 8, 12, 3)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.add_child(label(entry[0] if entry[0] is String else Controls.get_button_name(entry[0]), 20, Color(0.08, 0.08, 0.1), false))
		pair.add_child(chip)
		pair.add_child(label(entry[1], 22))
		node.add_child(pair)
	return node


## Fileira com as estrelas da fase; a de 100 moedas so aparece se foi pega.
static func stars(flags: int, size: float, count := 6) -> HBoxContainer:
	var node := row(int(size * 0.08))
	for i in count:
		node.add_child(icon(STAR if flags & (1 << i) else STAR_EMPTY, size))
	if flags & (1 << 6):
		node.add_child(icon(STAR, size))
	return node


static func count_stars(flags: int) -> int:
	var count := 0
	for i in 7:
		count += (flags >> i) & 1
	return count


## O SM64 poe o numero da fase no comeco do nome.
static func course_name(runtime: SM64Runtime, course: int) -> String:
	var text := runtime.get_text(SM64Runtime.TEXT_COURSE, course).strip_edges().lstrip("0123456789").strip_edges()
	return text if text != "" else "Fase %d" % course # ha hacks sem nomes


## O mesmo nome sem estar todo em maiusculas: "Bob-omb Battlefield".
static func course_title(runtime: SM64Runtime, course: int) -> String:
	var words := course_name(runtime, course).split(" ", false)
	for i in words.size():
		words[i] = words[i].left(1) + words[i].substr(1).to_lower()
	return " ".join(words).replace("Tiny-huge", "Tiny-Huge")


static func act_name(runtime: SM64Runtime, course: int, act: int) -> String:
	if course < 1 or course > 15 or act < 1 or act > 6:
		return ""
	return runtime.get_text(SM64Runtime.TEXT_ACT, (course - 1) * 6 + act - 1).strip_edges()


static func clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
