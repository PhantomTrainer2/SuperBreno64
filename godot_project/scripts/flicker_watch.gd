class_name FlickerWatch
extends Node
## So nos testes: acha personagens que alternam entre duas poses de um quadro para o outro, como
## quando uma animacao que acabou recomeca a cada quadro. A foto de um quadro so nao mostra isso.

const SAME := 0.02
const FAR := 0.08
const BONES := 14

## Quantas vezes cada um tremeu, pelo nome e a animacao
var found: Dictionary[String, int] = {}

var _main: Main
var _poses: Dictionary[int, Array] = {}


func _init(main: Main) -> void:
	_main = main
	process_priority = 1000


func _process(_delta: float) -> void:
	if _main.objects == null:
		return
	for id: StringName in _main.objects.characters:
		var view: CharacterView = _main.objects.characters[id]
		for slot: int in view.get_slots():
			_look(view.get_skeleton(slot), "%s %s" % [id, view.get_clip(slot)])


func _look(skeleton: Skeleton3D, title: String) -> void:
	if skeleton == null:
		return
	var pose := PackedVector3Array()
	var step := maxi(1, skeleton.get_bone_count() / BONES)
	for bone in range(0, skeleton.get_bone_count(), step):
		var place := skeleton.get_bone_global_pose(bone)
		pose.append(place.origin + place.basis.y.normalized() * 0.3)
	var last: Array = _poses.get_or_add(skeleton.get_instance_id(), [])
	if last.size() == 2 and _distance(pose, last[0]) < SAME and _distance(pose, last[1]) > FAR:
		found[title] = found.get(title, 0) + 1
	last.append(pose)
	if last.size() > 2:
		last.pop_front()


func _distance(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var far := 0.0
	for i in a.size():
		far = maxf(far, a[i].distance_to(b[i]))
	return far
