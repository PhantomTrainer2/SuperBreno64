class_name Rumble
extends RefCounted
## Vibracao do controle em dano, ground pound e estrela, a partir do estado do core.

## [motor fraco, motor forte, segundos]
const HIT := [0.35, 0.6, 0.22]
const POUND := [0.2, 0.55, 0.16]
const STAR := [0.45, 0.25, 0.6]
const SAMPLE := [0.4, 0.4, 0.25]

const GROUP_MASK := 0x1C0
const GROUP_SUBMERGED := 0x0C0

## O ultimo efeito pedido, para os testes
var last := []

var _health := 8
var _action := 0


func tick(mario: Dictionary) -> void:
	if not mario.valid:
		_health = 0
		return
	if mario.action != _action:
		_action = mario.action
		var action: String = SM64Names.ACTIONS.get(_action, "")
		if "GROUND_POUND_LAND" in action:
			play(POUND)
		elif "STAR_DANCE" in action or action.ends_with("FALL_AFTER_STAR_GRAB"):
			play(STAR)
	# Embaixo d'agua a energia cai sozinha, por falta de ar
	if mario.health < _health and _action & GROUP_MASK != GROUP_SUBMERGED:
		play(HIT)
	_health = mario.health


func play(effect: Array) -> void:
	last = effect
	if Settings.vibration and Controls.active_pad >= 0:
		Input.start_joy_vibration(Controls.active_pad, effect[0], effect[1], effect[2])
