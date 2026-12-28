class_name CostumePicker
extends HBoxContainer
## Os quatro trajes lado a lado. As cores de outros jogadores ficam bloqueadas.

signal picked(color: int)

const CARD_SIZE := Vector2(212, 318)

var cards: Array[Button] = []

var _status: Array[Label] = []
var _titles: Array[Label] = []
var _previews: Array[MarioPreview] = []


func _init() -> void:
	add_theme_constant_override("separation", 18)
	alignment = BoxContainer.ALIGNMENT_CENTER
	for color in PlayerColors.COUNT:
		var card := Button.new()
		card.custom_minimum_size = CARD_SIZE
		MenuSounds.attach(card)
		card.pressed.connect(picked.emit.bind(color))
		add_child(card)
		cards.append(card)

		var column := UiStyle.column(0)
		UiStyle.fill(column)
		column.offset_bottom = -14
		card.add_child(column)
		var preview := MarioPreview.new(color, 0.78, 3.9, 14.0)
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(preview)
		_previews.append(preview)
		var title := UiStyle.label(PlayerColors.NAMES[color], 28)
		_titles.append(title)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(title)
		var status := UiStyle.label("", 20, Color(1, 1, 1, 0.85))
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		status.clip_text = true
		column.add_child(status)
		_status.append(status)
	show_state(PlayerColors.NONE, {})


## hero: indice em Heroes
func show_hero(hero: int) -> void:
	for color in _previews.size():
		_previews[color].set_hero(hero)
		_titles[color].text = Heroes.get_color_name(hero, color)


## selected: a cor deste jogador; taken: cor -> apelido de quem ja a tem; shared: ha
## outros jogadores disputando as cores.
func show_state(selected: int, taken: Dictionary, shared := true) -> void:
	for color in PlayerColors.COUNT:
		var blocked := color in taken
		var card := cards[color]
		card.disabled = blocked
		card.focus_mode = Control.FOCUS_NONE if blocked else Control.FOCUS_ALL
		_status[color].text = str(taken[color]) if blocked else "Sua cor" if color == selected else "Livre" if shared else ""
		_previews[color].modulate = Color(0.32, 0.32, 0.38, 0.75) if blocked else Color.WHITE
		_style(card, PlayerColors.COLORS[color], color == selected)
	_link_cards(taken)


## Esquerda e direita passam so pelas cores livres, dando a volta.
func _link_cards(taken: Dictionary) -> void:
	var free := cards.filter(func(card: Button) -> bool: return cards.find(card) not in taken)
	for i in free.size():
		var card: Button = free[i]
		card.focus_neighbor_left = card.get_path_to(free[i - 1])
		card.focus_neighbor_right = card.get_path_to(free[(i + 1) % free.size()])


func _style(card: Button, color: Color, selected: bool) -> void:
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := UiStyle.box(Color(color, 0.42 if selected else 0.14), 22, 0, 0)
		box.set_border_width_all(6 if selected else 3)
		box.border_color = Color(color, 1.0 if selected else 0.45)
		match state:
			"hover", "pressed":
				box.bg_color.a += 0.12
			"disabled":
				box.bg_color = Color(0, 0, 0, 0.45)
				box.border_color = Color(1, 1, 1, 0.1)
			"focus":
				# Desenhado por cima do cartao
				box.draw_center = false
				box.set_border_width_all(5)
				box.border_color = Color.WHITE
				box.set_expand_margin_all(8)
				box.set_corner_radius_all(28)
		card.add_theme_stylebox_override(state, box)
