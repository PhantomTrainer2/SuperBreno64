class_name CharacterView
extends Node3D
## Todos os objetos que usam um mesmo personagem do Odyssey. O esqueleto de cada um
## tem a propria pose, entao nao cabem num MultiMesh: os nos sao reaproveitados
## (pooling) em vez de criados e apagados. A tabela fica em characters.gd.

const FADE := 0.12
## Entre animacoes calmas, que se repetem; as outras sao golpes e sustos, que tem de aparecer logo
const CALM_FADE := 0.22


class Actor:
	var root: Node3D
	var players: Array[AnimationPlayer] = []
	var clip := &""
	var used := false
	var model_id := -1
	var bodies: Dictionary[StringName, MeshInstance3D] = {}
	var blink := 0.0
	## Quadro da animacao do SM64 nos dois ultimos ticks, e o tick em que foi lido
	var frames := Vector2.ZERO
	var tick := -1


var batch := -1

var _runtime: SM64Runtime
var _id := &""
var _info := {}
var _scene: PackedScene
var _by_slot: Dictionary[int, Actor] = {}
var _free: Array[Actor] = []


static func is_available(model: String) -> bool:
	return ResourceLoader.exists(GameFiles.model(model))


func setup(runtime: SM64Runtime, id: StringName, info: Dictionary) -> void:
	_runtime = runtime
	_id = id
	_info = info


func get_count() -> int:
	return _by_slot.size()


func get_slots() -> Array:
	return _by_slot.keys()


func get_facing(slot: int) -> Basis:
	return _by_slot[slot].root.global_basis.orthonormalized() if _by_slot.has(slot) else Basis.IDENTITY


func get_skeleton(slot: int) -> Skeleton3D:
	return _by_slot[slot].root.find_children("*", "Skeleton3D", true, false)[0] if _by_slot.has(slot) else null


func get_clip(slot: int) -> StringName:
	return _by_slot[slot].clip if _by_slot.has(slot) else &""


## Montar um modelo leva alguns milissegundos: no maximo uma leva por quadro.
const BUDGET_USEC := 4000

static var _frame_started := 0
static var _waiting := false
static var _was_waiting := false


static func start_frame() -> void:
	_frame_started = Time.get_ticks_usec()
	_was_waiting = _waiting
	_waiting = false


## Ainda ha personagens da fase por montar?
static func is_busy() -> bool:
	return _waiting or _was_waiting


func get_models() -> Array[String]:
	var models: Array[String] = [GameFiles.model(_info.model)]
	if _info.has("attached"):
		models.append(GameFiles.model(_info.attached[0]))
	return models


func update(fraction: float, delta: float) -> void:
	if batch < 0 and _by_slot.is_empty():
		return
	for actor: Actor in _by_slot.values():
		actor.used = false
	if batch >= 0:
		for object: Dictionary in _runtime.get_batch_objects(batch, fraction):
			var actor: Actor = _by_slot.get(object.slot)
			if actor == null:
				if _free.is_empty() and Time.get_ticks_usec() - _frame_started > BUDGET_USEC:
					_waiting = true
					continue
				actor = _take()
				_by_slot[object.slot] = actor
			actor.used = true
			_pose(actor, object, fraction, delta)
	for slot: int in _by_slot.keys():
		if not _by_slot[slot].used:
			_release(_by_slot[slot])
			_by_slot.erase(slot)


func _pose(actor: Actor, object: Dictionary, fraction: float, delta: float) -> void:
	var place: Transform3D = object.transform
	var size: float = place.basis.get_scale().y * _info.scale
	if object.held:
		# O jogo o desenha na mao do Mario, e nao na posicao do objeto
		place.origin.y -= size * 0.6
	actor.root.transform = place.translated_local(_info.get("offset", Vector3.ZERO)).scaled_local(Vector3.ONE * _info.scale)

	object.size = size
	var next: Array = _info.clips.call(object)
	var player := actor.players[0]
	if not player.has_animation(next[0]) and player.has_animation(&"Wait"):
		next = [&"Wait", 1.0] # Uma hackrom pode ter animacoes que o original nao tem
	player.speed_scale = next[1]
	var changed: bool = next[0] != actor.clip
	if changed:
		var fresh := actor.clip == &""
		var calm := next.size() == 2 and player.has_animation(next[0]) \
				and player.get_animation(next[0]).loop_mode != Animation.LOOP_NONE
		actor.clip = next[0]
		# Quem segue o SM64 nao anda sozinho: ao chegar ao fim, tocaria de novo a cada quadro e tremeria
		player.play(next[0], CALM_FADE if calm else FADE, 1.0 if next.size() == 2 else 0.0)
		if fresh and calm:
			# Cada um no seu passo: um grupo que aparece junto nao anda em coro
			player.seek(randf() * player.current_animation_length)
	elif next.size() == 2 and Characters.AFTER.has(actor.clip) and player.current_animation == "" \
			and player.has_animation(Characters.AFTER[actor.clip]):
		player.play(Characters.AFTER[actor.clip], FADE)
	if next.size() > 2:
		_follow(actor, object.anim_frame, fraction, changed)

	if actor.model_id != object.model_id:
		actor.model_id = object.model_id
		var bodies: Dictionary = _info.get("bodies", {})
		for body: StringName in bodies:
			if actor.bodies.has(body):
				actor.bodies[body].visible = object.model_id in bodies[body]
	if _id == &"goomba":
		_blink(actor, object, delta)


## Poe a animacao no quadro em que a do SM64 esta, mesmo quando ela volta para tras.
func _follow(actor: Actor, frame: int, fraction: float, changed: bool) -> void:
	var tick := Engine.get_physics_frames()
	if changed:
		actor.frames = Vector2(frame, frame)
	elif tick != actor.tick:
		# Recomecou: nao passa por todos os quadros de tras para a frente
		var jumped := absf(frame - actor.frames.y) > 4.0
		actor.frames = Vector2(maxf(frame - 1.0, 0.0) if jumped else actor.frames.y, frame)
	actor.tick = tick
	var player := actor.players[0]
	player.seek(minf(lerpf(actor.frames.x, actor.frames.y, fraction) / 30.0, player.current_animation_length - 0.001))


func _blink(actor: Actor, object: Dictionary, delta: float) -> void:
	actor.blink -= delta
	if actor.blink < -0.12:
		actor.blink = randf_range(1.5, 4.0)
	var closed: bool = actor.blink < 0.0 or object.action >= 100
	actor.bodies[&"EyeClosed"].visible = closed
	actor.bodies[&"EyeOpen"].visible = not closed
	actor.bodies[&"Pupil"].visible = not closed


## So a aparencia, fora do jogo: para ShaderWarmUp.
func make_sample() -> Node3D:
	var root := _instantiate()
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		CharacterMaterials.prepare(mesh)
	return root


func _instantiate() -> Node3D:
	if _scene == null:
		_scene = load(GameFiles.model(_info.model))
	var root: Node3D = _scene.instantiate()
	if _info.has("attached") and is_available(_info.attached[0]):
		var extra: Node3D = (load(GameFiles.model(_info.attached[0])) as PackedScene).instantiate()
		extra.position = _info.attached[1]
		root.add_child(extra)
		(extra.find_children("*", "AnimationPlayer")[0] as AnimationPlayer).play(_info.attached[2])
	return root


func _take() -> Actor:
	var actor: Actor = _free.pop_back()
	if actor == null:
		actor = Actor.new()
		actor.root = _instantiate()
		actor.players.assign(actor.root.find_children("*", "AnimationPlayer", true, false))
		for mesh: MeshInstance3D in actor.root.find_children("*", "MeshInstance3D", true, false):
			CharacterMaterials.prepare(mesh)
			actor.bodies[mesh.name] = mesh
		add_child(actor.root)
	actor.root.show()
	for player in actor.players:
		player.active = true
		if player.has_animation(&"Wait"):
			AnimationBase.apply(player, &"Wait")
	if _info.has("make"):
		_info.make.call(actor.players[0])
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
