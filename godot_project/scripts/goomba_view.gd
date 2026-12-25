class_name GoombaView
extends Node3D
## Goombas do Odyssey. O esqueleto de cada um tem a propria pose, entao nao cabem
## num MultiMesh: os nos sao reaproveitados (pooling) em vez de criados e apagados.

const MODEL_PATH := "res://assets/smo/goomba.glb"
## O core ja informa a escala do objeto (1,5 no goomba comum); isto ajusta o
## modelo do Odyssey (1,46 m) ao tamanho do original (perto de 1 m).
const MODEL_SCALE := 0.5
const FADE := 0.12

# oAction (include/object_constants.h)
const ACT_JUMP := 2
const ACT_HORIZONTAL_KNOCKBACK := 100
const ACT_VERTICAL_KNOCKBACK := 101
const ACT_SQUISHED := 102

## Velocidade, em m/s, em que o pe nao desliza, com o modelo em escala 1.
const WALK_SPEED := 1.0
const RUN_SPEED := 5.4
## Acima disto ele esta perseguindo o Mario.
const CHASE_SPEED := 1.5


class Goomba:
	var root: Node3D
	var player: AnimationPlayer
	var clip := &""
	var used := false
	var eyes: Array[MeshInstance3D] = []
	var closed_eyes: MeshInstance3D
	var blink := 0.0


var batch := -1

var _runtime: SM64Runtime
var _scene: PackedScene
var _by_slot: Dictionary[int, Goomba] = {}
var _free: Array[Goomba] = []


static func is_available() -> bool:
	return ResourceLoader.exists(MODEL_PATH)


func setup(runtime: SM64Runtime) -> void:
	_runtime = runtime
	_scene = load(MODEL_PATH)


func get_count() -> int:
	return _by_slot.size()


func get_slots() -> Array:
	return _by_slot.keys()


func get_clip(slot: int) -> StringName:
	return _by_slot[slot].clip if _by_slot.has(slot) else &""


func update(fraction: float, delta: float) -> void:
	for goomba: Goomba in _by_slot.values():
		goomba.used = false
	if batch >= 0:
		for object: Dictionary in _runtime.get_batch_objects(batch, fraction):
			var goomba: Goomba = _by_slot.get(object.slot)
			if goomba == null:
				goomba = _take()
				_by_slot[object.slot] = goomba
			goomba.used = true
			_pose(goomba, object, delta)
	for slot: int in _by_slot.keys():
		if not _by_slot[slot].used:
			_release(_by_slot[slot])
			_by_slot.erase(slot)


func _pose(goomba: Goomba, object: Dictionary, delta: float) -> void:
	var transform_now: Transform3D = object.transform
	goomba.root.transform = transform_now.scaled_local(Vector3.ONE * MODEL_SCALE)
	var size := transform_now.basis.get_scale().x * MODEL_SCALE

	var clip := &"Walk"
	var speed: float = object.speed / (WALK_SPEED * size)
	match object.action:
		ACT_JUMP:
			# O pulinho de quando ele ve o Mario
			clip = &"Find"
			speed = 1.0
		ACT_HORIZONTAL_KNOCKBACK, ACT_VERTICAL_KNOCKBACK:
			clip = &"BlowDown"
			speed = 1.0
		ACT_SQUISHED:
			clip = &"PressDown"
			speed = 1.0
		_:
			if object.speed > CHASE_SPEED:
				clip = &"Run"
				speed = object.speed / (RUN_SPEED * size)
			elif object.speed < 0.05:
				clip = &"Wait"
				speed = 1.0
	goomba.player.speed_scale = clampf(speed, 0.4, 3.0)
	if clip != goomba.clip:
		goomba.clip = clip
		goomba.player.play(clip, FADE)

	goomba.blink -= delta
	if goomba.blink < -0.12:
		goomba.blink = randf_range(1.5, 4.0)
	var closed: bool = goomba.blink < 0.0 or object.action >= ACT_HORIZONTAL_KNOCKBACK
	goomba.closed_eyes.visible = closed
	for mesh in goomba.eyes:
		mesh.visible = not closed


func _take() -> Goomba:
	var goomba: Goomba = _free.pop_back()
	if goomba == null:
		goomba = Goomba.new()
		goomba.root = _scene.instantiate()
		goomba.player = goomba.root.find_children("*", "AnimationPlayer")[0]
		for mesh: MeshInstance3D in goomba.root.find_children("*", "MeshInstance3D"):
			CharacterMaterials.prepare(mesh)
			if mesh.name == &"EyeClosed":
				goomba.closed_eyes = mesh
			elif mesh.name != &"Body":
				goomba.eyes.append(mesh)
		add_child(goomba.root)
	goomba.root.show()
	goomba.player.active = true
	goomba.clip = &""
	goomba.blink = randf_range(0.5, 4.0)
	return goomba


func _release(goomba: Goomba) -> void:
	goomba.root.hide()
	goomba.player.stop()
	goomba.player.active = false
	_free.append(goomba)
