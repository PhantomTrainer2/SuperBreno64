class_name HeadIcon
extends SubViewport
## A cabeca de um personagem como um desenho 2D, para o contador de vidas. Sai do modelo e do
## traje que ele esta usando, uma vez por aparencia; depois e uma textura comum.

const SIZE := 256
const MARGIN := 1.1
## Virada de lado, em graus, e vista um pouco de cima
const TURN := 24.0
const PITCH := -4.0
const OUTLINE := Color(0.13, 0.05, 0.08)
## A espessura do contorno, em relacao a altura da cabeca
const OUTLINE_WIDTH := 0.017
const HIDDEN: Array[StringName] = [&"EyelidClosed", &"HairNoCap"]
## O contorno delas mancharia o rosto
const NO_OUTLINE: Array[StringName] = [&"Eyelid", &"Eyeball", &"Pupil", &"PupilRight"]
## Ate onde o cabelo da Peach desce, em metros no modelo: o resto encolhe, para o rosto ficar maior
const HAIR_END := 1.40
const HAIR_SPACE := 0.13

static var _ready_icons: Dictionary[Array, Texture2D] = {}


static func get_key(view: MarioView) -> Array:
	return [view.hero, view.costume, view.retro]


## Nulo se ainda nao foi desenhado.
static func find(key: Array) -> Texture2D:
	return _ready_icons.get(key)


## Desenha e guarda; precisa de um no para ficar na arvore enquanto isso.
static func draw(view: MarioView, parent: Node) -> void:
	var key := get_key(view)
	var icon := HeadIcon.new()
	if not icon._build(view):
		icon.free()
		_ready_icons[key] = UiStyle.CAP
		return
	parent.add_child(icon)
	icon.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := icon.get_texture().get_image()
	image.generate_mipmaps()
	_ready_icons[key] = ImageTexture.create_from_image(image)
	icon.queue_free()


func _build(view: MarioView) -> bool:
	var bounds := AABB()
	var head := Node3D.new()
	add_child(head)
	head.basis = Basis.from_euler(Vector3(deg_to_rad(-PITCH), deg_to_rad(TURN), 0))
	var shapes: Array[Mesh] = []
	for part: MeshInstance3D in view.get_parts():
		if part.name in HIDDEN or (view.hero == Heroes.PEACH and part.name == &"Cap" and not view.retro):
			continue
		# No Mario do Odyssey, a palpebra em repouso fica no meio do olho
		if view.hero == Heroes.MARIO and part.name == &"Eyelid" and not view.retro:
			continue
		for surface in part.mesh.get_surface_count():
			var shape := _cut_head(part, surface, view.hero == Heroes.PEACH)
			if shape == null:
				continue
			if view.retro or part.name not in NO_OUTLINE: # Nos de Mario 64, o rosto inteiro pisca
				shapes.append(shape)
			var node := MeshInstance3D.new()
			node.mesh = shape
			head.add_child(node)
			var box: AABB = Transform3D(head.basis, Vector3.ZERO) * shape.get_aabb()
			bounds = bounds.merge(box) if bounds.has_volume() else box
	if shapes.is_empty():
		return false
	var side := maxf(bounds.size.x, bounds.size.y)
	for shape in shapes:
		var line := StandardMaterial3D.new()
		line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		line.albedo_color = OUTLINE
		line.cull_mode = BaseMaterial3D.CULL_FRONT
		line.grow = true
		line.grow_amount = OUTLINE_WIDTH * side
		shape.surface_get_material(0).next_pass = line
	size = Vector2i(SIZE, SIZE)
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_8X
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = side * MARGIN
	camera.position = bounds.get_center() + Vector3(0, 0, 5)
	add_child(camera)
	return true


## So os triangulos presos a cabeca, como estao no modelo em repouso.
static func _cut_head(part: MeshInstance3D, surface: int, is_long: bool) -> Mesh:
	var arrays := part.mesh.surface_get_arrays(surface)
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var skeleton := part.get_node(part.skeleton) as Skeleton3D
	if part.skin == null or skeleton == null or count == 0 or indices.is_empty():
		return null
	var on_head := PackedByteArray()
	var head := skeleton.find_bone(&"Head")
	for bind in part.skin.get_bind_count():
		var bone := part.skin.get_bind_bone(bind)
		if bone < 0:
			bone = skeleton.find_bone(part.skin.get_bind_name(bind))
		while bone >= 0 and bone != head:
			bone = skeleton.get_bone_parent(bone)
		on_head.append(int(bone >= 0))
	var each := weights.size() / count
	var inside := PackedByteArray()
	inside.resize(count)
	for vertex in count:
		var total := 0.0
		for i in range(vertex * each, (vertex + 1) * each):
			if weights[i] > 0.0 and on_head[bones[i]]:
				total += weights[i]
		inside[vertex] = int(total > 0.5)
	var kept := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		if inside[indices[i]] and inside[indices[i + 1]] and inside[indices[i + 2]]:
			kept.append_array([indices[i], indices[i + 1], indices[i + 2]])
	if kept.is_empty():
		return null
	var shape := ArrayMesh.new()
	var cut := []
	cut.resize(Mesh.ARRAY_MAX)
	# So os vertices usados, para a caixa ser a da cabeca
	var places := {}
	var used := PackedInt32Array()
	for i in kept.size():
		var vertex := kept[i]
		if vertex not in places:
			places[vertex] = used.size()
			used.append(vertex)
		kept[i] = places[vertex]
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for vertex in used:
		var point: Vector3 = arrays[Mesh.ARRAY_VERTEX][vertex]
		if is_long and part.name in [&"Hair", &"Body"] and point.y < HAIR_END: # No de Mario 64, e uma malha so
			point.y = HAIR_END - HAIR_SPACE * (1.0 - exp((point.y - HAIR_END) / HAIR_SPACE))
		points.append(point)
		normals.append(arrays[Mesh.ARRAY_NORMAL][vertex])
		uvs.append(arrays[Mesh.ARRAY_TEX_UV][vertex])
	cut[Mesh.ARRAY_VERTEX] = points
	cut[Mesh.ARRAY_NORMAL] = normals
	cut[Mesh.ARRAY_TEX_UV] = uvs
	cut[Mesh.ARRAY_INDEX] = kept
	shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cut)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/head_icon.gdshader")
	var original := part.mesh.surface_get_material(surface)
	if original is BaseMaterial3D:
		material.set_shader_parameter("albedo_map", original.albedo_texture)
		material.set_shader_parameter("has_mask", original.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)
	elif original is ShaderMaterial:
		material.set_shader_parameter("albedo_map", original.get_shader_parameter("albedo_map"))
	shape.surface_set_material(0, material)
	return shape
