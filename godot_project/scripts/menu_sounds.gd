class_name MenuSounds
extends Node
## Musica e efeitos dos menus do programa, com os sons do Odyssey (OdysseySounds). Os menus
## que sao do SM64, como a escolha de estrela, continuam com os sons do core.
##
## Quem quer um efeito chama MenuSounds.play(). Num mesmo quadro so toca um, o mais
## importante: o botao que volta pede os sons de confirmar e de voltar, e so se ouve o ultimo.

enum Effect { SELECT, DECIDE, BACK }

const MUSIC_VOLUME := 0.5 # O do Odyssey, 64 de 127
const FADE := 1.2 # Segundos
const VOICES := 4

## O RomFS desta maquina, no editor
const EDITOR_ROMFS := "res://../raw_assets/smo_romfs"
const EDITOR_FOLDER := "res://../build/menu_sounds"

static var _current: MenuSounds
static var _sounds: Dictionary[String, AudioStreamWAV] = {}

## Para os testes
var played: Array[Effect] = []

var _music := AudioStreamPlayer.new()
var _effects: Array[AudioStreamPlayer] = []
var _wants_music := false
var _level := 0.0
var _pending := -1
var _task := -1
var _read_sounds: Dictionary[String, AudioStreamWAV] = {}
var _navigated := -1
var _pointed := -1


static func play(effect: Effect) -> void:
	if is_instance_valid(_current):
		_current._pending = maxi(_current._pending, effect)


## Liga e desliga a musica, sem cortes.
static func set_music(wanted: bool) -> void:
	if is_instance_valid(_current):
		_current._wants_music = wanted


## Todo botao dos menus passa por aqui.
static func attach(button: BaseButton) -> void:
	button.pressed.connect(play.bind(Effect.DECIDE))
	button.mouse_entered.connect(func() -> void:
		# So quando o mouse andou, e nao quando um botao apareceu embaixo dele
		if not button.disabled and is_instance_valid(_current) and _current._pointed == Engine.get_process_frames():
			play(Effect.SELECT))


func _ready() -> void:
	_current = self
	process_mode = PROCESS_MODE_ALWAYS
	add_child(_music)
	for name in OdysseySounds.EFFECTS:
		var player := AudioStreamPlayer.new()
		player.max_polyphony = VOICES
		add_child(player)
		_effects.append(player)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	if _sounds.is_empty():
		_task = WorkerThreadPool.add_task(_read)
	else:
		_set_streams()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _current == self:
		_current = null


static func _get_romfs() -> String:
	if not GameFiles.is_external():
		return ProjectSettings.globalize_path(EDITOR_ROMFS)
	var file := ConfigFile.new()
	file.load(SetupWizard.PATHS)
	return str(file.get_value("paths", "romfs", ""))


func _read() -> void:
	var folder := GameFiles.folder.path_join("sounds") if GameFiles.is_external() else ProjectSettings.globalize_path(EDITOR_FOLDER)
	_read_sounds = OdysseySounds.load_or_read(_get_romfs(), folder)


func is_loaded() -> bool:
	return not _sounds.is_empty()


func is_music_playing() -> bool:
	return _music.playing


func _set_streams() -> void:
	_music.stream = _sounds[OdysseySounds.MUSIC]
	for i in _effects.size():
		_effects[i].stream = _sounds[OdysseySounds.EFFECTS[i]]


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_pointed = Engine.get_process_frames()
	else:
		for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev"]:
			if event.is_action_pressed(action, true):
				_navigated = Engine.get_process_frames()


## O foco tambem muda quando uma pagina abre; ai quem soa e o botao que a abriu.
func _on_focus_changed(_control: Control) -> void:
	if _navigated == Engine.get_process_frames():
		play(Effect.SELECT)


func _process(delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _read_sounds.is_empty():
			print("  menus sem som: o RomFS do Odyssey nao foi encontrado ou nao tem SoundData")
		else:
			_sounds = _read_sounds
			_set_streams()
	if _pending >= 0:
		if is_loaded():
			_effects[_pending].play()
		played.append(_pending)
		if played.size() > 100:
			played.pop_front()
		_pending = -1
	if not is_loaded():
		return
	_level = move_toward(_level, 1.0 if _wants_music else 0.0, delta / FADE)
	if _wants_music and not _music.playing:
		_level = 1.0
		_music.play()
	elif not _wants_music and _level == 0.0 and _music.playing:
		_music.stop()
	_music.volume_linear = MUSIC_VOLUME * _level
