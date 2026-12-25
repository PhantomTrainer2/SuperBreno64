class_name MaterialFactory
extends RefCounted
## Converte os materiais descritos pelo core em ShaderMaterial, reaproveitando
## shaders, texturas e materiais iguais entre fases.

enum Layer { FORCE, OPAQUE, OPAQUE_DECAL, OPAQUE_INTER, ALPHA, TRANSPARENT, TRANSPARENT_DECAL, TRANSPARENT_INTER }

var _shaders: Dictionary[String, Shader] = {}
var _textures: Dictionary[int, ImageTexture] = {}
var _materials: Dictionary[int, ShaderMaterial] = {}


## Aplica a cada surface da malha o material correspondente.
func apply(mesh: ArrayMesh, indices: PackedInt32Array, materials: Array) -> void:
	for surface in indices.size():
		mesh.surface_set_material(surface, _get_material(materials[indices[surface]]))


func _get_material(info: Dictionary) -> ShaderMaterial:
	var id: int = info.id
	if _materials.has(id):
		return _materials[id]

	var flags: int = info.flags
	var material := ShaderMaterial.new()
	material.shader = _get_shader(info.layer, flags)
	material.set_shader_parameter(&"texture_alpha", flags & SM64Runtime.MATERIAL_TEXTURE_ALPHA != 0)
	material.set_shader_parameter(&"wrap_mode", Vector2i(info.wrap_s, info.wrap_t))
	if info.image != null:
		material.set_shader_parameter(&"albedo_texture", _get_texture(info.texture_id, info.image))
	_materials[id] = material
	return material


func _get_texture(id: int, image: Image) -> ImageTexture:
	if not _textures.has(id):
		image.generate_mipmaps()
		_textures[id] = ImageTexture.create_from_image(image)
	return _textures[id]


func _get_shader(layer: Layer, flags: int) -> Shader:
	var modes := PackedStringArray(["diffuse_burley"])
	var defines := PackedStringArray()
	modes.append("cull_back" if flags & SM64Runtime.MATERIAL_CULL_BACK else "cull_disabled")
	if layer == Layer.ALPHA:
		defines.append("ALPHA_TEST")
	elif layer >= Layer.TRANSPARENT:
		defines.append("TRANSPARENT")
	if layer == Layer.OPAQUE_DECAL or layer == Layer.TRANSPARENT_DECAL:
		defines.append("DECAL")
	if flags & SM64Runtime.MATERIAL_TEXTURE_GEN:
		defines.append("TEXTURE_GEN")

	var code := "shader_type spatial;\nrender_mode %s;\n" % ", ".join(modes)
	for define in defines:
		code += "#define %s\n" % define
	code += "#include \"res://shaders/level.gdshaderinc\"\n"
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	return _shaders[code]
