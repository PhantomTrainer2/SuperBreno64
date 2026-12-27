class_name TestPilot
extends Node
## Joga pelo teste: leva o Mario a pontos do mapa usando so o controle, como um
## jogador, e fecha os dialogos que aparecerem.

const ARRIVAL_DISTANCE := 1.2

var main: Main
## Pula de tempos em tempos enquanto anda.
var jumping := false
## Falso para conferir que o jogo nao depende de ninguem fechar um dialogo.
var closing_dialogs := true
## Botoes extras para o proximo tick.
var press := 0

var _target := Vector2.INF
var _tick := 0


func get_input(runtime: SM64Runtime) -> Dictionary:
	_tick += 1
	var buttons := press
	press = 0
	if closing_dialogs and runtime.get_ui_state().dialog_id >= 0:
		return {stick = Vector2.ZERO, buttons = SM64Runtime.BUTTON_A if _tick % 12 == 0 else 0}
	if not runtime.has_mario() or _target == Vector2.INF:
		return {stick = Vector2.ZERO, buttons = buttons}

	var position: Vector3 = runtime.get_mario().position
	var to_target := _target - Vector2(position.x, position.z)
	# O jogo interpreta o analogico em relacao a camera
	var basis := runtime.get_camera_transform(1.0).basis
	var right := Vector2(basis.x.x, basis.x.z).normalized()
	var forward := -Vector2(basis.z.x, basis.z.z).normalized()
	var stick := Vector2(to_target.dot(right), to_target.dot(forward)).normalized()
	if jumping and _tick % 45 < 10:
		buttons |= SM64Runtime.BUTTON_A
	return {stick = stick, buttons = buttons}


## Passa pelos pontos (x, z), em metros. Devolve false se demorar demais, ou
## true antes do fim se o jogo mudar de area no caminho.
func follow(points: Array, seconds_per_point := 12.0) -> bool:
	var generation: int = main.runtime.get_level_info().generation
	for point: Vector2 in points:
		_target = point
		var deadline := Time.get_ticks_msec() + int(seconds_per_point * 1000.0)
		while _get_distance() > ARRIVAL_DISTANCE:
			if main.runtime.get_level_info().generation != generation:
				_target = Vector2.INF
				return true
			if Time.get_ticks_msec() > deadline:
				print("    parado em %s, a caminho de %s" % [main.runtime.get_mario().position, point])
				_target = Vector2.INF
				return false
			await get_tree().physics_frame
	_target = Vector2.INF
	return true


## Espera o jogo chegar a uma fase, com o Mario em cena.
func wait_for_level(level_num: int, seconds := 15.0, button := 0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if main.runtime.get_level_info().level_num == level_num and main.runtime.has_mario():
			return true
		if button != 0 and not main.runtime.has_mario() and _tick % 20 == 0:
			press = button
		await get_tree().physics_frame
	return false


## Anda ate o ponto (x, z) sem esperar; Vector2.INF para.
func set_target(target: Vector2) -> void:
	_target = target


func _get_distance() -> float:
	if not main.runtime.has_mario():
		return INF
	var position: Vector3 = main.runtime.get_mario().position
	return Vector2(position.x, position.z).distance_to(_target)
