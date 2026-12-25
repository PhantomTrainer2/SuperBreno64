class_name MarioView
extends Node3D
## Boneco provisorio e articulado do Mario. A pose vem so do estado que o core
## informa; nada aqui influencia a simulacao.

# Bits de m->action (include/sm64.h)
const GROUP_MASK := 0x1C0
const GROUP_SUBMERGED := 0x0C0
const FLAG_AIR := 1 << 11
const FLAG_SHORT_HITBOX := 1 << 15
const FLAG_SLIDE := 1 << 18
const FLAG_DIVING := 1 << 19
const FLAG_ON_POLE := 1 << 20
const FLAG_HANGING := 1 << 21
const FLAG_ATTACKING := 1 << 23
const ACT_GROUND_POUND := 0x008008A9
const ACT_BUTT_SLIDE := 0x00840452
# Bits de m->flags
const MARIO_CAP_ON_HEAD := 1 << 4

const RED := Color(0.82, 0.08, 0.08)
const BLUE := Color(0.1, 0.22, 0.75)
const SKIN := Color(0.96, 0.74, 0.55)
const BROWN := Color(0.3, 0.16, 0.08)
const WHITE := Color(0.95, 0.95, 0.95)
const YELLOW := Color(1.0, 0.8, 0.1)
const BLACK := Color(0.05, 0.05, 0.06)

const POSE_SPEED := 18.0

var _body: Node3D
var _torso: Node3D
var _cap: Node3D
var _arms: Array[Node3D] = []
var _legs: Array[Node3D] = []

var _action := 0
var _flags := 0
var _speed := 0.0
var _invincible := 0
var _stride := 0.0


func _ready() -> void:
	_body = _joint(self, Vector3(0, 0.55, 0))
	_torso = _joint(_body, Vector3.ZERO)
	_part(_torso, _capsule(0.27, 0.62), Vector3(0, 0.16, 0), RED)
	_part(_torso, _capsule(0.285, 0.58), Vector3(0, 0.07, 0), BLUE)
	for side: float in [-1.0, 1.0]:
		_part(_torso, _sphere(0.045), Vector3(0.13 * side, 0.17, 0.265), YELLOW)

	var head := _joint(_torso, Vector3(0, 0.68, 0))
	_part(head, _sphere(0.27), Vector3.ZERO, SKIN)
	_part(head, _sphere(0.085), Vector3(0, -0.02, 0.29), SKIN.darkened(0.08))
	_part(head, _capsule(0.045, 0.28), Vector3(0, -0.1, 0.25), BLACK, Vector3(0, 0, PI / 2.0))
	for side: float in [-1.0, 1.0]:
		_part(head, _sphere(0.055), Vector3(0.09 * side, 0.06, 0.235), WHITE)
		_part(head, _sphere(0.03), Vector3(0.09 * side, 0.06, 0.275), BLACK)
	_part(head, _sphere(0.265), Vector3(0, -0.01, -0.035), BROWN)

	# A aba aponta para a frente: e o que mostra para onde ele olha
	_cap = _joint(head, Vector3(0, 0.12, 0))
	var dome := _sphere(0.3)
	dome.height = 0.36
	_part(_cap, dome, Vector3(0, 0.06, -0.02), RED)
	var brim := CylinderMesh.new()
	brim.top_radius = 0.22
	brim.bottom_radius = 0.22
	brim.height = 0.04
	_part(_cap, brim, Vector3(0, 0.02, 0.23), RED.darkened(0.15))

	# Pivos no ombro e no quadril; os membros pendem em -Y
	for side: float in [1.0, -1.0]:
		var arm := _joint(_torso, Vector3(0.29 * side, 0.36, 0))
		_part(arm, _capsule(0.085, 0.42), Vector3(0, -0.17, 0), RED)
		_part(arm, _sphere(0.12), Vector3(0, -0.41, 0), WHITE)
		_arms.append(arm)
		var leg := _joint(_body, Vector3(0.14 * side, -0.12, 0))
		_part(leg, _capsule(0.11, 0.38), Vector3(0, -0.14, 0), BLUE)
		_part(leg, _sphere(0.13), Vector3(0, -0.33, 0.06), BROWN)
		_legs.append(leg)


## Le o estado do tick atual.
func tick(mario: Dictionary) -> void:
	_action = mario.action
	_flags = mario.flags
	_speed = mario.forward_velocity
	_invincible = mario.invincibility_timer


func animate(delta: float) -> void:
	_cap.visible = _flags & MARIO_CAP_ON_HEAD != 0
	# Pisca enquanto esta invencivel, como no jogo
	_body.visible = _invincible == 0 or Engine.get_process_frames() / 4 % 2 == 0

	# Alvos em radianos: X positivo leva o membro para tras, ou inclina para a frente
	var lean := 0.0
	var height := 0.55
	var crouch := 1.0
	var arms := Vector2(0.0, 0.0)
	var legs := Vector2(0.0, 0.0)
	var arm_spread := 0.15

	if _action & GROUP_MASK == GROUP_SUBMERGED:
		var stroke := sin(Time.get_ticks_msec() * 0.006)
		lean = 1.3
		arms = Vector2(-2.0 + stroke, -2.0 + stroke)
		legs = Vector2(stroke * 0.5, -stroke * 0.5)
		arm_spread = 0.6
	elif _action & (FLAG_ON_POLE | FLAG_HANGING):
		arms = Vector2(-2.9, -2.9)
		legs = Vector2(-0.3, 0.2)
	elif _action == ACT_GROUND_POUND:
		height = 0.5
		arms = Vector2(-1.2, -1.2)
		legs = Vector2(-1.5, -1.5)
	elif _action & FLAG_DIVING:
		lean = 1.4
		height = 0.35
		arms = Vector2(-2.9, -2.9)
	elif _action & FLAG_SLIDE:
		lean = -0.35
		height = 0.25
		arms = Vector2(0.6, 0.6)
		legs = Vector2(-1.4, -1.4)
	elif _action & FLAG_AIR:
		# Punho para cima, como no pulo do jogo
		arms = Vector2(-2.9, 0.6)
		legs = Vector2(-0.9, 0.5)
		arm_spread = 0.25
	elif _action & FLAG_SHORT_HITBOX:
		lean = 0.7
		height = 0.4
		crouch = 0.75
		arms = Vector2(-0.9, -0.9)
		legs = Vector2(-0.8, -0.8)
	else:
		_stride = wrapf(_stride + _speed * delta * 1.9, 0.0, TAU)
		var swing := sin(_stride) * clampf(absf(_speed) / 6.0, 0.0, 1.0)
		lean = clampf(_speed * 0.025, -0.2, 0.3)
		arms = Vector2(-swing, swing) * 0.9
		legs = Vector2(swing, -swing) * 0.9
		if _action & FLAG_ATTACKING:
			arms.x = -PI / 2.0

	var weight := 1.0 - exp(-POSE_SPEED * delta)
	_body.position.y = lerpf(_body.position.y, height, weight)
	_body.scale = _body.scale.lerp(Vector3(1.0, crouch, 1.0), weight)
	_body.rotation.x = lerp_angle(_body.rotation.x, lean if absf(lean) > 1.0 else 0.0, weight)
	_torso.rotation.x = lerp_angle(_torso.rotation.x, lean if absf(lean) <= 1.0 else 0.0, weight)
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		_arms[i].rotation.x = lerpf(_arms[i].rotation.x, arms[i], weight)
		_arms[i].rotation.z = lerpf(_arms[i].rotation.z, arm_spread * side, weight)
		_legs[i].rotation.x = lerpf(_legs[i].rotation.x, legs[i], weight)


func _joint(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = at
	parent.add_child(node)
	return node


func _part(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, color: Color, angles := Vector3.ZERO) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.7
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.rotation = angles
	parent.add_child(instance)


func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	return mesh


func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 20
	mesh.rings = 6
	return mesh
