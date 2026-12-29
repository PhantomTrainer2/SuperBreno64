class_name CastleWindows
## Poe as janelas do castelo do Odyssey no lugar das do SM64, que eram um desenho
## colado na parede. So a aparencia muda: a colisao e a do core.

const TEXTURE := -983050362783739010
const MODEL := "castle_window"
## Altura da janela do Odyssey, em metros, e quanto ela passa da original
const MODEL_HEIGHT := 3.97
const GROWTH := 1.2

static var _mesh: ArrayMesh


static func get_mesh() -> ArrayMesh:
	if _mesh == null:
		_mesh = ObjectView.bake(MODEL, Transform3D.IDENTITY)
	return _mesh


## Tira as janelas da malha e devolve as novas em um lote so, ou null se nao houver.
static func take(mesh: ArrayMesh, indices: PackedInt32Array, materials: Array) -> MultiMeshInstance3D:
	if not ResourceLoader.exists(GameFiles.model(MODEL)):
		return null
	var places: Array[Transform3D] = []
	for surface in range(indices.size() - 1, -1, -1):
		if materials[indices[surface]].texture_id == TEXTURE:
			_find_places(mesh.surface_get_arrays(surface), places)
			mesh.surface_remove(surface)
	if places.is_empty():
		return null
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = get_mesh()
	multimesh.instance_count = places.size()
	for i in places.size():
		multimesh.set_instance_transform(i, places[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = "Windows"
	instance.multimesh = multimesh
	return instance


## Cada janela sao dois triangulos com a textura inteira; as UVs dao o centro e o tamanho.
static func _find_places(arrays: Array, places: Array[Transform3D]) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in range(0, points.size(), 3):
		var side := points[i + 1] - points[i]
		var other := points[i + 2] - points[i]
		var uv_side := uvs[i + 1] - uvs[i]
		var uv_other := uvs[i + 2] - uvs[i]
		var area := uv_side.cross(uv_other)
		if is_zero_approx(area):
			continue
		var across := (side * uv_other.y - other * uv_side.y) / area
		var down := (other * uv_side.x - side * uv_other.x) / area
		var center := points[i] + across * (0.5 - uvs[i].x) + down * (0.5 - uvs[i].y)
		if places.any(func(place: Transform3D) -> bool: return place.origin.distance_to(center) < 0.5):
			continue
		# As faces do Godot giram no sentido horario
		var front := other.cross(side).normalized()
		var up := -down.normalized()
		var size := down.length() * GROWTH / MODEL_HEIGHT
		places.append(Transform3D(Basis(up.cross(front), up, front) * size, center))
