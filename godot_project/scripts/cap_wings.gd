class_name CapWings
extends BoneAttachment3D
## Asas do Wing Cap. O Odyssey nao tem esse bone, entao as penas sao modeladas
## aqui e batem no ritmo do SM64 (geo_mario_rotate_wing_cap_wings).

## O do Mario, e o dos outros
const BONES: Array[String] = ["Head_Cap", "Head"]
## Penas de cada asa: [angulo em graus acima da horizontal, comprimento em metros]
const FEATHERS: Array[Array] = [[62.0, 0.42], [42.0, 0.45], [22.0, 0.4], [2.0, 0.31], [-18.0, 0.21]]
const FEATHER_WIDTH := 0.11
const FEATHER_THICKNESS := 0.045
const TICKS_PER_SECOND := 30.0

static var _wing: ArrayMesh

var _sides: Array[Node3D] = []
var _time := 0.0


## Prende as asas dos dois lados do bone, que na pose de descanso ocupa box.
func attach(skeleton: Skeleton3D, box: AABB) -> void:
	skeleton.add_child(self)
	bone_name = BONES[0] if skeleton.find_bone(BONES[0]) >= 0 else BONES[1]
	var to_bone := skeleton.get_bone_global_rest(skeleton.find_bone(bone_name)).affine_inverse()
	for side: float in [1.0, -1.0]:
		var hinge := Node3D.new()
		var place := Vector3(side * box.size.x * 0.42, box.position.y + box.size.y * 0.5, box.get_center().z - box.size.z * 0.12)
		# Para fora do bone, um pouco para tras
		hinge.transform = to_bone * Transform3D(Basis(Vector3.UP, 0.0 if side > 0.0 else PI).rotated(Vector3.UP, side * 0.45), place)
		add_child(hinge)
		var wing := MeshInstance3D.new()
		wing.mesh = _get_wing()
		hinge.add_child(wing)
		_sides.append(wing)
	hide()


## 1 inteiras, 0 invisiveis
func set_solid(solid: float) -> void:
	for wing: MeshInstance3D in _sides:
		wing.transparency = 1.0 - solid


func animate(delta: float, flying: bool) -> void:
	if not visible:
		return
	_time += delta * TICKS_PER_SECOND
	var angle := (cos(_time * TAU / 8.0) + 1.0) * 33.75 if flying else (cos(_time * TAU / 16.0) + 1.0) * 22.5
	for wing in _sides:
		wing.rotation.z = deg_to_rad(angle * 0.7 - 20.0)


## A asa aponta para +X. As penas se sobrepoem em leque.
static func _get_wing() -> ArrayMesh:
	if _wing != null:
		return _wing
	var feather := SphereMesh.new()
	feather.radius = 0.5
	feather.height = 1.0
	feather.radial_segments = 16
	feather.rings = 8
	var tool := SurfaceTool.new()
	for i in FEATHERS.size():
		var length: float = FEATHERS[i][1]
		var basis := Basis(Vector3.BACK, deg_to_rad(FEATHERS[i][0]))
		var shape := basis * Basis.from_scale(Vector3(length, FEATHER_WIDTH, FEATHER_THICKNESS))
		tool.append_from(feather, 0, Transform3D(shape, basis.x * length * 0.45 + Vector3(0, 0, i * 0.006)))
	_wing = tool.commit()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.95, 0.95, 0.97)
	material.roughness = 0.65
	material.rim_enabled = true
	material.rim = 0.4
	material.rim_tint = 0.3
	_wing.surface_set_material(0, material)
	return _wing
