class_name TongueView
extends Node3D
## A lingua do Yoshi, da boca ate a ponta, que o core move.

const MODEL := "yoshi_tongue"

static var _scene: PackedScene

var _skeleton: Skeleton3D
## Os ossos, da raiz a ponta, o quanto eles se estendem e o que passa do ultimo, em metros
var _bones := PackedInt32Array()
var _reach := 0.0
var _tip := 0.0


func _ready() -> void:
	top_level = true
	hide()
	if not ResourceLoader.exists(GameFiles.model(MODEL)):
		return
	if _scene == null:
		_scene = load(GameFiles.model(MODEL))
	var model := _scene.instantiate() as Node3D
	add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D")[0]
	for bone in _skeleton.get_bone_count():
		if _skeleton.get_bone_name(bone).begins_with("Tongue"):
			_bones.append(bone)
	_reach = _skeleton.get_bone_global_rest(_bones[-1]).origin.z - _skeleton.get_bone_global_rest(_bones[0]).origin.z
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		CharacterMaterials.prepare(mesh)
		_tip = maxf(_tip, mesh.get_aabb().end.z - _skeleton.get_bone_global_rest(_bones[-1]).origin.z)
		# A malha estica muito alem da caixa dela
		mesh.extra_cull_margin = 6.0


## Escondida se to for a propria boca
func update(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	visible = _skeleton != null and length > 0.08
	if not visible:
		return
	var way := (to - from) / length
	var up := Vector3.UP if absf(way.y) < 0.95 else Vector3.RIGHT
	# Curta, ela inteira encolhe; comprida, so o meio estica
	var shrink := minf(length / (_tip * 1.5), 1.0)
	global_transform = Transform3D(Basis.looking_at(way, up, true).scaled(Vector3.ONE * shrink), from)
	var stretch := (length / shrink - _tip) / _reach
	for i in range(1, _bones.size()):
		_skeleton.set_bone_pose_position(_bones[i], _skeleton.get_bone_rest(_bones[i]).origin * stretch)
