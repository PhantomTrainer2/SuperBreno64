class_name Places
## Onde se entra em cada fase. Os teleportes so vao a lugares desta lista: o que chega
## pela rede escolhe um deles, nunca uma entrada qualquer.

## level_num -> [nome, no de entrada na area 1]
const ENTRIES: Dictionary[int, Array] = {
	16: ["Jardim do Castelo", 0], 6: ["Castelo", 1], 26: ["Pátio do Castelo", 1],
	9: ["Bob-omb Battlefield", 10], 24: ["Whomp's Fortress", 10], 12: ["Jolly Roger Bay", 10], 5: ["Cool, Cool Mountain", 10],
	4: ["Big Boo's Haunt", 10], 7: ["Hazy Maze Cave", 10], 22: ["Lethal Lava Land", 10], 8: ["Shifting Sand Land", 10],
	23: ["Dire, Dire Docks", 10], 10: ["Snowman's Land", 10], 11: ["Wet-Dry World", 10], 36: ["Tall, Tall Mountain", 10],
	13: ["Tiny-Huge Island", 10], 14: ["Tick Tock Clock", 10], 15: ["Rainbow Ride", 10],
	17: ["Bowser in the Dark World", 10], 19: ["Bowser in the Fire Sea", 10], 21: ["Bowser in the Sky", 10],
	30: ["Arena do Bowser 1", 10], 33: ["Arena do Bowser 2", 10], 34: ["Arena do Bowser 3", 10],
	27: ["Princess's Secret Slide", 10], 20: ["Secret Aquarium", 10], 31: ["Wing Mario over the Rainbow", 10],
	28: ["Metal Cap", 10], 29: ["Wing Cap", 10], 18: ["Vanish Cap", 10],
}

const HACK_AREAS := 32

## Outras areas de cada fase: [area, no] por onde se entra. As que o jogo so alcanca
## andando (check_instant_warp) entram pela vizinha, e o core troca de area na chegada.
const AREAS: Dictionary[int, Dictionary] = {
	6: {2: [2, 0], 3: [3, 0]}, 5: {2: [2, 10]}, 12: {2: [2, 10]}, 22: {2: [2, 10]}, 10: {2: [2, 10]}, 23: {2: [1, 10]},
	8: {2: [2, 10], 3: [2, 10]}, 13: {2: [2, 10], 3: [3, 10]}, 36: {2: [2, 10], 3: [2, 10], 4: [4, 10]}, 11: {2: [1, 10]},
}


## O nome da fase na ROM escolhida.
static func get_title(level_num: int) -> String:
	return Roms.get_course_name(PlayersPanel.COURSES[level_num]) if Roms.is_hack() and level_num in PlayersPanel.COURSES else ENTRIES[level_num][0]


## Para SM64Runtime.join(), ou {} se nao for um lugar conhecido.
static func get_location(level_num: int, area_index: int, act: int) -> Dictionary:
	if level_num not in ENTRIES:
		return {}
	var entry: Array = [1, ENTRIES[level_num][1]] if area_index == 1 else AREAS.get(level_num, {}).get(area_index, [])
	if entry.is_empty() and Roms.is_hack() and area_index >= 0 and area_index < HACK_AREAS:
		# As areas de um hack sao outras; o motor acha a entrada, e recusa a area que nao existe
		entry = [maxi(area_index, 1), 10]
	if entry.is_empty():
		return {}
	return {level_num = level_num, area_index = area_index, act = clampi(act, 0, 6), entry_area = entry[0], entry_node = entry[1]}
