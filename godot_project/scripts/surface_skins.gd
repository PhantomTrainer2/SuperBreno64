class_name SurfaceSkins
## Texturas do SM64 trocadas pelas do Reino dos Cogumelos do Odyssey.
##
## A pele usa as UVs da textura original, entao continua alinhada a portas e
## quinas. Onde o SM64 tem o mesmo material em outra cor, "recolor" leva a cor
## media da pele para a da textura original. O que nao esta aqui nao tem
## equivalente no Odyssey e fica com a textura do SM64 (SurfaceKinds).

## Camadas de skin_albedo.png e skin_normal.png (tools/smo/detail.py).
enum Look {
	WHITE_BRICK, YELLOW_BRICK, ROUGH_BRICK, PINK_BRICK, BLOCKS, SLABS, ROOF, PLASTER,
	MARBLE, CHECKER, CLOUDS, CARPET, PLANKS, SUN, PEACH_WINDOW, PEACH_ROUND,
}

## Como a pele reage a luz, se nao for como a textura original.
const KINDS: Dictionary[Look, StringName] = {
	Look.WHITE_BRICK: &"brick", Look.YELLOW_BRICK: &"brick", Look.ROUGH_BRICK: &"brick", Look.PINK_BRICK: &"brick",
	Look.BLOCKS: &"stone", Look.SLABS: &"stone", Look.ROOF: &"roof", Look.PLASTER: &"plaster",
	Look.MARBLE: &"marble", Look.CHECKER: &"marble", Look.CLOUDS: &"plaster", Look.CARPET: &"fabric",
	Look.PLANKS: &"wood", Look.SUN: &"fabric", Look.PEACH_WINDOW: &"picture", Look.PEACH_ROUND: &"picture",
}

## Por texture_id:
##   repeat    repeticoes da pele em cada repeticao da original
##   recolor   0 = cor do Odyssey, 1 = cor media da textura do SM64
##   turn      gira 90 graus
##   exact     desenho unico, que segue o espelhamento e a borda da original
const TEXTURES: Dictionary[int, Dictionary] = {
	# Castelo por fora e patio
	-8759124833951022361: {skin = Look.WHITE_BRICK, repeat = Vector2(1, 0.5)},
	4976743368646083115: {skin = Look.ROUGH_BRICK, repeat = Vector2(1.5, 0.75), recolor = 0.5},
	2579754536947720224: {skin = Look.PLASTER, repeat = Vector2(8, 4.7), recolor = 0},
	6864660869049152409: {skin = Look.ROOF, repeat = Vector2(1, 1)},
	-93533928111760653: {skin = Look.SLABS, repeat = Vector2(0.5, 0.5), recolor = 0.35},
	-9078796571997205576: {skin = Look.SLABS, repeat = Vector2(0.5, 0.5)},
	8956829180463966523: {skin = Look.MARBLE, repeat = Vector2(1, 1.2)},
	-8728709098754050425: {skin = Look.BLOCKS, repeat = Vector2(1, 1)},
	1934053729923859413: {skin = Look.CARPET, repeat = Vector2(5, 2.5)},
	1813757690548197232: {skin = Look.PLANKS, repeat = Vector2(1.6, 2.8), recolor = 0.5},
	3358684208206378852: {skin = Look.PEACH_WINDOW, repeat = Vector2(1, 0.5), offset = Vector2(0, 0.5), exact = true},
	6962209816603046671: {skin = Look.PEACH_WINDOW, repeat = Vector2(1, 0.5), exact = true},
	# Castelo por dentro
	-1358486262480761923: {skin = Look.CARPET, repeat = Vector2(1, 1)},
	7630269579144700973: {skin = Look.CHECKER, repeat = Vector2(0.3333, 0.3333)},
	6707243589198834626: {skin = Look.YELLOW_BRICK, repeat = Vector2(0.5, 0.5), recolor = 0.9},
	-3746753518221587793: {skin = Look.CLOUDS, repeat = Vector2(1, 0.5)},
	2862670578725895546: {skin = Look.CLOUDS, repeat = Vector2(2, 0.8)},
	1314533549596172052: {skin = Look.SLABS, repeat = Vector2(0.5, 0.5), recolor = 0.3},
	5921177969156953418: {skin = Look.YELLOW_BRICK, repeat = Vector2(0.25, 0.25), recolor = 0.9},
	-2832052724856092451: {skin = Look.PLASTER, repeat = Vector2(0.75, 2), recolor = 0.6},
	2864335632601287723: {skin = Look.PEACH_ROUND, repeat = Vector2(1, 1), exact = true},
	3570934880982227044: {skin = Look.SUN, repeat = Vector2(1, 1), exact = true},
	-7626772225155421775: {skin = Look.PLASTER, repeat = Vector2(1, 2), recolor = 0.8},
	7210651133542557474: {skin = Look.PLASTER, repeat = Vector2(12, 5), recolor = 0.8},
	2755836156377327842: {skin = Look.BLOCKS, repeat = Vector2(1, 2), recolor = 1},
	-4803168466009919891: {skin = Look.BLOCKS, repeat = Vector2(1, 2), recolor = 1},
	-5199739381562253119: {skin = Look.BLOCKS, repeat = Vector2(1, 2), recolor = 1},
	-6492274158721372637: {skin = Look.CLOUDS, repeat = Vector2(2, 2)}, # O teto e um ceu
	# Torre do Wing Cap: o tijolo do castelo, na cor dela
	-559460722949368542: {skin = Look.WHITE_BRICK, repeat = Vector2(2, 2), recolor = 0.8},
	-1635806538907076335: {skin = Look.WHITE_BRICK, repeat = Vector2(1, 1), recolor = 0.8},
	5133533121271171779: {skin = Look.PLASTER, repeat = Vector2(1, 1), recolor = 0.8},
	# Outras fases, na cor original
	1790717436700154589: {skin = Look.PLASTER, repeat = Vector2(2.5, 2.5), recolor = 0.9},
	3994005688342535283: {skin = Look.BLOCKS, repeat = Vector2(0.65, 0.65), recolor = 1},
	-4943971984473925682: {skin = Look.PLANKS, repeat = Vector2(1.5, 1.5), recolor = 0.8},
	-8176498807596726125: {skin = Look.CHECKER, repeat = Vector2(0.3333, 0.3333)},
	-6790965226539752559: {skin = Look.YELLOW_BRICK, repeat = Vector2(0.65, 0.65), recolor = 1},
	5716957746051000957: {skin = Look.YELLOW_BRICK, repeat = Vector2(0.65, 0.65), recolor = 1},
	-1447102480791576787: {skin = Look.YELLOW_BRICK, repeat = Vector2(1.25, 1.25), recolor = 1},
	7217723233266119005: {skin = Look.SLABS, repeat = Vector2(0.65, 0.65), recolor = 1},
	-8359195895089962903: {skin = Look.PLANKS, repeat = Vector2(2, 4), recolor = 0.8},
	-2752980019424486062: {skin = Look.PLANKS, repeat = Vector2(1, 1), recolor = 0.8},
	-2004189594324183900: {skin = Look.PLANKS, repeat = Vector2(1, 1), recolor = 0.8, turn = true},
	-5605801977351629516: {skin = Look.PLANKS, repeat = Vector2(1, 1), recolor = 0.8},
	2500909971401215159: {skin = Look.PLANKS, repeat = Vector2(1.6, 5), recolor = 1},
	-3972594388653850042: {skin = Look.PLANKS, repeat = Vector2(1, 0.5), recolor = 1, turn = true},
	602817448827008782: {skin = Look.ROUGH_BRICK, repeat = Vector2(1.3, 2.6), recolor = 1},
	4072243793060852586: {skin = Look.PINK_BRICK, repeat = Vector2(1, 1), recolor = 1},
	-6826282660582312883: {skin = Look.ROUGH_BRICK, repeat = Vector2(1, 1), recolor = 1},
	6860905925785997078: {skin = Look.PINK_BRICK, repeat = Vector2(1, 1), recolor = 1},
	2245479574630349029: {skin = Look.MARBLE, repeat = Vector2(1, 1), recolor = 0.8},
}


static func find(texture_id: int) -> Dictionary:
	var skin: Dictionary = TEXTURES.get(texture_id, {})
	if skin.is_empty() or skin.has("kind"):
		return skin
	skin = skin.duplicate()
	skin.kind = KINDS[skin.skin]
	return skin
