class_name StartMenu
extends CanvasLayer
## Tela inicial e lobby da partida em grupo. Funciona com mouse, teclado ou controle.

signal solo_chosen(start: Solo)
## O host aceitou a entrada: hora de abrir o jogo.
signal game_entered
## Refazer game_data, no assistente
signal rebuild_chosen

enum Page { TITLE, SOLO, SPEEDRUN, HOST, JOIN, LOBBY, PICK, UPDATE, ROMS, SAVES }
enum Solo { PLAY, SPEEDRUN }

const MARGIN := 110
const LIST_WIDTH := 640

var page := Page.TITLE
var picker: CostumePicker
var primary: Button # A acao principal da pagina
## Main diz a pasta dos saves da ROM escolhida, de onde saem as 4 (SaveSlots)
var get_save_base := func() -> String: return Main.SAVE_DIR

var _session: Session
var _versus: Versus
var _mode_row: OptionRow
var _detail_row: OptionRow
var _about: Label
var _pick_status: Label
var _root := UiStyle.fill(Control.new()) as Control
var _body: Control
var _hero: MarioPreview
var _footer := UiStyle.row()
var _text_pad := TextPad.new()
var _message := UiStyle.label("", 28, UiStyle.GOLD)
var _name_field: LineEdit
var _code_field: LineEdit
var _address_field: LineEdit
var _port_field: LineEdit
var _roster: VBoxContainer
var _host_color := PlayerColors.RED
var _hero_row: OptionRow
var _hero_about: Label
var _device := -1
var _save_row: OptionRow
## O save que se esta clonando, ou -1
var _cloning := -1
var _updater := Updater.new()
var _update_button: Button
var _update_bar: ProgressBar


func setup(session: Session, versus: Versus) -> void:
	_session = session
	_versus = versus
	versus.changed.connect(_on_players_changed)
	session.players_changed.connect(_on_players_changed)
	session.color_refused.connect(_on_color_refused)
	session.ended.connect(_on_session_ended)
	session.entry_accepted.connect(func() -> void: game_entered.emit())


func _ready() -> void:
	_bind_pad_button(&"ui_accept", JOY_BUTTON_A)
	_bind_pad_button(&"ui_cancel", JOY_BUTTON_B)
	layer = 5 # Acima do HUD
	_root.theme = UiStyle.get_theme()
	add_child(_root)
	var background := ColorRect.new()
	background.material = ShaderMaterial.new()
	(background.material as ShaderMaterial).shader = load("res://shaders/menu_background.gdshader")
	_root.add_child(UiStyle.fill(background))
	_message.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 104)
	_message.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_message)
	_footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 40)
	_footer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_footer)
	_root.add_child(_text_pad)
	add_child(_updater)
	_updater.changed.connect(_on_update_changed)
	hide()


## O Godot nem sempre liga os botoes do controle a estas acoes.
static func _bind_pad_button(action: StringName, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.device = -1 # Qualquer controle
	event.button_index = button
	event.pressed = true
	if not InputMap.event_is_action(event, action):
		InputMap.action_add_event(action, event)


func open(message := "") -> void:
	show()
	MenuSounds.set_music(true)
	_show_page(Page.TITLE)
	_message.text = message
	if not Updater.is_supported():
		return
	var failed := Updater.get_folder().path_join("update_failed")
	if FileAccess.file_exists(failed):
		DirAccess.remove_absolute(failed)
		_message.text = "A atualização não deu certo, e o jogo continua na versão %s." % Updater.get_version()
	# Uma vez por abertura; os testes nao usam a internet
	if _updater.state == Updater.State.IDLE and not OS.get_cmdline_user_args().has("--test"):
		_updater.check()


## A partida acabou e a sala continua aberta.
func open_lobby() -> void:
	show()
	MenuSounds.set_music(true)
	_show_page(Page.LOBBY)


func close() -> void:
	hide()
	MenuSounds.set_music(false)
	_text_pad.hide()
	if _body != null:
		# Os bonecos do menu nao podem custar nada durante o jogo
		_body.queue_free()
		_body = null
		_hero = null
		picker = null


func _process(_delta: float) -> void:
	if visible and _device != Controls.device:
		_device = Controls.device
		_update_footer()
	if visible and _update_bar != null:
		_update_bar.value = _updater.progress * 100.0
	if visible and page == Page.PICK:
		_update_pick()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back()


func back() -> void:
	if _text_pad.visible:
		_text_pad.close()
	elif page == Page.SAVES and _cloning >= 0:
		MenuSounds.play(MenuSounds.Effect.BACK)
		_show_saves()
	elif page in [Page.SPEEDRUN, Page.SAVES]:
		MenuSounds.play(MenuSounds.Effect.BACK)
		_show_page(Page.SOLO)
	elif page != Page.TITLE and _updater.state != Updater.State.DOWNLOADING:
		MenuSounds.play(MenuSounds.Effect.BACK)
		_session.leave()
		_show_page(Page.TITLE)


# Paginas

func _show_page(new_page: Page) -> void:
	page = new_page
	_message.text = ""
	if _body != null:
		_root.remove_child(_body)
		_body.queue_free()
	picker = null
	_hero = null
	_roster = null
	_mode_row = null
	_detail_row = null
	_pick_status = null
	_update_button = null
	_update_bar = null
	_body = UiStyle.fill(Control.new())
	_root.add_child(_body)
	_root.move_child(_body, 1)
	match page:
		Page.TITLE: _build_title()
		Page.SOLO: _build_solo()
		Page.SPEEDRUN: _build_speedrun()
		Page.HOST: _build_host()
		Page.JOIN: _build_join()
		Page.LOBBY: _build_lobby()
		Page.PICK: _build_pick()
		Page.UPDATE: _build_update()
		Page.ROMS: _build_roms()
		Page.SAVES: _build_saves()
	_update_footer()


func _build_title() -> void:
	_hero = MarioPreview.new(Settings.color, 0.76, 4.2, -18.0, Settings.hero)
	_hero.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_hero.offset_left = -1010
	_hero.offset_right = -90
	_hero.offset_top = 30
	_body.add_child(_hero)
	var column := _add_column(22)
	column.add_child(UiStyle.label("SM64", 150))
	column.add_child(UiStyle.label("ODYSSEY REMAKE", 54, UiStyle.GOLD))
	column.add_child(UiStyle.spacer(34))
	primary = _add_button(column, "Jogar Solo", _show_page.bind(Page.SOLO))
	_add_button(column, "Multiplayer — Criar Sala", _show_page.bind(Page.HOST))
	_add_button(column, "Multiplayer — Entrar na Sala", _show_page.bind(Page.JOIN))
	_add_button(column, "Selecionar ROM", _show_page.bind(Page.ROMS))
	if GameFiles.is_external():
		_add_button(column, "Reconstruir / Alterar ROMs", rebuild_chosen.emit)
	if Updater.is_supported():
		_update_button = _add_button(column, "", _press_update)
		_label_update_button()
	_add_button(column, "Sair", func() -> void: get_tree().quit())
	primary.grab_focus()


func _label_update_button() -> void:
	var available := _updater.state == Updater.State.AVAILABLE
	_update_button.text = "Atualizar para a versão %s" % _updater.version if available else "Atualizar"
	_update_button.add_theme_color_override(&"font_color", UiStyle.GOLD if available else UiStyle.WHITE)


func _press_update() -> void:
	_show_page(Page.UPDATE)
	if _updater.state != Updater.State.AVAILABLE:
		_updater.check()


func _on_update_changed() -> void:
	if not visible:
		return
	if page == Page.UPDATE:
		_show_page(Page.UPDATE)
	elif _update_button != null:
		_label_update_button()


func _build_update() -> void:
	var column := _add_wide_column("Atualização")
	var text := ""
	match _updater.state:
		Updater.State.CURRENT: text = "Você já tem a versão mais nova: %s." % Updater.get_version()
		Updater.State.AVAILABLE: text = "Versão %s disponível. A sua é a %s." % [_updater.version, Updater.get_version()]
		Updater.State.DOWNLOADING: text = "Baixando a versão %s. O jogo vai fechar e abrir sozinho." % _updater.version
		Updater.State.FAILED: text = _updater.error
		_: text = "Procurando atualizações…"
	column.add_child(UiStyle.label(text, 30))
	if _updater.state in [Updater.State.AVAILABLE, Updater.State.DOWNLOADING] and _updater.notes != "":
		var about := UiStyle.label(_updater.notes, 24, UiStyle.DIM)
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		about.custom_minimum_size.x = 1000
		column.add_child(about)
	column.add_child(UiStyle.spacer(10))
	if _updater.state == Updater.State.DOWNLOADING:
		_update_bar = ProgressBar.new()
		_update_bar.custom_minimum_size = Vector2(1000, 34)
		_update_bar.add_theme_stylebox_override("background", UiStyle.box(UiStyle.DARK, 12, 4, 4))
		_update_bar.add_theme_stylebox_override("fill", UiStyle.box(UiStyle.RED, 12, 4, 4))
		_update_bar.add_theme_font_size_override("font_size", 22)
		column.add_child(_update_bar)
		return
	var actions := UiStyle.row(20)
	column.add_child(actions)
	if _updater.state == Updater.State.AVAILABLE:
		primary = _add_button(actions, "Baixar e Instalar", _updater.install)
		_add_button(actions, "Voltar", back)
	else:
		primary = _add_button(actions, "Voltar", back)
	primary.grab_focus()


## A original e as hackroms de quem joga.
func _build_roms() -> void:
	var column := _add_wide_column("Selecionar ROM")
	var about := UiStyle.label("Hackroms rodam o próprio código, com o Mario e os inimigos refeitos. Cada ROM tem os seus 4 saves, "
			+ "e todos na sala precisam da mesma.", 26, UiStyle.DIM)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size.x = 1000
	column.add_child(about)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(1000, minf(76.0 * (Roms.hacks.size() + 1), 456.0))
	column.add_child(scroll)
	var list := UiStyle.column(12)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var ids: Array[String] = [""]
	ids.append_array(Roms.hacks.keys())
	for id in ids:
		var button := _add_button(list, ("✔  " if id == Roms.selected else "") + Roms.get_title(id), _pick_rom.bind(id))
		if id == Roms.selected:
			primary = button
	var actions := UiStyle.row(20)
	column.add_child(actions)
	_add_button(actions, "Adicionar ROM ou Patch", _add_rom)
	if Roms.is_hack():
		_add_button(actions, "Tirar da Lista", func() -> void:
			Roms.remove(Roms.selected)
			_show_page(Page.ROMS))
	_add_button(actions, "Voltar", back)
	_link_list(list, actions)
	primary.grab_focus()


func _pick_rom(id: String) -> void:
	var title := Roms.get_title(id)
	if Roms.select(id):
		Roms.save_file()
		_show_page(Page.TITLE)
		_message.text = "ROM escolhida: %s" % title
	else:
		_show_page(Page.ROMS)
		_message.text = "O arquivo de %s não está mais no lugar. Adicione a ROM de novo." % title


func _add_rom() -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.title = "Hackrom de Super Mario 64"
	dialog.filters = PackedStringArray(["*.z64,*.n64,*.v64,*.bps,*.ips;ROM do Nintendo 64 ou patch"])
	dialog.file_selected.connect(func(path: String) -> void:
		dialog.queue_free()
		add_rom(path.replace("\\", "/")))
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.7)


func add_rom(path: String) -> void:
	_message.text = "Lendo %s…" % path.get_file()
	await get_tree().process_frame
	await get_tree().process_frame
	var problem := Roms.add(path)
	_show_page(Page.ROMS if problem != "" else Page.TITLE)
	_message.text = problem if problem != "" else "ROM escolhida: %s" % Roms.get_title()


func _build_solo() -> void:
	var column := _add_wide_column("Jogar Solo")
	_add_picker(column, _pick_solo_hero, _pick_solo_color)
	_show_hero(Settings.hero)
	picker.show_state(Settings.color, {}, false)
	_save_row = OptionRow.new("Save")
	_save_row.custom_minimum_size.x = 620
	_save_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_save_row.picked.connect(func(slot: int) -> void:
		Settings.set_slot(slot)
		_update_save_row())
	column.add_child(_save_row)
	var actions := UiStyle.row(20)
	column.add_child(actions)
	primary = _add_button(actions, "", solo_chosen.emit.bind(Solo.PLAY))
	_update_save_row()
	_add_button(actions, "Clonar / Apagar", _show_saves)
	_add_button(actions, "Modo Speedrun", _show_page.bind(Page.SPEEDRUN))
	_add_button(actions, "Voltar", back)
	var about := UiStyle.label("Speedrun: jogo do zero, com cronômetro. As estrelas não perguntam se é para salvar, e os seus saves não mudam.",
			24, Color(1, 1, 1, 0.85))
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(about)
	for item in picker.cards:
		item.focus_neighbor_bottom = item.get_path_to(_save_row)
	_save_row.focus_neighbor_top = _save_row.get_path_to(picker.cards[Settings.color])
	_save_row.focus_neighbor_bottom = _save_row.get_path_to(primary)
	for action: Button in actions.get_children():
		action.focus_neighbor_top = action.get_path_to(_save_row)
	_link_row(actions)
	primary.grab_focus()


func _update_save_row() -> void:
	var slot := Settings.get_slot()
	_save_row.show_values(_get_save_names(), slot, true)
	primary.text = "Continuar" if SaveSlots.has_progress(SaveSlots.get_dir(get_save_base.call(), slot)) else "Novo Jogo"


func _get_save_names() -> Array[String]:
	var base: String = get_save_base.call()
	var names: Array[String] = []
	for slot in SaveSlots.COUNT:
		names.append(SaveSlots.describe(base, slot))
	return names


func _show_saves(cloning := -1, message := "") -> void:
	_cloning = cloning
	_show_page(Page.SAVES)
	_message.text = message


## Clonar e apagar. Ao clonar, os outros saves viram os destinos.
func _build_saves() -> void:
	var column := _add_wide_column("Clonar o Save %d" % (_cloning + 1) if _cloning >= 0 else "Saves")
	column.add_child(UiStyle.label(Roms.get_title() if _cloning < 0 else "Escolha para onde vai a cópia.", 28, UiStyle.DIM))
	var base: String = get_save_base.call()
	var list := GridContainer.new()
	list.columns = 3
	list.add_theme_constant_override("h_separation", 20)
	list.add_theme_constant_override("v_separation", 14)
	column.add_child(list)
	primary = null
	for slot in SaveSlots.COUNT:
		var used := SaveSlots.has_progress(SaveSlots.get_dir(base, slot))
		var line := UiStyle.panel(Color(0.02, 0.02, 0.04, 0.38), 16, 30, 10)
		line.custom_minimum_size = Vector2(420, 72)
		var text := UiStyle.label(SaveSlots.describe(base, slot), 32, UiStyle.WHITE if used else UiStyle.DIM, false)
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.add_child(text)
		list.add_child(line)
		var buttons: Array[Button] = []
		if _cloning < 0:
			buttons.append(_add_button(list, "Clonar", _show_saves.bind(slot)))
			var remove := _add_button(list, "Apagar", Callable())
			remove.pressed.connect(_confirm.bind(remove, "O Save %d vai ser apagado. Aperte de novo para confirmar." % (slot + 1), func() -> void:
				SaveSlots.discard(SaveSlots.get_dir(base, slot))
				_show_saves(-1, "Save %d apagado." % (slot + 1))))
			buttons.append(remove)
		else:
			var here := _add_button(list, "Clonar Aqui" if slot != _cloning else "Original", Callable())
			var from := _cloning
			var clone := func() -> void:
				SaveSlots.clone(base, from, slot)
				_show_saves(-1, "O Save %d agora é uma cópia do Save %d." % [slot + 1, from + 1])
			if used:
				here.pressed.connect(_confirm.bind(here, "A cópia toma o lugar do Save %d. Aperte de novo para confirmar." % (slot + 1), clone))
			else:
				here.pressed.connect(clone)
			buttons.append(here)
			list.add_child(Control.new())
		for button in buttons:
			button.disabled = slot == _cloning if _cloning >= 0 else not used
			button.focus_mode = Control.FOCUS_NONE if button.disabled else Control.FOCUS_ALL
			if primary == null and not button.disabled:
				primary = button
	var actions := UiStyle.row(20)
	column.add_child(actions)
	var leave := _add_button(actions, "Cancelar" if _cloning >= 0 else "Voltar", back)
	if primary == null:
		primary = leave
	primary.grab_focus()


func _pick_solo_hero(hero: int) -> void:
	var color := _get_color_for(hero, Settings.color)
	Settings.hero = hero
	_show_hero(hero)
	_pick_solo_color(color)


## Quem estava na cor original de um personagem passa para a do outro.
func _get_color_for(hero: int, color: int) -> int:
	return Heroes.DEFAULT_COLORS[hero] if color == Heroes.DEFAULT_COLORS[Settings.hero] else color


func _pick_solo_color(color: int) -> void:
	Settings.color = color
	Settings.save_file()
	picker.show_state(color, {}, false)


## O movimento e a camera da corrida, que nao mudam mais ate ela acabar.
func _build_speedrun() -> void:
	var column := _add_wide_column("Modo Speedrun")
	column.add_child(UiStyle.label("Escolha como jogar. O movimento e a câmera ficam travados até o fim.", 28, UiStyle.DIM))
	column.add_child(UiStyle.spacer(10))
	var rows: Array[OptionRow] = []
	for option: Array in [["Movimentação", Settings.modern_movement], ["Câmera", Settings.modern_camera]]:
		var row := OptionRow.new(option[0])
		row.custom_minimum_size = Vector2(820, 66)
		row.set_title_width(270)
		row.show_values(ControlsPage.STYLES, int(option[1]), true)
		row.picked.connect(func(index: int) -> void: row.show_values(ControlsPage.STYLES, index, true))
		column.add_child(row)
		rows.append(row)
	column.add_child(UiStyle.spacer(10))
	var actions := UiStyle.row(20)
	column.add_child(actions)
	primary = _add_button(actions, "Começar", func() -> void:
		Settings.locked = [rows[0].index == 1, rows[1].index == 1]
		solo_chosen.emit(Solo.SPEEDRUN))
	_add_button(actions, "Voltar", back)
	rows[0].grab_focus()


## O que faz perder um save pede um segundo toque; sair do botao cancela.
func _confirm(button: Button, question: String, action: Callable) -> void:
	if button.text == "Confirmar":
		action.call()
		return
	var before := button.text
	button.text = "Confirmar"
	_message.text = question
	button.focus_exited.connect(func() -> void:
		if button.is_inside_tree() and not button.is_queued_for_deletion():
			button.text = before
			_message.text = "", CONNECT_ONE_SHOT)


func _build_host() -> void:
	var column := _add_wide_column("Criar Sala")
	var fields := UiStyle.row(24)
	fields.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.add_child(fields)
	_name_field = _add_field(fields, "Apelido", Settings.nickname, 420, Session.NAME_LENGTH, TextPad.LETTERS)
	_port_field = _add_field(fields, "Porta", str(Settings.port), 190, 5, TextPad.DIGITS)
	_add_addresses(column)
	_add_picker(column, _pick_host_hero, _pick_host_color)
	_show_hero(Settings.hero)
	_host_color = Settings.color
	picker.show_state(_host_color, {})
	var actions := UiStyle.row(20)
	column.add_child(actions)
	primary = _add_button(actions, "Criar Sala", create_room)
	_add_button(actions, "Voltar", back)
	_link_focus(_name_field, primary)
	_link_row(actions)
	_name_field.grab_focus()


func _build_join() -> void:
	var column := _add_wide_column("Entrar na Sala")
	column.add_child(UiStyle.label("Peça ao host o IP e o código, que aparecem no lobby dele.", 28, UiStyle.DIM))
	column.add_child(UiStyle.spacer(20))
	_name_field = _add_field(column, "Apelido", Settings.nickname, 620, Session.NAME_LENGTH, TextPad.LETTERS)
	_address_field = _add_field(column, "IP do host", Settings.address, 620, 64, TextPad.DIGITS + ".")
	var last := UiStyle.row(24)
	last.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.add_child(last)
	_code_field = _add_field(last, "Código da sala", "", 380, RoomLock.CODE_LENGTH + 2, RoomLock.ALPHABET)
	_port_field = _add_field(last, "Porta", str(Settings.port), 216, 5, TextPad.DIGITS)
	column.add_child(UiStyle.spacer(20))
	var actions := UiStyle.row(20)
	actions.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.add_child(actions)
	primary = _add_button(actions, "Conectar", join_room)
	_add_button(actions, "Voltar", back)
	(_name_field if Settings.nickname == "" else _address_field if Settings.address == "" else _code_field).grab_focus()


func _build_lobby() -> void:
	var column := _add_wide_column("Lobby")
	if _session.role == Session.Role.HOST:
		_add_addresses(column)
	var sides := UiStyle.row(20)
	sides.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.add_child(sides)
	_roster = UiStyle.column(8)
	_roster.custom_minimum_size = Vector2(400, 210)
	sides.add_child(_roster)
	var rules := UiStyle.column(8)
	sides.add_child(rules)
	_mode_row = OptionRow.new("Modo")
	_mode_row.picked.connect(_pick_mode)
	rules.add_child(_mode_row)
	_detail_row = OptionRow.new("")
	_detail_row.picked.connect(_pick_detail)
	rules.add_child(_detail_row)
	_about = UiStyle.label("", 20, Color(1, 1, 1, 0.8), false)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.custom_minimum_size.x = 480
	rules.add_child(_about)
	_add_picker(column, func(hero: int) -> void:
		Settings.hero = hero
		Settings.save_file()
		_session.request_hero(hero),
	func(color: int) -> void:
		_message.text = ""
		_session.request_color(color))
	var actions := UiStyle.row(20)
	column.add_child(actions)
	primary = _add_button(actions, "Entrar no Jogo", _press_primary)
	_add_button(actions, "Sair da Sala", back)
	_update_lobby()
	if not primary.disabled:
		primary.grab_focus()


# Acoes

func create_room() -> void:
	var port := _read_fields()
	if port == 0:
		return
	Settings.color = _host_color
	Settings.save_file()
	var error := _session.host(Settings.nickname, port, _host_color, Settings.hero)
	if error != OK:
		_message.text = "Não foi possível abrir a porta %d. Ela já está em uso?" % port
		return
	_versus.configure(_versus.mode, _versus.course, _versus.minutes, Settings.get_slot())
	_show_page(Page.LOBBY)


func join_room() -> void:
	var port := _read_fields()
	if port == 0:
		return
	var address := _address_field.text.strip_edges()
	if address == "":
		_message.text = "Digite o IP do host."
		_address_field.grab_focus()
		return
	var code := RoomLock.clean_code(_code_field.text)
	if code.length() != RoomLock.CODE_LENGTH:
		_message.text = "Digite o código de %d letras e números que aparece no lobby do host." % RoomLock.CODE_LENGTH
		_code_field.grab_focus()
		return
	Settings.address = address
	Settings.save_file()
	if _session.join(address, port, Settings.nickname, code) != OK:
		_message.text = "O endereço \"%s\" não é válido." % address
		return
	primary.disabled = true
	_message.text = "Conectando a %s:%d…" % [address, port]


## Preenche os campos sem digitar, para os testes.
func fill_fields(nickname: String, port: int, address := "", code := "") -> void:
	_name_field.text = nickname
	_port_field.text = str(port)
	if page == Page.JOIN:
		_address_field.text = address
		_code_field.text = code


## Guarda apelido e porta; devolve a porta, ou 0 se nao servir.
func _read_fields() -> int:
	Settings.nickname = Session.clean_name(_name_field.text)
	var port := _port_field.text.to_int()
	if not _port_field.text.is_valid_int() or port < 1024 or port > 65535:
		_message.text = "A porta precisa ser um número de 1024 a 65535."
		_port_field.grab_focus()
		return 0
	Settings.port = port
	return port


func _pick_host_hero(hero: int) -> void:
	var color := _get_color_for(hero, _host_color)
	Settings.hero = hero
	_show_hero(hero)
	_pick_host_color(color)


func _pick_host_color(color: int) -> void:
	_host_color = color
	picker.show_state(color, {})


# Sessao

func _on_players_changed() -> void:
	if not visible or not _session.is_active():
		return
	var wanted := Page.PICK if _versus.phase == Versus.Phase.PICK and _session.get_my_id() in _versus.ids else Page.LOBBY
	if page != wanted:
		_show_page(wanted)
	elif page == Page.PICK:
		return
	else:
		_update_lobby()


func _update_lobby() -> void:
	var me := _session.get_me()
	var taken := {}
	UiStyle.clear(_roster)
	for id: int in _session.players:
		var player: Dictionary = _session.players[id]
		if id != _session.get_my_id() and player.color != PlayerColors.NONE:
			taken[player.color] = player.name
		_roster.add_child(_roster_line(id, player))
	var focused := get_viewport().gui_get_focus_owner()
	_show_hero(me.hero)
	picker.show_state(me.color, taken)
	_update_rules()
	primary.disabled = not _can_press_primary()
	primary.focus_mode = Control.FOCUS_NONE if primary.disabled else Control.FOCUS_ALL
	# A cor em que o jogador estava pode ter acabado de ser tomada
	if focused == null or not focused.is_inside_tree() or focused.focus_mode == Control.FOCUS_NONE:
		for color in PlayerColors.COUNT:
			if color not in taken:
				picker.cards[color].grab_focus()
				break


# Modo da partida: o host escolhe e todos veem

func _update_rules() -> void:
	var mode := _versus.mode
	var editable := _versus.can_configure()
	_mode_row.show_values(Versus.MODE_NAMES, mode, editable)
	var values: Array[String] = []
	var selected := 0
	match mode:
		Versus.Mode.COOP:
			# Os amigos nao sabem quantas estrelas tem cada save do host
			if _session.role == Session.Role.HOST:
				values.assign(_get_save_names())
			else:
				for slot in SaveSlots.COUNT:
					values.append("Save %d do host" % (slot + 1))
			values.append("Novo, sem salvar")
			selected = _versus.save
		Versus.Mode.HIDE, Versus.Mode.PROP_HUNT:
			for minutes in Versus.MINUTES:
				values.append("%d minutos" % minutes)
			selected = maxi(Versus.MINUTES.find(_versus.minutes), 0)
		Versus.Mode.LEVEL_RACE:
			values.assign(Versus.get_course_names(mode))
			selected = mini(_versus.course, values.size()) - 1
	_detail_row.visible = not values.is_empty()
	if _detail_row.visible:
		_detail_row.set_title({Versus.Mode.COOP: "Save", Versus.Mode.HIDE: "Tempo", Versus.Mode.PROP_HUNT: "Tempo", Versus.Mode.LEVEL_RACE: "Fase"}[mode])
		_detail_row.show_values(values, selected, editable)
	_about.text = {
		Versus.Mode.COOP: "Todos do zero, no mesmo jogo. Nada fica salvo no fim." if _versus.save == Versus.UNSAVED \
				else "Todos no mesmo jogo: as estrelas de cada um valem para o grupo e ficam no save do host.",
		Versus.Mode.RACE: "Todos do zero, cada um com as suas estrelas, e os golpes machucam. Vence quem zerar o jogo primeiro.",
		Versus.Mode.HIDE: "O caçador sorteado escolhe a fase. Encostou, pegou!",
		Versus.Mode.PROP_HUNT: "Copie os objetos da fase com [%s] e se misture. O caçador precisa atacar, e errar o alvo custa energia." \
				% Controls.get_action_name(Bindings.Action.TRANSFORM),
		Versus.Mode.LEVEL_RACE: "As 7 estrelas da fase, em ordem, e os golpes machucam. Vence quem pegar todas primeiro.",
	}[mode]
	primary.text = "Entrar no Jogo" if mode == Versus.Mode.COOP else "Entrar na Partida" if _versus.can_join_running() \
			else "Começar" if _session.role == Session.Role.HOST else "Aguarde o host"


func _can_press_primary() -> bool:
	if _versus.mode == Versus.Mode.COOP:
		return PlayerColors.is_valid(_session.get_me().color)
	return _versus.can_start() or _versus.can_join_running()


func _press_primary() -> void:
	if _versus.mode == Versus.Mode.COOP:
		_session.request_entry()
	elif _session.role == Session.Role.HOST:
		_versus.start()
	else:
		_versus.request_join()


func _pick_mode(index: int) -> void:
	_versus.configure(index as Versus.Mode, _versus.course, _versus.minutes, _versus.save)


func _pick_detail(index: int) -> void:
	match _versus.mode:
		Versus.Mode.COOP: _versus.configure(_versus.mode, _versus.course, _versus.minutes, index)
		Versus.Mode.HIDE, Versus.Mode.PROP_HUNT: _versus.configure(_versus.mode, _versus.course, Versus.MINUTES[index], _versus.save)
		Versus.Mode.LEVEL_RACE: _versus.configure(_versus.mode, index + 1, _versus.minutes, _versus.save)


## O cacador escolhe a fase; os outros esperam.
func _build_pick() -> void:
	var hunting := _versus.is_seeker()
	var hunter: String = _session.players.get(_versus.seeker, {}).get("name", "")
	var column := _add_wide_column("Você é o caçador!" if hunting else "%s é o caçador!" % hunter)
	_pick_status = UiStyle.label("", 32, UiStyle.GOLD)
	column.add_child(_pick_status)
	column.add_child(UiStyle.spacer(16))
	if hunting:
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 14)
		column.add_child(grid)
		var names := Versus.get_course_names(_versus.mode)
		for i in names.size():
			var button := UiStyle.button(names[i], 28)
			button.clip_text = true
			button.custom_minimum_size = Vector2(430, 76)
			button.pressed.connect(_versus.pick_course.bind(i + 1))
			grid.add_child(button)
			if i == 0:
				primary = button
		primary.grab_focus()
	_update_pick()


func _update_pick() -> void:
	_pick_status.text = ("Escolha a fase da partida  (%d s)" if _versus.is_seeker() else "Escolhendo a fase…  (%d s)") % _versus.get_countdown()


func _roster_line(id: int, player: Dictionary) -> Control:
	var line := UiStyle.row(16)
	line.alignment = BoxContainer.ALIGNMENT_BEGIN
	line.add_child(UiStyle.dot(PlayerColors.get_color(player.color), 26))
	var title: String = player.name
	if id == Session.HOST_ID:
		title += "  (host)"
	var name_label := UiStyle.label(title, 30)
	name_label.custom_minimum_size.x = 250
	line.add_child(name_label)
	var status := "Jogando" if player.playing else "Pronto" if player.color != PlayerColors.NONE else "Escolhendo a cor…"
	line.add_child(UiStyle.label("%s · %s" % [Heroes.NAMES[player.hero], status], 24, UiStyle.DIM))
	return line


func _on_color_refused(color: int) -> void:
	if visible:
		_message.text = "%s acabou de ser escolhido por outro jogador." % Heroes.get_color_name(Settings.hero, color)


func _on_session_ended(reason: String) -> void:
	if not visible:
		return
	if page == Page.JOIN:
		primary.disabled = false
		primary.grab_focus()
	else:
		_show_page(Page.TITLE)
	_message.text = reason


# Pecas

func _add_column(separation: int) -> VBoxContainer:
	var column := UiStyle.column(separation)
	column.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	column.offset_left = MARGIN
	column.offset_right = MARGIN + LIST_WIDTH
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.add_child(column)
	return column


func _add_wide_column(title: String) -> VBoxContainer:
	var center := CenterContainer.new()
	UiStyle.fill(center)
	center.offset_bottom = -120
	_body.add_child(center)
	var column := UiStyle.column(16)
	center.add_child(column)
	column.add_child(UiStyle.label(title, 64))
	return column


func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := UiStyle.button(text, 36)
	button.custom_minimum_size = Vector2(340, 72)
	if action.is_valid():
		button.pressed.connect(action)
	parent.add_child(button)
	return button


## Quem e em que cor. As duas acoes recebem o indice escolhido.
func _add_picker(column: Control, pick_hero: Callable, pick_color: Callable) -> void:
	var line := UiStyle.row(20)
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(line)
	_hero_row = OptionRow.new("Personagem")
	_hero_row.set_title_width(150)
	_hero_row.picked.connect(func(index: int) -> void: pick_hero.call(_get_heroes()[index]))
	line.add_child(_hero_row)
	_hero_about = UiStyle.label("", 20, Color(1, 1, 1, 0.85), false)
	_hero_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hero_about.custom_minimum_size = Vector2(400, 60) # Duas linhas
	_hero_about.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(_hero_about)
	picker = CostumePicker.new()
	picker.picked.connect(pick_color)
	column.add_child(picker)
	for card in picker.cards:
		card.focus_neighbor_top = card.get_path_to(_hero_row)


func _get_heroes() -> Array:
	return range(Heroes.COUNT).filter(Heroes.exists)


func _show_hero(hero: int) -> void:
	var names: Array[String] = []
	for index: int in _get_heroes():
		names.append(Heroes.NAMES[index])
	if names.is_empty():
		return
	_hero_row.show_values(names, maxi(_get_heroes().find(hero), 0), true)
	_hero_about.text = Heroes.ABOUT[hero]
	HeroVoice.prepare(hero)
	picker.show_hero(hero)


func _add_field(parent: Control, title: String, value: String, width: float, max_length: int, characters: String) -> LineEdit:
	var column := UiStyle.column(6)
	parent.add_child(column)
	column.add_child(UiStyle.label(title, 24, UiStyle.DIM))
	var field := UiStyle.line_edit(value, 32)
	field.custom_minimum_size = Vector2(width, 64)
	field.max_length = max_length
	column.add_child(field)
	field.text_submitted.connect(func(_text: String) -> void: field.find_next_valid_focus().grab_focus())
	field.focus_entered.connect(func() -> void:
		# Quem chega pelo teclado ja pode digitar; pelo controle, A abre as letras
		if Controls.device == Controls.Device.KEYBOARD:
			field.edit.call_deferred())
	field.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
			field.accept_event()
			field.unedit()
			_text_pad.open(field, characters, _body))
	return field


func _add_addresses(column: Control) -> void:
	var addresses := Session.find_addresses()
	var line := UiStyle.row(16)
	line.alignment = BoxContainer.ALIGNMENT_BEGIN
	column.add_child(line)
	if addresses.is_empty():
		line.add_child(UiStyle.label("Nenhuma rede encontrada: abra a Radmin VPN e volte aqui.", 26, UiStyle.GOLD))
		return
	var best := addresses[0]
	line.add_child(UiStyle.label("Seu IP (%s):" % best.network, 26, UiStyle.DIM))
	line.add_child(UiStyle.label(best.address, 34))
	var copy := UiStyle.button("Copiar IP", 24)
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(best.address)
		copy.text = "Copiado!"
		await get_tree().create_timer(1.5).timeout
		if is_instance_valid(copy):
			copy.text = "Copiar IP")
	line.add_child(copy)
	if _session.role == Session.Role.HOST:
		line.add_child(UiStyle.label("  Código da sala:", 26, UiStyle.DIM))
		line.add_child(UiStyle.label(_session.code, 34, UiStyle.GOLD))


## Uma lista larga em cima de uma fileira de botoes. Pela posicao na tela, o Godot iria para o
## lado e cairia na lista, sem nunca chegar aos outros botoes.
func _link_list(list: Container, actions: Container) -> void:
	var last := list.get_child(-1) as Control
	last.focus_neighbor_bottom = last.get_path_to(actions.get_child(0))
	for item: Control in list.get_children():
		item.focus_neighbor_left = ^"."
		item.focus_neighbor_right = ^"."
	for action: Control in actions.get_children():
		action.focus_neighbor_top = action.get_path_to(last)
		action.focus_neighbor_bottom = ^"."
	_link_row(actions)


## Para os lados, so entre os botoes da propria fileira.
func _link_row(actions: Container) -> void:
	for i in actions.get_child_count():
		var action := actions.get_child(i) as Control
		action.focus_neighbor_left = action.get_path_to(actions.get_child(maxi(i - 1, 0)))
		action.focus_neighbor_right = action.get_path_to(actions.get_child(mini(i + 1, actions.get_child_count() - 1)))


## As setas passam dos campos para o personagem, dele para as cores e delas para as acoes.
func _link_focus(field: Control, action: Control) -> void:
	field.focus_neighbor_bottom = field.get_path_to(_hero_row)
	_hero_row.focus_neighbor_top = _hero_row.get_path_to(field)
	for item in picker.cards:
		item.focus_neighbor_bottom = item.get_path_to(action)
	action.focus_neighbor_top = action.get_path_to(picker.cards[_host_color])


func _update_footer() -> void:
	UiStyle.clear(_footer)
	var stick := "Setas" if Controls.device == Controls.Device.KEYBOARD else "Analógico"
	var entries := [[stick, "Mover"], [Controls.ACCEPT, "Escolher"]]
	if page != Page.TITLE:
		entries.append([Controls.BACK, "Voltar"])
	_footer.add_child(UiStyle.hints(entries))
