class_name DebugPage
extends VBoxContainer
## Teleportes: para uma fase, dentro dela ou ate um jogador. So existe para quem joga
## sozinho ou e o host do co-op; quem decide isso e Main.can_debug().

signal level_chosen(level_num: int)
signal player_chosen(id: int)
signal spot_chosen(spot: Spot)
signal closed

enum Spot { START, STAR, MARK, RETURN }

const COLUMNS := 5
const SPOT_NAMES: Array[String] = ["Início da fase", "Estrela mais próxima", "Marcar este lugar", "Voltar ao lugar marcado"]

var _first: Button


## players: id -> apelido, dos que estao em jogo
func _init(players: Dictionary) -> void:
	add_theme_constant_override("separation", 12)
	var title := UiStyle.label("Debug", 56)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)
	_add_section("Ir para uma fase")
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	add_child(grid)
	for level: int in Places.ENTRIES:
		var button := _add_button(grid, Places.ENTRIES[level][0], level_chosen.emit.bind(level), 20)
		button.custom_minimum_size = Vector2(356, 52)
		if _first == null:
			_first = button
	_add_section("Nesta fase")
	var spots := UiStyle.row(10)
	add_child(spots)
	for spot: Spot in Spot.values():
		_add_button(spots, SPOT_NAMES[spot], spot_chosen.emit.bind(spot), 22)
	if not players.is_empty():
		_add_section("Ir até um jogador")
		var names := UiStyle.row(10)
		add_child(names)
		for id: int in players:
			_add_button(names, players[id], player_chosen.emit.bind(id), 22)
	add_child(UiStyle.spacer(4))
	var actions := UiStyle.row(10)
	add_child(actions)
	_add_button(actions, "Voltar", closed.emit, 28)


func focus_first() -> void:
	_first.grab_focus()


func _add_section(text: String) -> void:
	var label := UiStyle.label(text, 24, UiStyle.GOLD)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(label)


func _add_button(parent: Control, text: String, action: Callable, size_: int) -> Button:
	var button := UiStyle.button(text, size_)
	button.clip_text = parent is GridContainer
	button.pressed.connect(action)
	parent.add_child(button)
	return button
