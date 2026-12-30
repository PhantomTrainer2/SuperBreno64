class_name OdysseySounds
## Le do RomFS do jogador os sons dos menus do Odyssey: a musica do titulo, de um .bfstm, e
## os efeitos, do banco de sons. O proprio jogo faz isso, em segundos, e guarda o resultado
## em game_data/sounds. Pode rodar fora da linha principal.

const MUSIC := "RsBgmTitle.nk.48.dspadpcm"
## Os nomes que os efeitos tem no Odyssey
const EFFECTS: Array[String] = ["WsUiBaseSelect", "WsUiBaseDecide", "WsUiBaseBack"]
const EFFECT_ARCHIVE := "SeResourceStd2nd.aras"
## O que veio nas atualizacoes do jogo: cada um tem o proprio indice. Podem faltar no RomFS.
const PATCH_ARCHIVES: Array[String] = ["PatchBalloon.aras", "Patch01.aras"]

const DSP_ADPCM := 2
const FRAME_SAMPLES := 14
const FRAME_BYTES := 8
# Tipos de referencia dos arquivos da Nintendo
const WAVE_SOUND := 0x2202
const FULL_VOLUME := 127.0


## Devolve nome -> AudioStreamWAV: os ja guardados em output ou, na falta deles, os do RomFS.
## Vazio se algum nao pode ser lido.
static func load_or_read(romfs: String, output: String) -> Dictionary[String, AudioStreamWAV]:
	var sounds := _load(output, [MUSIC] + EFFECTS)
	if not sounds.is_empty() or romfs == "":
		return sounds
	for folder: String in [romfs, romfs.path_join("romfs")]:
		var data := folder.path_join("SoundData")
		if DirAccess.dir_exists_absolute(data):
			sounds = _read(data)
			break
	if sounds.is_empty():
		return sounds
	save(sounds, output)
	return sounds


## O mesmo para outros efeitos, como as vozes, que podem faltar em alguns RomFS.
static func load_or_read_effects(romfs: String, output: String, names: Array[String]) -> Dictionary[String, AudioStreamWAV]:
	var sounds := _load(output, names)
	if not sounds.is_empty() or romfs == "":
		return sounds
	for folder: String in [romfs, romfs.path_join("romfs")]:
		if DirAccess.dir_exists_absolute(folder.path_join("SoundData")):
			sounds = _read_effects(folder.path_join("SoundData"), names)
			break
	if not sounds.is_empty():
		save(sounds, output)
	return sounds


## Os que existirem, dos efeitos do jogo e das atualizacoes dele.
static func load_or_read_any(romfs: String, output: String, names: Array[String]) -> Dictionary[String, AudioStreamWAV]:
	var sounds := _load(output, names)
	if not sounds.is_empty():
		return sounds
	for folder: String in [romfs, romfs.path_join("romfs")]:
		var data := folder.path_join("SoundData")
		if romfs == "" or not DirAccess.dir_exists_absolute(data):
			continue
		var group := FileAccess.open(data.path_join(EFFECT_ARCHIVE), FileAccess.READ)
		var archive := FileAccess.get_file_as_bytes(data.path_join("SeData.bfsar"))
		if group != null and _is(archive, "FSAR"):
			_add_effects(archive, group, _find_group(group), names, sounds)
		for patch in PATCH_ARCHIVES:
			group = FileAccess.open(data.path_join(patch), FileAccess.READ)
			var start := _find_group(group, "FSAR") if group != null else -1
			if start >= 0:
				group.seek(start)
				_add_effects(group.get_buffer(group.get_length() - start), group, start, names, sounds)
		break
	save(sounds, output)
	# Sem o RomFS, ou com um incompleto, o que ja foi lido antes
	for name in names:
		if name not in sounds:
			sounds.merge(_load(output, [name]))
	return sounds


static func _add_effects(archive: PackedByteArray, group: FileAccess, start: int, names: Array[String], sounds: Dictionary[String, AudioStreamWAV]) -> void:
	for name in names:
		if name not in sounds:
			var effect := _read_effect(archive, group, start, name)
			if effect != null:
				sounds[name] = effect


static func save(sounds: Dictionary[String, AudioStreamWAV], output: String) -> void:
	DirAccess.make_dir_recursive_absolute(output)
	for name in sounds:
		ResourceSaver.save(sounds[name], _get_path(output, name), ResourceSaver.FLAG_COMPRESS)


static func _get_path(folder: String, name: String) -> String:
	return folder.path_join(name.get_slice(".", 0) + ".res")


static func _load(folder: String, names: Array) -> Dictionary[String, AudioStreamWAV]:
	var sounds: Dictionary[String, AudioStreamWAV] = {}
	for name: String in names:
		var path := _get_path(folder, name)
		var sound := ResourceLoader.load(path) as AudioStreamWAV if FileAccess.file_exists(path) else null
		if sound == null:
			return {}
		sounds[name] = sound
	return sounds


static func _read(folder: String) -> Dictionary[String, AudioStreamWAV]:
	var sounds: Dictionary[String, AudioStreamWAV] = {}
	var music := _read_stream(FileAccess.get_file_as_bytes(folder.path_join("stream/%s.bfstm" % MUSIC)))
	if music == null:
		return {}
	sounds[MUSIC] = music
	var effects := _read_effects(folder, EFFECTS)
	if effects.is_empty():
		return {}
	sounds.merge(effects)
	return sounds


static func _read_effects(folder: String, names: Array[String]) -> Dictionary[String, AudioStreamWAV]:
	var sounds: Dictionary[String, AudioStreamWAV] = {}
	var archive := FileAccess.get_file_as_bytes(folder.path_join("SeData.bfsar"))
	var group := FileAccess.open(folder.path_join(EFFECT_ARCHIVE), FileAccess.READ)
	if not _is(archive, "FSAR") or group == null:
		return {}
	var start := _find_group(group)
	for name in names:
		var effect := _read_effect(archive, group, start, name)
		if effect == null:
			return {}
		sounds[name] = effect
	return sounds


static func _is(data: PackedByteArray, magic: String) -> bool:
	return data.size() > 64 and data.slice(0, 4).get_string_from_ascii() == magic


## Onde comeca cada bloco do arquivo, depois do cabecalho de 8 bytes do bloco.
static func _find_blocks(data: PackedByteArray) -> PackedInt64Array:
	var blocks := PackedInt64Array()
	for i in data.decode_u16(16):
		blocks.append(data.decode_u32(20 + 12 * i + 4) + 8)
	return blocks


# Musica: .bfstm, com os canais intercalados em blocos

static func _read_stream(data: PackedByteArray) -> AudioStreamWAV:
	if not _is(data, "FSTM"):
		return null
	var blocks := _find_blocks(data)
	var info := blocks[0]
	var stream := info + data.decode_u32(info + 4)
	var channels := info + data.decode_u32(info + 20)
	var count := data.decode_u8(stream + 2)
	if data.decode_u8(stream) != DSP_ADPCM or count == 0 or data.decode_u32(channels) < count:
		return null
	var frames := data.decode_u32(stream + 12)
	var block_count := data.decode_u32(stream + 16)
	var block_size := data.decode_u32(stream + 20)
	var last_size := data.decode_u32(stream + 28)
	var last_padded := data.decode_u32(stream + 36)
	var samples := blocks[2] + data.decode_u32(stream + 52)
	var decoded: Array[PackedByteArray] = []
	for channel in mini(count, 2):
		var channel_info := channels + data.decode_u32(channels + 4 + 8 * channel + 4)
		var coefficients := channel_info + data.decode_u32(channel_info + 4)
		var joined := PackedByteArray()
		for block in block_count:
			var last := block == block_count - 1
			var start := samples + block * block_size * count + channel * (last_padded if last else block_size)
			joined.append_array(data.slice(start, start + (last_size if last else block_size)))
		decoded.append(_decode(joined, _read_coefficients(data, coefficients), frames))
	var loop := data.decode_u32(stream + 8) if data.decode_u8(stream + 1) else -1
	return _make_wave(decoded, data.decode_u32(stream + 4), loop)


# Efeitos: nome -> som -> banco de sons -> onda

static func _read_effect(archive: PackedByteArray, group: FileAccess, start: int, name: String) -> AudioStreamWAV:
	var sound := _find_sound(archive, name) if start >= 0 else {}
	if sound.is_empty():
		return null
	var bank_at := _find_file(archive, group, start, sound.file)
	if bank_at.y == 0:
		return null
	group.seek(bank_at.x)
	var bank := group.get_buffer(bank_at.y)
	if not _is(bank, "FWSD"):
		return null

	# A primeira nota do som diz qual onda toca
	var info := _find_blocks(bank)[0]
	var waves := info + bank.decode_u32(info + 4)
	var sounds := info + bank.decode_u32(info + 12)
	if sound.index >= bank.decode_u32(sounds):
		return null
	var entry := sounds + bank.decode_u32(sounds + 4 + 8 * sound.index + 4)
	var notes := entry + bank.decode_u32(entry + 20)
	var wave := bank.decode_u32(notes + bank.decode_u32(notes + 8))
	if wave >= bank.decode_u32(waves):
		return null
	var wave_archive := bank.decode_u32(waves + 4 + 8 * wave) & 0xFFFFFF
	var wave_index := bank.decode_u32(waves + 8 + 8 * wave)

	var info_block := _find_blocks(archive)[1]
	var wave_archives := info_block + archive.decode_u32(info_block + 3 * 8 + 4)
	var file := archive.decode_u32(wave_archives + archive.decode_u32(wave_archives + 4 + 8 * wave_archive + 4))
	var waves_at := _find_file(archive, group, start, file)
	if waves_at.y == 0:
		return null
	group.seek(waves_at.x)
	var header := group.get_buffer(64)
	if not _is(header + PackedByteArray([0]), "FWAR"):
		return null
	var blocks := _find_blocks(header)
	group.seek(waves_at.x + blocks[0] + 4 + 12 * wave_index + 4)
	var offset := group.get_32()
	var size := group.get_32()
	group.seek(waves_at.x + blocks[1] + offset)
	return _read_wave(group.get_buffer(size), sound.volume)


static func _find_sound(archive: PackedByteArray, name: String) -> Dictionary:
	var blocks := _find_blocks(archive)
	var strings := blocks[0] + archive.decode_u32(blocks[0] + 4)
	var wanted := name.to_ascii_buffer()
	var id := -1
	for i in archive.decode_u32(strings):
		var entry := strings + 4 + 12 * i
		if archive.decode_u32(entry + 8) == wanted.size() + 1:
			var text := strings + archive.decode_u32(entry + 4)
			if archive.slice(text, text + wanted.size()) == wanted:
				id = i
				break
	var sounds := blocks[1] + archive.decode_u32(blocks[1] + 4)
	for i in archive.decode_u32(sounds):
		var sound := sounds + archive.decode_u32(sounds + 4 + 8 * i + 4)
		# O primeiro campo opcional, quando existe, e o nome
		if archive.decode_u32(sound + 20) & 1 and archive.decode_u32(sound + 24) == id:
			if archive.decode_u16(sound + 12) != WAVE_SOUND:
				return {}
			return {
				file = archive.decode_u32(sound),
				volume = archive.decode_u8(sound + 8) / FULL_VOLUME,
				index = archive.decode_u32(sound + archive.decode_u32(sound + 16)),
			}
	return {}


## O .aras e um SARC com um unico arquivo: o grupo ou, nas atualizacoes, um indice com tudo dentro.
static func _find_group(file: FileAccess, magic := "FGRP") -> int:
	file.seek(0)
	var header := file.get_buffer(64)
	if not _is(header + PackedByteArray([0]), "SARC"):
		return -1
	var start := header.decode_u32(12)
	file.seek(start)
	return start if file.get_buffer(4).get_string_from_ascii() == magic else -1


## Posicao e tamanho de um dos arquivos do grupo.
static func _find_file(archive: PackedByteArray, file: FileAccess, start: int, id: int) -> Vector2i:
	file.seek(start)
	if file.get_buffer(4).get_string_from_ascii() == "FSAR":
		var parts := _find_blocks(archive)
		var files := parts[1] + archive.decode_u32(parts[1] + 6 * 8 + 4)
		if id >= archive.decode_u32(files):
			return Vector2i.ZERO
		var place := files + archive.decode_u32(files + 4 + 8 * id + 4)
		place += archive.decode_u32(place + 4)
		return Vector2i(start + parts[2] + archive.decode_u32(place + 4), archive.decode_u32(place + 8))
	file.seek(start)
	var blocks := _find_blocks(file.get_buffer(64))
	file.seek(start + blocks[0])
	var count := file.get_32()
	var table := file.get_buffer(8 * count)
	for i in count:
		file.seek(start + blocks[0] + table.decode_u32(8 * i + 4))
		var entry := file.get_buffer(16)
		if entry.decode_u32(0) == id:
			return Vector2i(start + blocks[1] + entry.decode_u32(8), entry.decode_u32(12)) if entry.decode_s32(8) != -1 else Vector2i.ZERO
	return Vector2i.ZERO


static func _read_wave(data: PackedByteArray, volume: float) -> AudioStreamWAV:
	if not _is(data, "FWAV"):
		return null
	var blocks := _find_blocks(data)
	var info := blocks[0]
	if data.decode_u8(info) != DSP_ADPCM:
		return null
	var frames := data.decode_u32(info + 12)
	var channels := info + 20
	var decoded: Array[PackedByteArray] = []
	for channel in mini(data.decode_u32(channels), 2):
		var channel_info := channels + data.decode_u32(channels + 4 + 8 * channel + 4)
		var start := blocks[1] + data.decode_u32(channel_info + 4)
		var coefficients := channel_info + data.decode_u32(channel_info + 12)
		decoded.append(_decode(data.slice(start, start + ceili(float(frames) / FRAME_SAMPLES) * FRAME_BYTES),
				_read_coefficients(data, coefficients), frames, volume))
	return _make_wave(decoded, data.decode_u32(info + 4), -1)


# DSP-ADPCM: quadros de 8 bytes, com 14 amostras previstas a partir das duas anteriores

static func _read_coefficients(data: PackedByteArray, start: int) -> PackedInt32Array:
	var coefficients := PackedInt32Array()
	for i in 16:
		coefficients.append(data.decode_s16(start + 2 * i))
	return coefficients


static func _decode(data: PackedByteArray, coefficients: PackedInt32Array, frames: int, volume := 1.0) -> PackedByteArray:
	var output := PackedByteArray()
	output.resize(frames * 2)
	var before := 0
	var last := 0
	var done := 0
	var position := 0
	while done < frames:
		var header := data[position]
		var scale := 2048 << (header & 15)
		var predictor := (header >> 4) * 2
		var a := coefficients[predictor]
		var b := coefficients[predictor + 1]
		for i in mini(FRAME_SAMPLES, frames - done):
			var pair := data[position + 1 + (i >> 1)]
			var nibble := pair & 15 if i & 1 else pair >> 4
			if nibble > 7:
				nibble -= 16
			var sample := clampi((nibble * scale + 1024 + a * last + b * before) >> 11, -32768, 32767)
			before = last
			last = sample
			output.encode_s16(done * 2, roundi(sample * volume) if volume != 1.0 else sample)
			done += 1
		position += FRAME_BYTES
	return output


static func _make_wave(channels: Array[PackedByteArray], rate: int, loop: int) -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = rate
	wave.stereo = channels.size() == 2
	var frames := channels[0].size() / 2
	if wave.stereo:
		var mixed := PackedByteArray()
		mixed.resize(frames * 4)
		for i in frames:
			mixed.encode_u16(i * 4, channels[0].decode_u16(i * 2))
			mixed.encode_u16(i * 4 + 2, channels[1].decode_u16(i * 2))
		wave.data = mixed
	else:
		wave.data = channels[0]
	if loop >= 0:
		wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wave.loop_begin = loop
		wave.loop_end = frames
	return wave
