class_name AssetCooker
## Ultima etapa da construcao: prepara para a placa de video os .glb e .png que o Blender
## gerou. Faz o que a importacao do editor faria (compressao das texturas, mipmaps, niveis
## de detalhe e malhas de sombra), que o jogo exportado nao tem. Roda sem janela:
##
##     SuperBreno64.exe --headless -- --cook=<pasta dos .glb> --out=<game_data/smo>

const LAYER_SIZE := 512
## Texturas em camadas, e se podem ser comprimidas: o relevo tem tres canais sem relacao
## entre si, que o BC7 borra.
const LAYERED: Dictionary[String, bool] = {detail_albedo = false, detail_normal = false, skin_albedo = true, skin_normal = false}
const COLORS: Array[BaseMaterial3D.TextureParam] = [
	BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_EMISSION,
]
const TANGENTS_AND_NAMED_SKINS := 8 | 16 # GLTFDocument, as mesmas opcoes do editor


## Devolve a mensagem de erro, ou "".
static func run(source: String, output: String) -> String:
	DirAccess.make_dir_recursive_absolute(output)
	var files := Array(DirAccess.get_files_at(source)).filter(func(file: String) -> bool:
		return file.get_extension() in ["glb", "png"])
	if files.is_empty():
		return "nada para preparar em %s" % source
	for i in files.size():
		var file: String = files[i]
		var resource: Resource = _cook_model(source.path_join(file)) if file.ends_with(".glb") else _cook_texture(source.path_join(file))
		if resource == null:
			return "%s nao pode ser lido" % file
		var path := output.path_join(file.get_basename() + (".scn" if resource is PackedScene else ".res"))
		var error := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			return "%s nao pode ser gravado: %s" % [path, error_string(error)]
		print("preparado %d/%d: %s" % [i + 1, files.size(), file.get_basename()])
	return ""


static func compress(image: Image, normal_map := false) -> Image:
	image.convert(Image.FORMAT_RGBA8)
	if image.get_width() % 4 != 0 or image.get_height() % 4 != 0:
		image.resize(ceili(image.get_width() / 4.0) * 4, ceili(image.get_height() / 4.0) * 4)
	image.generate_mipmaps(normal_map)
	return BlockCompressor.compress(image, normal_map)


static func _cook_texture(path: String) -> Resource:
	var image := Image.load_from_file(path)
	if image == null:
		return null
	var name := path.get_file().get_basename()
	if not LAYERED.has(name):
		return ImageTexture.create_from_image(compress(image))
	var layers := LayeredImages.new()
	for top in range(0, image.get_height(), LAYER_SIZE):
		var layer := image.get_region(Rect2i(0, top, LAYER_SIZE, LAYER_SIZE))
		if LAYERED[name]:
			layer = compress(layer)
		else:
			layer.convert(Image.FORMAT_RGBA8)
			layer.generate_mipmaps()
		layers.images.append(layer)
	return layers


static func _cook_model(path: String) -> PackedScene:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state, TANGENTS_AND_NAMED_SKINS) != OK:
		return null
	var root := document.generate_scene(state, 30, false, false)
	if root == null:
		return null
	root.name = path.get_file().get_basename()
	var textures: Dictionary[Texture2D, Texture2D] = {}
	var materials: Dictionary[Material, bool] = {}
	for instance: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		instance.mesh = _add_details(instance.mesh)
		for surface in instance.mesh.get_surface_count():
			materials[instance.mesh.surface_get_material(surface)] = true
	for material in materials:
		if material is BaseMaterial3D:
			_compress_textures(material, textures)
	for player: AnimationPlayer in root.find_children("*", "AnimationPlayer", true, false):
		_even_tracks(player)
		_name_loops(player)
	for node in root.find_children("*", "", true, false):
		node.owner = root
	var scene := PackedScene.new()
	var error := scene.pack(root)
	root.free()
	return scene if error == OK else null


static func _compress_textures(material: BaseMaterial3D, done: Dictionary[Texture2D, Texture2D]) -> void:
	for slot: BaseMaterial3D.TextureParam in COLORS + [BaseMaterial3D.TEXTURE_NORMAL]:
		var texture := material.get_texture(slot)
		if texture == null:
			continue
		if not done.has(texture):
			var small := ImageTexture.create_from_image(compress(texture.get_image(), slot == BaseMaterial3D.TEXTURE_NORMAL))
			done[texture] = small
			done[small] = small
		material.set_texture(slot, done[texture])


## Todas as animacoes ficam com as mesmas trilhas, senao um osso que so uma delas move
## ficaria onde ela o deixou. As que nenhuma move saem.
static func _even_tracks(player: AnimationPlayer) -> void:
	var base := player.get_node(player.root_node)
	var rests: Dictionary[String, Variant] = {}
	var moving: Dictionary[String, bool] = {}
	var clips := player.get_animation_list()
	for clip in clips:
		var animation := player.get_animation(clip)
		for track in animation.get_track_count():
			var path := animation.track_get_path(track)
			var type := animation.track_get_type(track)
			var key := "%d %s" % [type, path]
			if not rests.has(key):
				rests[key] = _get_rest(base, path, type)
			for i in animation.track_get_key_count(track):
				if rests[key] == null or not rests[key].is_equal_approx(animation.track_get_key_value(track, i)):
					moving[key] = true
					break
	for clip in clips:
		var animation := player.get_animation(clip)
		var present := {}
		for track in range(animation.get_track_count() - 1, -1, -1):
			var key := "%d %s" % [animation.track_get_type(track), animation.track_get_path(track)]
			present[key] = true
			if not moving.has(key):
				animation.remove_track(track)
		for key: String in moving:
			if not present.has(key) and rests[key] != null:
				var track := animation.add_track(key.get_slice(" ", 0).to_int() as Animation.TrackType)
				animation.track_set_path(track, NodePath(key.substr(key.find(" ") + 1)))
				animation.track_insert_key(track, 0.0, rests[key])


static func _get_rest(base: Node, path: NodePath, type: Animation.TrackType) -> Variant:
	var node := base.get_node_or_null(NodePath(path.get_concatenated_names())) as Node3D
	if node == null:
		return null
	var rest := node.transform
	if node is Skeleton3D and path.get_subname_count() > 0:
		var bone: int = node.find_bone(path.get_subname(0))
		if bone < 0:
			return null
		rest = node.get_bone_rest(bone)
	match type:
		Animation.TYPE_POSITION_3D: return rest.origin
		Animation.TYPE_ROTATION_3D: return rest.basis.get_rotation_quaternion()
		Animation.TYPE_SCALE_3D: return rest.basis.get_scale()
	return null


## "Run-loop" vira "Run", em ciclo.
static func _name_loops(player: AnimationPlayer) -> void:
	for library_name in player.get_animation_library_list():
		var library := player.get_animation_library(library_name)
		for clip in library.get_animation_list():
			var animation := library.get_animation(clip)
			animation.optimize()
			if clip.ends_with("-loop"):
				animation.loop_mode = Animation.LOOP_LINEAR
				library.rename_animation(clip, clip.trim_suffix("-loop"))


# Malhas

## Acrescenta os niveis de detalhe e, nas malhas paradas, a das sombras, que so tem as
## posicoes.
static func _add_details(mesh: ArrayMesh) -> ArrayMesh:
	var detailed := ImporterMesh.from_mesh(mesh)
	detailed.generate_lods(25.0, 60.0, [])
	var shadow := ImporterMesh.new()
	for surface in detailed.get_surface_count():
		var arrays := detailed.get_surface_arrays(surface)
		if arrays[Mesh.ARRAY_INDEX] == null or arrays[Mesh.ARRAY_BONES] != null:
			return detailed.get_mesh()
		_add_shadow_surface(shadow, detailed, surface, arrays)
	var result := detailed.get_mesh()
	result.shadow_mesh = shadow.get_mesh()
	return result


## Os mesmos triangulos, em cada nivel, com os vertices de posicao igual unidos.
static func _add_shadow_surface(shadow: ImporterMesh, source: ImporterMesh, surface: int, arrays: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var seen: Dictionary[Vector3, int] = {}
	var moved := PackedInt32Array()
	moved.resize(points.size())
	var kept := PackedVector3Array()
	for i in points.size():
		if not seen.has(points[i]):
			seen[points[i]] = kept.size()
			kept.append(points[i])
		moved[i] = seen[points[i]]
	var unique := []
	unique.resize(Mesh.ARRAY_MAX)
	unique[Mesh.ARRAY_VERTEX] = kept
	unique[Mesh.ARRAY_INDEX] = _move(arrays[Mesh.ARRAY_INDEX], moved)
	var levels := {}
	for level in source.get_surface_lod_count(surface):
		levels[source.get_surface_lod_size(surface, level)] = _move(source.get_surface_lod_indices(surface, level), moved)
	# Compactada como a outra, para as posicoes arredondarem igual
	var flags := source.get_surface_format(surface) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
	shadow.add_surface(Mesh.PRIMITIVE_TRIANGLES, unique, [], levels, null, "", flags)


static func _move(indices: PackedInt32Array, moved: PackedInt32Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	result.resize(indices.size())
	for i in indices.size():
		result[i] = moved[indices[i]]
	return result
