class_name MarioAnimations
## Tabela que liga o estado do Mario no SM64 as animacoes do Odyssey.
##
## A busca vai de BY_ACTION para BY_ANIM e, se nada servir, para get_fallback().
## Cada entrada e o nome de uma animacao de mario.glb, ou um dicionario com:
##   clip     nome da animacao; MOVE = andar/correr conforme a velocidade
##   speed    multiplicador de velocidade (padrao 1)
##   fade     duracao da transicao, em segundos (padrao DEFAULT_FADE)
##   then     o que vem quando a animacao acaba antes da do SM64: outra animacao, MOVE,
##            ou HOLD para ficar no ultimo quadro. O padrao esta em get_next().
##   loop     repete uma animacao que nao foi feita para isso
##   offset   deslocamento do modelo, em metros, onde a origem das animacoes difere
##   carry    os bracos seguram algo, com as pernas livres
##   eyes     segundos ate os olhos fecharem
##   rolling  gira de acordo com a velocidade e nao recomeca no meio
##   linger   segundos em que uma queda comum nao a interrompe: o fim de um arremesso no ar
##
## Sm64_<numero> sao as animacoes do proprio SM64 no esqueleto do Odyssey, para o que ele
## nao tem (tools/smo/sm64_anims.py). Duram o mesmo que as do jogo.

const MOVE := &"@move"
const HOLD := &"@hold"
const DEFAULT_FADE := 0.12
## Para passar de uma animacao que acabou para a seguinte
const NEXT_FADE := 0.16
const SM64_PREFIX := "Sm64_"
## Animacoes que comecam depois do inicio, em segundos: o preparo do soco do Odyssey
## vira o Mario de costas por um instante, o que atrasa e estraga o combo do SM64. Os
## arremessos do Cappy soltam o bone 0,1 s depois de comecar.
const STARTS: Dictionary[StringName, float] = {
	&"KoopaCapPunchL": 0.05, &"KoopaCapPunchR": 0.05, &"SpinCapStartDoubleUp": 0.06, &"SpinCapStartDoubleDown": 0.06,
	&"EatStart": 0.08, &"SpinCapAirStartDoubleUp": 0.1, &"SpinCapAirStartDoubleDown": 0.1,
}
## O fim da queda, que vai e volta enquanto ele nao toca o chao
const FALLING := &"FallLoop"
const FALLING_FROM := 0.25

const NO_OFFSET := Vector3.ZERO
## No SM64 a raiz fica no poste a 47 unidades do pe; no Odyssey, na altura das maos.
const ON_POLE := Vector3(0, 0.42, 0.04)
## O SM64 pendura o Mario 160 unidades abaixo do teto; no Odyssey a origem e o teto.
const ON_CEILING := Vector3(0, 1.6, 0)
const HANDSTAND := Vector3(0, 1.05, 0)
const SWIMMING := Vector3(0, -0.5, 0)
const FLOATING := Vector3(0, -0.2, 0)

## Acoes (include/sm64.h) em que a animacao do SM64 nao basta para decidir.
const BY_ACTION := {
	0x04000440: MOVE, # WALKING: inclui a ponta do pe e o inicio da corrida
	0x0400044A: MOVE, # DECELERATING
	0x04000445: {clip = &"DashBrake", fade = 0.08, then = HOLD}, # BRAKING
	0x00000443: {clip = &"DashBrake", fade = 0.08, then = HOLD}, # TURNING_AROUND
	# Comeca de costas, onde a derrapada terminou, e acaba de frente
	0x00000444: {clip = &"Turn", fade = 0.0, then = MOVE}, # FINISH_TURNING_AROUND
	0x000008A7: {clip = &"WallSlideL", fade = 0.08}, # AIR_HIT_WALL
	0x03000886: {clip = &"WallJump", fade = 0.08}, # WALL_KICK_AIR
	0x04808459: &"SquatWait", # CROUCH_SLIDE
	0x00020449: {clip = &"FireRun", speed = 1.4}, # BURNING_GROUND
	0x010208B4: &"FireRun", # BURNING_JUMP
	0x010208B5: &"FireRun", # BURNING_FALL
}

const ACT_DIVE_SLIDE := 0x00880456
## As do movimento moderno (SM64_ACT_* em sm64_bridge.h), que vencem as de cima.
const MODERN := {
	0x0080844D: {clip = &"RollingStart", fade = 0.05, then = &"Rolling", rolling = true}, # ROLLING
	0x01808896: {clip = &"Rolling", fade = 0.05, rolling = true}, # ROLL_AIR
	0x0000044E: {clip = &"SpinGroundL", loop = true, fade = 0.08}, # GROUND_SPIN
	0x01000893: {clip = &"SpinJumpL", loop = true, fade = 0.06}, # SPIN_JUMP
	0x0000144F: {clip = &"HeadSlidingStart", speed = 1.6, fade = 0.05, then = HOLD}, # CAP_REEL
	0x01000891: {clip = &"JumpCapCatchCommon", fade = 0.05}, # CAP_BOUNCE
	0x01000892: {clip = &"JumpHipDrop", fade = 0.05}, # GROUND_POUND_JUMP
	0x00000895: {clip = &"WallSlideL", fade = 0.08}, # WALL_SLIDE
	0x0188088A: {clip = &"HeadSlidingStart", speed = 1.3, fade = 0.05, then = HOLD}, # DIVE
	# No Odyssey ele desce uma ladeira de areia: no chao plano, as maos ficariam dentro dele
	ACT_DIVE_SLIDE: {clip = &"HeadSliding", loop = true, fade = 0.06, offset = Vector3(0, 0.13, 0)},
}
## Como o Cappy e jogado, por SM64_THROW_*: para a frente, para cima, para baixo e em volta
const ACT_CAP_THROW := 0x0000044C
const ACT_CAP_THROW_AIR := 0x01000890
const ACT_CAP_BOUNCE := 0x01000891
const THROWS := [
	{clip = &"SpinCapStart", fade = 0.04}, {clip = &"SpinCapStartDoubleUp", fade = 0.04},
	{clip = &"SpinCapStartDoubleDown", fade = 0.04}, {clip = &"SpinCapStartDoubleRight", speed = 1.8, fade = 0.04},
]
const AIR_THROWS := [
	{clip = &"SpinCapAirStart", speed = 1.2, fade = 0.04, linger = 0.6},
	{clip = &"SpinCapAirStartDoubleUp", fade = 0.04, linger = 0.33},
	{clip = &"SpinCapAirStartDoubleDown", fade = 0.04, linger = 0.36},
	{clip = &"SpinCapAirStartLeft", speed = 1.2, fade = 0.04, linger = 0.6},
]
## As dos outros personagens; as da lingua, so o Yoshi tem
const FLOAT := {clip = FALLING, speed = 0.7, loop = true, fade = 0.2}
## Com a saia da Peach, o do Odyssey a deixaria de cabeca para baixo
const GOWN_SLIDE := {clip = &"Sm64_137", fade = 0.08}
const FLUTTER := {clip = &"JumpFlap", speed = 2.0, loop = true, fade = 0.06}
const TONGUE := {clip = &"EatStart", fade = 0.03, then = &"Eat"}
const SWALLOW := {clip = &"EatEnd", fade = 0.06, then = &"Wait"}
const ACT_CAP_REEL := 0x0000144F
## Ao receber o Cappy de volta, parado
const CATCH := {clip = &"CatchCap", fade = 0.06, then = &"Wait"}

## Animacoes do SM64 (include/mario_animation_ids.h).
const BY_ANIM := {
	# Parado e olhando em volta
	14: &"Wait", 48: &"Sm64_48", 88: &"Sm64_88", 94: &"Sm64_94", 126: &"Sm64_126", 194: &"Wait",
	195: &"Wait", 196: &"Wait", 197: &"Wait", 186: &"Sm64_186",
	25: &"Sm64_25", 26: &"Sm64_26", 27: &"WaitCold",
	29: &"Sm64_29", 30: &"Sm64_30", 31: &"Sm64_31", 32: &"Sm64_32", 33: &"Sm64_33", 34: &"Sm64_34", 39: &"Sm64_39",
	54: &"Sm64_54", 55: &"Sm64_55", 56: &"Sm64_56", 98: &"Sm64_98", 99: &"Sm64_99", 100: &"Sm64_100",

	# Dormir
	129: &"Sm64_129", 130: &"Sm64_130", 131: &"Sm64_131",
	132: {clip = &"Sm64_132", eyes = 1.2}, 133: {clip = &"Sm64_133", eyes = 0.0},
	134: {clip = &"Sm64_134", eyes = 0.0}, 135: {clip = &"Sm64_135", eyes = 0.0},
	200: {clip = &"Sm64_200", fade = 0.05}, 201: {clip = &"Sm64_201", fade = 0.05},

	# Andar e correr
	72: MOVE, 114: MOVE, 115: MOVE, 127: MOVE, 128: MOVE, 146: MOVE, 202: MOVE, 35: MOVE, 36: MOVE,
	15: {clip = &"DashBrake", fade = 0.08, then = HOLD}, 16: {clip = &"Sm64_16", fade = 0.08},
	188: {clip = &"DashBrake", fade = 0.08, then = HOLD}, 189: {clip = &"Turn", fade = 0.0, then = MOVE},
	119: &"Sm64_119", 120: &"Sm64_120",
	108: &"Push", 109: &"Sm64_109", 71: {clip = &"Sm64_71", fade = 0.08}, 84: &"Sm64_84", 74: &"Sm64_74",

	# Pulos
	77: {clip = &"Jump", fade = 0.08}, 80: {clip = &"Jump2", fade = 0.08}, 76: {clip = &"Jump2", fade = 0.08},
	193: {clip = &"Jump3", fade = 0.08}, 208: {clip = &"Jump3", fade = 0.08},
	4: {clip = &"JumpBack", fade = 0.08}, 191: {clip = &"JumpTurn", speed = 1.25, fade = 0.05},
	19: {clip = &"JumpBroad", speed = 0.6, fade = 0.08, then = FALLING}, 20: {clip = &"JumpBroad", speed = 0.6, fade = 0.08, then = FALLING},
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
	151: {clip = &"SquatStart", fade = 0.08, then = &"SquatWait"}, 152: &"SquatWait", 150: &"SquatEnd",
	153: {clip = &"SquatWalk", speed = 1.2}, 154: &"SquatWait", 155: &"SquatWait",

	# Bundada, mergulho e escorregoes
	59: {clip = &"HipDropStart", speed = 0.75, fade = 0.05, then = &"HipDrop"},
	60: {clip = &"HipDropStart", speed = 1.1, fade = 0.05, then = &"HipDrop"},
	61: {clip = &"HipDrop", fade = 0.05, then = HOLD}, 58: {clip = &"HipDropLand", fade = 0.03, then = HOLD},
	136: {clip = &"Sm64_136", fade = 0.06}, 137: {clip = &"Sm64_137", fade = 0.06},
	21: &"Sm64_21", 44: {clip = &"Sm64_44", fade = 0.08}, 90: {clip = &"Sm64_90", fade = 0.08},
	138: {clip = &"Sm64_138", fade = 0.06}, 140: {clip = &"Sm64_140", fade = 0.06}, 141: {clip = &"Sm64_141", fade = 0.08},
	142: &"SlopeSlide", 143: {clip = &"Sm64_143", fade = 0.08}, 145: &"SlopeSlide",

	# Golpes
	103: {clip = &"KoopaCapPunchL", fade = 0.04}, 105: {clip = &"KoopaCapPunchL", fade = 0.04},
	104: {clip = &"KoopaCapPunchR", fade = 0.04}, 106: {clip = &"KoopaCapPunchR", fade = 0.04},
	102: {clip = &"Sm64_102", fade = 0.04}, 79: {clip = &"Kick", fade = 0.04},
	113: {clip = &"Sm64_113", fade = 0.06},

	# Carregar e arremessar
	22: {clip = MOVE, carry = true}, 23: {clip = MOVE, carry = true}, 24: {clip = MOVE, carry = true}, 187: {clip = MOVE, carry = true},
	63: &"CarryFront", 125: &"CarryFront", 64: &"Sm64_64", 65: &"Sm64_65", 66: &"Sm64_66", 67: &"Sm64_67", 68: &"Sm64_68",
	69: &"Sm64_69", 70: &"Sm64_70", 139: &"Sm64_139",
	82: {clip = &"CarryFrontThrow", fade = 0.05}, 101: {clip = &"Sm64_101", fade = 0.05}, 185: {clip = &"Sm64_185", fade = 0.05},
	107: &"Sm64_107", 110: &"Sm64_110", 89: &"Sm64_89",
	181: &"Sm64_181", 182: &"Sm64_182", 184: &"Sm64_184", 183: {clip = &"Sm64_183", fade = 0.05},

	# Beirada: nos dois jogos a origem e o alto da beirada
	51: &"WallCatch", 0: {clip = &"WallCatchEnd", speed = 0.75, fade = 0.08},
	52: {clip = &"WallCatchEndFast", fade = 0.08}, 28: {clip = &"WallCatch", fade = 0.15},

	# Teto (198 e 199 tem nome de bananeira, mas sao a espera pendurado), postes e arvores
	53: {clip = &"GrabCeilWait", offset = ON_CEILING, fade = 0.05}, 198: {clip = &"GrabCeilWait", offset = ON_CEILING},
	199: {clip = &"GrabCeilWait", offset = ON_CEILING}, 43: {clip = &"GrabCeilWait", offset = ON_CEILING},
	92: {clip = &"GrabCeilSwing", speed = 1.54, loop = true, offset = ON_CEILING},
	93: {clip = &"GrabCeilSwing", speed = 1.54, loop = true, offset = ON_CEILING},
	5: {clip = &"PoleClimb", offset = Vector3(0, 0.25, 0.04)},
	6: {clip = &"PoleWait", offset = ON_POLE, fade = 0.08}, 7: {clip = &"PoleWait", offset = ON_POLE, fade = 0.08},
	8: {clip = &"PoleWait", offset = ON_POLE, fade = 0.08}, 13: {clip = &"PoleWait", offset = ON_POLE},
	9: {clip = &"PoleHandStandWait", offset = HANDSTAND},
	11: {clip = &"PoleHandStandStart", offset = HANDSTAND, then = &"PoleHandStandWait"},
	12: {clip = &"PoleHandStandEnd", offset = HANDSTAND, then = HOLD},
	10: {clip = &"Sm64_10", fade = 0.05},

	# Agua
	178: {clip = &"SwimWait", offset = FLOATING}, 172: {clip = &"SwimSurface", speed = 1.8, offset = SWIMMING},
	170: &"Sm64_170", 171: &"Sm64_171", 173: &"Sm64_173", 159: &"Sm64_159", 160: &"Sm64_160", 161: &"Sm64_161",
	162: &"Sm64_162", 163: &"Sm64_163", 164: &"Sm64_164", 174: &"Sm64_174", 175: &"Sm64_175", 176: &"Sm64_176",
	177: &"Sm64_177", 158: &"Sm64_158", 168: &"Sm64_168",
	165: &"Sm64_165", 166: {clip = &"Sm64_166", eyes = 0.0}, 167: {clip = &"Sm64_167", eyes = 0.0},
	179: &"Sm64_179", 180: &"Sm64_180",

	# Dano e morte
	2: {clip = &"Damage", fade = 0.05}, 45: {clip = &"Damage", fade = 0.05},
	116: {clip = &"Sm64_116", fade = 0.05}, 117: {clip = &"Sm64_117", fade = 0.05},
	123: {clip = &"Sm64_123", fade = 0.05}, 124: {clip = &"Sm64_124", fade = 0.05},
	121: {clip = &"Sm64_121", fade = 0.05}, 122: {clip = &"Sm64_122", fade = 0.05}, 41: &"FireRun", 40: &"Sm64_40",
	57: &"Sm64_57", 62: &"Sm64_62", 85: &"Sm64_85",
	1: &"Sm64_1", 3: {clip = &"Sm64_3", eyes = 1.2}, 46: {clip = &"Sm64_46", eyes = 1.0},
	47: {clip = &"Sm64_47", eyes = 2.0}, 50: {clip = &"Sm64_50", eyes = 2.6}, 118: {clip = &"Sm64_118", eyes = 2.4},

	# Voo
	42: &"Sm64_42", 91: {clip = &"Sm64_91", fade = 0.05},

	# Portas: o jogo leva o Mario pelo percurso da animacao
	95: {clip = &"Sm64_95", fade = 0.05}, 96: {clip = &"Sm64_96", fade = 0.05}, 97: &"Sm64_97", 49: &"Sm64_49",

	# Estrelas
	205: &"Sm64_205", 206: &"Sm64_206", 156: &"Sm64_156", 157: &"Sm64_157", 37: &"Sm64_37", 38: &"Sm64_38",
}

# Bits de m->action
const _GROUP_MASK := 0x1C0
const _GROUP_SUBMERGED := 0x0C0
const FLAG_AIR := 1 << 11
const _FLAG_MOVING := 1 << 10


## Quanto mais rapido o Mario rola, mais rapido ele gira. speed em m/s.
static func get_roll_rate(speed: float) -> float:
	return remap(clampf(speed, 3.0, 21.0), 3.0, 21.0, 0.2, 1.0)


## Entrada completa para o estado, sempre com todos os campos. throw: SM64_THROW_*
static func find(action: int, anim_id: int, modern := false, throw := 0) -> Dictionary:
	if action == ACT_CAP_THROW:
		return THROWS[throw]
	if action == ACT_CAP_THROW_AIR:
		return AIR_THROWS[throw]
	var entry: Variant = BY_ACTION.get(action, BY_ANIM.get(anim_id))
	# O pulo no Cappy de um amigo vale tambem no movimento classico
	if modern or action == ACT_CAP_BOUNCE:
		entry = MODERN.get(action, entry)
	if entry == null:
		entry = get_fallback(action)
	if entry is StringName:
		entry = {clip = entry}
	return entry


## O que um personagem faz que o Mario nao faz, ou {}. mario: o estado, com o campo cap
static func find_own(hero: int, mario: Dictionary) -> Dictionary:
	if hero == Heroes.YOSHI and mario.action != ACT_CAP_REEL \
			and (mario.get("cap", {}) or mario.action in [ACT_CAP_THROW, ACT_CAP_THROW_AIR]):
		return TONGUE
	if hero == Heroes.PEACH and mario.action == ACT_DIVE_SLIDE:
		return GOWN_SLIDE
	return [{}, FLOAT, FLUTTER][clampi(mario.get("ability", 0), 0, 2)]


## Para estados fora da tabela: nunca a pose de descanso do esqueleto.
static func get_fallback(action: int) -> Variant:
	if action & _GROUP_MASK == _GROUP_SUBMERGED:
		return {clip = &"SwimWait", offset = FLOATING}
	if action & FLAG_AIR:
		return &"Fall"
	if action & _FLAG_MOVING:
		return MOVE
	return &"Wait"


## O que mostrar quando a animacao da entrada acaba e o SM64 segue no mesmo estado, para
## o Mario nunca congelar na ultima pose.
static func get_next(entry: Dictionary, clip: StringName, action: int, speed: float) -> StringName:
	if clip == &"Fall":
		return FALLING
	if entry.has("then"):
		return entry.then
	if String(entry.clip).begins_with(SM64_PREFIX):
		return HOLD
	if action & FLAG_AIR or String(entry.clip).contains("Jump") and not String(entry.clip).begins_with("Land"):
		return &"Fall"
	return MOVE if speed > 1.0 and action & _FLAG_MOVING else &"Wait"


## Todas as animacoes citadas, sem repetir.
static func get_clips(hero := Heroes.MARIO) -> Array[StringName]:
	var clips: Array[StringName] = [&"Wait", &"Fall", &"SwimWait", FALLING]
	for list: Array in [BY_ACTION.values(), MODERN.values(), THROWS, AIR_THROWS, [CATCH], BY_ANIM.values()]:
		for entry: Variant in list:
			for clip: StringName in [entry] if entry is StringName else [entry.clip, entry.get("then", HOLD)]:
				if clip != MOVE and clip != HOLD and not clips.has(clip):
					clips.append(clip)
	if hero != Heroes.MARIO:
		clips.append(FLUTTER.clip)
	if hero == Heroes.YOSHI:
		clips.append_array([TONGUE.clip, TONGUE.then, SWALLOW.clip])
	return clips
