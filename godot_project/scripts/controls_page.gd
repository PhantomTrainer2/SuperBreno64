class_name ControlsPage
extends VBoxContainer
## Os binds de teclado, mouse e controle, que o jogador muda aqui, e a escolha do movimento e da camera.

signal closed

const CAPTURE_SECONDS := 5.0
const SPEEDS: Array[float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
const BIND_WIDTH := 250.0
const STYLES: Array[String] = ["Clássica (Mario 64)", "Moderna (Odyssey)"]

var _controls: Controls
var _movement := OptionRow.new("Movimentação")
var _camera := OptionRow.new("Câmera")
var _speed := OptionRow.new("Velocidade da câmera")
var _invert := OptionRow.new("Inverter vertical")
var _vibration := OptionRow.new("Vibração")
var _hint := UiStyle.label("", 24, UiStyle.DIM)
var _pad_headers: Array[Label] = []
## As opcoes na ordem de leitura
var _options: Array[OptionRow] = [_movement, _camera, _vibration, _speed, _invert]
var _names: Dictionary[Bindings.Action, Label] = {}
## [acao, do controle] -> botao
var _binds: Dictionary[Array, Button] = {}
var _back: Button
## [acao, do controle] esperando a entrada nova
var _capturing := []
var _time_left := 0.0


func _init(controls: Controls) -> void:
	_controls = controls
	add_theme_constant_override("separation", 14)
	var title := UiStyle.label("Controller Binds", 56)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var options := GridContainer.new()
	options.columns = 2
	options.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	options.add_theme_constant_override("h_separation", 24)
	options.add_theme_constant_override("v_separation", 10)
	add_child(options)
	for option in _options:
		option.custom_minimum_size.x = 820
		option.set_title_width(270)
		options.add_child(option)
	_movement.picked.connect(func(index: int) -> void: Settings.modern_movement = index == 1; _save())
	_camera.picked.connect(func(index: int) -> void: Settings.modern_camera = index == 1; _save())
	_speed.picked.connect(func(index: int) -> void: Settings.camera_speed = SPEEDS[index]; _save())
	_invert.picked.connect(func(index: int) -> void: Settings.invert_camera = index == 1; _save())
	_vibration.picked.connect(func(index: int) -> void:
		Settings.vibration = index == 1
		_save()
		Rumble.new().play(Rumble.SAMPLE))

	add_child(UiStyle.spacer(2))
	var tables := UiStyle.row(40)
	add_child(tables)
	var half := ceili(Bindings.NAMES.size() / 2.0)
	tables.add_child(_make_table(0, half))
	tables.add_child(_make_table(half, Bindings.NAMES.size()))

	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)
	var buttons := UiStyle.row(20)
	add_child(buttons)
	var reset := UiStyle.button("Restaurar padrão", 28)
	reset.pressed.connect(func() -> void: Bindings.reset(); _save("Os controles voltaram ao padrão."))
	buttons.add_child(reset)
	_back = UiStyle.button("Voltar", 28)
	_back.pressed.connect(closed.emit)
	buttons.add_child(_back)
	refresh()


func focus_first() -> void:
	_link_options()
	(_movement if _movement.focus_mode == Control.FOCUS_ALL else _vibration).grab_focus()


func is_capturing() -> bool:
	return not _capturing.is_empty()


## Chame a cada evento antes de todo o resto. Devolve true se ele foi usado aqui.
func capture(event: InputEvent) -> bool:
	if _capturing.is_empty():
		return false
	var code := Bindings.get_code(event)
	if code == "":
		# Soltar o botao que abriu a captura segue para a interface
		return event is InputEventMouseMotion or event is InputEventJoypadMotion
	var action: Bindings.Action = _capturing[0]
	var for_pad: bool = _capturing[1]
	if code == "key:%d" % KEY_ESCAPE and (for_pad or action != Bindings.Action.PAUSE):
		_stop_capture()
	elif Bindings.is_pad_code(code) == for_pad:
		var problem := Bindings.rebind(action, code)
		_stop_capture()
		_save(problem)
	return true


## Textos de acordo com as preferencias e o controle ligado.
func refresh(message := "") -> void:
	var free := Settings.locked.is_empty()
	var modern := Settings.uses_modern_camera()
	_movement.show_values(STYLES, int(Settings.uses_modern_movement()), free)
	_camera.show_values(STYLES, int(modern), free)
	var speeds: Array[String] = []
	speeds.assign(SPEEDS.map(func(speed: float) -> String: return "%d%%" % roundi(speed * 100)))
	var nearest := 0
	for i in SPEEDS.size():
		if absf(SPEEDS[i] - Settings.camera_speed) < absf(SPEEDS[nearest] - Settings.camera_speed):
			nearest = i
	_speed.show_values(speeds, nearest, modern)
	_invert.show_values(["Não", "Sim"], int(Settings.invert_camera), modern)
	for option: OptionRow in [_speed, _invert]:
		option.modulate.a = 1.0 if modern else 0.4
	_vibration.show_values(["Desligada", "Ligada"], int(Settings.vibration), true)
	_link_options()
	var playstation := _controls.has_playstation()
	for header in _pad_headers:
		header.text = "Controle (PlayStation)" if playstation else "Controle (Xbox)"
	for action in _names:
		_names[action].text = Bindings.NAMES[action]
		if action == Bindings.Action.CAMERA_CENTER and not modern:
			_names[action].text = Bindings.CLASSIC_CENTER_NAME
		elif action == Bindings.Action.ATTACK and Settings.uses_modern_movement():
			_names[action].text = Bindings.MODERN_ATTACK_NAME
		if action in Bindings.CAP_ACTIONS:
			_names[action].modulate.a = 1.0 if Settings.uses_modern_movement() else 0.4
	for bind in _binds:
		var text := Bindings.describe(bind[0], bind[1], playstation)
		if bind[1] and bind[0] in Bindings.MOVES:
			text = "Analógico esq." if Settings.uses_modern_movement() or not Bindings.is_walking(Bindings.DPAD[bind[0]]) \
					else "Analógico / D-pad"
		_binds[bind].text = "..." if bind == _capturing else text
	if is_capturing():
		_hint.text = "Aperte o novo botão do controle para \"%s\"  (Esc cancela)" % Bindings.NAMES[_capturing[0]] if _capturing[1] \
				else "Aperte a nova tecla ou botão do mouse para \"%s\"%s" % [Bindings.NAMES[_capturing[0]],
				"" if _capturing[0] == Bindings.Action.PAUSE else "  (Esc cancela)"]
	elif message != "":
		_hint.text = message
	else:
		_hint.text = "O movimento e a câmera ficam como você escolheu até o fim da speedrun." if not free else "Escolha um bind para trocar.  No controle, o analógico esquerdo anda e o direito move a câmera."
	_hint.add_theme_color_override("font_color", UiStyle.GOLD if is_capturing() or message != "" else UiStyle.DIM)


## Para os lados se troca o valor: baixo e cima passam por todas as opcoes, nas duas colunas.
func _link_options() -> void:
	var before: OptionRow = null
	for option in _options:
		option.focus_neighbor_top = NodePath()
		option.focus_neighbor_bottom = NodePath()
		if option.focus_mode == Control.FOCUS_NONE or not option.is_inside_tree():
			continue
		if before != null:
			option.focus_neighbor_top = option.get_path_to(before)
			before.focus_neighbor_bottom = before.get_path_to(option)
		before = option


func _process(delta: float) -> void:
	if is_capturing():
		_time_left -= delta
		if _time_left <= 0.0:
			_stop_capture()


func _start_capture(bind: Array) -> void:
	_capturing = bind
	_time_left = CAPTURE_SECONDS
	refresh()


func _stop_capture() -> void:
	_capturing = []
	refresh()


func _save(message := "") -> void:
	Settings.save_file()
	refresh(message)


func _make_table(from: int, to: int) -> Control:
	var table := GridContainer.new()
	table.columns = 3
	table.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	table.add_theme_constant_override("h_separation", 10)
	table.add_theme_constant_override("v_separation", 5)
	for text: String in ["Ação", "Teclado e mouse", ""]:
		var header := UiStyle.label(text, 20, UiStyle.GOLD, false)
		if text != "Ação":
			header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if text == "":
			_pad_headers.append(header)
		table.add_child(header)
	for action: Bindings.Action in range(from, to):
		var label := UiStyle.label("", 23)
		label.custom_minimum_size.x = 290
		_names[action] = label
		table.add_child(label)
		for for_pad: bool in [false, true]:
			var bind := [action, for_pad]
			var button := UiStyle.button("", 22)
			button.custom_minimum_size = Vector2(BIND_WIDTH, 43)
			button.clip_text = true
			if for_pad and action in Bindings.MOVES:
				button.disabled = true
				button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_start_capture.bind(bind))
			_binds[bind] = button
			table.add_child(button)
	return table
