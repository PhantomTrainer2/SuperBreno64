class_name MarioPreview
extends SubViewportContainer
## Um personagem fora do jogo, para os menus, com luz e camera proprias.

var mario := MarioView.new()

var _viewport := SubViewport.new()


## focus: altura para onde a camera olha; distance: em metros.
func _init(color: int, focus: float, distance: float, turn_degrees := 0.0, hero := Heroes.MARIO) -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	add_child(_viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.8, 1.0)
	environment.ambient_light_energy = 0.75
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_white = 2.0
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)
	for light: Array in [[Vector3(-35, 35, 0), 2.2, Color(1.0, 0.95, 0.86)], [Vector3(-20, -150, 0), 1.3, Color(0.8, 0.88, 1.0)]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = light[0]
		sun.light_energy = light[1]
		sun.light_color = light[2]
		_viewport.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 28.0
	camera.position = Vector3(0, focus + distance * 0.08, distance)
	_viewport.add_child(camera)
	camera.look_at_from_position(camera.position, Vector3(0, focus, 0))

	mario.hero = hero
	mario.costume = color
	mario.rotation_degrees.y = turn_degrees
	_viewport.add_child(mario)


func _ready() -> void:
	mario.show_clip(&"Wait")


func set_hero(hero: int) -> void:
	if hero != mario.hero:
		mario.hero = hero
		mario.show_clip(&"Wait")


func _process(delta: float) -> void:
	if is_visible_in_tree():
		mario.animate(delta)
