class_name CharacterView
extends Node3D
## Todos os objetos que usam um mesmo personagem do Odyssey. O esqueleto de cada um
## tem a propria pose, entao nao cabem num MultiMesh: os nos sao reaproveitados
## (pooling) em vez de criados e apagados. A tabela fica em characters.gd.

const MODEL_PATH := "res://assets/smo/%s.glb"
const FADE := 0.12


class Actor:
	var root: Node3D
	var players: Array[AnimationPlayer] = []
	var clip := &""
	var used := false
	var model_id := -1
	var bodies: Dictionary[StringName, MeshInstance3D] = {}
	var blink := 0.0


var batch := -1

var _runtime: SM64Runtime
var _id := &""
var _info := {}
var _scene: PackedScene
var _by_slot: Dictionary[int, Actor] = {}
var _free: Array[Actor] = []


static func is_available(model: String) -> bool:
	return ResourceLoader.exists(MODEL_PATH % model)


func setup(runtime: SM64Runtime, id: StringName, info: Dictionary) -> void:
	_runtime = runtime
	_id = id
	_info = info


func get_count() -> int:
	return _by_slot.size()


func get_slots() -> Array:
	return _by_slot.keys()


func get_clip(slot: int) -> StringName:
	return _by_slot[slot].clip if _by_slot.has(slot) else &""


func update(fraction: float, delta: float) -> void:
	if batch < 0 and _by_slot.is_empty():
		return
	for actor: Actor in _by_slot.values():
		actor.used = false
	if batch >= 0:
		for object: Dictionary in _runtime.get_batch_objects(batch, fraction):
			var actor: Actor = _by_slot.get(object.slot)
			if actor == null:
				actor = _take()
				_by_slot[object.slot] = actor
			actor.used = true
			_pose(actor, object, delta)
	for slot: int in _by_slot.keys():
		if not _by_slot[slot].used:
			_release(_by_slot[slot])
			_by_slot.erase(slot)


func _pose(actor: Actor, object: Dictionary, delta: float) -> void:
	var place: Transform3D = object.transform
	var size: float = place.basis.get_scale().y * _info.scale
	if object.held:
		# O jogo o desenha na mao do Mario, e nao na posicao do objeto
		place.origin.y -= size * 0.6
	actor.root.transform = place.translated_local(_info.get("offset", Vector3.ZERO)).scaled_local(Vector3.ONE * _info.scale)

	object.size = size
	var next: Array = _info.clips.call(object)
	actor.players[0].speed_scale = next[1]
	if next[0] != actor.clip:
		actor.clip = next[0]
		actor.players[0].play(next[0], FADE)

	if actor.model_id != object.model_id:
		actor.model_id = object.model_id
		var bodies: Dictionary = _info.get("bodies", {})
		for body: StringName in bodies:
			if actor.bodies.has(body):
				actor.bodies[body].visible = object.model_id in bodies[body]
	if _id == &"goomba":
		_blink(actor, object, delta)


func _blink(actor: Actor, object: Dictionary, delta: float) -> void:
	actor.blink -= delta
	if actor.blink < -0.12:
		actor.blink = randf_range(1.5, 4.0)
	var closed: bool = actor.blink < 0.0 or object.action >= 100
	actor.bodies[&"EyeClosed"].visible = closed
	actor.bodies[&"EyeOpen"].visible = not closed
	actor.bodies[&"Pupil"].visible = not closed


func _take() -> Actor:
	var actor: Actor = _free.pop_back()
	if actor == null:
		actor = Actor.new()
		if _scene == null:
			_scene = load(MODEL_PATH % _info.model)
		actor.root = _scene.instantiate()
		if _info.has("attached") and is_available(_info.attached[0]):
			var extra: Node3D = (load(MODEL_PATH % _info.attached[0]) as PackedScene).instantiate()
			extra.position = _info.attached[1]
			actor.root.add_child(extra)
			(extra.find_children("*", "AnimationPlayer")[0] as AnimationPlayer).play(_info.attached[2])
		actor.players.assign(actor.root.find_children("*", "AnimationPlayer", true, false))
		for mesh: MeshInstance3D in actor.root.find_children("*", "MeshInstance3D", true, false):
			CharacterMaterials.prepare(mesh)
			actor.bodies[mesh.name] = mesh
		add_child(actor.root)
	actor.root.show()
	for player in actor.players:
		player.active = true
	actor.clip = &""
	actor.model_id = -1
	actor.blink = randf_range(0.5, 4.0)
	return actor


func _release(actor: Actor) -> void:
	actor.root.hide()
	for player in actor.players:
		player.active = false
	actor.players[0].stop()
	_free.append(actor)
