class_name Heroes
## Quem se pode escolher para jogar. Todos fazem o que o Mario faz; as habilidades de cada
## um estao no core (characters.c), e aqui fica so a aparencia.

const MARIO := 0
const LUIGI := 1
const PEACH := 2
const YOSHI := 3
const COUNT := 4

const NAMES: Array[String] = ["Mario", "Luigi", "Peach", "Yoshi"]
const ABOUT: Array[String] = [
	"O de sempre, sem tirar nem pôr.",
	"Pula mais alto e cai devagar.",
	"Segure o pulo para flutuar por um instante.",
	"Segure o pulo para bater as pernas. No movimento Odyssey, a língua engole inimigos.",
]
## A cor original de cada um
const DEFAULT_COLORS: Array[int] = [PlayerColors.RED, PlayerColors.GREEN, PlayerColors.RED, PlayerColors.GREEN]
const MODELS: Array[String] = ["mario", "luigi", "peach_player", "yoshi_player"]
## So as pecas que mudam de cor; vazio e o proprio modelo.
const OUTFITS: Array[Array] = [
	["", "mario_green", "mario_yellow", "mario_purple"],
	["luigi_red", "", "luigi_yellow", "luigi_purple"],
	["", "peach_green", "peach_yellow", "peach_purple"],
	["yoshi_red", "", "yoshi_yellow", "yoshi_purple"],
]
## O traje do Mario 64 de cada um, o do Konami code
const CLASSICS: Array[String] = ["mario_64", "luigi_64", "peach_64", "yoshi_64"]
## O Mario do Odyssey tem 1,53 m; o do SM64, 1,60 m (100 unidades = 1 m).
const SCALES: Array[float] = [MarioView.MODEL_SCALE, 1.0, 0.95, 1.0]
## O tamanho do passo, comparado ao do Mario
const STRIDES: Array[float] = [1.0, 1.22, 1.09, 0.95]
## Do chao ate o apelido, em metros
const NAME_HEIGHTS: Array[float] = [2.05, 2.15, 2.25, 2.1]

## O chapeu longe da cabeca: o meio da base dele na malha em repouso, onde ficam os olhos,
## o tamanho deles e quanto ele cresce. O Yoshi nao tem.
const CAPS: Array[Dictionary] = [
	{eyes = "cappy_eyes", base = Vector3(0, 1.13, -0.02), place = Vector3(0, 1.375, 0.235), tilt = -22.0, eyes_size = 1.15, size = 1.0},
	{eyes = "cappy_eyes", base = Vector3(0, 1.31, -0.02), place = Vector3(0, 1.565, 0.2), tilt = -22.0, eyes_size = 1.05, size = 1.05},
	{eyes = "tiara_eyes", base = Vector3(0, 1.74, 0.03), place = Vector3(0, 1.80, 0.1), tilt = -8.0, eyes_size = 0.42, size = 1.9},
	{},
]
## O que muda de lugar no traje do Mario 64
const CLASSIC_CAPS := {
	LUIGI: {eyes = "cappy_eyes", base = Vector3(0, 1.24, -0.02), place = Vector3(0, 1.53, 0.26), tilt = -22.0, eyes_size = 1.05, size = 1.05},
	PEACH: {eyes = "tiara_eyes", base = Vector3(0, 1.845, 0.03), place = Vector3(0, 1.925, 0.145), tilt = -8.0, eyes_size = 0.42, size = 1.9},
}
const CLASSIC_WINGS := {
	LUIGI: AABB(Vector3(-0.324, 1.181, -0.331), Vector3(0.648, 0.564, 0.731)),
	PEACH: AABB(Vector3(-0.38, 1.5, -0.3), Vector3(0.76, 0.5, 0.5)),
	YOSHI: AABB(Vector3(-0.27, 1.45, -0.1), Vector3(0.54, 0.5, 0.5)),
}
## Onde ficam as asas do Wing Cap, na malha em repouso
const WINGS: Array[AABB] = [
	AABB(Vector3(-0.281, 1.084, -0.325), Vector3(0.562, 0.444, 0.697)),
	AABB(Vector3(-0.242, 1.268, -0.315), Vector3(0.484, 0.459, 0.614)),
	AABB(Vector3(-0.27, 1.5, -0.3), Vector3(0.54, 0.4, 0.5)),
	AABB(Vector3(-0.27, 1.25, -0.35), Vector3(0.54, 0.4, 0.5)),
]


static func is_valid(hero: int) -> bool:
	return hero >= 0 and hero < COUNT


## O vermelho da Peach e o rosa de sempre.
static func get_color_name(hero: int, color: int) -> String:
	return "Rosa" if hero == PEACH and color == PlayerColors.RED else PlayerColors.NAMES[color]


static func get_model(hero: int) -> String:
	return GameFiles.model(MODELS[hero])


## Quem foi convertido: uma instalacao antiga pode ainda so ter o Mario.
static func exists(hero: int) -> bool:
	return ResourceLoader.exists(get_model(hero))


static func get_classic(hero: int) -> String:
	return GameFiles.model(CLASSICS[hero])


static func get_cap(hero: int, classic: bool) -> Dictionary:
	return CLASSIC_CAPS[hero] if classic and hero in CLASSIC_CAPS else CAPS[hero]


static func get_wings(hero: int, classic: bool) -> AABB:
	return CLASSIC_WINGS[hero] if classic and hero in CLASSIC_WINGS else WINGS[hero]


static func get_outfit(hero: int, color: int) -> String:
	return GameFiles.model(OUTFITS[hero][color]) if OUTFITS[hero][color] != "" else ""


## Tudo o que um jogador usa, para carregar antes de ele aparecer.
static func get_files(hero: int, color: int) -> Array[String]:
	var files: Array[String] = [get_model(hero)]
	if OUTFITS[hero][color] != "":
		files.append(get_outfit(hero, color))
	files.append(GameFiles.model(CAPS[hero].eyes if CAPS[hero] else TongueView.MODEL))
	return files
