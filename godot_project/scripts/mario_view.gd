class_name MarioView
extends Node3D
## O personagem do jogador, no visual do Odyssey, animado conforme o estado que o core
## informa. Nada aqui influencia a simulacao.

## O Mario do Odyssey tem 1,53 m; o do SM64, 1,60 m (100 unidades = 1 m).
const MODEL_SCALE := 1.05

# Bits de m->flags (include/sm64.h)
const FLAG_VANISH_CAP := 1 << 1
const FLAG_METAL_CAP := 1 << 2
const FLAG_WING_CAP := 1 << 3
const FLAG_CAP_ON_HEAD := 1 << 4

## Pontos do BlendSpace1D de andar: [animacao, m/s em que ela aparece inteira, m/s em que o
## pe nao desliza]. O SM64 corre no maximo a 9,6 m/s; ali o Mario ja vai com os bracos para
## tras, como o do Odyssey em disparada.
const GAITS: Array[Array] = [[&"Walk", 1.15, 1.15], [&"Run", 5.0, 9.9], [&"DashFast", 8.2, 14.7]]
## Quanto acelerar as passadas largas da corrida, para parecerem com as do Odyssey
const RUN_HASTE := 1.25
const ACTION_FLYING := 0x10880899
## Nos teleportes dentro da fase ele some aos poucos e reaparece assim no destino
const ACTION_FADE_OUT := 0x00001336
const ACTION_FADE_IN := 0x00001337
## Por segundo: o jogo soma 8 de 255 a cada tick
const FADE_SPEED := 8.0 * 30.0 / 255.0
const VANISH_SOLID := 0.3
const MIN_MOVE_SPEED := 0.4
## Com menos ticks que isto o jogo nao pisca (mario.c); as regras das partidas
## protegem o Mario assim, sem o pisca.
const BLINK_FROM := 3

## Ossos que seguram o que o Mario carrega; o resto continua andando
const CARRY_BONES: Array[String] = ["Shoulder", "Arm", "Hand", "Spine2"]

const BLINK_SECONDS := 0.1
## A boca do Yoshi na pose de descanso
const MOUTH := Vector3(0, 1.08, 0.16)
const CLASSIC_MOUTH := Vector3(0, 1.36, 0.42)

var model: Node3D
## Indice em Heroes; pode mudar a qualquer momento.
var hero := Heroes.MARIO:
	set(value):
		if value != hero and Heroes.exists(value):
			hero = value
			if is_node_ready():
				_build_model()
## Indice em PlayerColors; pode mudar a qualquer momento.
var costume := PlayerColors.RED:
	set(value):
		if value != costume:
			costume = value
			_update_outfit()
## A versao de Mario 64 do personagem, no lugar da cor.
var retro := false:
	set(value):
		if value != retro:
			retro = value
			_update_outfit()

var _shadow := BlobShadow.new()
var _wings: CapWings
## Vestido como no Mario 64
var _classic := false
var _cappy := CappyView.new()
var _tongue := TongueView.new()
var _skeleton: Skeleton3D
## Onde o Cappy esta neste tick, ou {} na cabeca, e o que aparece no lugar do Mario
var _cap := {}
var _look := {}
var _player: AnimationPlayer
var _tree: AnimationTree
var _transition: AnimationNodeTransition
var _meshes: Dictionary[StringName, MeshInstance3D] = {}
var _strides := PackedFloat32Array()
var _modern := false
## As pecas de mario.glb que o traje troca: nome -> [malha, skin]
var _original_parts: Dictionary[StringName, Array] = {}
## As que o traje de agora nao tem
var _absent: Array[StringName] = []
## [modelo, metal, invisivel] que esta vestido
var _outfit := []

var _entry := {}
var _entry_time := 0.0
var _clip := &""
## Quanto da animacao ja passou, e se ela ja deu lugar a seguinte
var _clip_time := 0.0
var _finished := false
var _anim_id := -1
var _anim_frame := 0
var _offset := Vector3.ZERO
var _speed := 0.0
var _action := 0
var _carry := 0.0
var _invincible := 0
var _flags := -1
## Quanto do Mario se ve: 1 fora dos teleportes
var _solid := 1.0
var _blink_timer := 2.0
## Fica na memoria: reler o arquivo a cada Mario travaria quando um amigo chega
static var _scenes: Dictionary[int, PackedScene] = {}


func _ready() -> void:
	_shadow.top_level = true
	add_child(_shadow)
	add_child(_cappy)
	add_child(_tongue)
	if Heroes.exists(hero):
		_build_model()
	else:
		push_warning("o modelo do Mario nao existe; rode tools/convert_smo_assets.ps1")


## Monta o personagem de agora no lugar do anterior.
func _build_model() -> void:
	if model != null:
		model.free()
	_meshes.clear()
	_original_parts.clear()
	_absent.clear()
	_outfit.clear()
	_strides.clear()
	_entry = {}
	_clip = &""
	_finished = false
	if hero not in _scenes:
		_scenes[hero] = load(Heroes.get_model(hero))
	model = _scenes[hero].instantiate()
	model.scale = Vector3.ONE * Heroes.SCALES[hero]
	add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D"):
		_meshes[mesh.name] = mesh
		CharacterMaterials.prepare(mesh)
	_player = model.find_children("*", "AnimationPlayer")[0]
	_skeleton = model.find_children("*", "Skeleton3D")[0]
	_wings = null
	_fit(false)
	AnimationBase.apply(_player, &"Wait")
	for clip in MarioAnimations.STARTS:
		AnimationBase.trim(_player, clip, MarioAnimations.STARTS[clip])
	AnimationBase.add_ending(_player, &"Fall", MarioAnimations.FALLING, MarioAnimations.FALLING_FROM)
	_build_tree()
	# Nos menus nao ha ticks: comeca de bone, com o cabelo que cabe embaixo dele
	_flags = FLAG_CAP_ON_HEAD
	_update_outfit()
	_update_cap()


func has_clip(clip: StringName) -> bool:
	return _player != null and _player.has_animation(clip)


func get_clip() -> StringName:
	return _clip


func get_clip_time() -> float:
	return _clip_time


## Le o estado do tick atual.
func tick(mario: Dictionary) -> void:
	_shadow.tick(mario)
	if model == null:
		return
	if mario.action == ACTION_FADE_IN and _action != ACTION_FADE_IN:
		_solid = 0.0
	_action = mario.action
	_speed = absf(mario.forward_velocity)
	_invincible = mario.invincibility_timer
	var returned: bool = not _cap.is_empty() and mario.get("cap", {}).is_empty()
	var is_capped := _cap.is_empty()
	_cap = mario.get("cap", {})
	_look = mario.get("look", {})
	_shadow.visible = _look.is_empty()
	var modern: bool = mario.get("modern", false)
	if _flags != mario.flags or is_capped != _cap.is_empty() or modern != _modern:
		_flags = mario.flags
		_modern = modern
		_update_outfit()
		_update_cap()
	retro = mario.get("retro", retro)

	var entry := MarioAnimations.find(mario.action, mario.anim_id, mario.get("modern", false), mario.get("throw", 0))
	var own := MarioAnimations.find_own(hero, mario)
	if own:
		entry = own
	var rolling: bool = entry.get("rolling", false)
	if rolling and _clip == &"Rolling":
		entry = _entry # Pousou rolando: continua, sem se encolher de novo
	if returned and entry.clip == &"Wait":
		_start_special(MarioAnimations.SWALLOW if hero == Heroes.YOSHI else MarioAnimations.CATCH)
	if entry.clip == &"Fall" and _entry_time < _entry.get("linger", 0.0) \
			or _entry in [MarioAnimations.CATCH, MarioAnimations.SWALLOW] and entry.clip == &"Wait":
		return
	# O SM64 pode recomecar a mesma animacao, como em dois golpes seguidos
	var again: bool = mario.anim_id == _anim_id and mario.anim_frame < _anim_frame - 1 and not _loops(entry.clip) and not rolling
	_anim_id = mario.anim_id
	_anim_frame = mario.anim_frame
	if entry != _entry or again:
		_entry_time = 0.0
		_finished = false
		_entry = entry
		_play(entry.clip, entry.get("fade", MarioAnimations.DEFAULT_FADE), entry.get("speed", 1.0), again)


## Uma animacao que nao vem do estado do Mario, mas do que acabou de acontecer.
func _start_special(entry: Dictionary) -> void:
	_entry = entry
	_entry_time = 0.0
	_finished = false
	_play(entry.clip, entry.fade, 1.0, true)


## cap: onde o Cappy esta neste quadro
func animate(delta: float, cap := {}) -> void:
	_shadow.follow(global_position)
	if model == null:
		return
	_fade(delta)
	_entry_time += delta
	if cap.is_empty():
		cap = _cap
	if hero != Heroes.YOSHI:
		_cappy.update(cap, _meshes[&"Cap"], delta)
	# Pisca enquanto esta invencivel, como no jogo
	model.visible = _look.is_empty() and (_invincible < BLINK_FROM or Engine.get_process_frames() / 4 % 2 == 0)

	_clip_time += delta * _entry.get("speed", 1.0)
	if not _finished and not _loops(_clip) and _clip_time > _get_length(_clip) - MarioAnimations.NEXT_FADE * 0.5:
		var next := MarioAnimations.get_next(_entry, _clip, _action, _speed)
		if next != MarioAnimations.HOLD:
			# Numa queda longa, o comeco dela ainda da lugar ao laco
			_finished = next != &"Fall"
			_play(next, MarioAnimations.NEXT_FADE)

	var offset: Vector3 = _entry.get("offset", Vector3.ZERO)
	var weight := 1.0 - exp(-delta * 3.0 / _entry.get("fade", MarioAnimations.DEFAULT_FADE))
	_offset = _offset.lerp(offset, weight)
	model.position = _offset
	if hero == Heroes.YOSHI:
		var mouth := _get_mouth()
		_tongue.update(mouth, cap.position if cap else mouth)

	_carry = move_toward(_carry, 1.0 if _entry.get("carry", false) else 0.0, delta * 8.0)
	_tree["parameters/carry/blend_amount"] = _carry
	_update_move(_speed)
	if _entry.get("rolling", false):
		_tree["parameters/speed/scale"] = MarioAnimations.get_roll_rate(_speed)
	_wings.animate(delta, _action == ACTION_FLYING)
	_blink_timer -= delta
	if _blink_timer < -BLINK_SECONDS:
		_blink_timer = randf_range(2.0, 5.0)
	_update_eyes(_blink_timer < 0.0 or _entry_time > _entry.get("eyes", INF))


## A boca do Yoshi, onde a lingua comeca
func _get_mouth() -> Vector3:
	var bone := _skeleton.find_bone(&"Mouth")
	var place := _skeleton.get_bone_global_rest(bone).affine_inverse() * (CLASSIC_MOUTH if _classic else MOUTH)
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(bone) * place


func _fade(delta: float) -> void:
	var before := _solid
	if _action == ACTION_FADE_OUT:
		_solid = move_toward(_solid, 0.0, delta * FADE_SPEED)
	elif _action == ACTION_FADE_IN:
		_solid = move_toward(_solid, 1.0, delta * FADE_SPEED)
	else:
		_solid = 1.0
	if _solid == before:
		return
	_shadow.solid = _solid
	_wings.set_solid(_solid)
	if (_solid < 1.0) != (before < 1.0):
		_update_materials()
	for mesh: MeshInstance3D in _meshes.values():
		_show_solid(mesh)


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
		_strides.append(gait[2] * animation.length * Heroes.STRIDES[hero])

	_transition = AnimationNodeTransition.new()
	var clips := MarioAnimations.get_clips(hero)
	_transition.input_count = clips.size() + 1
	_transition.allow_transition_to_self = true
	# Sem curva, um quadro mais longo que o fim da transicao extrapola a pose; a curva a limita
	var ease_curve := Curve.new()
	ease_curve.add_point(Vector2.ZERO)
	ease_curve.add_point(Vector2.ONE)
	_transition.xfade_curve = ease_curve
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
	for table: Array in [MarioAnimations.BY_ACTION.values(), MarioAnimations.MODERN.values(), MarioAnimations.BY_ANIM.values(),
			[MarioAnimations.FLUTTER]]:
		for entry: Variant in table:
			if entry is Dictionary and entry.get("loop", false) and _player.has_animation(entry.clip):
				_player.get_animation(entry.clip).loop_mode = Animation.LOOP_LINEAR
	for i in clips.size():
		if not _player.has_animation(clips[i]):
			push_error("animacao %s nao existe em %s.glb" % [clips[i], Heroes.MODELS[hero]])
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


func _play(clip: StringName, fade: float, speed := 1.0, restart := false) -> void:
	_tree["parameters/speed/scale"] = speed
	if clip == _clip and not restart:
		return
	_clip = clip
	_clip_time = 0.0
	_transition.xfade_time = fade
	_tree["parameters/state/transition_request"] = String(clip)


func _loops(clip: StringName) -> bool:
	return not _player.has_animation(clip) or _player.get_animation(clip).loop_mode != Animation.LOOP_NONE


func _get_length(clip: StringName) -> float:
	return _player.get_animation(clip).length


## Mistura andar e correr e ajusta o passo para o pe acompanhar o chao.
func _update_move(speed: float) -> void:
	speed = maxf(speed, MIN_MOVE_SPEED)
	var stride := _strides[-1]
	for i in GAITS.size() - 1:
		if speed <= GAITS[i + 1][1]:
			var weight := clampf(inverse_lerp(GAITS[i][1], GAITS[i + 1][1], speed), 0.0, 1.0)
			stride = lerpf(_strides[i], _strides[i + 1], weight)
			break
	_tree["parameters/gaits/blend_position"] = minf(speed, GAITS[-1][1])
	var haste := remap(clampf(speed, GAITS[0][1], GAITS[-1][1]), GAITS[0][1], GAITS[-1][1], 1.0, RUN_HASTE)
	_tree["parameters/move/scale"] = speed / stride * haste


# Aparencia

## Os bones de metal e invisivel vencem a cor e o traje de Mario 64, que voltam quando
## o efeito acaba. O Mario invisivel e o original, sem o bone, como no Odyssey. Nos outros,
## so o material muda.
func _update_outfit() -> void:
	if model == null:
		return
	var metal := _flags & FLAG_METAL_CAP != 0
	var vanish := _flags & FLAG_VANISH_CAP != 0
	var path := Heroes.get_outfit(hero, costume)
	if hero == Heroes.MARIO:
		var special := PlayerColors.METAL_MODEL if metal else "" if vanish else Heroes.get_classic(hero) if retro else path
		if special == "" or ResourceLoader.exists(special):
			path = special
	elif retro and ResourceLoader.exists(Heroes.get_classic(hero)):
		path = Heroes.get_classic(hero)
	var wanted := [path, metal, vanish]
	if wanted == _outfit:
		return
	_outfit = wanted
	_wear(path)
	if _classic != (path == Heroes.get_classic(hero)):
		_fit(not _classic)
	_update_materials()
	for mesh: MeshInstance3D in _meshes.values():
		CharacterMaterials.fade_near(mesh.mesh)
	_update_cap()
	_update_eyes(false)


## O bone e as asas ficam em outro lugar no traje do Mario 64.
func _fit(classic: bool) -> void:
	if _wings != null:
		_wings.free()
	_wings = CapWings.new()
	_wings.attach(_skeleton, Heroes.get_wings(hero, classic))
	_cappy.dress(hero, classic)
	_classic = classic


func _update_materials() -> void:
	var metal := _flags & FLAG_METAL_CAP != 0
	var see_through := _flags & FLAG_VANISH_CAP != 0 or _solid < 1.0
	for mesh: MeshInstance3D in _meshes.values():
		mesh.material_override = CharacterMaterials.get_metal() if metal \
				else CharacterMaterials.get_vanish(mesh.mesh) if see_through else null
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if see_through else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_show_solid(mesh)


## Se o personagem esta com a propria aparencia, sem o efeito de um bone.
func is_plain() -> bool:
	return model != null and _flags & (FLAG_METAL_CAP | FLAG_VANISH_CAP) == 0 and not _outfit.is_empty()


## As pecas que o traje de agora tem.
func get_parts() -> Array[MeshInstance3D]:
	var parts: Array[MeshInstance3D] = []
	for part in _meshes:
		if part not in _absent:
			parts.append(_meshes[part])
	return parts


func _show_solid(mesh: MeshInstance3D) -> void:
	mesh.transparency = 1.0 - _solid if _flags & FLAG_METAL_CAP else 0.0
	mesh.set_instance_shader_parameter(&"solid", _solid * (VANISH_SOLID if _flags & FLAG_VANISH_CAP else 1.0))


## Os trajes tem o esqueleto do Mario; so a malha e os materiais mudam.
func _wear(path: String) -> void:
	for part in _original_parts:
		if _original_parts[part].is_empty():
			_meshes[part].free()
			_meshes.erase(part)
		else:
			_dress(part, _original_parts[part][0], _original_parts[part][1])
	_original_parts.clear()
	for part in _absent:
		_meshes[part].visible = true
	_absent.clear()
	if path == "":
		return
	if not ResourceLoader.exists(path) or OS.get_cmdline_user_args().has("--no-costumes"):
		for part: StringName in [&"Body", &"Cap"]:
			if part not in _meshes:
				continue
			_original_parts[part] = [_meshes[part].mesh, _meshes[part].skin]
			_meshes[part].mesh = CharacterMaterials.get_recolored(_meshes[part], PlayerColors.COLORS[costume])
		return
	var scene := (load(path) as PackedScene).instantiate()
	if path == PlayerColors.METAL_MODEL or path == Heroes.get_classic(hero):
		# Um corpo inteiro: o que ele nao tem, como o bigode, nao aparece
		_absent.assign(_meshes.keys().filter(func(part: StringName) -> bool: return scene.find_child(part) == null))
		for part in _absent:
			_meshes[part].visible = false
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


## Para ShaderWarmUp: tudo o que ele pode mostrar, ao mesmo tempo.
func show_everything() -> void:
	if model == null:
		return
	if &"Cap" in _meshes:
		_cappy.update({state = 0, yaw = 0.0, position = global_position}, _meshes[&"Cap"], 0.0)
	for node: Node3D in find_children("*", "Node3D", true, false):
		node.show()
		if node.top_level:
			node.global_position = global_position


## Toca uma animacao fora do jogo, como nos menus.
func show_clip(clip: StringName) -> void:
	if model != null:
		_entry = {clip = clip}
		_play(clip, MarioAnimations.DEFAULT_FADE)


func _update_eyes(closed: bool) -> void:
	_show(&"EyelidClosed", closed)
	_show(&"Eyelid", not closed)
	_show(&"Pupil", not closed)


func _update_cap() -> void:
	var on_head := _flags & FLAG_CAP_ON_HEAD != 0 and _cap.is_empty()
	var bare := not on_head or _flags & FLAG_VANISH_CAP != 0
	# A Peach so troca a coroa pela Tiara onde ela serve de Cappy
	var crowned := hero == Heroes.PEACH and not _modern and not retro
	_show(&"Cap", not bare and not crowned)
	_show(&"Crown", not bare and crowned)
	_show(&"CrownGem", not bare and crowned)
	_show(&"Hair", not bare or &"HairNoCap" not in _meshes)
	_show(&"HairNoCap", bare)
	for part: StringName in [&"Eyeball", &"Mustache"]:
		_show(part, true)
	_wings.visible = on_head and _flags & FLAG_WING_CAP != 0


func _show(part: StringName, shown: bool) -> void:
	if part in _meshes:
		_meshes[part].visible = shown and part not in _absent
