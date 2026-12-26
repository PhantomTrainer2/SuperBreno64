class_name MaterialFactory
extends RefCounted
## Converte os materiais descritos pelo core em ShaderMaterial PBR, reaproveitando
## shaders, texturas e materiais iguais entre fases.
##
## A textura original da a cor e o relevo; SurfaceKinds diz de que material ela e.

enum Layer { FORCE, OPAQUE, OPAQUE_DECAL, OPAQUE_INTER, ALPHA, TRANSPARENT, TRANSPARENT_DECAL, TRANSPARENT_INTER }

const DETAIL_ALBEDO := "res://assets/smo/detail_albedo.png"
const DETAIL_NORMAL := "res://assets/smo/detail_normal.png"
const SKIN_ALBEDO := "res://assets/smo/skin_albedo.png"
const SKIN_NORMAL := "res://assets/smo/skin_normal.png"

## Lado maior das texturas ampliadas. As do SM64 tem 32 ou 64 pixels.
const TEXTURE_SIZE := 256
## Texels de borda usados na ampliacao, para as repeticoes emendarem.
const BORDER := 4


class Surface:
	var albedo: ImageTexture
	var relief: ImageTexture
	var mean := Color.WHITE


## As combinacoes de render_mode e #define que o jogo usa, uma por linha. Os testes acrescentam
## as que encontrarem; ShaderWarmUp monta todas antes de o jogo comecar.
const VARIANTS := "res://shaders/level_variants.txt"

static var _shaders: Dictionary[String, Shader] = {}
var _surfaces: Dictionary[String, Surface] = {}
var _materials: Dictionary[String, ShaderMaterial] = {}
var _paintings: Dictionary[int, Array] = {}
## Onde cada quadro estava quando a malha foi montada
var _painting_places: Dictionary[int, Vector3] = {}
var _detail_albedo: TextureLayered
var _detail_normal: TextureLayered
var _waves: Texture2D
var _skin_albedo: TextureLayered
var _skin_normal: TextureLayered


func _init() -> void:
	if ResourceLoader.exists(DETAIL_ALBEDO) and ResourceLoader.exists(DETAIL_NORMAL):
		_detail_albedo = load(DETAIL_ALBEDO)
		_detail_normal = load(DETAIL_NORMAL)
		_waves = load(LevelView.WAVES)
		_skin_albedo = load(SKIN_ALBEDO)
		_skin_normal = load(SKIN_NORMAL)
	else:
		push_warning("Texturas de detalhe ausentes; rode tools/convert_smo_assets.ps1")


## Aplica a cada surface da malha o material correspondente.
func apply(mesh: ArrayMesh, indices: PackedInt32Array, materials: Array, billboard := false, flame := false) -> void:
	for surface in indices.size():
		var box := AABB()
		if billboard:
			box = mesh.get_aabb()
		var info: Dictionary = materials[indices[surface]]
		var grass := SurfaceKinds.is_painted_grass(info.texture_id, mesh, surface)
		mesh.surface_set_material(surface, _get_material(info, box, flame, grass))
	if billboard:
		_share_ball_color(mesh)


## As esferas do SM64 sao duas metades, com texturas diferentes; a cor e uma so.
func _share_ball_color(mesh: ArrayMesh) -> void:
	var total := Color(0, 0, 0, 0)
	var balls: Array[ShaderMaterial] = []
	for surface in mesh.get_surface_count():
		var material: ShaderMaterial = mesh.surface_get_material(surface)
		if material.shader.code.contains("#define BALL"):
			balls.append(material)
			total += material.get_shader_parameter(&"mean_color")
	for material in balls:
		material.set_shader_parameter(&"mean_color", total / balls.size())


## As cores lisas de um objeto viram metal polido.
func make_golden(mesh: ArrayMesh) -> void:
	for surface in mesh.get_surface_count():
		var material: ShaderMaterial = mesh.surface_get_material(surface).duplicate()
		material.set_shader_parameter(&"base_metallic", 0.75)
		material.set_shader_parameter(&"base_roughness", 0.25)
		mesh.surface_set_material(surface, material)


## So os quadros da fase atual recebem a ondulacao.
func clear_paintings() -> void:
	_paintings.clear()
	_painting_places.clear()


func update_paintings(paintings: Array) -> void:
	for index: int in _paintings:
		if index >= paintings.size():
			continue
		var painting: Dictionary = paintings[index]
		var place: Vector3 = (painting.transform as Transform3D).origin
		var first: Vector3 = _painting_places.get_or_add(index, place)
		var space := Projection((painting.transform as Transform3D).affine_inverse())
		for material: ShaderMaterial in _paintings[index]:
			material.set_shader_parameter(&"painting_space", space)
			material.set_shader_parameter(&"painting_shift", place - first)
			material.set_shader_parameter(&"ripple",
					Vector4(painting.magnitude, painting.rate, painting.timer, painting.dispersion))
			material.set_shader_parameter(&"ripple_origin", painting.origin)
			material.set_shader_parameter(&"painting_size", Vector2.ONE * painting.size)


func _get_material(info: Dictionary, sprite_box: AABB, flame: bool, grass: bool) -> ShaderMaterial:
	var kind_name := &"flame" if flame else SurfaceKinds.find(info.texture_id, info.image)
	if info.painting > 0:
		# Cada metade do quadro cobre a textura inteira; repetir mancharia a emenda
		info.wrap_s = 2
		info.wrap_t = 2
	if kind_name == &"sand" and info.scroll != 0.0:
		kind_name = &"quicksand"
	var is_sprite := sprite_box.has_surface() or sprite_box.size.length() > 0.0
	if kind_name == &"vapor" and not is_sprite:
		kind_name = &"halo"
	if grass:
		kind_name = &"grass"
	var key := "%d %s %s %s" % [info.id, sprite_box if is_sprite else "", flame, grass]
	if _materials.has(key):
		var known := _materials[key]
		_track_painting(info, known)
		return known

	var flags: int = info.flags
	var skin := SurfaceSkins.find(info.texture_id) if _skin_albedo != null and not grass else {}
	var kind: Dictionary = SurfaceKinds.KINDS[skin.get("kind", kind_name)]
	var material := ShaderMaterial.new()
	var has_detail: bool = kind.has("detail") and _detail_albedo != null and skin.is_empty()
	var has_relief: bool = kind.get("relief", 0.0) > 0.0 and info.image != null and skin.is_empty() \
			and info.painting == 0 and flags & SM64Runtime.MATERIAL_TEXTURE_GEN == 0
	var mode: StringName = kind.get("mode", &"")
	material.shader = _get_shader(info, mode if is_sprite or mode != &"ball" else &"",
			has_detail, has_relief, is_sprite, kind.has("add"), not skin.is_empty())
	if not skin.is_empty():
		var repeat: Vector2 = skin.repeat
		var offset: Vector2 = skin.get("offset", Vector2.ZERO)
		material.set_shader_parameter(&"skin_albedo", _skin_albedo)
		material.set_shader_parameter(&"skin_normal", _skin_normal)
		material.set_shader_parameter(&"skin_layer", skin.skin)
		material.set_shader_parameter(&"skin_transform", Vector4(repeat.x, repeat.y, offset.x, offset.y))
		material.set_shader_parameter(&"skin_recolor", skin.get("recolor", 0.0))
		material.set_shader_parameter(&"skin_bump", skin.get("bump", 1.0))
		material.set_shader_parameter(&"skin_exact", skin.get("exact", false))
		material.set_shader_parameter(&"skin_turn", skin.get("turn", false))

	material.set_shader_parameter(&"burning", flame)
	material.set_shader_parameter(&"texture_alpha", flags & SM64Runtime.MATERIAL_TEXTURE_ALPHA != 0)
	material.set_shader_parameter(&"wrap_mode", Vector2i(info.wrap_s, info.wrap_t))
	material.set_shader_parameter(&"scroll", Vector2(info.scroll, 0.0))
	if info.image != null:
		var surface := _get_surface(info, has_relief)
		material.set_shader_parameter(&"albedo_texture", surface.albedo)
		material.set_shader_parameter(&"mean_color", surface.mean)
		if has_relief:
			material.set_shader_parameter(&"relief_texture", surface.relief)
	var source := kind if skin.is_empty() else skin # O tom da pele e o proprio
	material.set_shader_parameter(&"tint", _to_vector(source.get("tint", Color.WHITE)))
	material.set_shader_parameter(&"saturation", source.get("saturation", 1.0))
	material.set_shader_parameter(&"flatten_amount", source.get("flatten", 0.0))
	material.set_shader_parameter(&"contrast", source.get("contrast", 1.0))
	material.set_shader_parameter(&"base_roughness", kind.get("rough", 0.9))
	material.set_shader_parameter(&"base_metallic", kind.get("metal", 0.0))
	material.set_shader_parameter(&"base_specular", kind.get("specular", 0.4))
	material.set_shader_parameter(&"glow", kind.get("glow", 1.0 if mode == &"unlit" else 0.0))
	if flame:
		material.render_priority = 1 # Na frente do proprio clarao
	material.set_shader_parameter(&"leaf", kind.get("leaf", 0.0))
	material.set_shader_parameter(&"relief", kind.get("relief", 0.0))
	if mode == &"lava" and ResourceLoader.exists(LevelView.LAVA):
		material.set_shader_parameter(&"lava_texture", load(LevelView.LAVA))
	var liquid: bool = info.painting > 0 and flags & SM64Runtime.MATERIAL_TEXTURE_GEN != 0
	if liquid:
		material.set_shader_parameter(&"base_metallic", 0.9)
	if (mode == &"water" or flame or liquid) and _waves != null:
		material.set_shader_parameter(&"wave_normal", _waves)
	if has_detail:
		material.set_shader_parameter(&"detail_albedo", _detail_albedo)
		material.set_shader_parameter(&"detail_normal", _detail_normal)
		material.set_shader_parameter(&"detail_layer", kind.detail)
		material.set_shader_parameter(&"detail_tiles", kind.tiles)
		material.set_shader_parameter(&"detail_color", kind.color)
		material.set_shader_parameter(&"detail_bump", kind.bump)
	if is_sprite:
		var center := sprite_box.get_center()
		var half := sprite_box.size / 2.0
		material.set_shader_parameter(&"sprite_box",
				Vector4(center.x, center.y, maxf(half.x, 0.001), maxf(half.y, 0.001)))
	_materials[key] = material
	_track_painting(info, material)
	return material


func _track_painting(info: Dictionary, material: ShaderMaterial) -> void:
	if info.painting > 0:
		var list: Array = _paintings.get_or_add(info.painting - 1, [])
		if not list.has(material):
			list.append(material)


static func _to_vector(color: Color) -> Vector3:
	return Vector3(color.r, color.g, color.b)


## A ampliacao leva uns 10 ms por textura, entao roda em outras threads: ate la
## vale a original, que o fade de entrada da fase esconde.
func _get_surface(info: Dictionary, with_relief: bool) -> Surface:
	var key := "%d %d %d" % [info.texture_id, info.wrap_s, info.wrap_t]
	var surface: Surface = _surfaces.get(key)
	var is_new := surface == null
	if is_new:
		surface = Surface.new()
		surface.albedo = ImageTexture.create_from_image(info.image)
		surface.mean = _get_mean(info.image)
		_surfaces[key] = surface
	var needs_relief := with_relief and surface.relief == null
	if needs_relief:
		surface.relief = ImageTexture.create_from_image(_get_flat_normal())
	if is_new or needs_relief:
		var source: Image = info.image.duplicate()
		WorkerThreadPool.add_task(_refine.bind(surface, source, info.wrap_s, info.wrap_t, is_new, needs_relief))
	return surface


static func _get_flat_normal() -> Image:
	var image := Image.create_empty(4, 4, true, Image.FORMAT_RGBA8)
	image.fill(Color(0.5, 0.5, 1.0))
	image.generate_mipmaps()
	return image


## Em outra thread: amplia a textura com interpolacao cubica e tira dela o relevo.
static func _refine(surface: Surface, source: Image, wrap_s: int, wrap_t: int, with_albedo: bool, with_relief: bool) -> void:
	var albedo := _enlarge(source, wrap_s, wrap_t)
	var relief: Image = null
	if with_relief:
		relief = albedo.duplicate()
		relief.convert(Image.FORMAT_L8)
		relief.bump_map_to_normal_map(6.0)
		relief.generate_mipmaps(true)
	albedo.generate_mipmaps()
	_show_refined.call_deferred(WorkerThreadPool.get_caller_task_id(), surface, albedo if with_albedo else null, relief)


static func _show_refined(task: int, surface: Surface, albedo: Image, relief: Image) -> void:
	WorkerThreadPool.wait_for_task_completion(task) # Ja terminou; so libera
	if albedo != null:
		surface.albedo.set_image(albedo)
	if relief != null:
		surface.relief.set_image(relief)


static func _enlarge(source: Image, wrap_s: int, wrap_t: int) -> Image:
	var image: Image = source.duplicate()
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	image.fix_alpha_edges()
	if image.detect_alpha() != Image.ALPHA_NONE:
		_soften_alpha(image)
	var size := image.get_size()
	var scale := maxi(TEXTURE_SIZE / maxi(size.x, size.y), 1)
	if scale == 1:
		return image
	# Borda com os vizinhos que a repeticao traria
	var padded := Image.create_empty(size.x + BORDER * 2, size.y + BORDER * 2, false, Image.FORMAT_RGBA8)
	var flipped_x: Image = image.duplicate()
	if wrap_s & 1:
		flipped_x.flip_x()
	var flipped_y: Image = image.duplicate()
	if wrap_t & 1:
		flipped_y.flip_y()
	var whole := Rect2i(Vector2i.ZERO, size)
	for x: int in [-1, 1]:
		padded.blit_rect(flipped_x, whole, Vector2i(BORDER + x * size.x, BORDER))
	for y: int in [-1, 1]:
		padded.blit_rect(flipped_y, whole, Vector2i(BORDER, BORDER + y * size.y))
	padded.blit_rect(image, whole, Vector2i(BORDER, BORDER))
	# Presa na borda: a vizinhanca e a propria borda, e nao o lado oposto
	for i in BORDER:
		if wrap_s & 2:
			padded.blit_rect(image, Rect2i(0, 0, 1, size.y), Vector2i(i, BORDER))
			padded.blit_rect(image, Rect2i(size.x - 1, 0, 1, size.y), Vector2i(BORDER + size.x + i, BORDER))
		if wrap_t & 2:
			padded.blit_rect(image, Rect2i(0, 0, size.x, 1), Vector2i(BORDER, i))
			padded.blit_rect(image, Rect2i(0, size.y - 1, size.x, 1), Vector2i(BORDER, BORDER + size.y + i))
	padded.resize(padded.get_width() * scale, padded.get_height() * scale, Image.INTERPOLATE_CUBIC)
	return padded.get_region(Rect2i(Vector2i.ONE * BORDER * scale, size * scale))


## O recorte do N64 e tudo ou nada: sem isto, a borda ampliada vira uma escada.
static func _soften_alpha(image: Image) -> void:
	var width := image.get_width()
	var height := image.get_height()
	var data := image.get_data()
	var blurred := PackedInt32Array()
	blurred.resize(width * height)
	for y in height:
		for x in width:
			var left := data[(y * width + maxi(x - 1, 0)) * 4 + 3]
			var right := data[(y * width + mini(x + 1, width - 1)) * 4 + 3]
			blurred[y * width + x] = left + data[(y * width + x) * 4 + 3] * 2 + right
	for y in height:
		for x in width:
			var above := blurred[maxi(y - 1, 0) * width + x]
			var below := blurred[mini(y + 1, height - 1) * width + x]
			data[(y * width + x) * 4 + 3] = (above + blurred[y * width + x] * 2 + below) / 16
	image.set_data(width, height, false, Image.FORMAT_RGBA8, data)


## Media so dos pixels visiveis, em luz linear como a GPU faria.
static func _get_mean(source: Image) -> Color:
	var total := Vector3.ZERO
	var weight := 0.0
	for y in range(0, source.get_height(), 2):
		for x in range(0, source.get_width(), 2):
			var color := source.get_pixel(x, y).srgb_to_linear()
			total += Vector3(color.r, color.g, color.b) * color.a
			weight += color.a
	total /= maxf(weight, 0.001)
	return Color(total.x, total.y, total.z).linear_to_srgb()


func _get_shader(info: Dictionary, mode: StringName, detail: bool, relief: bool, billboard: bool, add: bool, skin: bool) -> Shader:
	var layer: Layer = info.layer
	var flags: int = info.flags
	var modes := PackedStringArray(["diffuse_burley"])
	var defines := PackedStringArray()
	modes.append("cull_back" if flags & SM64Runtime.MATERIAL_CULL_BACK else "cull_disabled")
	if add:
		modes.append("blend_add")
	if mode == &"unlit":
		defines.append("UNLIT")
		modes.append("shadows_disabled")
	elif mode == &"lava":
		defines.append("LAVA")
	elif mode == &"ball":
		defines.append("BALL")
	elif mode == &"water":
		defines.append("WATER")
		if layer >= Layer.ALPHA:
			defines.append("TRANSPARENT")
	elif layer == Layer.ALPHA:
		defines.append("ALPHA_TEST")
	elif layer >= Layer.TRANSPARENT:
		defines.append("TRANSPARENT")
	if layer == Layer.OPAQUE_DECAL or layer == Layer.TRANSPARENT_DECAL:
		defines.append("DECAL")
	if flags & SM64Runtime.MATERIAL_TEXTURE_GEN:
		defines.append("TEXTURE_GEN")
	if detail:
		defines.append("DETAIL")
	if relief:
		defines.append("RELIEF")
	if skin:
		defines.append("SKIN")
	if billboard:
		defines.append("BILLBOARD")
	if info.painting > 0:
		defines.append("PAINTING")
		if flags & SM64Runtime.MATERIAL_TEXTURE_GEN:
			defines.append("LIQUID")

	return get_variant("%s;%s" % [" ".join(modes), " ".join(defines)])


static func get_variant(variant: String) -> Shader:
	if not _shaders.has(variant):
		var code := "shader_type spatial;\nrender_mode %s;\n" % ", ".join(variant.get_slice(";", 0).split(" "))
		for define in variant.get_slice(";", 1).split(" ", false):
			code += "#define %s\n" % define
		var shader := Shader.new()
		shader.code = code + "#include \"res://shaders/level.gdshaderinc\"\n"
		_shaders[variant] = shader
	return _shaders[variant]


static func get_shader_count() -> int:
	return _shaders.size()


static func get_known_variants() -> PackedStringArray:
	return FileAccess.get_file_as_string(VARIANTS).split("\n", false)


## Para os testes: guarda as combinacoes que ainda nao estao na lista. Devolve quantas eram.
static func remember_variants() -> int:
	var known := get_known_variants()
	var added := 0
	for variant in _shaders:
		if not known.has(variant):
			known.append(variant)
			added += 1
	if added > 0:
		known.sort()
		FileAccess.open(VARIANTS, FileAccess.WRITE).store_string("\n".join(known) + "\n")
	return added
