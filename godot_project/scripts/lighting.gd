class_name Lighting
extends Node3D
## Sol, ceu e pos-processamento, conforme as regras de graficos do CLAUDE.md.

## Cores por ceu original (BACKGROUND_* em geo_commands.h): topo, horizonte, chao,
## cor e energia do sol.
const SKIES: Dictionary[int, Array] = {
	0: [Color(0.05, 0.3, 0.82), Color(0.52, 0.79, 1.0), Color(0.35, 0.5, 0.6), Color(1.0, 0.92, 0.77), 1.6],
	1: [Color(0.25, 0.04, 0.02), Color(0.9, 0.35, 0.08), Color(0.35, 0.08, 0.02), Color(1.0, 0.6, 0.35), 1.1],
	2: [Color(0.02, 0.12, 0.3), Color(0.08, 0.38, 0.55), Color(0.02, 0.1, 0.2), Color(0.6, 0.85, 1.0), 0.9],
	3: [Color(0.3, 0.55, 0.9), Color(0.85, 0.92, 1.0), Color(0.7, 0.8, 0.9), Color(1.0, 0.97, 0.9), 1.5],
	4: [Color(0.35, 0.55, 0.85), Color(0.88, 0.94, 1.0), Color(0.75, 0.82, 0.9), Color(0.95, 0.97, 1.0), 1.3],
	5: [Color(0.35, 0.6, 0.85), Color(0.98, 0.85, 0.6), Color(0.75, 0.6, 0.4), Color(1.0, 0.88, 0.65), 1.7],
	6: [Color(0.03, 0.03, 0.1), Color(0.2, 0.15, 0.32), Color(0.04, 0.04, 0.08), Color(0.6, 0.65, 1.0), 0.6],
	7: [Color(0.05, 0.25, 0.15), Color(0.35, 0.7, 0.4), Color(0.05, 0.2, 0.1), Color(0.8, 1.0, 0.8), 1.0],
	8: [Color(0.12, 0.35, 0.8), Color(0.75, 0.88, 1.0), Color(0.8, 0.88, 0.95), Color(1.0, 0.97, 0.9), 1.6],
	9: [Color(0.12, 0.05, 0.3), Color(0.55, 0.3, 0.7), Color(0.15, 0.08, 0.25), Color(0.9, 0.8, 1.0), 1.0],
}

## Quantidade de nuvens nos ceus de dia; os demais ficam limpos.
const CLOUDS: Dictionary[int, float] = {0: 0.5, 3: 0.45, 4: 0.6, 5: 0.2, 8: 0.75}

var environment := Environment.new()
var sun := DirectionalLight3D.new()

var _sky_material := ShaderMaterial.new()


func _ready() -> void:
	_sky_material.shader = load("res://shaders/sky.gdshader")
	environment.sky = Sky.new()
	environment.sky.sky_material = _sky_material
	# So o reflexo e a luz ambiente usam o ceu; ele e estatico, entao basta gerar uma vez
	environment.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment.sky.radiance_size = Sky.RADIANCE_SIZE_128

	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.0
	# O AgX dessatura os tons claros; compensa de leve
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.15
	environment.adjustment_contrast = 1.05
	environment.ssao_enabled = true
	environment.ssao_radius = 0.8
	environment.ssao_intensity = 1.6
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.glow_bloom = 0.02
	environment.glow_hdr_threshold = 1.1

	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.5
	add_child(sun)
	apply_background({background_type = SM64Runtime.BACKGROUND_SKYBOX, background = 0})


func apply_background(info: Dictionary) -> void:
	if info.background_type == SM64Runtime.BACKGROUND_SKYBOX:
		_apply_outdoor(SKIES.get(info.background, SKIES[0]), CLOUDS.get(info.background, 0.0))
	else:
		var color := Color.BLACK
		if info.background_type == SM64Runtime.BACKGROUND_COLOR:
			color = _from_rgba5551(info.background)
		_apply_indoor(color)


func _apply_outdoor(sky: Array, clouds: float) -> void:
	_sky_material.set_shader_parameter("top_color", sky[0])
	_sky_material.set_shader_parameter("horizon_color", sky[1])
	_sky_material.set_shader_parameter("ground_color", sky[2])
	_sky_material.set_shader_parameter("clouds", clouds)
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# O ceu sozinho deixaria as sombras azuis demais
	environment.ambient_light_sky_contribution = 0.35
	environment.ambient_light_color = Color(0.78, 0.83, 0.93)
	environment.ambient_light_energy = 0.75
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	sun.light_color = sky[3]
	sun.light_energy = sky[4]
	sun.shadow_enabled = true


## Interiores: o teto taparia o sol, entao a luz e ambiente, com uma direcional
## fraca e sem sombra so para dar volume.
func _apply_indoor(color: Color) -> void:
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = color
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1.0, 0.97, 0.92)
	environment.ambient_light_energy = 0.75
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 0.6
	sun.shadow_enabled = false


static func _from_rgba5551(value: int) -> Color:
	return Color((value >> 11 & 31) / 31.0, (value >> 6 & 31) / 31.0, (value >> 1 & 31) / 31.0)
