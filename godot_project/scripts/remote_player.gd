class_name RemotePlayer
extends Node3D
## Outro jogador: o Mario na cor dele, animado como o local, a partir dos estados
## que chegam pela rede. Fica um pouco no passado para ter entre o que interpolar.

const TICKS_PER_SECOND := 30.0
## Atraso, em ticks: absorve a variacao da rede sem se notar.
const DELAY := 3.0
const MAX_SNAPSHOTS := 30
## Mais longe que isto por tick foi um teleporte, nao um movimento.
const MAX_STEP := 1.5
const MAX_TURN := 1.8
## O mesmo para a camera, que gira longe do Mario
const MAX_CAMERA_STEP := 3.0
const NAME_HEIGHT := 2.05
## Fora de cena: entrando em um quadro, ou pego no esconde-esconde
const HIDDEN_ACTIONS: Array[int] = [Versus.ACT_DISAPPEARED, 0x00001371] # e dentro do canhao

var mario := MarioView.new()

var _name := Label3D.new()
var _plate := MeshInstance3D.new()
var _snapshots: Array[Dictionary] = []
var _clock := 0.0


func setup(nickname: String, color: int) -> void:
	mario.costume = color
	add_child(mario)
	_name.text = nickname
	_name.font = UiStyle.get_theme().default_font
	_name.font_size = 72
	_name.pixel_size = 0.003
	_name.outline_size = 20
	_name.outline_modulate = Color(0.02, 0.02, 0.04, 0.9)
	_name.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name.render_priority = 2
	_name.outline_render_priority = 1
	_name.position.y = NAME_HEIGHT
	add_child(_name)

	var size := _name.font.get_string_size(nickname, HORIZONTAL_ALIGNMENT_LEFT, -1, _name.font_size) * _name.pixel_size
	var quad := QuadMesh.new()
	quad.size = Vector2(size.x + 0.22, 0.3)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/name_plate.gdshader")
	material.set_shader_parameter("color", PlayerColors.get_color(color))
	material.set_shader_parameter("size", quad.size)
	quad.material = material
	_plate.mesh = quad
	_plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plate.position.y = NAME_HEIGHT
	add_child(_plate)
	hide()


func add_state(state: Dictionary) -> void:
	_snapshots.append(state)
	if _snapshots.size() == 1:
		_clock = state.tick - DELAY
		mario.tick(state)
	elif _snapshots.size() > MAX_SNAPSHOTS:
		_snapshots.pop_front()


## O estado que esta na tela agora, ou {}.
func get_shown_state() -> Dictionary:
	return _snapshots[0] if _snapshots else {}


## O que aparece no lugar dele, para o core desenhar entre os objetos, ou {}.
func get_puppet(id: int) -> Dictionary:
	var state := get_shown_state()
	if not visible or state.is_empty() or state.look.is_empty():
		return {}
	var puppet: Dictionary = state.look.duplicate()
	puppet.id = id
	puppet.position = position
	puppet.yaw = atan2(basis.z.x, basis.z.z)
	return puppet


## A camera deste jogador agora: [Transform3D, fov], ou [].
func get_camera() -> Array:
	if _snapshots.is_empty() or not _snapshots[0].get("has_camera", false):
		return []
	var from := _snapshots[0]
	if _snapshots.size() > 1 and _snapshots[1].get("has_camera", false):
		var to := _snapshots[1]
		var ticks: float = to.tick - from.tick
		if from.camera.origin.distance_to(to.camera.origin) < MAX_CAMERA_STEP * ticks:
			var fraction := clampf((_clock - from.tick) / ticks, 0.0, 1.0)
			return [from.camera.interpolate_with(to.camera, fraction), lerpf(from.camera_fov, to.camera_fov, fraction)]
	return [from.camera, from.camera_fov]


## Se ele esta na mesma fase e na mesma area, mesmo que em outra sala.
func is_here(info: Dictionary) -> bool:
	var state := get_shown_state()
	return not state.is_empty() and state.valid and state.level_num == info.level_num and state.area_index == info.area_index


## O cacador nao pode achar ninguem pelo apelido.
func show_name(shown: bool) -> void:
	_name.visible = shown
	_plate.visible = shown


func animate(delta: float, info: Dictionary) -> void:
	if _snapshots.is_empty():
		return
	_advance_clock(delta)
	while _snapshots.size() > 1 and _snapshots[1].tick <= _clock:
		_snapshots.pop_front()
		mario.tick(_snapshots[0])

	var from := _snapshots[0]
	# Salas diferentes do castelo nao se enxergam: a geometria da outra nem e desenhada
	var same_room: bool = from.room == 0 or info.visible_room == 0 or from.room == info.visible_room
	visible = from.valid and from.level_num == info.level_num and from.area_index == info.area_index and same_room \
			and from.action not in HIDDEN_ACTIONS
	if not from.valid:
		return
	var place := from.model_position as Vector3
	var turn := from.rotation as Quaternion
	var cap: Dictionary = from.cap
	if _snapshots.size() > 1:
		var to := _snapshots[1]
		var ticks: float = to.tick - from.tick
		var fraction := clampf((_clock - from.tick) / ticks, 0.0, 1.0)
		if to.valid and to.level_num == from.level_num and to.area_index == from.area_index \
				and place.distance_to(to.model_position) < MAX_STEP * ticks:
			place = place.lerp(to.model_position, fraction)
			if cap and to.cap:
				cap = cap.duplicate()
				cap.position = from.cap.position.lerp(to.cap.position, fraction)
			# Numa virada ele troca de lado de uma vez, e a animacao mostra o giro
			turn = turn.slerp(to.rotation, fraction) if turn.angle_to(to.rotation) < MAX_TURN * ticks else to.rotation
	transform = Transform3D(Basis(turn), place)
	if visible:
		# As plaquinhas ficam de pe mesmo com o Mario deitado ou de cabeca para baixo
		_name.global_position = place + Vector3.UP * NAME_HEIGHT
		_plate.global_position = _name.global_position
		mario.animate(delta, cap)


## Segue o relogio de quem envia, acelerando ou freando de leve em vez de saltar.
func _advance_clock(delta: float) -> void:
	var newest: float = _snapshots[-1].tick
	var error := newest - DELAY - _clock
	if absf(error) > 20.0:
		_clock = newest - DELAY
	else:
		_clock += delta * TICKS_PER_SECOND * (1.0 + clampf(error * 0.08, -0.4, 0.4))
	_clock = minf(_clock, newest)
