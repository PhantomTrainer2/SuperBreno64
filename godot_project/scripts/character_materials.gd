class_name CharacterMaterials
## Ajustes de material que o glTF nao carrega, comuns aos personagens do Odyssey.

## Contorno de luz: [intensidade, quanto usa da cor do material]
const RIM := Vector2(0.35, 0.4)
## Partes com pelo ou pano, em que o contorno do Odyssey e mais visivel.
const RIM_BY_MESH: Dictionary[StringName, Vector2] = {
	&"Cap": Vector2(0.5, 0.7), &"Hair": Vector2(0.5, 0.5), &"HairNoCap": Vector2(0.5, 0.5),
	&"Mustache": Vector2(0.4, 0.5), &"Body": Vector2(0.45, 0.7),
	# A pele fica laranja, como brasa, se o contorno for forte
	&"Face": Vector2(0.12, 0.2), &"Eyelid": Vector2(0.12, 0.2), &"EyelidClosed": Vector2(0.12, 0.2),
	# O branco ja e claro: contorno nenhum
	&"Hands": Vector2.ZERO, &"HandsRight": Vector2.ZERO,
	&"Eyeball": Vector2.ZERO, &"Pupil": Vector2.ZERO,
}

## Partes do rosto, coladas umas nas outras: a reducao de detalhe com a distancia deforma
## cada uma do seu jeito, e a pupila afunda no olho.
const FULL_DETAIL: Array[String] = ["Eye", "Pupil", "Face", "Head"]
const FULL_DETAIL_BIAS := 100.0

static var _metal: ShaderMaterial
static var _vanish: Dictionary[Texture2D, ShaderMaterial] = {}


static func prepare(mesh: MeshInstance3D) -> void:
	if FULL_DETAIL.any(func(part: String) -> bool: return String(mesh.name).contains(part)):
		mesh.lod_bias = FULL_DETAIL_BIAS
	var rim: Vector2 = RIM_BY_MESH.get(mesh.name, RIM)
	for i in mesh.mesh.get_surface_count():
		var material := mesh.mesh.surface_get_material(i) as BaseMaterial3D
		material.rim_enabled = rim.x > 0.0
		material.rim = rim.x
		material.rim_tint = rim.y


## Copia da malha com o vermelho trocado por outra cor.
static func get_recolored(part: MeshInstance3D, color: Color) -> Mesh:
	var mesh: Mesh = part.mesh.duplicate()
	for i in mesh.get_surface_count():
		var original := mesh.surface_get_material(i) as BaseMaterial3D
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/costume_recolor.gdshader")
		material.set_shader_parameter("albedo_map", original.albedo_texture)
		material.set_shader_parameter("orm_map", original.roughness_texture)
		material.set_shader_parameter("normal_map", original.normal_texture)
		material.set_shader_parameter("color", color)
		material.set_shader_parameter("rim_strength", RIM_BY_MESH.get(part.name, RIM).x)
		material.set_shader_parameter("rim_color", RIM_BY_MESH.get(part.name, RIM).y)
		mesh.surface_set_material(i, material)
	return mesh


## Encostada em uma parede, a camera entraria no personagem: ele se desfaz antes.
static func fade_near(mesh: Mesh) -> void:
	var material := mesh.surface_get_material(0) as BaseMaterial3D
	if material != null and material.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_DISABLED:
		material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
		material.distance_fade_min_distance = 0.5
		material.distance_fade_max_distance = 1.1


## O mesmo desenho da malha, quase transparente.
static func get_vanish(mesh: Mesh) -> ShaderMaterial:
	var original := mesh.surface_get_material(0) as BaseMaterial3D
	var texture := original.albedo_texture if original != null else null
	if texture not in _vanish:
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/vanish_cap.gdshader")
		if texture != null:
			material.set_shader_parameter("albedo_map", texture)
		_vanish[texture] = material
	return _vanish[texture]


static func get_metal() -> ShaderMaterial:
	if _metal == null:
		_metal = ShaderMaterial.new()
		_metal.shader = preload("res://shaders/metal_cap.gdshader")
	return _metal
