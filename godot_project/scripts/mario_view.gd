class_name MarioView
extends Node3D
## Mario do Odyssey, animado conforme o estado que o core informa. Nada aqui
## influencia a simulacao.

const MODEL_PATH := "res://assets/smo/mario.glb"
## O Mario do Odyssey tem 1,53 m; o do SM64, 1,60 m (100 unidades = 1 m).
const MODEL_SCALE := 1.05

# Bits de m->flags (include/sm64.h)
const FLAG_VANISH_CAP := 1 << 1
const FLAG_METAL_CAP := 1 << 2
const FLAG_WING_CAP := 1 << 3
const FLAG_CAP_ON_HEAD := 1 << 4

## Pontos do BlendSpace1D de andar: [animacao, m/s em que o pe nao desliza]
const GAITS: Array[Array] = [[&"Walk", 1.15], [&"Run", 9.9], [&"DashFast", 14.7]]
const ACTION_FLYING := 0x10880899
const MIN_MOVE_SPEED := 0.4
## Com menos ticks que isto o jogo nao pisca (mario.c); as regras das partidas
## protegem o Mario assim, sem o pisca.
const BLINK_FROM := 3

## Ossos que seguram o que o Mario carrega; o resto continua andando
const CARRY_BONES: Array[String] = ["Shoulder", "Arm", "Hand", "Spine2"]

const BLINK_SECONDS := 0.1

var model: Node3D
## Indice em PlayerColors; pode mudar a qualquer momento.
var costume := PlayerColors.RED:
	set(value):
		if value != costume:
			costume = value
			_update_outfit()
## O traje de Mario 64 do Odyssey, no lugar da cor.
var retro := false:
	set(value):
		if value != retro:
			retro = value
			_update_outfit()

var _shadow := BlobShadow.new()
var _wings := CapWings.new()
var _player: AnimationPlayer
var _tree: AnimationTree
var _transition: AnimationNodeTransition
var _meshes: Dictionary[StringName, MeshInstance3D] = {}
var _strides := PackedFloat32Array()
## As pecas de mario.glb que o traje troca: nome -> [malha, skin]
var _original_parts: Dictionary[StringName, Array] = {}
## As que o traje de agora nao tem
var _absent: Array[StringName] = []
## [modelo, metal, invisivel] que esta vestido
var _outfit := []

var _entry := {}
var _entry_time := 0.0
var _clip := &""
var _offset := Vector3.ZERO
var _turn := 0.0
var _speed := 0.0
var _action := 0
var _carry := 0.0
var _invincible := 0
var _flags := -1
var _blink_timer := 2.0


func _ready() -> void:
	_shadow.top_level = true
	add_child(_shadow)
	if not ResourceLoader.exists(MODEL_PATH):
		push_warning("mario.glb nao existe; rode tools/convert_smo_assets.ps1")
		return
	model = (load(MODEL_PATH) as PackedScene).instantiate()
	model.scale = Vector3.ONE * MODEL_SCALE
	add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		_meshes[mesh.name] = mesh
		CharacterMaterials.prepare(mesh)
	_player = model.find_children("*", "AnimationPlayer")[0]
	_wings.attach(model.find_children("*", "Skeleton3D")[0], _meshes[&"Cap"])
	_build_tree()
	# Nos menus nao ha ticks: comeca de bone, com o cabelo que cabe embaixo dele
	_flags = FLAG_CAP_ON_HEAD
	_update_outfit()
	_update_cap()


func has_clip(clip: StringName) -> bool:
	return _player != null and _player.has_animation(clip)


func get_clip() -> StringName:
	return _clip


## Le o estado do tick atual.
func tick(mario: Dictionary) -> void:
	_shadow.tick(mario)
	if model == null:
		return
	_action = mario.action
	_speed = absf(mario.forward_velocity)
	_invincible = mario.invincibility_timer
	if _flags != mario.flags:
		_flags = mario.flags
		_update_outfit()
		_update_cap()
	retro = mario.get("retro", retro)

	var entry := MarioAnimations.find(mario.action, mario.anim_id)
	if entry != _entry:
		_entry_time = 0.0
	_entry = entry
	_play(entry)


func animate(delta: float) -> void:
	_shadow.follow(global_position)
	if model == null:
		return
	_entry_time += delta
	# Pisca enquanto esta invencivel, como no jogo
	model.visible = _invincible < BLINK_FROM or Engine.get_process_frames() / 4 % 2 == 0

	var offset: Vector3 = _entry.get("offset", Vector3.ZERO)
	var turn := deg_to_rad(_entry.get("turn", 0.0))
	var speed := _speed
	if _entry.has("path"):
		var path: Array = _entry.path
		offset = path[0].lerp(path[1], minf(_entry_time / path[2], 1.0))
		speed = path[0].distance_to(path[1]) / path[2] if _entry_time < path[2] else 0.0
		_offset = offset
		_turn = turn
	var weight := 1.0 - exp(-delta * 3.0 / _entry.get("fade", MarioAnimations.DEFAULT_FADE))
	_offset = _offset.lerp(offset, weight)
	_turn = lerp_angle(_turn, turn, weight)
	model.position = _offset
	model.rotation.y = _turn

	_carry = move_toward(_carry, 1.0 if _entry.get("carry", false) else 0.0, delta * 8.0)
	_tree["parameters/carry/blend_amount"] = _carry
	_update_move(speed)
	_wings.animate(delta, _action == ACTION_FLYING)
	_blink_timer -= delta
	if _blink_timer < -BLINK_SECONDS:
		_blink_timer = randf_range(2.0, 5.0)
	_update_eyes(_blink_timer < 0.0 or _entry.get("eyes", &"") == &"closed")


# Animacao

## move ─ carry (bracos) ─┐
## clipes ────────────────┴─ state (cross-fade) ─ speed ─ saida
func _build_tree() -> void:
	var root := AnimationNodeBlendTree.new()
	var gaits := AnimationNodeBlendSpace1D.new()
	gaits.min_space = 0.0
	gaits.max_space = GAITS[-1][1]
	gaits.sync = true
	for gait in GAITS:
		var animation := _player.get_animation(gait[0])
		# Todas com um passo completo por segundo, para os pes nao se desencontrarem
		var node := _animation_node(gait[0])
		node.use_custom_timeline = true
		node.timeline_length = 1.0
		node.stretch_time_scale = true
		node.loop_mode = Animation.LOOP_LINEAR
		gaits.add_blend_point(node, gait[1], -1, gait[0])
		_strides.append(gait[1] * animation.length)

	_transition = AnimationNodeTransition.new()
	var clips := MarioAnimations.get_clips()
	_transition.input_count = clips.size() + 1
	root.add_node(&"gaits", gaits)
	root.add_node(&"move", AnimationNodeTimeScale.new())
	root.add_node(&"state", _transition)
	root.add_node(&"speed", AnimationNodeTimeScale.new())
	root.connect_node(&"move", 0, &"gaits")
	var carry := AnimationNodeBlend2.new()
	carry.filter_enabled = true
	var pose := _player.get_animation(&"CarryFront")
	for track in pose.get_track_count():
		var path := pose.track_get_path(track)
		var bone := path.get_concatenated_subnames()
		if CARRY_BONES.any(func(prefix: String) -> bool: return bone.begins_with(prefix)):
			carry.set_filter_path(path, true)
	root.add_node(&"carry", carry)
	root.add_node(&"carry_pose", _animation_node(&"CarryFront"))
	root.connect_node(&"carry", 0, &"move")
	root.connect_node(&"carry", 1, &"carry_pose")
	_transition.set_input_name(0, String(MarioAnimations.MOVE))
	root.connect_node(&"state", 0, &"carry")
	for i in clips.size():
		if not _player.has_animation(clips[i]):
			push_error("animacao %s nao existe em mario.glb" % clips[i])
			clips[i] = &"Wait"
		var node_name := StringName("clip_%d" % i)
		root.add_node(node_name, _animation_node(clips[i]))
		_transition.set_input_name(i + 1, String(clips[i]))
		root.connect_node(&"state", i + 1, node_name)
	root.connect_node(&"speed", 0, &"state")
	root.connect_node(&"output", 0, &"speed")

	_tree = AnimationTree.new()
	_tree.tree_root = root
	_tree.anim_player = NodePath("../" + String(model.get_path_to(_player)))
	model.add_child(_tree)
	_tree.active = true


func _animation_node(clip: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	return node


func _play(entry: Dictionary) -> void:
	var clip: StringName = entry.clip
	_tree["parameters/speed/scale"] = entry.get("speed", 1.0)
	if clip == _clip:
		return
	_clip = clip
	_transition.xfade_time = entry.get("fade", MarioAnimations.DEFAULT_FADE)
	_tree["parameters/state/transition_request"] = String(clip)


## Mistura andar e correr e ajusta o passo para o pe acompanhar o chao.
func _update_move(speed: float) -> void:
	speed = clampf(speed, MIN_MOVE_SPEED, GAITS[-1][1])
	var stride := _strides[-1]
	for i in GAITS.size() - 1:
		if speed <= GAITS[i + 1][1]:
			var weight := clampf(inverse_lerp(GAITS[i][1], GAITS[i + 1][1], speed), 0.0, 1.0)
			stride = lerpf(_strides[i], _strides[i + 1], weight)
			break
	_tree["parameters/gaits/blend_position"] = speed
	_tree["parameters/move/scale"] = speed / stride


# Aparencia

## Os bones de metal e invisivel vencem a cor e o traje de Mario 64, que voltam quando
## o efeito acaba. O Mario invisivel e o original, sem o bone, como no Odyssey.
func _update_outfit() -> void:
	if model == null:
		return
	var metal := _flags & FLAG_METAL_CAP != 0
	var vanish := _flags & FLAG_VANISH_CAP != 0
	var path := PlayerColors.METAL_MODEL if metal else "" if vanish else PlayerColors.RETRO_MODEL if retro \
			else PlayerColors.MODELS[costume]
	if path in [PlayerColors.METAL_MODEL, PlayerColors.RETRO_MODEL] and not ResourceLoader.exists(path):
		path = PlayerColors.MODELS[costume]
	var wanted := [path, metal, vanish]
	if wanted == _outfit:
		return
	_outfit = wanted
	_wear(path)
	for mesh: MeshInstance3D in _meshes.values():
		mesh.material_override = CharacterMaterials.get_vanish(mesh.mesh) if vanish else CharacterMaterials.get_metal() if metal else null
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if vanish else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		CharacterMaterials.fade_near(mesh.mesh)
	_update_cap()
	_update_eyes(false)


## Os trajes tem o esqueleto do Mario; so a malha e os materiais mudam.
func _wear(path: String) -> void:
	for part in _original_parts:
		if _original_parts[part].is_empty():
			_meshes[part].free()
			_meshes.erase(part)
		else:
			_dress(part, _original_parts[part][0], _original_parts[part][1])
	_original_parts.clear()
	_absent.clear()
	if path == "":
		return
	if not ResourceLoader.exists(path) or OS.get_cmdline_user_args().has("--no-costumes"):
		for part: StringName in [&"Body", &"Cap"]:
			_original_parts[part] = [_meshes[part].mesh, _meshes[part].skin]
			_meshes[part].mesh = CharacterMaterials.get_recolored(_meshes[part], PlayerColors.COLORS[costume])
		return
	var scene := (load(path) as PackedScene).instantiate()
	if scene.find_child("Face") != null:
		# Um corpo inteiro: o que ele nao tem, como o bigode, nao aparece
		_absent.assign(_meshes.keys().filter(func(part: StringName) -> bool: return scene.find_child(part) == null))
	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D"):
		if mesh.name in _meshes:
			_original_parts[mesh.name] = [_meshes[mesh.name].mesh, _meshes[mesh.name].skin]
		else:
			# As luvas do Waluigi tem uma textura para cada mao
			_original_parts[mesh.name] = []
			_meshes[mesh.name] = _meshes[&"Hands"].duplicate()
			_meshes[mesh.name].name = mesh.name
			_meshes[&"Hands"].get_parent().add_child(_meshes[mesh.name])
		_dress(mesh.name, mesh.mesh, mesh.skin)
		CharacterMaterials.prepare(_meshes[mesh.name])
	scene.free()


func _dress(part: StringName, mesh: Mesh, skin: Skin) -> void:
	_meshes[part].mesh = mesh
	_meshes[part].skin = skin


## Toca uma animacao fora do jogo, como nos menus.
func show_clip(clip: StringName) -> void:
	if model != null:
		_entry = {clip = clip}
		_play(_entry)


func _update_eyes(closed: bool) -> void:
	_show(&"EyelidClosed", closed)
	_show(&"Eyelid", not closed)
	_show(&"Pupil", not closed)


func _update_cap() -> void:
	var on_head := _flags & FLAG_CAP_ON_HEAD != 0
	var bare := not on_head or _flags & FLAG_VANISH_CAP != 0
	_show(&"Cap", not bare)
	_show(&"Hair", not bare)
	_show(&"HairNoCap", bare)
	for part: StringName in [&"Eyeball", &"Mustache"]:
		_show(part, true)
	_wings.visible = on_head and _flags & FLAG_WING_CAP != 0


func _show(part: StringName, shown: bool) -> void:
	_meshes[part].visible = shown and part not in _absent
