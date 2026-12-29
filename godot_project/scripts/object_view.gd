class_name ObjectView
extends Node3D
## Desenha gObjectPool. O core informa o que o jogo desenhou; aqui so se decide
## como cada objeto aparece:
##   - personagens do Odyssey: nos animados e reaproveitados (character_view.gd)
##   - itens do Odyssey: um MultiMesh por modelo
##   - todo o resto: as pecas originais do SM64, animadas pelo jogo, um MultiMesh
##     por peca, com material PBR
## Se um modelo do Odyssey nao foi convertido, o objeto usa as pecas originais.


## Itens do Odyssey por model_id (include/model_ids.h), so os que valem em todas
## as fases. offset e em metros e scale no tamanho do objeto do SM64.
const PROPS: Dictionary[int, Dictionary] = {
	0x74: {model = "coin", scale = 0.78, offset = Vector3(0, 0.32, 0), coin = Color(1.0, 0.78, 0.2)},
	0x75: {model = "coin", scale = 0.78, offset = Vector3(0, 0.32, 0), coin = Color(1.0, 0.78, 0.2)},
	0x76: {model = "coin", scale = 0.78, offset = Vector3(0, 0.32, 0), coin = Color(0.12, 0.3, 1.0)},
	0x77: {model = "coin", scale = 0.78, offset = Vector3(0, 0.32, 0), coin = Color(0.12, 0.3, 1.0)},
	0xD7: {model = "coin", scale = 0.78, offset = Vector3(0, 0.32, 0), coin = Color(1.0, 0.06, 0.04)},
	0xD8: {model = "coin", scale = 0.78, offset = Vector3(0, 0.32, 0), coin = Color(1.0, 0.06, 0.04)},
	0x78: {model = "heart", scale = 0.9, offset = Vector3(0, 0.0, 0)},
	0x79: {model = "star", scale = 0.8, ghost = Color(0.35, 0.6, 1.0)},
	0x7A: {model = "star", scale = 0.8},
	0x7C: {model = "sign", scale = 0.55, offset = Vector3(0.14, 0, 0)},
	0x81: {model = "crate"},
	0x82: {model = "crate"},
	0x17: {model = "tree", scale = 0.66},
	0xBE: {model = "koopa_shell"},
}

## Pelo behavior, onde o model_id muda de significado a cada fase.
const PROPS_BY_BEHAVIOR: Dictionary[StringName, Dictionary] = {
	&"bhvWarpPipe": {model = "pipe", scale = Vector3(1.5, 1.37, 1.5)},
	&"bhvChainChompChainPart": {model = "chomp_chain", scale = 0.5},
}

const LEVEL_TTM := 36
const MODEL_TREE := 0x17

## Enfeites ao pe das arvores: [modelo, escala, distancia do tronco, quantos]
const UNDERGROWTH: Array[Array] = [["bush", 0.32, 1.5, 2], ["flowers", 0.28, 1.25, 1]]

var characters: Dictionary[StringName, CharacterView] = {}

var _runtime: SM64Runtime
var _materials: MaterialFactory
var _batches: Node3D
var _batch_by_model: Dictionary[String, int] = {}
var _meshes: Dictionary[String, Mesh] = {}
var _shadows := MultiMesh.new()
var _needs_undergrowth := false
## Quando comecou a montagem das pecas deste tick, e em que tick
var _parts_started := 0
var _parts_tick := -1
## Os modelos, lidos em segundo plano para nenhum travar a fase ao aparecer
var _loading: Array[String] = []
var _loaded: Array[Resource] = []

## Quanto tempo gastar por tick montando pecas novas; o resto fica para o tick seguinte
const PARTS_BUDGET_USEC := 5000
const PART_LATER := -2
var _level := 0


func setup(runtime: SM64Runtime, materials: MaterialFactory) -> void:
	_runtime = runtime
	_materials = materials
	_runtime.set_object_classifier(_classify)
	_runtime.set_part_factory(_create_part)
	for id: StringName in Characters.TABLE:
		if CharacterView.is_available(Characters.TABLE[id].model):
			var view := CharacterView.new()
			view.name = String(id).to_pascal_case()
			view.setup(runtime, id, Characters.TABLE[id])
			add_child(view)
			characters[id] = view
	_add_shadows()


## Os model_ids mudam de significado a cada fase, entao os lotes recomecam.
func rebuild() -> void:
	if _batches:
		_batches.queue_free()
	_batches = Node3D.new()
	_batches.name = "Batches"
	add_child(_batches)
	for view: CharacterView in characters.values():
		view.batch = -1
	_batch_by_model.clear()
	_runtime.clear_object_batches()
	_level = _runtime.get_level_info().get("level_num", 0)
	_needs_undergrowth = true


func update(fraction: float, delta: float) -> void:
	_runtime.update_object_batches(fraction)
	CharacterView.start_frame()
	for view: CharacterView in characters.values():
		view.update(fraction, delta)
	_keep_loading()
	if _needs_undergrowth and not CharacterView.is_busy():
		_needs_undergrowth = false
		_plant_undergrowth()


## Um modelo por vez: o disco e a memoria de video tambem servem a fase.
func start_loading() -> void:
	for view: CharacterView in characters.values():
		_loading.append_array(view.get_models())
	for props: Dictionary in [PROPS, PROPS_BY_BEHAVIOR]:
		for prop: Dictionary in props.values():
			_loading.append(GameFiles.model(prop.model))
	for plant: Array in UNDERGROWTH:
		_loading.append(GameFiles.model(plant[0]))
	var seen := {}
	_loading.assign(_loading.filter(func(path: String) -> bool:
		var is_new := not seen.has(path)
		seen[path] = true
		return is_new and ResourceLoader.exists(path)))
	if not _loading.is_empty():
		ResourceLoader.load_threaded_request(_loading[0])


func _keep_loading() -> void:
	if _loading.is_empty() or ResourceLoader.load_threaded_get_status(_loading[0]) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_loaded.append(ResourceLoader.load_threaded_get(_loading.pop_front()))
	if not _loading.is_empty():
		ResourceLoader.load_threaded_request(_loading[0])


## Para ShaderWarmUp: funcoes que montam um de cada, para a placa de video ja conhecer todos.
func get_samples() -> Array[Callable]:
	var samples: Array[Callable] = []
	for view: CharacterView in characters.values():
		samples.append(view.make_sample)
	for props: Dictionary in [PROPS, PROPS_BY_BEHAVIOR]:
		for prop: Dictionary in props.values():
			if ResourceLoader.exists(GameFiles.model(prop.model)):
				samples.append(func() -> Node3D: return make_lot(_get_prop_mesh(prop, _get_prop_key(prop))))
	for plant: Array in UNDERGROWTH:
		if ResourceLoader.exists(GameFiles.model(plant[0])):
			samples.append(func() -> Node3D: return make_lot(_get_plant_mesh(plant)))
	return samples


## Um lote com um so.
static func make_lot(mesh: Mesh) -> MultiMeshInstance3D:
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = MultiMesh.new()
	instance.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	instance.multimesh.mesh = mesh
	instance.multimesh.instance_count = 1
	instance.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
	return instance


func get_character_count(id: StringName) -> int:
	return characters[id].get_count() if characters.has(id) else 0


func get_batch_count() -> int:
	return _batches.get_child_count() if _batches else 0


func _classify(behavior: StringName, model_id: int, _animated: bool) -> int:
	if behavior == &"bhvMario":
		return SM64Runtime.OBJECT_HIDDEN
	var id := Characters.find(behavior, _level)
	if id != &"":
		if id == Characters.HIDDEN:
			return SM64Runtime.OBJECT_HIDDEN
		if characters.has(id):
			var view := characters[id]
			if view.batch < 0:
				view.batch = _runtime.add_object_batch(RID())
			return view.batch
	var prop: Dictionary = PROPS_BY_BEHAVIOR.get(behavior, PROPS.get(model_id, {}))
	if prop.is_empty() or not ResourceLoader.exists(GameFiles.model(prop.model)):
		return SM64Runtime.OBJECT_ORIGINAL
	var key := _get_prop_key(prop)
	if not _batch_by_model.has(key):
		_batch_by_model[key] = _add_batch(_get_prop_mesh(prop, key), key)
	return _batch_by_model[key]


## Uma peca do modelo original, na primeira vez em que o jogo a desenha.
func _create_part(mesh_id: int, billboard: bool, behavior: StringName) -> int:
	var tick := Engine.get_physics_frames()
	if tick != _parts_tick:
		_parts_tick = tick
		_parts_started = Time.get_ticks_usec()
	elif Time.get_ticks_usec() - _parts_started > PARTS_BUDGET_USEC:
		return PART_LATER
	var geometry := _runtime.get_part_geometry(mesh_id)
	if geometry.rooms.is_empty():
		return -1
	var room: Dictionary = geometry.rooms[0]
	_materials.apply(room.mesh, room.materials, geometry.materials, billboard, billboard and String(behavior).contains("Flame"))
	if String(behavior).contains("BowserKey"):
		_materials.make_golden(room.mesh)
	if String(behavior).contains("Door"):
		room.mesh = _round_knobs(room.mesh)
	var batch := _add_batch(room.mesh, "%s %d" % [String(behavior).trim_prefix("bhv"), mesh_id], true)
	if geometry.materials.all(func(material: Dictionary) -> bool: return material.layer >= MaterialFactory.Layer.TRANSPARENT):
		(_batches.get_child(-1) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return batch


## As macanetas do SM64 sao octaedros amarelos; aqui viram esferas de metal.
func _round_knobs(mesh: ArrayMesh) -> ArrayMesh:
	var result := ArrayMesh.new()
	var knobs := {}
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var is_knob := not colors.is_empty() and colors[0].r > 0.5 and colors[0].b < 0.3 and colors[0].g > 0.4
		if not is_knob:
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			result.surface_set_material(result.get_surface_count() - 1, mesh.surface_get_material(i))
			continue
		# Uma de cada lado da porta
		for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			var side := vertex.z > 0.0
			knobs[side] = (knobs[side] as AABB).expand(vertex) if knobs.has(side) else AABB(vertex, Vector3.ZERO)
	if knobs.is_empty():
		return mesh
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 24
	ball.rings = 12
	var tool := SurfaceTool.new()
	for knob: AABB in knobs.values():
		tool.append_from(ball, 0, Transform3D(Basis.from_scale(knob.size), knob.get_center()))
	tool.commit(result)
	result.surface_set_material(result.get_surface_count() - 1, _get_brass())
	return result


func _get_brass() -> StandardMaterial3D:
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.95, 0.68, 0.2)
	brass.metallic = 0.35
	brass.metallic_specular = 0.9
	brass.roughness = 0.28
	brass.rim_enabled = true
	brass.rim = 0.5
	return brass


func _add_batch(mesh: Mesh, batch_name: String, colors := false) -> int:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = colors
	multimesh.mesh = mesh
	var instance := MultiMeshInstance3D.new()
	instance.name = batch_name.validate_node_name()
	instance.multimesh = multimesh
	_batches.add_child(instance)
	return _runtime.add_object_batch(multimesh.get_rid(), colors)


# Itens do Odyssey

static func _get_prop_key(prop: Dictionary) -> String:
	return "%s %s" % [prop.model, prop.get("coin", prop.get("ghost", ""))]


func _get_prop_mesh(prop: Dictionary, key: String) -> Mesh:
	if _meshes.has(key):
		return _meshes[key]
	var size: Variant = prop.get("scale", 1.0)
	var place := Transform3D(Basis.from_scale(size if size is Vector3 else Vector3.ONE * size),
			prop.get("offset", Vector3.ZERO))
	var mesh := bake(prop.model, place)
	for i in mesh.get_surface_count():
		var material := mesh.surface_get_material(i) as BaseMaterial3D
		if prop.has("coin"):
			mesh.surface_set_material(i, _get_coin_material(material, prop.coin))
		elif prop.has("ghost"):
			mesh.surface_set_material(i, _get_ghost_material(prop.ghost))
		elif prop.model == "star":
			# Brilho proprio, para se destacar tambem na sombra
			material.emission_enabled = true
			material.emission = Color(1.0, 0.62, 0.1)
			material.emission_energy_multiplier = 0.22
			material.metallic_specular = 0.8
			material.rim_enabled = true
			material.rim = 0.6
	if prop.model == "sign":
		_add_writing(mesh, place)
	_meshes[key] = mesh
	return mesh


## Rabiscos no meio da placa, para indicar que ha um texto para ler.
func _add_writing(mesh: ArrayMesh, place: Transform3D) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.7, 1.2)
	var tool := SurfaceTool.new()
	tool.append_from(quad, 0, place * Transform3D(Basis.IDENTITY, Vector3(-0.256, 1.455, 0.232)))
	tool.commit(mesh)
	var material := StandardMaterial3D.new()
	material.albedo_texture = _draw_writing()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.9
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


static func _draw_writing() -> ImageTexture:
	var image := Image.create_empty(340, 240, false, Image.FORMAT_RGBA8)
	var ink := Color(0.16, 0.09, 0.04)
	image.fill(Color(ink, 0.0))
	var dice := RandomNumberGenerator.new()
	dice.seed = 64
	for line in 4:
		var y := 36.0 + line * 56.0
		var end := 200.0 if line == 3 else 322.0
		var word_end := 0.0
		var x := 18.0
		var phase := 0.0
		while x < end:
			if x > word_end: # Outra palavra
				x += 16.0
				word_end = x + dice.randf_range(40.0, 90.0)
			phase += dice.randf_range(0.1, 0.3)
			var at := Vector2(x + sin(phase * 2.0) * 3.0, y + sin(phase) * 13.0)
			for dy in range(-4, 5):
				for dx in range(-4, 5):
					var spot := Vector2i(at) + Vector2i(dx, dy)
					if Rect2i(Vector2i.ZERO, image.get_size()).has_point(spot):
						var amount := clampf(4.0 - (Vector2(spot) - at).length(), 0.0, 1.0)
						image.set_pixelv(spot, Color(ink, maxf(image.get_pixelv(spot).a, amount * 0.9)))
			x += 0.8
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Junta as malhas da cena numa so, ja na posicao e no tamanho certos.
static func bake(model: String, place: Transform3D) -> ArrayMesh:
	var scene := (load(GameFiles.model(model)) as PackedScene).instantiate()
	var result := ArrayMesh.new()
	for instance: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var local := place * instance.transform
		for i in instance.mesh.get_surface_count():
			var tool := SurfaceTool.new()
			tool.append_from(instance.mesh, i, local)
			tool.commit(result)
			var material := instance.mesh.surface_get_material(i) as BaseMaterial3D
			result.surface_set_material(result.get_surface_count() - 1, material)
	scene.free()
	return result


func _get_coin_material(source: BaseMaterial3D, color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/spinning.gdshader")
	material.set_shader_parameter(&"normal_texture", source.normal_texture)
	material.set_shader_parameter(&"color", color)
	return material


func _get_ghost_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color, 0.45)
	material.roughness = 0.1
	material.rim_enabled = true
	material.rim = 1.0
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.25
	return material


# Enfeites e sombras

## Arbustos e flores ao pe das arvores do Odyssey. Sem colisao, como todo enfeite.
func _plant_undergrowth() -> void:
	var trunks: Array[Vector3] = []
	for object: Dictionary in _runtime.get_objects():
		if object.behavior == &"bhvTree" and object.model_id == MODEL_TREE and object.batch >= 0:
			trunks.append(object.position)
	if trunks.is_empty():
		return
	for plant: Array in UNDERGROWTH:
		if not ResourceLoader.exists(GameFiles.model(plant[0])):
			continue
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = _get_plant_mesh(plant)
		multimesh.instance_count = trunks.size() * plant[3]
		for i in multimesh.instance_count:
			# Sempre no mesmo lugar para a mesma arvore
			var trunk: Vector3 = trunks[i / plant[3]]
			var random := RandomNumberGenerator.new()
			random.seed = hash([trunk, i, plant[0]])
			var turn := random.randf() * TAU
			var place: Vector3 = trunk + Vector3(cos(turn), 0, sin(turn)) * plant[2] + Vector3.DOWN * 0.12
			var basis_now := Basis(Vector3.UP, random.randf() * TAU).scaled(Vector3.ONE * random.randf_range(0.8, 1.2))
			multimesh.set_instance_transform(i, Transform3D(basis_now, place))
		var instance := MultiMeshInstance3D.new()
		instance.name = "Undergrowth " + plant[0]
		instance.multimesh = multimesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_batches.add_child(instance)


func _get_plant_mesh(plant: Array) -> Mesh:
	if not _meshes.has(plant[0]):
		_meshes[plant[0]] = bake(plant[0], Transform3D(Basis.from_scale(Vector3.ONE * plant[1])))
	return _meshes[plant[0]]


## As sombras redondas do SM64, no lugar e no tamanho que o jogo calculou.
func _add_shadows() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/blob_shadow.gdshader")
	material.set_shader_parameter(&"opacity", 0.8)
	quad.material = material
	_shadows.transform_format = MultiMesh.TRANSFORM_3D
	_shadows.use_colors = true
	_shadows.mesh = quad
	var instance := MultiMeshInstance3D.new()
	instance.name = "Shadows"
	instance.multimesh = _shadows
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	_runtime.set_shadow_multimesh(_shadows.get_rid())
