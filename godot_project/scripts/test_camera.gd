extends Node
## A camera moderna: segue, gira, volta para tras do Mario, nao atravessa paredes e
## devolve tudo como estava ao trocar para a classica.

const FLAT := Vector3(-13.28, 3.0, 44.0)
const CASTLE := 6
const A := SM64Runtime.BUTTON_A
const C_UP := SM64Runtime.BUTTON_C_UP

var _test: Node
var _main: Main
var _runtime: SM64Runtime
var _stick := Vector2.ZERO
var _look := Vector2.ZERO
var _recenter := false
var _buttons := 0
var _triangles: Dictionary[Mesh, TriangleMesh] = {}


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_runtime = _main.runtime
	await _test.wait(1.5)
	_main.input_override = _get_input
	var classic := _runtime.get_camera_transform(1.0)
	Settings.modern_camera = true
	await _test.wait(1.0)
	_test.check(_runtime.is_camera_free(), "a camera moderna assume")
	await _shoot("start")
	_test.check(absf(_distance() - 10.0) < 2.5, "a %.1f m do Mario" % _distance())

	# Girar
	var before := _yaw()
	_look = Vector2(0.06, 0)
	await _test.wait(0.5)
	_look = Vector2.ZERO
	await _test.wait(0.2)
	var turned := wrapf(_yaw() - before, -PI, PI)
	_test.check(turned < -0.7 and turned > -1.2, "olhar para a direita gira a vista para a direita (%.2f rad)" % turned)
	_look = Vector2(0, -0.06)
	await _test.wait(1.0)
	var top := _pitch()
	await _shoot("above")
	_look = Vector2(0, 0.06)
	await _test.wait(1.6)
	var bottom := _pitch()
	await _shoot("below")
	_look = Vector2.ZERO
	_test.check(top < -1.0 and bottom > 0.2, "de cima (%.2f) ate de baixo (%.2f)" % [top, bottom])
	_recenter = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	_recenter = false
	await _test.wait(1.0)
	var facing: float = _runtime.get_mario().face_angle.y
	_test.check(absf(wrapf(_yaw() + PI - facing, -PI, PI)) < 0.1, "recentralizar vai para tras do Mario")

	# Andar: a direcao vem desta camera
	for direction: Vector2 in [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)]:
		_runtime.place_mario(FLAT)
		await _test.wait(0.6)
		_stick = direction
		await _test.wait(0.8)
		var velocity: Vector3 = _runtime.get_mario().velocity
		var basis := _runtime.get_camera_transform(1.0).basis
		var expected := basis.x * direction.x - Vector3(basis.z.x, 0, basis.z.z).normalized() * direction.y
		_stick = Vector2.ZERO
		var angle := rad_to_deg(Vector2(velocity.x, velocity.z).angle_to(Vector2(expected.x, expected.z)))
		_test.check(velocity.length() > 0.1 and absf(angle) < 15.0, "anda para %s (desvio de %.0f graus)" % [direction, angle])
		await _test.wait(0.3)

	# Um pulo nao sacode a camera
	await _test.wait(0.5)
	var height := _runtime.get_camera_transform(1.0).origin.y
	var highest := 0.0
	_buttons = A
	for i in 25:
		await get_tree().physics_frame
		highest = maxf(highest, absf(_runtime.get_camera_transform(1.0).origin.y - height))
	_buttons = 0
	_test.check(highest < 0.4, "no pulo a camera sobe so %.2f m" % highest)
	await _test.wait(0.5)

	# Primeira pessoa
	for press in 2: # Conforme o modo da camera do jogo, o primeiro so aproxima
		_buttons = C_UP if not _runtime.is_first_person() else 0
		await get_tree().physics_frame
		await get_tree().physics_frame
		_buttons = 0
		await _test.wait(0.8)
	_test.check(_runtime.is_first_person() and not _runtime.is_camera_free(), "primeira pessoa do jogo")
	await _shoot("first_person")
	_buttons = SM64Runtime.BUTTON_C_DOWN
	await get_tree().physics_frame
	await get_tree().physics_frame
	_buttons = 0
	await _test.wait(1.0)
	_test.check(_runtime.is_camera_free(), "e a camera moderna volta")

	await _check_walls()

	Settings.modern_camera = false
	_main.input_override = Callable()
	_runtime.warp(16, 1, 0)
	await _test.wait(4.0)
	_test.check(not _runtime.is_camera_free(), "a classica volta")
	_test.check(classic.origin.is_finite(), "fim")
	await _shoot("classic")


## Dentro do castelo, girando em volta do Mario em varios pontos, a vista nunca atravessa
## uma parede.
func _check_walls() -> void:
	_runtime.warp(CASTLE, 1, 1)
	if not _test.check(await _test.pilot.wait_for_level(CASTLE, 15.0), "dentro do castelo"):
		return
	await _test.wait(3.0)
	await _shoot("castle")
	var start: Vector3 = _runtime.get_mario().position
	var crossings := 0
	var closest := INF
	for heading: Vector2 in [Vector2(0, 1), Vector2(1, 0.3), Vector2(-1, 0.3), Vector2(0, -1)]:
		_runtime.place_mario(start + Vector3(0, 0.3, 0))
		_stick = heading
		_look = Vector2(0.05, 0.01)
		for i in 130:
			await get_tree().physics_frame
			var mario: Vector3 = _runtime.get_mario().position + Vector3(0, 1.2, 0)
			var eye := _runtime.get_camera_transform(1.0).origin
			closest = minf(closest, mario.distance_to(eye))
			if _runtime.is_camera_free() and _is_blocked(mario, eye):
				crossings += 1
			if i == 70:
				await _shoot("castle_%d" % int(rad_to_deg(heading.angle()) + 360))
	_stick = Vector2.ZERO
	_look = Vector2.ZERO
	_test.check(crossings < 6, "paredes entre a camera e o Mario em %d de 520 ticks (mais perto: %.1f m)" % [crossings, closest])
	await _test.wait(0.5)


## Pelas malhas desenhadas, e nao pela colisao que a camera ja usa.
func _is_blocked(from: Vector3, to: Vector3) -> bool:
	for node: MeshInstance3D in _main.level.find_children("*", "MeshInstance3D", true, false):
		if not node.is_visible_in_tree() or node.mesh == null:
			continue
		if node.mesh not in _triangles:
			_triangles[node.mesh] = node.mesh.generate_triangle_mesh()
		var inside := node.global_transform.affine_inverse()
		var hit := _triangles[node.mesh].intersect_segment(inside * from, inside * to)
		if hit and (node.global_transform * (hit.position as Vector3)).distance_to(to) > 0.05:
			return true
	return false


func _get_input(_runtime_now: SM64Runtime) -> Dictionary:
	if _runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = A if Engine.get_physics_frames() % 12 == 0 else 0}
	return {stick = _stick, buttons = _buttons, look = _look, recenter = _recenter}


func _distance() -> float:
	return _runtime.get_camera_transform(1.0).origin.distance_to(_runtime.get_mario().position + Vector3(0, 1.2, 0))


## Para onde a camera olha, em torno do Y
func _yaw() -> float:
	var back := _runtime.get_camera_transform(1.0).basis.z
	return atan2(back.x, back.z)


func _pitch() -> float:
	return asin(-_runtime.get_camera_transform(1.0).basis.z.y)


func _shoot(suffix: String) -> void:
	await _test.capture(_test.get_shot_path().replace(".png", "_%s.png" % suffix))
