class_name FreeCamera
extends RefCounted
## A camera solta de quem se esconde: voa pela fase para ver onde o cacador esta,
## enquanto o personagem espera parado. Anda por tick, como a do jogo, e o quadro interpola.

## Metros por segundo
const SPEED := 20.0
const LIFT_SPEED := 12.0
## Quanto da velocidade nova entra a cada tick, para nao arrancar nem parar de uma vez
const RESPONSE := 0.35
const MAX_PITCH := 1.5
## As fases cabem em 164 m de lado
const LIMIT := Vector3(110, 110, 110)
const FOV := 60.0

var active := false

var _yaw := 0.0
var _pitch := 0.0
var _velocity := Vector3.ZERO
var _position := Vector3.ZERO
var _previous := Transform3D()
var _current := Transform3D()


## Comeca de onde a camera do jogo esta.
func start(from: Transform3D) -> void:
	active = true
	var forward := -from.basis.z
	_yaw = atan2(-forward.x, -forward.z)
	_pitch = clampf(asin(clampf(forward.y, -1.0, 1.0)), -MAX_PITCH, MAX_PITCH)
	_velocity = Vector3.ZERO
	_position = from.origin
	_current = _get_pose()
	_previous = _current


func stop() -> void:
	active = false


## look em radianos, direita e cima; lift de -1 a 1.
func tick(stick: Vector2, look: Vector2, lift: float, delta: float) -> void:
	_previous = _current
	_yaw = wrapf(_yaw - look.x, -PI, PI)
	_pitch = clampf(_pitch + look.y, -MAX_PITCH, MAX_PITCH)
	var aim := Basis.from_euler(Vector3(_pitch, _yaw, 0))
	var wanted := aim * Vector3(stick.x, 0, -stick.y) * SPEED + Vector3.UP * lift * LIFT_SPEED
	_velocity = _velocity.lerp(wanted, RESPONSE)
	_position = (_position + _velocity * delta).clamp(-LIMIT, LIMIT)
	_current = _get_pose()


func get_pose(fraction: float) -> Transform3D:
	return _previous.interpolate_with(_current, fraction)


func _get_pose() -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(_pitch, _yaw, 0)), _position)
