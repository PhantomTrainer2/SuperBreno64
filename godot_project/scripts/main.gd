class_name Main
extends Node3D
## Liga o core a apresentacao: um tick do SM64 por passo de fisica (30 Hz) e
## interpolacao a cada quadro desenhado. Comeca no menu inicial, a nao ser com
## --autostart, --scenario=... ou --test depois de "--" na linha de comando.

const SAVE_DIR := "user://sm64_save"
## Quem entra na sala de outro joga com o progresso de la, sem mexer no proprio save.
const GUEST_SAVE_DIR := "user://sm64_save_coop_%d"

# Grupos de acao do Mario (include/sm64.h)
const GROUP_MASK := 0x1C0
const GROUP_MOVING := 0x040
const GROUP_CUTSCENE := 0x100

## A terceira opcao depois de uma estrela: salvar e fechar o programa
const SAVE_AND_CLOSE := 3
## SM64_PUPPET_SELF: a aparencia que acompanha o Mario deste jogo
const SELF_PUPPET := 0
const SAVE_FILE := "sm64_save_file.bin"
## O das hackroms e a memoria do cartucho, com os jogos no mesmo formato
const ROM_SAVE_FILE := "save.eep"

## Os shaders estao prontos: o menu ou a fase ja vai abrir
signal prepared

@onready var runtime: SM64Runtime = $Runtime
@onready var level: LevelView = $Level
@onready var objects: ObjectView = $Objects
@onready var mario: MarioView = $Mario
@onready var lighting: Lighting = $Lighting
@onready var camera: Camera3D = $Camera
@onready var audio: CoreAudio = $Audio
@onready var hud: HUD = $HUD
@onready var session: Session = $Session
@onready var remotes: RemotePlayers = $Remotes
@onready var versus: Versus = $Versus
@onready var menu: StartMenu = $Menu

var controls := Controls.new()
var rumble := Rumble.new()
var konami := KonamiCode.new()
var free_camera := FreeCamera.new()
var voice := HeroVoice.new()
## Substitui os controles em testes: func(runtime) -> { stick: Vector2, buttons: int }
var input_override := Callable()
var save_dir := SAVE_DIR
var is_prepared := false
## Os testes nao podem depender de qual janela esta na frente.
var follow_focus := true
var guest_save_dir := GUEST_SAVE_DIR

## Botoes que o programa aperta no proximo tick
var _press := 0
## Lugar marcado no menu Debug: [fase, area, posicao]
var _mark := []
var _known_players: Dictionary = {}
## Em um modo de disputa, que acaba junto com a sala
var _in_match := false
## Modo speedrun: ticks desde a largada, ate a estrela final
var _speedrun := false
var _run_ticks := 0
var _run_finished := false
var _had_puppets := false
## Mantem os trajes carregados, para ninguem engasgar quando um amigo entra
var _costumes: Array[Resource] = []


func _ready() -> void:
	objects.setup(runtime, level.materials)
	runtime.area_changed.connect(_on_area_changed)
	session.progress_changed.connect(_merge_progress)
	session.star_collected.connect(_on_star_collected)
	session.players_changed.connect(_announce_players)
	session.ended.connect(_on_session_ended)
	remotes.setup(session)
	versus.setup(session, remotes)
	versus.phase_changed.connect(_on_phase_changed)
	versus.notice.connect(func(text: String) -> void: hud.toast(text))
	versus.whistled.connect(_on_whistled)
	add_child(MenuSounds.new())
	add_child(voice)
	menu.setup(session, versus)
	menu.solo_chosen.connect(play_solo)
	menu.has_save = func() -> bool: return has_progress(Roms.get_save_dir(save_dir))
	menu.has_room_save = func() -> bool: return has_progress(_get_room_save_dir())
	menu.game_entered.connect(_play_together)
	menu.rebuild_chosen.connect(func() -> void:
		Boot.wants_setup = true
		get_tree().change_scene_to_file("res://boot.tscn"))
	controls.pad_changed.connect(_on_pad_changed)
	hud.pause.controls = controls
	hud.pause.resume_chosen.connect(_close_pause)
	hud.pause.camera_chosen.connect(func(option: int) -> void: runtime.set_pause_option(3, option))
	hud.pause.level_chosen.connect(go_to_level)
	hud.pause.player_chosen.connect(go_to_player)
	hud.pause.spot_chosen.connect(go_to_spot)
	hud.pause.cap_chosen.connect(give_cap)
	hud.pause.moon_jump_chosen.connect(set_moon_jump)
	hud.pause.end_chosen.connect(versus.return_to_lobby)
	hud.pause.quit_chosen.connect(quit_to_menu)

	var arguments := OS.get_cmdline_user_args()
	var starts_playing := arguments.has("--autostart") \
			or Array(arguments).any(func(argument: String) -> bool: return argument.begins_with("--scenario"))
	if arguments.has("--test"):
		var test: Node = load("res://scripts/test_runner.gd").new()
		add_child(test)
		starts_playing = test.starts_playing()
	Settings.load_file()
	Roms.load_file()
	await _warm_up_shaders()
	objects.start_loading()
	is_prepared = true
	prepared.emit()
	if starts_playing:
		play_solo()
	else:
		menu.open()


func _warm_up_shaders() -> void:
	hud.black_out()
	var warm_up := ShaderWarmUp.new()
	var started := Time.get_ticks_msec()
	warm_up.progressed.connect(func(done: int, total: int) -> void:
		if Time.get_ticks_msec() - started > 700:
			hud.show_message("Preparando os gráficos: %d%%\nSó demora na primeira vez." % (100 * done / total)))
	add_child(warm_up)
	await warm_up.run()
	hud.show_message("")
	camera.make_current()
	print("  shaders prontos em %d ms" % (Time.get_ticks_msec() - started))


func play_solo(start := StartMenu.Solo.CONTINUE) -> void:
	session.leave()
	_load_costumes(Heroes.get_files(Settings.hero, Settings.color))
	mario.hero = Settings.hero
	mario.costume = Settings.color
	match start:
		StartMenu.Solo.CONTINUE:
			start_core(_get_save_dir())
		StartMenu.Solo.NEW_GAME:
			# O save trocado fica ao lado, para quem se arrepender
			_copy_save(_get_save_dir(), _get_save_dir() + "_old")
			_erase_save(_get_save_dir())
			start_core(_get_save_dir())
		StartMenu.Solo.SPEEDRUN:
			_speedrun = true
			if Settings.locked.is_empty():
				Settings.locked = [Settings.modern_movement, Settings.modern_camera]
			start_core(_get_save_dir() + "_speedrun")


func _play_together() -> void:
	var color: int = session.get_me().color
	# Os amigos podem chegar depois, como qualquer um
	for other in Heroes.COUNT:
		for other_color in PlayerColors.COUNT:
			_load_costumes(Heroes.get_files(other, other_color))
	mario.hero = session.get_me().hero
	mario.costume = color
	_in_match = versus.is_playing()
	if _in_match:
		var match_directory := versus.get_save_dir(_get_save_dir())
		if versus.mode != Versus.Mode.RACE:
			_erase_save(match_directory)
		start_core(match_directory)
	elif session.role == Session.Role.HOST:
		if versus.save == Versus.Save.HOST:
			# Os amigos somam ao save do host; a copia de antes da partida fica ao lado
			_copy_save(_get_save_dir(), _get_save_dir() + "_backup")
			start_core(_get_save_dir())
		else:
			if versus.save == Versus.Save.NEW:
				_erase_save(_get_room_save_dir())
			start_core(_get_room_save_dir())
	else:
		# Apelidos e cores sao unicos na sala: cada janela deste PC tem a sua pasta
		var directory := Roms.get_save_dir(guest_save_dir % color)
		_erase_save(directory)
		start_core(directory)


func _load_costumes(paths: Array[String]) -> void:
	for path in paths:
		if ResourceLoader.exists(path):
			var costume := load(path)
			if costume not in _costumes:
				_costumes.append(costume)


## A placa de video monta cada material na primeira vez que o desenha, o que leva ate um
## segundo: os bones aparecem uma vez atras da tela preta, para nao travar a fase.
func _warm_up_caps() -> void:
	if not ResourceLoader.exists(PlayerColors.METAL_MODEL):
		return
	var parts: Array[Node3D] = []
	for vanish: bool in [false, true]:
		var part := (load(PlayerColors.METAL_MODEL) as PackedScene).instantiate() as Node3D
		for mesh: MeshInstance3D in part.find_children("*", "MeshInstance3D"):
			mesh.material_override = CharacterMaterials.get_vanish(mesh.mesh) if vanish else CharacterMaterials.get_metal()
			if vanish:
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		camera.add_child(part)
		part.position = Vector3(0.5 if vanish else -0.5, -0.5, -4.0)
		parts.append(part)
	for i in 4:
		await get_tree().process_frame
	for part in parts:
		part.queue_free()


## directory vazio: recomeca com o mesmo save.
func start_core(directory := "") -> void:
	if directory != "":
		set_meta(&"save_dir", directory)
	directory = get_meta(&"save_dir", _get_save_dir())
	menu.close()
	_load_costumes([PlayerColors.METAL_MODEL])
	for hero in Heroes.CLASSICS.size():
		_load_costumes([Heroes.get_classic(hero)])
	DirAccess.make_dir_recursive_absolute(directory)
	if _speedrun:
		_erase_save(directory)
	_run_ticks = 0
	_run_finished = false
	_had_puppets = false
	hud.pause.moon_jump = false
	hud.save_option = 0
	level.clear()
	objects.rebuild()
	hud.black_out()
	hud.show_message("")
	audio.stop_core()
	controls.clear()
	_mark = []
	runtime.set_core_path(Roms.get_core())
	runtime.set_rom_path(Roms.get_file())
	if runtime.init_core(true, directory, 16.0 / 9.0):
		versus.begin(runtime)
		if _speedrun:
			runtime.set_rules({level_num = 0, act = 0, star = SM64Runtime.STAR_ANY, flags = SM64Runtime.RULE_SKIP_SAVE})
		_merge_progress()
		_warm_up_caps()
		audio.start()
	else:
		hud.show_message("O core não iniciou:\n%s" % runtime.get_last_error())


func quit_to_menu(message := "") -> void:
	session.leave()
	_stop_game()
	menu.open(message)


func _stop_game() -> void:
	voice.stop()
	_in_match = false
	_speedrun = false
	free_camera.stop()
	Settings.locked = []
	hud.show_run_time(-1, false)
	versus.end()
	audio.stop_core()
	runtime.shutdown_core()
	level.clear()
	objects.rebuild()
	mario.hide()
	hud.black_out()
	_costumes.clear()
	mario.retro = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _exit_tree() -> void:
	runtime.shutdown_core()


func _notification(what: int) -> void:
	if follow_focus and (what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_OUT):
		controls.set_focused(what == NOTIFICATION_APPLICATION_FOCUS_IN)


func _input(event: InputEvent) -> void:
	if hud.pause.is_modal() and hud.pause.is_capturing() and hud.pause.handle_event(event):
		get_viewport().set_input_as_handled()
		return
	if controls.handle_event(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F3:
				hud.toggle_debug()
			KEY_F5:
				# Recomecar tambem leva a outro lugar; depois de uma falha, e a unica saida
				if not menu.visible and (can_debug() or _speedrun or not runtime.is_running()):
					start_core()
			KEY_F11:
				var fullscreen := get_window().mode == Window.MODE_FULLSCREEN
				get_window().mode = Window.MODE_WINDOWED if fullscreen else Window.MODE_FULLSCREEN
	if menu.visible or not runtime.is_running():
		return
	if hud.pause.is_modal():
		if hud.pause.handle_event(event):
			get_viewport().set_input_as_handled()
	elif not hud.in_menu:
		if konami.handle_event(event):
			mario.retro = not mario.retro
			hud.toast("★ %s de Mario 64!" % Heroes.NAMES[mario.hero] if mario.retro else "De volta ao traje de antes.", UiStyle.GOLD)


## O core fecha a propria pausa, com o Start.
func _close_pause(leaving: bool) -> void:
	runtime.set_pause_option(2 if leaving else 1, maxi(runtime.get_ui_state().camera_option, 1))
	_press |= SM64Runtime.BUTTON_START


## "Salvar e sair" e o fim do jogo levam ao menu do programa; o do SM64 nao existe aqui.
func _leave_game() -> void:
	if hud.save_option == SAVE_AND_CLOSE:
		session.leave()
		_stop_game()
		get_tree().quit()
	else:
		quit_to_menu()


## Com a camera moderna, o mouse e dela enquanto se joga pelo teclado.
func _update_mouse() -> void:
	var captured := (Settings.uses_modern_camera() or free_camera.active) and follow_focus and controls.is_focused() and not hud.in_menu \
			and Controls.device == Controls.Device.KEYBOARD and not input_override.is_valid() \
			and not versus.is_spectating() and versus.phase != Versus.Phase.RESULTS
	var mode := Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != mode:
		Input.mouse_mode = mode


func _physics_process(_delta: float) -> void:
	if not runtime.is_running():
		return
	var stick := Vector2.ZERO
	var look := Vector2.ZERO
	var buttons := 0
	var recenter := false
	var extra := 0
	var transforming := false
	var freeing := false
	var lift := 0.0
	controls.can_free_camera = versus.can_free_camera()
	if input_override.is_valid():
		var input: Dictionary = input_override.call(runtime)
		stick = input.stick
		buttons = input.buttons
		look = input.get("look", look)
		recenter = input.get("recenter", recenter)
		extra = input.get("extra", extra)
		transforming = input.get("transform", transforming)
		freeing = input.get("free", freeing)
		lift = input.get("lift", lift)
	else:
		stick = controls.get_stick()
		look = controls.take_look()
		recenter = controls.is_recentering()
		buttons = controls.take_buttons()
		extra = controls.extra
		transforming = controls.transforming
		freeing = controls.freeing
		lift = controls.lift
		if hud.pause.is_modal():
			stick = Vector2.ZERO
			look = Vector2.ZERO
			buttons = 0
			extra = 0
			transforming = false
			freeing = false
			lift = 0.0
	if _move_free_camera(freeing, stick, look, lift):
		# O personagem fica onde esta; so a pausa continua valendo
		stick = Vector2.ZERO
		look = Vector2.ZERO
		recenter = false
		buttons &= SM64Runtime.BUTTON_START
		extra = 0
		transforming = false
	runtime.set_camera(Settings.uses_modern_camera(), look, recenter)
	runtime.set_movement(Settings.uses_modern_movement())
	runtime.set_character(mario.hero)
	voice.before_tick(runtime, mario.hero)
	var filtered := versus.filter_input(runtime, stick, buttons, extra, transforming)
	if not runtime.is_running():
		return # O resultado foi fechado: todos voltaram ao lobby
	runtime.set_input(filtered[0], filtered[1] | _press, filtered[2])
	_press = 0
	versus.before_tick(runtime)
	_send_puppets()

	if not runtime.step_frame():
		if runtime.has_quit():
			_leave_game()
			return
		audio.stop_core()
		hud.show_message("A simulação parou:\n%s\n\n[F5] reiniciar" % runtime.get_last_error())
		return
	versus.after_tick(runtime)
	audio.tick(runtime)
	voice.after_tick(runtime, mario.hero)
	level.tick(runtime)
	var shape := runtime.get_capture()
	if shape:
		versus.disguise = {}
	else:
		shape = versus.disguise
	var state := PlayerState.read(runtime, shape)
	mario.visible = runtime.has_mario() and (state.visible or shape) and state.action != Versus.ACT_DISAPPEARED
	if mario.visible:
		mario.tick(state)
	rumble.tick(state)
	if _speedrun:
		_run_finished = _run_finished or state.action == Versus.ACT_GRAND_STAR
		_run_ticks += int(not _run_finished)
		hud.show_run_time(_run_ticks, _run_finished, "%s · Movimento %s · Câmera %s" % [
				Heroes.NAMES[mario.hero], "moderno" if Settings.uses_modern_movement() else "clássico", "moderna" if Settings.uses_modern_camera() else "clássica"])
	hud.pause.can_debug = can_debug()
	hud.pause.players = _get_others() if hud.pause.is_modal() else {}
	hud.pause.can_end = session.role == Session.Role.HOST and _in_match
	remotes.names_hidden = versus.is_playing() and versus.is_seeker()
	var was_modal := hud.pause.is_modal()
	hud.tick(runtime, session, versus)
	hud.show_hero(mario)
	controls.in_menu = hud.in_menu
	controls.first_person = runtime.is_first_person() and not free_camera.active
	if was_modal and not hud.pause.is_modal():
		controls.block_held()
	if session.is_active():
		session.send_state(state, runtime, mario.retro)
		if versus.mode == Versus.Mode.COOP:
			session.check_progress(runtime.get_progress())


## Devolve true enquanto a camera estiver solta.
func _move_free_camera(toggled: bool, stick: Vector2, look: Vector2, lift: float) -> bool:
	if not versus.can_free_camera():
		free_camera.stop()
	elif toggled and free_camera.active:
		free_camera.stop()
	elif toggled and runtime.has_camera():
		free_camera.start(runtime.get_camera_transform(1.0))
	if free_camera.active:
		free_camera.tick(stick, look, lift, get_physics_process_delta_time())
	versus.is_camera_free = free_camera.active
	runtime.set_view(free_camera.active, free_camera.get_pose(1.0).origin)
	return free_camera.active


## Os disfarces e as capturas de todos sao desenhados pelo core, entre os objetos da fase.
func _send_puppets() -> void:
	var puppets := remotes.get_puppets()
	if versus.disguise:
		puppets.append(versus.disguise.merged({id = SELF_PUPPET}))
	if puppets or _had_puppets:
		_had_puppets = not puppets.is_empty()
		runtime.set_puppets(puppets)


func _process(delta: float) -> void:
	if not runtime.is_running():
		return
	var fraction := Engine.get_physics_interpolation_fraction()
	if runtime.has_camera():
		camera.transform = runtime.get_camera_transform(fraction)
		camera.fov = runtime.get_camera_fov(fraction)
		var watched := versus.get_watched_view()
		var seen: Array = watched.get_camera() if watched != null and watched.visible else []
		if seen:
			camera.transform = seen[0]
			camera.fov = seen[1]
		elif free_camera.active:
			camera.transform = free_camera.get_pose(fraction)
			camera.fov = FreeCamera.FOV
		var water := level.find_water(camera.position)
		lighting.set_submerged(not water.is_empty(), water.get("kind", 0) == LevelView.Water.GAS)
	if mario.visible:
		mario.transform = runtime.get_mario_transform(fraction)
		mario.animate(delta, runtime.get_thrown_cap(fraction))
	remotes.animate(delta, runtime.get_level_info(), runtime.has_mario())
	objects.update(fraction, delta)
	hud.update_debug(runtime, audio)
	_update_mouse()


func _on_area_changed(level_num: int, area_index: int) -> void:
	objects.rebuild()
	# O jardim por onde o core passa a caminho da fase da partida nao aparece
	if area_index < 0 or (versus.is_traveling() and level_num != versus.get_level()):
		level.clear()
		hud.black_out()
		return
	level.rebuild(runtime)
	lighting.apply_background(runtime.get_level_info())
	hud.fade_in()


# Teleportes do menu Debug. Cada um confere can_debug() de novo: esconder o botao nao basta.

## So quem joga sozinho ou e o host do co-op. Nos modos de disputa, ninguem.
func can_debug() -> bool:
	if _in_match or _speedrun or not runtime.is_running():
		return false
	return session.role == Session.Role.NONE or (session.role == Session.Role.HOST and versus.mode == Versus.Mode.COOP)


func go_to_level(level_num: int) -> void:
	if can_debug() and level_num in Places.ENTRIES and runtime.warp(level_num, 1, Places.ENTRIES[level_num][1]):
		_close_pause(false)


func go_to_player(id: int) -> void:
	if not can_debug():
		return
	var spot: Dictionary = session.spots.get(id, {})
	var location := Places.get_location(spot.level_num, spot.area_index, spot.act) if spot else {}
	if location.is_empty() or session.states.get(id, {}).get("level_num", 0) != spot.level_num or not runtime.join(location, spot.position):
		hud.toast("Esse jogador não está em um lugar firme agora. Tente de novo.")
		return
	_close_pause(false)


func go_to_spot(spot: DebugPage.Spot) -> void:
	if not can_debug() or not runtime.has_mario():
		return
	var info := runtime.get_level_info()
	var here: Vector3 = runtime.get_mario().position
	match spot:
		DebugPage.Spot.START:
			go_to_level(info.level_num)
			return
		DebugPage.Spot.MARK:
			_mark = [info.level_num, info.area_index, here]
			hud.toast("Lugar marcado.")
		DebugPage.Spot.RETURN:
			if _mark.is_empty() or _mark[0] != info.level_num or _mark[1] != info.area_index:
				hud.toast("Nenhum lugar marcado nesta fase.")
				return
			runtime.place_mario(_mark[2] + Vector3(0, 0.1, 0))
		DebugPage.Spot.STAR:
			var stars := runtime.get_objects().filter(func(object: Dictionary) -> bool: return object.behavior == &"bhvStar")
			if stars.is_empty():
				hud.toast("Nenhuma estrela à vista agora.")
				return
			stars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return here.distance_squared_to(a.position) < here.distance_squared_to(b.position))
			runtime.place_mario(stars[0].position + Vector3(0, 0.5, 0))
	_close_pause(false)


func give_cap(cap: int) -> void:
	if can_debug() and runtime.give_cap(cap):
		_close_pause(false)


func set_moon_jump(enabled: bool) -> void:
	hud.pause.moon_jump = enabled and can_debug()
	runtime.set_moon_jump(hud.pause.moon_jump)


## Os amigos que estao em jogo: id -> apelido.
func _get_others() -> Dictionary:
	var others := {}
	for id: int in session.players:
		if id != session.get_my_id() and session.players[id].playing:
			others[id] = session.players[id].name
	return others


# Partida em grupo

func _merge_progress() -> void:
	if runtime.is_running() and session.is_active() and versus.mode == Versus.Mode.COOP and not session.progress.is_empty():
		runtime.merge_progress(session.progress)


func _on_star_collected(by: int, course: int) -> void:
	if by == session.get_my_id() or by not in session.players or not runtime.is_running():
		return
	var place := UiStyle.course_title(runtime, course) if course > 0 else "Castelo"
	hud.toast("★ %s pegou uma estrela: %s" % [session.players[by].name, place], UiStyle.GOLD)


func _announce_players() -> void:
	var now := {}
	for id: int in session.players:
		if session.players[id].playing:
			now[id] = session.players[id].name
	if runtime.is_running() and session.is_active():
		for id: int in now:
			if id not in _known_players and id != session.get_my_id():
				hud.toast("%s entrou no jogo" % now[id])
		for id: int in _known_players:
			if id not in now:
				hud.toast("%s saiu" % _known_players[id])
	_known_players = now


## O host levou todos de volta ao lobby, ou encerrou a partida.
func _on_phase_changed() -> void:
	if versus.phase == Versus.Phase.LOBBY and _in_match:
		_stop_game()
		menu.open_lobby()


func _on_whistled(id: int) -> void:
	if not runtime.is_running():
		return
	if id == session.get_my_id():
		Whistle.play_at(self, camera.global_position, mario.costume, true)
	elif id in remotes.views and remotes.views[id].is_here(runtime.get_level_info()):
		Whistle.play_at(self, remotes.views[id].global_position + Vector3.UP, session.players[id].color)


func _on_session_ended(reason: String) -> void:
	if _in_match:
		quit_to_menu(reason)
	elif not menu.visible:
		hud.toast("%s Você continua jogando sozinho." % reason, UiStyle.GOLD)


func _on_pad_changed(pad_name: String, connected: bool) -> void:
	hud.toast("Controle conectado: %s" % pad_name if connected else "Controle desconectado")


## O co-op que comecou do zero tem a sua pasta e nao mexe no save do host.
func _get_room_save_dir() -> String:
	return _get_save_dir() + "_room"


func _get_save_dir() -> String:
	return Roms.get_save_dir(save_dir)


## O core cria o arquivo mesmo sem nada salvo: vale o primeiro jogo dele ter alguma flag
## (SaveFile.flags em src/game/save_file.h).
static func has_progress(directory: String) -> bool:
	var file := FileAccess.open(directory.path_join(ROM_SAVE_FILE if Roms.is_hack() else SAVE_FILE), FileAccess.READ)
	if file == null or file.get_length() < 12:
		return false
	file.seek(8)
	return file.get_32() != 0


static func _copy_save(from: String, to: String) -> void:
	if not DirAccess.dir_exists_absolute(from):
		return
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(file), to.path_join(file))


static func _erase_save(directory: String) -> void:
	if not DirAccess.dir_exists_absolute(directory):
		return
	for file in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
