class_name SaveSlots
## Os 4 saves de cada ROM, cada um na sua pasta. O primeiro fica na pasta que ja existia antes de
## haver 4, para ninguem perder nada.

const COUNT := 4
const FILE := "sm64_save_file.bin"
## O das hackroms e a memoria do cartucho, com os jogos no mesmo formato
const ROM_FILE := "save.eep"

# SaveFile em src/game/save_file.h, com os bytes na ordem do N64 nos dois arquivos
const FLAGS := 8
const COURSE_STARS := 12
const SIGNATURE := 0x4441
## Onde a assinatura fica no jogo original. As hackroms com mais fases a empurram para diante, e
## nao guardam as moedas, que vem entre as estrelas e ela.
const ORIGINAL_SIGNATURE := 52
const COIN_SCORES := 15
const STAR_BITS := 0x7F # O outro bit e o do canhao aberto


static func get_dir(base: String, slot: int) -> String:
	return base if slot == 0 else "%s_slot%d" % [base, slot + 1]


## O core cria o arquivo mesmo sem nada salvo: vale o primeiro jogo dele ter alguma flag.
static func has_progress(directory: String) -> bool:
	var data := _read(directory)
	return data.size() >= COURSE_STARS and data.decode_u32(FLAGS) != 0


static func count_stars(directory: String) -> int:
	var data := _read(directory)
	var end := _find_signature(data)
	if end < 0:
		return 0
	if end == ORIGINAL_SIGNATURE:
		end -= COIN_SCORES
	var stars := _count_bits(data[FLAGS] & STAR_BITS) # As do castelo
	for i in range(COURSE_STARS, end):
		stars += _count_bits(data[i] & STAR_BITS)
	return stars


static func describe(base: String, slot: int) -> String:
	var directory := get_dir(base, slot)
	return "Save %d  ·  %s" % [slot + 1, "★ %d" % count_stars(directory) if has_progress(directory) else "vazio"]


## O destino vira uma copia exata.
static func copy(from: String, to: String) -> void:
	if from == to or not DirAccess.dir_exists_absolute(from):
		return
	erase(to)
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from.path_join(file), to.path_join(file))


static func erase(directory: String) -> void:
	if not DirAccess.dir_exists_absolute(directory):
		return
	for file in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))


## Apaga um save do jogador. O ultimo apagado fica ao lado, para quem se arrepender.
static func discard(directory: String) -> void:
	if has_progress(directory):
		copy(directory, directory + "_old")
	erase(directory)


static func clone(base: String, from: int, to: int) -> void:
	if from == to or not has_progress(get_dir(base, from)):
		return
	discard(get_dir(base, to))
	copy(get_dir(base, from), get_dir(base, to))


## Antes dos 4 saves, o co-op comecado do zero tinha uma pasta so dele: passa para o primeiro vazio.
static func adopt_room(base: String) -> void:
	var room := base + "_room"
	if not has_progress(room):
		return
	for slot in COUNT:
		if not has_progress(get_dir(base, slot)):
			copy(room, get_dir(base, slot))
			if has_progress(get_dir(base, slot)):
				erase(room)
			return


## Depois da assinatura vem a soma de tudo o que ha antes, com ela: nenhuma fase se passa por uma.
static func _find_signature(data: PackedByteArray) -> int:
	var sum := (SIGNATURE >> 8) + (SIGNATURE & 0xFF)
	for i in mini(COURSE_STARS, data.size()):
		sum += data[i]
	for at in range(COURSE_STARS, data.size() - 3, 2):
		if (data[at] << 8 | data[at + 1]) == SIGNATURE and (data[at + 2] << 8 | data[at + 3]) == sum & 0xFFFF:
			return at
		sum += data[at] + data[at + 1]
	return -1


static func _read(directory: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(directory.path_join(ROM_FILE if Roms.is_hack() else FILE))


static func _count_bits(value: int) -> int:
	var count := 0
	while value > 0:
		count += value & 1
		value >>= 1
	return count
