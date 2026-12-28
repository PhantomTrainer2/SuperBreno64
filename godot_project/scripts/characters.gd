class_name Characters
## Personagens do Odyssey que substituem os do SM64: modelo, tamanho e qual
## animacao tocar em cada estado. O core continua dono da acao, da posicao e da escala.
##
## Campos de TABLE:
##   model       arquivo em assets/smo
##   scale       ajuste ao tamanho do original, alem da escala do objeto
##   offset      em metros do modelo, antes da escala
##   clips       funcao (objeto) -> [animacao, velocidade], e FOLLOW no fim para seguir o
##               quadro da animacao do SM64
##   make        funcao (AnimationPlayer) que cria as animacoes que faltam ao modelo
##   bodies      malhas so visiveis com certos model_ids: {malha: [model_id, ...]}
##   attached    outro modelo desenhado junto: [modelo, deslocamento, animacao]

const HIDDEN := &"@hidden"
const LEVEL_TTM := 36
const FOLLOW := true
## O que vem depois das animacoes que acabam, para ninguem congelar na ultima pose. As que nao
## estao aqui ficam no ultimo quadro de proposito, como a do Goomba esmagado.
const AFTER: Dictionary[StringName, StringName] = {
	&"AttackSign": &"Wait", &"Find": &"Wait", &"Reaction": &"Wait", &"JumpEnd": &"Wait", &"Talk": &"Wait",
	&"SwoonStart": &"Swoon", &"Surprise": &"Wait",
}

const MODEL_KOOPA_WITHOUT_SHELL := 0xBF

const BEHAVIORS: Dictionary[StringName, StringName] = {
	&"bhvGoomba": &"goomba",
	&"bhvKoopa": &"koopa",
	&"bhvChainChomp": &"chomp",
	&"bhvPiranhaPlant": &"piranha",
	&"bhvFirePiranhaPlant": &"fire_piranha",
	&"bhvEnemyLakitu": &"lakitu",
	&"bhvCameraLakitu": &"lakitu",
	&"bhvBeginningLakitu": &"lakitu",
	&"bhvSpiny": &"spiny",
	&"bhvBulletBill": &"bullet_bill",
	&"bhvBub": &"cheep_cheep",
	&"bhvBowser": &"bowser",
	&"bhvEndPeach": &"peach",
	&"bhvBeginningPeach": &"peach",
	&"bhvToadMessage": &"toad",
	&"bhvEndToad": &"end_toad",
	&"bhvYoshi": &"yoshi",
	&"bhvMips": &"rabbit",
	&"bhvDorrie": &"dorrie",
}

static var TABLE: Dictionary[StringName, Dictionary] = {
	&"goomba": {model = "goomba", scale = 0.5, clips = _goomba},
	&"koopa": {model = "koopa", scale = 0.55, clips = _koopa, bodies = {&"ShellMT": [0x68]}},
	&"chomp": {model = "chomp", scale = 0.6, offset = Vector3(0, -0.21, 0), clips = _chomp, make = _make_chomp},
	&"piranha": {model = "piranha", scale = 0.9, clips = _piranha, make = _make_piranha},
	&"fire_piranha": {model = "piranha", scale = 0.8, clips = _fire_piranha, make = _make_piranha},
	&"lakitu": {model = "lakitu", scale = 0.62, offset = Vector3(0, 0, -0.38), clips = _lakitu,
			attached = ["lakitu_cloud", Vector3(0, -0.75, 0), &"Wait"]},
	&"spiny": {model = "spiny", scale = 0.55, clips = _spiny},
	&"bullet_bill": {model = "bullet_bill", scale = 3.4, clips = _bullet_bill},
	&"cheep_cheep": {model = "cheep_cheep", scale = 0.85, clips = _cheep_cheep},
	&"bowser": {model = "bowser", scale = 0.86, clips = _bowser},
	&"peach": {model = "peach", scale = 1.0, clips = _peach},
	&"toad": {model = "toad", scale = 0.84, clips = _toad},
	&"end_toad": {model = "toad", scale = 0.84, clips = _end_toad},
	&"yoshi": {model = "yoshi", scale = 1.0, clips = _yoshi},
	&"dorrie": {model = "dorrie", scale = 0.8, offset = Vector3(0, -0.95, -0.7), clips = _dorrie, make = _make_dorrie},
	&"rabbit": {model = "rabbit", scale = 0.62, clips = _rabbit},
}


## O personagem de um behavior, HIDDEN para o que ele ja traz junto, ou vazio.
static func find(behavior: StringName, level: int) -> StringName:
	# A nuvem do Lakitu vem com o modelo; a de Tall, Tall Mountain e outra
	if (behavior == &"bhvCloud" or behavior == &"bhvCloudPart") and level != LEVEL_TTM \
			and CharacterView.is_available("lakitu"):
		return HIDDEN
	return BEHAVIORS.get(behavior, &"")


## Passo cuja velocidade acompanha o chao. speeds: [animacao, m/s com o modelo em escala 1]
static func _stride(object: Dictionary, walk: Array, run: Array, run_from: float) -> Array:
	var gait := run if object.speed > run_from * object.size else walk
	return [gait[0], clampf(object.speed / (gait[1] * object.size), 0.5, 3.0)]


## A animacao do proprio SM64, no esqueleto do Odyssey, quadro a quadro; other no lugar de algumas.
static func _original(object: Dictionary, other: StringName, except: Array[int]) -> Array:
	if object.anim_id < 0 or object.anim_id in except:
		return [other, 1.0]
	return [StringName("Sm64_%d" % object.anim_id), 1.0, FOLLOW]


# oAction: include/object_constants.h. anim_id: a ordem em actors/*/anims/table.inc.c.

## O comeco do bote do Odyssey: abre a boca toda e fecha.
static func _make_piranha(player: AnimationPlayer) -> void:
	AnimationBase.add_part(player, &"AttackSign", &"Bite", 0.0, 0.62)


static func _make_chomp(player: AnimationPlayer) -> void:
	AnimationBase.add_part(player, &"Turn", &"Lunge", 0.0, 0.13)


## Baixa o pescoco para o Mario subir, e o ergue, no tempo da animacao do SM64. O chapeu fica na
## altura em que o jogo poe o Mario, em cima da cabeca.
static func _make_dorrie(player: AnimationPlayer) -> void:
	# O pescoco solido do jogo nao se mexe enquanto ela nada
	AnimationBase.add_calm(player, &"Swim", &"CalmSwim", 2.89, 0.2, ["FrontLeg", "RearLeg", "Tail"])
	AnimationBase.add_bend(player, &"CalmSwim", &"LowerHead",
			{"Neck2": -26.0, "Neck3": -45.0, "Neck4": -23.0, "Neck5": -9.0, "Head": -93.0},
			[[0.0, 0.0], [1.17, 1.0], [2.47, 0.12]])


static func _goomba(object: Dictionary) -> Array:
	match object.action:
		100, 101: # Arremessado
			return [&"BlowDown", 1.0]
		102: # Esmagado
			return [&"PressDown", 1.0]
		2: # O pulinho de quando ele ve o Mario
			return [&"Find", 1.0]
	if object.speed < 0.05:
		return [&"Wait", 1.0]
	return _stride(object, [&"Walk", 1.0], [&"Run", 5.4], 2.0)


static func _koopa(object: Dictionary) -> Array:
	return _original(object, &"Wait", [7])


## Late e morde o tempo todo, como no original; no bote, de boca escancarada.
static func _chomp(object: Dictionary) -> Array:
	return [&"Lunge", 1.0] if object.speed > 7.0 else [&"Return", 1.0]


static func _piranha(object: Dictionary) -> Array:
	match object.action:
		2:
			return [&"Bite", 1.15]
		3, 4:
			return [&"Wait", 1.2]
		5, 6:
			return [&"SwoonStart", 1.6]
	return [&"Wait", 0.4] # Dormindo


static func _fire_piranha(object: Dictionary) -> Array:
	if object.anim_id == 2:
		return [&"BlowDown", 1.0]
	# O fogo sai no quadro 56 da animacao em que ela cresce
	return [&"AttackSign", 1.0] if object.anim_id == 4 and object.anim_frame >= 46 else [&"Wait", 1.0]


## Com o espinho na mao, ele o joga; o da camera nao joga nada.
static func _lakitu(object: Dictionary) -> Array:
	match object.anim_id:
		2:
			return [&"Throw", 1.0]
		3:
			return [&"Carry", 1.0]
	return [&"Wait", 1.0]


static func _spiny(object: Dictionary) -> Array:
	match object.action:
		1:
			return [&"Wait", 1.0]
		2:
			return [&"Fall", 1.0]
		100, 101, 102:
			return [&"BlowDown", 1.0]
	return _stride(object, [&"Walk", 0.8], [&"Run", 3.0], 2.0)


static func _bullet_bill(_object: Dictionary) -> Array:
	return [&"FlyWait", 1.0]


static func _cheep_cheep(object: Dictionary) -> Array:
	return [&"Swim", 1.0] if object.speed > 0.5 else [&"SwimWait", 1.0]


## As do proprio SM64, no esqueleto do Odyssey: os golpes, o passo e o giro pela cauda dependem
## do quadro exato. A 4 e so de uma parte solta.
static func _bowser(object: Dictionary) -> Array:
	return _original(object, &"Wait", [4])


static func _dorrie(object: Dictionary) -> Array:
	if object.anim_id == 2:
		return [&"LowerHead", 1.0, FOLLOW]
	return [&"CalmSwim", clampf(object.speed / 2.0, 0.6, 1.6)]


static func _peach(object: Dictionary) -> Array:
	return _original(object, &"Wait", [])


static func _toad(object: Dictionary) -> Array:
	return [&"Talk", 1.0] if object.action == 4 else [&"Wait", 1.0]


static func _end_toad(object: Dictionary) -> Array:
	return _original(object, &"Wait", [])


static func _yoshi(object: Dictionary) -> Array:
	match object.action:
		3, 4:
			return [&"Jump", 1.0]
	return [&"Walk", 1.0] if object.speed > 0.1 else [&"Wait", 1.0]


static func _rabbit(object: Dictionary) -> Array:
	if object.held:
		return [&"SwoonLoop", 1.4]
	match object.anim_id:
		1:
			return [&"Run", 0.8]
		2, 3:
			return [&"JumpLoop", 1.0]
	return [&"Wait", 1.0]
