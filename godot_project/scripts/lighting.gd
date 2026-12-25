class_name Lighting
extends Node3D
## Sol, ceu e pos-processamento, conforme as regras de graficos do CLAUDE.md.

const DEFAULT_SKY := {
	top_color = Color(0.05, 0.3, 0.82), horizon_color = Color(0.52, 0.79, 1.0), ground_color = Color(0.2, 0.48, 0.75),
	cloud_color = Color.WHITE, clouds = 0.0, cloud_sea = 0.0, stars = 0.0,
	ridge_height = 0.0, ridge_sharpness = 1.0, ridge_color = Color(0.5, 0.5, 0.5), ridge_top_color = Color.WHITE,
	glow_color = Color.BLACK, water_rays = 0.0,
}
## Por ceu original (BACKGROUND_* em geo_commands.h): os parametros de sky.gdshader,
## mais o sol (cor, energia, inclinacao), a luz ambiente e a neblina.
const SKIES: Dictionary[int, Dictionary] = {
	# Dia de sol sobre o mar
	0: {clouds = 0.5, cloud_sea = 0.55, sun = Color(1.0, 0.92, 0.77), energy = 1.6},
	# Fogo
	1: {top_color = Color(0.13, 0.02, 0.02), horizon_color = Color(0.85, 0.28, 0.05), ground_color = Color(0.45, 0.08, 0.01),
		glow_color = Color(0.75, 0.2, 0.03), sun = Color(1.0, 0.72, 0.5), energy = 1.15,
		ambient = Color(0.95, 0.74, 0.66), fog = 0.0025, fog_color = Color(0.42, 0.1, 0.03), sky_light = 0.12},
	# Cidade submersa
	2: {top_color = Color(0.1, 0.5, 0.72), horizon_color = Color(0.05, 0.32, 0.5), ground_color = Color(0.01, 0.08, 0.18),
		water_rays = 0.6, sun = Color(0.65, 0.9, 1.0), energy = 0.95, pitch = -70.0, ambient = Color(0.6, 0.85, 1.0), fog = 0.008},
	# Abaixo das nuvens
	3: {top_color = Color(0.3, 0.55, 0.9), horizon_color = Color(0.85, 0.92, 1.0), ground_color = Color(0.55, 0.72, 0.9),
		clouds = 0.8, cloud_sea = 0.7, sun = Color(1.0, 0.97, 0.9), energy = 1.5},
	# Montanhas de neve
	4: {top_color = Color(0.25, 0.47, 0.82), horizon_color = Color(0.86, 0.93, 1.0), ground_color = Color(0.72, 0.82, 0.93),
		clouds = 0.35, cloud_sea = 0.85, ridge_height = 0.34, ridge_color = Color(0.3, 0.4, 0.56),
		ridge_top_color = Color(0.95, 0.97, 1.0), sun = Color(1.0, 0.96, 0.9), energy = 1.25, pitch = -38.0, fog = 0.002},
	# Deserto
	5: {top_color = Color(0.2, 0.48, 0.82), horizon_color = Color(1.0, 0.86, 0.6), ground_color = Color(0.85, 0.66, 0.38),
		clouds = 0.12, ridge_height = 0.12, ridge_sharpness = 0.15, ridge_color = Color(0.72, 0.47, 0.24),
		ridge_top_color = Color(0.98, 0.76, 0.45), sun = Color(1.0, 0.87, 0.64), energy = 1.8, pitch = -42.0,
		ambient = Color(0.95, 0.86, 0.76), fog = 0.002},
	# Mal-assombrado
	6: {top_color = Color(0.012, 0.015, 0.06), horizon_color = Color(0.17, 0.14, 0.32), ground_color = Color(0.03, 0.03, 0.08),
		clouds = 0.35, cloud_color = Color(0.17, 0.16, 0.3), stars = 1.0, ridge_height = 0.2,
		ridge_color = Color(0.03, 0.03, 0.08), ridge_top_color = Color(0.09, 0.08, 0.17),
		sun = Color(0.66, 0.74, 1.0), energy = 1.7, pitch = -35.0, ambient = Color(1.15, 1.2, 1.6), fog = 0.006, sky_light = 0.0},
	# Verde
	7: {top_color = Color(0.03, 0.2, 0.14), horizon_color = Color(0.4, 0.75, 0.42), ground_color = Color(0.04, 0.18, 0.1),
		clouds = 0.5, cloud_color = Color(0.55, 0.85, 0.6), cloud_sea = 0.4, sun = Color(0.85, 1.0, 0.8), energy = 1.1,
		ambient = Color(0.75, 0.95, 0.8), fog = 0.003},
	# Acima das nuvens
	8: {top_color = Color(0.07, 0.28, 0.78), horizon_color = Color(0.72, 0.88, 1.0), ground_color = Color(0.7, 0.84, 0.98),
		clouds = 0.25, cloud_sea = 1.0, sun = Color(1.0, 0.96, 0.88), energy = 1.65},
	# Roxo
	9: {top_color = Color(0.05, 0.02, 0.17), horizon_color = Color(0.58, 0.28, 0.68), ground_color = Color(0.12, 0.05, 0.24),
		clouds = 0.4, cloud_color = Color(0.62, 0.4, 0.8), cloud_sea = 0.5, stars = 0.8,
		sun = Color(0.95, 0.82, 1.0), energy = 1.05, ambient = Color(0.75, 0.68, 0.95), fog = 0.003},
}
const UNDERWATER_COLOR := Color(0.03, 0.3, 0.42)
const GAS_COLOR := Color(0.45, 0.42, 0.08)

var environment := Environment.new()
var sun := DirectionalLight3D.new()

var _sky_material := ShaderMaterial.new()
var _fog_color := Color.BLACK
var _fog_density := 0.0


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
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_sun_scatter = 0.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.glow_bloom = 0.02
	environment.glow_hdr_threshold = 1.1

	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.08
	sun.shadow_normal_bias = 3.0
	add_child(sun)
	apply_background({background_type = SM64Runtime.BACKGROUND_SKYBOX, background = 0})


func apply_background(info: Dictionary) -> void:
	if info.background_type == SM64Runtime.BACKGROUND_SKYBOX:
		_apply_outdoor(SKIES.get(info.background, SKIES[0]))
	else:
		var color := Color.BLACK
		if info.background_type == SM64Runtime.BACKGROUND_COLOR:
			color = _from_rgba5551(info.background)
		_apply_indoor(color)
	set_submerged(false)


## Dentro da agua (ou do gas) a neblina fecha e toma a cor dela.
func set_submerged(submerged: bool, gas := false) -> void:
	environment.fog_enabled = submerged or _fog_density > 0.0
	environment.fog_light_color = (GAS_COLOR if gas else UNDERWATER_COLOR) if submerged else _fog_color
	environment.fog_density = 0.035 if submerged else _fog_density
	environment.fog_sky_affect = 0.9 if submerged else 0.0


func _apply_outdoor(sky: Dictionary) -> void:
	for parameter: String in DEFAULT_SKY:
		_sky_material.set_shader_parameter(parameter, sky.get(parameter, DEFAULT_SKY[parameter]))
	_fog_color = sky.get("fog_color", sky.get("horizon_color", DEFAULT_SKY.horizon_color))
	_fog_density = sky.get("fog", 0.0012)
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# O ceu sozinho deixaria as sombras azuis demais
	environment.ambient_light_sky_contribution = sky.get("sky_light", 0.35)
	environment.ambient_light_color = sky.get("ambient", Color(0.78, 0.83, 0.93))
	environment.ambient_light_energy = 0.75
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	sun.light_color = sky.sun
	sun.light_energy = sky.energy
	sun.rotation_degrees = Vector3(sky.get("pitch", -48.0), 35, 0)
	sun.shadow_enabled = true


## Interiores: o teto taparia o sol, entao a luz e ambiente, com uma direcional
## fraca e sem sombra so para dar volume.
func _apply_indoor(color: Color) -> void:
	_fog_density = 0.0
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = color
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1.0, 0.97, 0.92)
	environment.ambient_light_energy = 0.95
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 0.7
	sun.shadow_enabled = false


static func _from_rgba5551(value: int) -> Color:
	return Color((value >> 11 & 31) / 31.0, (value >> 6 & 31) / 31.0, (value >> 1 & 31) / 31.0)
