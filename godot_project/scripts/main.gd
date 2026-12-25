class_name Main
extends Node3D
## Liga o core a apresentacao: um tick do SM64 por passo de fisica (30 Hz) e
## interpolacao a cada quadro desenhado.

const SAVE_DIR := "user://sm64_save"

@onready var runtime: SM64Runtime = $Runtime
@onready var level: LevelView = $Level
@onready var objects: ObjectView = $Objects
@onready var mario: MarioView = $Mario
@onready var lighting: Lighting = $Lighting
@onready var camera: Camera3D = $Camera
@onready var audio: CoreAudio = $Audio
@onready var hud: HUD = $HUD

var controls := Controls.new()
## Substitui os controles em testes: func(runtime) -> { stick: Vector2, buttons: int }
var input_override := Callable()
var save_dir := SAVE_DIR


func _ready() -> void:
	objects.setup(runtime, level.materials)
	runtime.area_changed.connect(_on_area_changed)
	if OS.get_cmdline_user_args().has("--test"):
		add_child(load("res://scripts/test_runner.gd").new())
	start_core()


func start_core() -> void:
	DirAccess.make_dir_recursive_absolute(save_dir)
	level.clear()
	objects.rebuild()
	hud.black_out()
	hud.show_message("")
	audio.stop_core()
	if runtime.init_core(true, save_dir, 16.0 / 9.0):
		audio.start()
	else:
		hud.show_message("O core não iniciou:\n%s" % runtime.get_last_error())


func _exit_tree() -> void:
	runtime.shutdown_core()


func _input(event: InputEvent) -> void:
	controls.handle_event(event)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F3:
				hud.toggle_debug()
			KEY_F5:
				start_core()
			KEY_F11:
				var fullscreen := get_window().mode == Window.MODE_FULLSCREEN
				get_window().mode = Window.MODE_WINDOWED if fullscreen else Window.MODE_FULLSCREEN


func _physics_process(_delta: float) -> void:
	if not runtime.is_running():
		return
	if input_override.is_valid():
		var input: Dictionary = input_override.call(runtime)
		runtime.set_input(input.stick, input.buttons)
	else:
		runtime.set_input(controls.get_stick(), controls.take_buttons())

	if not runtime.step_frame():
		audio.stop_core()
		hud.show_message("A simulação parou:\n%s\n\n[F5] reiniciar" % runtime.get_last_error())
		return
	audio.tick(runtime)
	level.tick(runtime)
	mario.visible = runtime.has_mario()
	if mario.visible:
		mario.tick(runtime.get_mario())
	hud.tick(runtime)


func _process(delta: float) -> void:
	if not runtime.is_running():
		return
	var fraction := Engine.get_physics_interpolation_fraction()
	if runtime.has_camera():
		camera.transform = runtime.get_camera_transform(fraction)
		camera.fov = runtime.get_camera_fov(fraction)
		var water := level.find_water(camera.position)
		lighting.set_submerged(not water.is_empty(), water.get("kind", 0) == LevelView.Water.GAS)
	if mario.visible:
		mario.transform = runtime.get_mario_transform(fraction)
		mario.animate(delta)
	objects.update(fraction, delta)
	hud.update_debug(runtime, audio)


func _on_area_changed(_level_num: int, area_index: int) -> void:
	objects.rebuild()
	if area_index < 0:
		level.clear()
		hud.black_out()
		return
	level.rebuild(runtime)
	lighting.apply_background(runtime.get_level_info())
	hud.fade_in()
