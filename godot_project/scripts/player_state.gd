class_name PlayerState
## O que cada jogador conta aos outros a cada tick, em 82 bytes.

const SIZE := 82
const HAS_MARIO := 1
const HAS_FLOOR := 2
const RETRO := 4
## A estrela escolhida, de 0 a 6, nos bits acima dos de cima
const ACT_SHIFT := 4
## O core guarda coordenadas em 16 bits, ate 327 m; o core nao pode receber nada alem disso.
const MAX_COORDINATE := 327.0
const MAX_AREA := 7


static func encode(runtime: SM64Runtime, tick: int, retro := false) -> PackedByteArray:
	var info := runtime.get_level_info()
	var mario := runtime.get_mario()
	var bytes := PackedByteArray()
	bytes.resize(SIZE)
	bytes.encode_u32(0, tick)
	bytes.encode_u8(4, info.level_num)
	bytes.encode_s8(5, info.area_index)
	bytes.encode_u8(6, info.visible_room)
	if not mario.valid:
		return bytes
	bytes.encode_u8(7, HAS_MARIO | (HAS_FLOOR if mario.has_floor else 0) | (RETRO if retro else 0) \
			| (int(runtime.get_location().get("act", 0)) << ACT_SHIFT))
	var transform := runtime.get_mario_transform(1.0)
	var turn := transform.basis.get_rotation_quaternion()
	var rotation := Vector4(turn.x, turn.y, turn.z, turn.w)
	for i in 3:
		bytes.encode_float(8 + i * 4, transform.origin[i])
		bytes.encode_half(30 + i * 2, mario.velocity[i])
		bytes.encode_half(54 + i * 2, mario.floor_normal[i])
	for i in 4:
		bytes.encode_half(20 + i * 2, rotation[i])
	bytes.encode_half(28, mario.forward_velocity)
	bytes.encode_u32(36, mario.action)
	bytes.encode_s16(40, mario.anim_id)
	bytes.encode_s16(42, mario.anim_frame)
	bytes.encode_u32(44, mario.flags)
	bytes.encode_u8(48, clampi(mario.invincibility_timer, 0, 255))
	bytes.encode_u8(49, clampi(mario.health, 0, 255))
	bytes.encode_float(50, mario.floor_height)
	# A camera, para quem estiver assistindo
	if runtime.has_camera():
		var view := runtime.get_camera_transform(1.0)
		var facing := view.basis.get_rotation_quaternion()
		var angles := Vector4(facing.x, facing.y, facing.z, facing.w)
		for i in 3:
			bytes.encode_float(60 + i * 4, view.origin[i])
		for i in 4:
			bytes.encode_half(72 + i * 2, angles[i])
		bytes.encode_half(80, runtime.get_camera_fov(1.0))
	return bytes


## Com os mesmos nomes de SM64Runtime.get_mario(), para o MarioView servir a todos.
## Devolve {} se os bytes nao fizerem sentido.
static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() != SIZE:
		return {}
	var status := bytes.decode_u8(7)
	var state := {
		tick = bytes.decode_u32(0),
		level_num = bytes.decode_u8(4),
		area_index = bytes.decode_s8(5),
		room = bytes.decode_u8(6),
		valid = status & HAS_MARIO != 0,
		has_floor = status & HAS_FLOOR != 0,
		retro = status & RETRO != 0,
		act = mini(status >> ACT_SHIFT, 6),
		model_position = Vector3(bytes.decode_float(8), bytes.decode_float(12), bytes.decode_float(16)),
		rotation = Quaternion.IDENTITY,
		forward_velocity = bytes.decode_half(28),
		velocity = Vector3(bytes.decode_half(30), bytes.decode_half(32), bytes.decode_half(34)),
		action = bytes.decode_u32(36),
		anim_id = bytes.decode_s16(40),
		anim_frame = bytes.decode_s16(42),
		flags = bytes.decode_u32(44),
		invincibility_timer = bytes.decode_u8(48),
		health = bytes.decode_u8(49),
		floor_height = bytes.decode_float(50),
		floor_normal = Vector3(bytes.decode_half(54), bytes.decode_half(56), bytes.decode_half(58)),
	}
	if state.area_index > MAX_AREA:
		return {}
	if not state.valid:
		return state
	var rotation := Quaternion(bytes.decode_half(20), bytes.decode_half(22), bytes.decode_half(24), bytes.decode_half(26))
	if not _is_in_level(state.model_position) or not state.velocity.is_finite() or not rotation.is_finite() or rotation.length_squared() < 0.5 \
			or not is_finite(state.floor_height) or not is_finite(state.forward_velocity):
		return {}
	state.rotation = rotation.normalized()
	var facing := Quaternion(bytes.decode_half(72), bytes.decode_half(74), bytes.decode_half(76), bytes.decode_half(78))
	var origin := Vector3(bytes.decode_float(60), bytes.decode_float(64), bytes.decode_float(68))
	state.has_camera = _is_in_level(origin) and facing.is_finite() and facing.length_squared() > 0.5
	if state.has_camera:
		state.camera = Transform3D(Basis(facing.normalized()), origin)
		state.camera_fov = clampf(bytes.decode_half(80), 5.0, 120.0)
	# O plano da sombra divide pela altura da normal
	state.has_floor = state.has_floor and state.floor_normal.is_finite() and state.floor_normal.y > 0.01
	state.floor_normal = state.floor_normal.normalized() if state.has_floor else Vector3.UP
	return state


static func _is_in_level(place: Vector3) -> bool:
	return place.is_finite() and maxf(maxf(absf(place.x), absf(place.y)), absf(place.z)) <= MAX_COORDINATE
