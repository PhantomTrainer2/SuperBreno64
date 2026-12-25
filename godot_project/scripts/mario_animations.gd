class_name MarioAnimations
## Tabela que liga o estado do Mario no SM64 as animacoes do Odyssey.
##
## A busca vai de BY_ACTION para BY_ANIM e, se nada servir, para get_fallback().
## Cada entrada e o nome de uma animacao de mario.glb, ou um dicionario com:
##   clip     nome da animacao; MOVE = andar/correr conforme a velocidade
##   speed    multiplicador de velocidade (padrao 1)
##   fade     duracao da transicao, em segundos (padrao DEFAULT_FADE)
##   offset   deslocamento do modelo, em metros, onde a origem das animacoes difere
##   path     [de, ate, segundos]: percurso que o SM64 guarda na animacao, nao na posicao
##   turn     giro do modelo, em graus
##   carry    os bracos seguram algo, com as pernas livres
##   eyes     &"closed" para os olhos fechados

const MOVE := &"@move"
const DEFAULT_FADE := 0.12

const NO_OFFSET := Vector3.ZERO
## No SM64 a raiz fica no poste a 47 unidades do pe; no Odyssey, na altura das maos.
const ON_POLE := Vector3(0, 0.42, 0.04)
## O SM64 pendura o Mario 160 unidades abaixo do teto; no Odyssey a origem e o teto.
const ON_CEILING := Vector3(0, 1.6, 0)
const HANDSTAND := Vector3(0, 1.05, 0)
const SWIMMING := Vector3(0, -0.5, 0)
const FLOATING := Vector3(0, -0.2, 0)
## Voando, a origem do SM64 e o centro do corpo.
const FLYING := Vector3(0, -0.46, 0)

## Acoes (include/sm64.h) em que a animacao do SM64 nao basta para decidir.
const BY_ACTION := {
	0x04000440: MOVE, # WALKING: inclui a ponta do pe e o inicio da corrida
	0x0400044A: MOVE, # DECELERATING
	0x04000445: {clip = &"DashBrake", fade = 0.08}, # BRAKING
	0x00000443: {clip = &"DashBrake", fade = 0.08}, # TURNING_AROUND
	0x00000444: {clip = &"TurnPoint", speed = 1.5, fade = 0.08}, # FINISH_TURNING_AROUND
	0x000008A7: {clip = &"WallSlideL", fade = 0.08}, # AIR_HIT_WALL
	0x03000886: {clip = &"WallJump", fade = 0.08}, # WALL_KICK_AIR
	0x04808459: &"SquatWait", # CROUCH_SLIDE
	0x00020449: {clip = &"FireRun", speed = 1.4}, # BURNING_GROUND
	0x010208B4: &"FireRun", # BURNING_JUMP
	0x010208B5: &"FireRun", # BURNING_FALL
}

## Animacoes do SM64 (include/mario_animation_ids.h).
const BY_ANIM := {
	# Parado e olhando em volta
	14: &"Wait", 48: &"DamageWait", 88: &"Fall", 94: &"Wait", 126: &"Wait", 194: &"Wait",
	195: &"Wait", 196: &"Wait", 197: &"Wait", 186: &"DamageWait",
	25: &"WaitCold", 26: &"WaitCold", 27: &"WaitCold",
	29: &"Wait", 30: &"Wait", 31: &"Wait", 32: &"Wait", 33: &"Wait", 34: &"Wait", 39: &"GetShine",
	54: &"Wait", 55: &"Wait", 56: &"Wait", 98: &"Wait", 99: &"Wait", 100: &"Wait",

	# Dormir
	129: &"Wait", 130: &"Wait", 131: &"Wait",
	132: {clip = &"Snooze", fade = 0.4, eyes = &"closed"}, 133: {clip = &"Snooze", eyes = &"closed"},
	134: {clip = &"Sleep", fade = 0.4, eyes = &"closed"}, 135: {clip = &"Sleep", eyes = &"closed"},
	200: {clip = &"SquatEnd", fade = 0.3}, 201: {clip = &"SquatEnd", fade = 0.3},

	# Andar e correr
	72: MOVE, 114: MOVE, 115: MOVE, 120: MOVE, 127: MOVE, 128: MOVE, 146: MOVE, 202: MOVE, 35: MOVE, 36: MOVE,
	15: {clip = &"DashBrake", fade = 0.08}, 16: {clip = &"Wait", fade = 0.15},
	188: {clip = &"DashBrake", fade = 0.08}, 189: {clip = &"TurnPoint", speed = 1.5, fade = 0.08},
	108: &"Push", 119: &"Wait", 71: &"SquatWait", 109: &"SquatWait", 84: &"SquatWait", 74: &"SquatWait",

	# Pulos
	77: {clip = &"Jump", fade = 0.08}, 80: {clip = &"Jump2", fade = 0.08}, 76: {clip = &"Jump2", fade = 0.08},
	193: {clip = &"Jump3", fade = 0.08}, 208: {clip = &"Jump3", fade = 0.08},
	4: {clip = &"JumpBack", fade = 0.08}, 191: {clip = &"JumpTurn", fade = 0.08},
	19: {clip = &"JumpBroad", fade = 0.08}, 20: {clip = &"JumpBroad", fade = 0.08},
	203: {clip = &"WallJump", fade = 0.08}, 204: {clip = &"WallSlideL", fade = 0.08},
	86: &"Fall", 144: &"Fall", 83: &"Fall", 169: &"Fall",
	73: {clip = &"Rolling", fade = 0.08}, 81: {clip = &"Rolling", fade = 0.08}, 111: {clip = &"Rolling", fade = 0.08},
	112: {clip = &"Rolling", speed = -1.0, fade = 0.08}, 207: {clip = &"Rolling", fade = 0.08},
	147: &"Land", 148: &"SpinJumpDownFallL", 149: &"SpinJumpDownFallL",

	# Aterrissagens
	78: {clip = &"Land", fade = 0.08}, 75: {clip = &"Land", fade = 0.08}, 87: {clip = &"Land", fade = 0.08},
	190: {clip = &"Land", fade = 0.08}, 192: {clip = &"LandJump3", speed = 1.3, fade = 0.08},
	17: {clip = &"SquatWait", fade = 0.1}, 18: {clip = &"SquatWait", fade = 0.1},

	# Agachar e engatinhar
	151: {clip = &"SquatStart", fade = 0.08}, 152: &"SquatWait", 150: &"SquatEnd",
	153: {clip = &"SquatWalk", speed = 1.2}, 154: &"SquatWait", 155: &"SquatWait",

	# Bundada, mergulho e escorregoes
	59: {clip = &"HipDropStart", speed = 1.4, fade = 0.08}, 60: {clip = &"HipDropStart", speed = 1.4, fade = 0.08},
	61: {clip = &"HipDrop", fade = 0.08}, 58: {clip = &"HipDropLand", fade = 0.05},
	136: {clip = &"HeadSlidingStart", fade = 0.1}, 137: {clip = &"HeadSlidingStart", fade = 0.1},
	21: &"HeadSliding", 44: {clip = &"HeadSliding", fade = 0.1}, 90: {clip = &"SquatEnd", speed = 0.5, fade = 0.15},
	138: &"DamageLand", 140: {clip = &"Slide", fade = 0.08}, 141: &"SquatWait",
	142: &"SlopeSlide", 143: {clip = &"SquatEnd", speed = 0.7}, 145: &"SlopeSlide",

	# Golpes
	103: {clip = &"KoopaCapPunchL", fade = 0.05}, 105: {clip = &"KoopaCapPunchL", fade = 0.05},
	104: {clip = &"KoopaCapPunchR", fade = 0.05}, 106: {clip = &"KoopaCapPunchR", fade = 0.05},
	102: {clip = &"Kick", fade = 0.05}, 79: {clip = &"Kick", fade = 0.05},
	113: {clip = &"SpinGroundL", fade = 0.08},

	# Carregar e arremessar
	22: {clip = MOVE, carry = true}, 23: {clip = MOVE, carry = true}, 24: {clip = MOVE, carry = true}, 63: &"CarryFront", 64: &"CarryFront", 65: &"CarryFront",
	66: &"CarryFront", 67: &"CarryFront", 68: &"CarryFront", 69: &"SlopeSlide", 70: &"CarryFront", 139: &"CarryFront",
	82: {clip = &"CarryFrontThrow", fade = 0.05}, 101: {clip = &"CarryFrontThrow", fade = 0.05},
	185: {clip = &"CarryFrontThrow", fade = 0.05}, 107: &"CarryFrontStart", 110: {clip = &"CarryFrontStart", speed = -1.0},
	89: &"CarryFrontStart", 125: &"CarryFront", 187: {clip = MOVE, carry = true},
	181: &"CarryFrontStart", 182: &"CarryFront", 184: &"CarryFront", 183: &"CarryFrontThrow",

	# Beirada: nos dois jogos a origem e o alto da beirada
	51: &"WallCatch", 0: {clip = &"WallCatchEnd", speed = 0.75, fade = 0.08},
	52: {clip = &"WallCatchEndFast", fade = 0.08}, 28: {clip = &"WallCatch", fade = 0.15},

	# Teto, postes e arvores
	53: {clip = &"GrabCeilWait", offset = ON_CEILING}, 92: {clip = &"GrabCeilSwing", speed = 2.0, offset = ON_CEILING},
	93: {clip = &"GrabCeilSwing", speed = 2.0, offset = ON_CEILING}, 43: {clip = &"GrabCeilWait", offset = ON_CEILING},
	5: {clip = &"PoleClimb", offset = Vector3(0, 0.25, 0.04)},
	6: {clip = &"PoleWait", offset = ON_POLE, fade = 0.08}, 7: {clip = &"PoleWait", offset = ON_POLE, fade = 0.08},
	8: {clip = &"PoleWait", offset = ON_POLE, fade = 0.08}, 13: {clip = &"PoleWait", offset = ON_POLE},
	9: {clip = &"PoleHandStandWait", offset = HANDSTAND}, 198: {clip = &"PoleHandStandWait", offset = HANDSTAND},
	199: {clip = &"PoleHandStandWait", offset = HANDSTAND},
	11: {clip = &"PoleHandStandStart", offset = HANDSTAND}, 12: {clip = &"PoleHandStandStart", offset = HANDSTAND},
	10: {clip = &"Jump3", offset = HANDSTAND, fade = 0.08},

	# Agua
	178: {clip = &"SwimWait", offset = FLOATING}, 164: {clip = &"SwimWait", offset = FLOATING},
	173: {clip = &"SwimWait", offset = FLOATING, fade = 0.15}, 162: {clip = &"SwimWait", offset = FLOATING, fade = 0.15},
	170: {clip = &"SwimSurface", speed = 1.4, offset = SWIMMING}, 171: {clip = &"SwimSurface", speed = 1.4, offset = SWIMMING},
	172: {clip = &"SwimSurface", speed = 1.8, offset = SWIMMING}, 159: {clip = &"SwimSurface", offset = SWIMMING},
	160: {clip = &"SwimSurface", offset = SWIMMING}, 161: {clip = &"SwimSurface", speed = 1.8, offset = SWIMMING},
	163: {clip = &"SwimWait", offset = FLOATING}, 174: {clip = &"SwimWait", offset = FLOATING},
	175: {clip = &"SwimWait", offset = FLOATING}, 176: {clip = &"SwimWait", offset = FLOATING},
	177: {clip = &"SwimWait", offset = FLOATING},
	158: {clip = &"DamageSwim", offset = FLOATING}, 168: {clip = &"DamageSwim", offset = FLOATING},
	165: {clip = &"DamageSwim", offset = FLOATING}, 166: {clip = &"DamageSwim", offset = FLOATING, eyes = &"closed"},
	167: {clip = &"DamageSwim", offset = FLOATING, eyes = &"closed"},
	179: {clip = &"GetShine", offset = FLOATING}, 180: {clip = &"SwimWait", offset = FLOATING},

	# Dano e morte
	2: {clip = &"Damage", fade = 0.05}, 45: {clip = &"Damage", fade = 0.05}, 116: {clip = &"Damage", fade = 0.05},
	117: {clip = &"Damage", fade = 0.05}, 123: {clip = &"DamageLand", fade = 0.08}, 124: {clip = &"DamageLand", fade = 0.08},
	121: {clip = &"Damage", fade = 0.05}, 122: {clip = &"Damage", fade = 0.05}, 41: &"FireRun", 40: &"DamageLand",
	57: &"HeadSliding", 62: &"SlopeSlide", 85: &"Wait",
	1: {clip = &"DeadFall", fade = 0.15}, 3: {clip = &"DeadFall", eyes = &"closed"},
	46: {clip = &"HeadSliding", speed = 0.3, eyes = &"closed"}, 47: {clip = &"DeadFall", fade = 0.15, eyes = &"closed"},
	50: {clip = &"DeadFall", fade = 0.15}, 118: {clip = &"DamageWait", eyes = &"closed"},

	# Voo
	42: {clip = &"HeadSliding", offset = FLYING}, 91: {clip = &"HeadSliding", offset = FLYING},

	# Portas: o percurso esta na animacao do SM64, com a posicao do Mario parada
	95: {clip = MOVE, path = [Vector3(0, 0, -1.1), Vector3(0, 0, 3.0), 2.0]},
	96: {clip = MOVE, path = [Vector3(0, 0, 0.9), Vector3(0, 0, -3.0), 1.67], turn = 180.0},
	97: {clip = &"CarryFrontStart", offset = Vector3(0, 0, -1.1)}, 49: &"GetShine",

	# Estrelas
	205: &"GetShine", 206: &"Wait", 156: &"GetShine", 157: &"Wait", 37: &"GetShine", 38: &"GetShine",
}

# Bits de m->action
const _GROUP_MASK := 0x1C0
const _GROUP_SUBMERGED := 0x0C0
const _FLAG_AIR := 1 << 11
const _FLAG_MOVING := 1 << 10


## Entrada completa para o estado, sempre com todos os campos.
static func find(action: int, anim_id: int) -> Dictionary:
	var entry: Variant = BY_ACTION.get(action, BY_ANIM.get(anim_id))
	if entry == null:
		entry = get_fallback(action)
	if entry is StringName:
		entry = {clip = entry}
	return entry


## Para estados fora da tabela: nunca a pose de descanso do esqueleto.
static func get_fallback(action: int) -> Variant:
	if action & _GROUP_MASK == _GROUP_SUBMERGED:
		return {clip = &"SwimWait", offset = FLOATING}
	if action & _FLAG_AIR:
		return &"Fall"
	if action & _FLAG_MOVING:
		return MOVE
	return &"Wait"


## Todas as animacoes citadas, sem repetir.
static func get_clips() -> Array[StringName]:
	var clips: Array[StringName] = [&"Wait", &"Fall", &"SwimWait"]
	for table: Dictionary in [BY_ACTION, BY_ANIM]:
		for entry: Variant in table.values():
			var clip: StringName = entry if entry is StringName else entry.clip
			if clip != MOVE and not clips.has(clip):
				clips.append(clip)
	return clips
