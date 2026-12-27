class_name VersusHud
extends Control
## O que os modos de disputa mostram por cima do jogo: contagem, tempo, objetivo,
## a tela preta do cacador e o resultado.

const NOTICE_TIME := 4.0
const GO_TIME := 1.0
## O tiro que comeca as corridas do Koopa the Quick (SOUND_GENERAL_RACE_GUN_SHOT)
const SOUND_RACE_GUN_SHOT := 0x314D4081

var _black := ColorRect.new()
var _top := UiStyle.panel(Color(0.035, 0.04, 0.06, 0.72), 20, 30, 8)
var _title := UiStyle.label("", 46)
var _subtitle := UiStyle.label("", 24, UiStyle.GOLD)
var _center := UiStyle.column(6)
var _center_small := UiStyle.label("", 40, UiStyle.GOLD)
var _center_big := UiStyle.label("", 200)
var _notice := UiStyle.label("", 46, UiStyle.GOLD)
var _notice_tween: Tween
var _watching := UiStyle.row()
var _results := UiStyle.panel(UiStyle.DARK, 28, 60, 36)
var _results_list := UiStyle.column(14)
var _key := ""
var _go_until := 0
var _last_phase := Versus.Phase.LOBBY
var _last_stage := -1


func _ready() -> void:
	UiStyle.fill(self)
	_black.color = Color.BLACK
	add_child(UiStyle.fill(_black))

	_top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 28)
	_top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var lines := UiStyle.column(-2)
	_top.add_child(lines)
	_add_centered(lines, [_title, _subtitle])
	add_child(_top)

	_center.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.grow_vertical = Control.GROW_DIRECTION_BOTH
	_add_centered(_center, [_center_small, _center_big])
	add_child(_center)

	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 260)
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice.modulate.a = 0.0
	add_child(_notice)

	_watching.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 40)
	_watching.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_watching.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_watching)

	_results.add_child(_results_list)
	_results.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_results.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_results.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_results)
	hide()


func _add_centered(parent: Control, labels: Array[Label]) -> void:
	for label in labels:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		parent.add_child(label)


func tick(runtime: SM64Runtime, session: Session, versus: Versus, in_menu: bool) -> void:
	visible = versus.is_playing()
	if not visible:
		_last_phase = Versus.Phase.LOBBY
		_last_stage = -1
		_notice.modulate.a = 0.0
		return
	if versus.phase != _last_phase:
		if versus.phase == Versus.Phase.RUNNING and _last_phase == Versus.Phase.COUNTDOWN:
			runtime.play_sound(SOUND_RACE_GUN_SHOT)
		if versus.phase == Versus.Phase.RUNNING:
			_go_until = Time.get_ticks_msec() + int(GO_TIME * 1000.0)
			if versus.is_seeker():
				_show_notice("Ataque quem estiver disfarçado!" if versus.mode == Versus.Mode.PROP_HUNT else "Encontre os outros jogadores!")
			elif versus.has_seeker() and not versus.is_caught():
				_show_notice("O caçador está solto!")
		_last_phase = versus.phase
	_announce_stage(runtime, versus)
	_black.visible = versus.is_blind()
	_update_top(runtime, session, versus)
	_top.visible = _title.text != "" and not in_menu and not _black.visible and versus.phase != Versus.Phase.RESULTS
	_update_center(versus)
	if in_menu and not _black.visible:
		_center.hide()
	_notice.visible = not in_menu
	_update_watching(session, versus)
	_update_results(session, versus)


func _announce_stage(runtime: SM64Runtime, versus: Versus) -> void:
	if versus.mode != Versus.Mode.LEVEL_RACE or versus.stage == _last_stage or versus.phase >= Versus.Phase.RESULTS \
			or versus.is_traveling() or not runtime.has_mario() \
			or runtime.get_mario().action & Versus.GROUP_MASK == Versus.GROUP_CUTSCENE:
		return
	_last_stage = versus.stage
	if versus.stage == Versus.STAGES - 1:
		_show_notice("Junte 100 moedas e pegue a estrela!")
	elif versus.stage < Versus.STAGES:
		_show_notice("Estrela %d: %s" % [versus.stage + 1, UiStyle.act_name(runtime, versus.course, versus.stage + 1)])


func _show_notice(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	if _notice_tween != null:
		_notice_tween.kill()
	_notice_tween = create_tween()
	_notice_tween.tween_interval(NOTICE_TIME)
	_notice_tween.tween_property(_notice, "modulate:a", 0.0, 0.6)


func _update_top(runtime: SM64Runtime, session: Session, versus: Versus) -> void:
	_title.text = ""
	_subtitle.text = ""
	var hunter := _get_name(session, versus.seeker)
	match versus.phase:
		Versus.Phase.LOADING:
			_title.text = Versus.MODE_NAMES[versus.mode]
			_subtitle.text = "Esperando todos chegarem…"
		Versus.Phase.HIDING:
			_title.text = _clock(versus.get_countdown())
			_subtitle.text = "Esconda-se! O caçador é %s" % hunter
			if versus.mode == Versus.Mode.PROP_HUNT:
				_subtitle.text = _get_disguise_hint(versus)
			_subtitle.text = _add_camera_hint(versus, _subtitle.text)
		Versus.Phase.COUNTDOWN, Versus.Phase.RUNNING:
			if versus.mode == Versus.Mode.LEVEL_RACE:
				var stage := mini(versus.stage, Versus.STAGES - 1)
				_title.text = "Estrela %d de %d" % [stage + 1, Versus.STAGES]
				_subtitle.text = UiStyle.act_name(runtime, versus.course, stage + 1) if stage < Versus.STAGES - 1 \
						else "Junte 100 moedas e pegue a estrela  (%d/100)" % mini(runtime.get_ui_state().coins, 100)
			elif versus.has_seeker():
				_title.text = _clock(versus.get_countdown())
				if versus.is_caught():
					_subtitle.text = "Você morreu!" if versus.has_died() else "Você foi pego!"
				elif versus.is_seeker():
					_subtitle.text = ("Ataque os disfarçados; errar custa energia  (%d de %d)" if versus.mode == Versus.Mode.PROP_HUNT \
							else "Encoste nos outros para pegá-los  (%d de %d)") % [versus.caught.size(), versus.ids.size() - 1]
				elif versus.mode == Versus.Mode.PROP_HUNT:
					_subtitle.text = _get_disguise_hint(versus)
				else:
					_subtitle.text = "Fuja do caçador: %s" % hunter
				_subtitle.text = _add_camera_hint(versus, _subtitle.text)


func _update_center(versus: Versus) -> void:
	_center_small.text = ""
	_center_big.text = ""
	if versus.is_blind():
		_center_small.text = "Você é o caçador!\n%s" % ("Os outros estão se escondendo…" if versus.phase == Versus.Phase.HIDING \
				else "Esperando todos chegarem…")
		if versus.phase == Versus.Phase.HIDING:
			_center_big.text = str(versus.get_countdown())
	elif versus.phase == Versus.Phase.COUNTDOWN:
		_center_big.text = str(clampi(versus.get_countdown(), 1, 3))
	elif versus.phase == Versus.Phase.RUNNING and not versus.has_seeker() and Time.get_ticks_msec() < _go_until:
		_center_big.text = "VAI!"
	_center.visible = _center_big.text != "" or _center_small.text != ""


func _update_watching(session: Session, versus: Versus) -> void:
	_watching.visible = versus.is_spectating() and versus.phase == Versus.Phase.RUNNING
	if not _watching.visible:
		return
	var key := "%s %d" % [_get_name(session, versus.watched), Controls.device]
	if _watching.get_meta(&"key", "") == key:
		return
	_watching.set_meta(&"key", key)
	UiStyle.clear(_watching)
	_watching.add_child(UiStyle.label("Assistindo: %s   " % _get_name(session, versus.watched), 32))
	_watching.add_child(UiStyle.hints([[SM64Runtime.BUTTON_A, "Trocar de jogador"]]))


func _update_results(session: Session, versus: Versus) -> void:
	_results.visible = versus.phase == Versus.Phase.RESULTS
	if not _results.visible:
		_key = ""
		return
	var key := str([versus.ids, versus.scores, versus.caught, Controls.device])
	if key == _key:
		return
	_key = key
	UiStyle.clear(_results_list)
	var title := ""
	var order := versus.ids.duplicate()
	if versus.has_seeker():
		title = "O caçador venceu!" if versus.winner == versus.seeker \
				else "O caçador morreu: os escondidos venceram!" if versus.seeker in versus.dead else "Os escondidos venceram!"
		order.erase(versus.seeker)
		order.push_front(versus.seeker)
	else:
		title = "%s venceu!" % _get_name(session, versus.winner)
		order.sort_custom(func(a: int, b: int) -> bool:
			return a == versus.winner or (b != versus.winner and versus.scores.get(a, 0) > versus.scores.get(b, 0)))
	_add_centered(_results_list, [UiStyle.label(title, 64, UiStyle.GOLD)])
	for id: int in order:
		if id not in session.players:
			continue
		var line := UiStyle.row(18)
		line.add_child(UiStyle.dot(PlayerColors.get_color(session.players[id].color), 26))
		var name_label := UiStyle.label(session.players[id].name, 34)
		name_label.custom_minimum_size.x = 340
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name_label)
		if versus.has_seeker():
			var fate := UiStyle.label("Caçador" if id == versus.seeker else "Morreu" if id in versus.dead else "Pego" if id in versus.caught else "Escapou", 30, UiStyle.DIM)
			fate.custom_minimum_size.x = 130
			line.add_child(fate)
		else:
			line.add_child(UiStyle.icon(UiStyle.STAR, 40))
			var score := UiStyle.label("× %d" % versus.scores.get(id, 0), 34)
			score.custom_minimum_size.x = 90
			line.add_child(score)
		_results_list.add_child(line)
	_results_list.add_child(UiStyle.spacer(8))
	if session.role == Session.Role.HOST:
		_results_list.add_child(UiStyle.hints([[SM64Runtime.BUTTON_A, "Voltar ao lobby"]]))
	else:
		_add_centered(_results_list, [UiStyle.label("Esperando o host voltar ao lobby…", 26, UiStyle.DIM)])


static func _get_disguise_hint(versus: Versus) -> String:
	var button := Controls.get_action_name(Bindings.Action.TRANSFORM)
	return "[%s] perto de um objeto: ficar igual a ele" % button if versus.disguise.is_empty() else "[%s] trocar ou tirar o disfarce" % button


## Quem se esconde pode olhar a fase com a camera solta.
static func _add_camera_hint(versus: Versus, text: String) -> String:
	if not versus.can_free_camera():
		return text
	var button := Controls.get_action_name(Bindings.Action.FREE_CAMERA)
	if not versus.is_camera_free:
		return "%s\n[%s] câmera livre" % [text, button]
	return "Câmera livre: seu personagem está parado\n[%s] voltar    [%s] / [%s] subir e descer" % [
			button, Controls.get_action_name(Bindings.Action.JUMP), Controls.get_action_name(Bindings.Action.CROUCH)]


static func _get_name(session: Session, id: int) -> String:
	return session.players.get(id, {}).get("name", "Ninguém")


static func _clock(seconds: int) -> String:
	return "%d:%02d" % [int(seconds / 60.0), seconds % 60]
