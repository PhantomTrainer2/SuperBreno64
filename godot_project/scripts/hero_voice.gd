class_name HeroVoice
extends AudioStreamPlayer
## A voz de quem nao e o Mario. O core avisa cada fala que o Mario teria, e aqui toca a do
## personagem, sempre feita dos arquivos do proprio jogador. Sem eles, continua a voz do Mario.
##
## Todos falam com as gravacoes deles no Odyssey; as do Luigi e parte das da Peach vieram nas
## atualizacoes do jogo. Quem nao as tem no RomFS ouve as falas do Mario 64, com a voz trocada
## pelo VoiceChanger.

enum Kind { NONE, JUMP, CHEER, EFFORT, THROW, SCARED, FALL, HURT, TONGUE, SWALLOW, FLUTTER }

## Id do som no SM64 (SOUND_MARIO_*) -> o que se diz. O resto, como roncar e tossir, fica em silencio.
const KINDS := {
	0x00: Kind.JUMP, 0x01: Kind.JUMP, 0x02: Kind.JUMP, 0x03: Kind.JUMP, 0x04: Kind.CHEER,
	0x05: Kind.EFFORT, 0x06: Kind.EFFORT, 0x07: Kind.THROW, 0x08: Kind.SCARED, 0x09: Kind.EFFORT,
	0x0A: Kind.HURT, 0x0B: Kind.HURT, 0x0C: Kind.CHEER, 0x10: Kind.FALL, 0x11: Kind.CHEER, 0x13: Kind.EFFORT,
	0x14: Kind.HURT, 0x15: Kind.FALL, 0x1E: Kind.THROW, 0x1F: Kind.THROW, 0x20: Kind.SCARED, 0x21: Kind.CHEER,
	0x22: Kind.THROW, 0x23: Kind.FALL, 0x24: Kind.THROW, 0x2B: Kind.CHEER, 0x2C: Kind.CHEER, 0x2D: Kind.CHEER,
	0x2E: Kind.CHEER, 0x2F: Kind.CHEER, 0x30: Kind.HURT, 0x34: Kind.CHEER, 0x36: Kind.CHEER,
	0xF0: Kind.TONGUE, 0xF1: Kind.SWALLOW, 0xF2: Kind.FLUTTER,
}

## Id do som -> a gravacao do Mario: [banco, instrumento, semitom no comeco, semitom no fim], e
## as vezes onde o jogo a corta, em segundos. Os tons sao os da sequencia de sons do jogo.
const MARIO := {
	0x00: [10, 9, -1, -2], 0x01: [8, 1, -3, -3], 0x02: [8, 0, -2, 2], 0x03: [10, 1, 0, 5],
	0x04: [8, 4, 1, -2], 0x05: [8, 5, -3, 0], 0x06: [8, 6, 3, 3, 0.42], 0x07: [8, 7, -3, -3],
	0x08: [8, 8, -1, -1, 0.6], 0x09: [8, 9, -1, -1], 0x0A: [8, 10, 0, 0], 0x0B: [8, 11, -3, -3],
	0x0C: [8, 12, -1, 2], 0x10: [10, 0, -2, -2, 1.9], 0x11: [8, 3, -1, -1], 0x13: [10, 6, 2, 2],
	0x14: [10, 5, -2, -2], 0x15: [10, 4, -2, -2, 1.55], 0x1F: [10, 10, 1, -3], 0x20: [10, 11, -1, -3],
	0x23: [10, 13, -1, -1], 0x2E: [8, 24, 0, 0], 0x2F: [8, 25, 0, 0], 0x30: [8, 16, 0, 0],
	0x34: [8, 20, 0, 0], 0x36: [8, 22, 0, 0],
}
## Sons que o Mario repete com outro nome
const SAME := {
	0x1E: 0x00, 0x21: 0x04, 0x22: 0x07, 0x24: 0x01, 0x2B: 0x04, 0x2C: 0x04, 0x2D: 0x04,
}
## Como a voz do Mario vira a de cada um: [garganta, para onde vai o la de 440 Hz, quanto a
## melodia varia, timbre em dB de grave a agudo]
const SPEAKERS := {
	Heroes.LUIGI: [0.94, 390.0, 0.97, [-1.0, 4.0, 0.0, -2.0, 1.5, 0.0, 0.0]],
	Heroes.PEACH: [1.17, 455.0, 0.75, [5.0, 3.0, 1.0, -1.0, -3.0, -2.0, -2.0]],
}

## O Yoshi fala quase como no Odyssey, so um pouco menos agudo
const YOSHI_PITCH := 0.95
## O que cada um diz em cada caso: [fala] inteira ou [fala, comeco, fim, tom no comeco, tom no fim].
## Um numero no lugar do caso e so aquele som.
const LINES := {
	Heroes.LUIGI: {
		Kind.JUMP: [["WsNvLuigi_Reaction_LU_14_05"], ["WsNvLuigi_Reaction_rc_LuV_i_04_01"], ["WsNvLuigi_Reaction_rc_LuV_m_07_04"], ["WsNvLuigi_Reaction_rc_LuV_l_07_03"]],
		Kind.CHEER: [["WsNvLuigi_Start_rc_LuV_k_09_type2_Wahhoo"], ["WsNvLuigi_Start_rc_LuV_k_09_02"], ["WsNvLuigi_Happy_LU_08_05"]],
		Kind.EFFORT: [["WsNvLuigi_Normal_rc_LuV_l_02_01"], ["WsNvLuigi_Reaction_LU_14_04"], ["WsNvLuigi_Reaction_LU_14_00"]],
		Kind.THROW: [["WsNvLuigi_AppearSign_LU_12_Statue_11"], ["WsNvLuigi_Reaction_rc_LuV_m_07_03"], ["WsNvLuigi_Hey_rc_LuV_m_04_02"]],
		Kind.SCARED: [["WsNvLuigi_Surprise_LU_14_02"], ["WsNvLuigi_Surprise_LU_14_03"]],
		Kind.FALL: [["WsNvLuigiNPC_Ho", 0.0, 0.9, 1.25, 0.7]],
		Kind.HURT: [["WsNvLuigi_Reaction_rc_LuV_l_07_01"], ["WsNvLuigi_Reaction_rc_LuV_i_01_03"], ["WsNvLuigi_Reaction_rc_LuV_l_07_02"]],
	},
	Heroes.PEACH: {
		Kind.JUMP: [["WsNvPeachExplorerTalk02"], ["WsNvPeachExplorerTalk03"], ["WsNvPeachExplorerTalk04"], ["WsNvPeachExplorerTalk05"]],
		Kind.CHEER: [["WsNvPeach_a04_021"], ["WsNvPeach_a04_022"], ["WsNvPeach_b04_003"], ["WsNvPeach_b04_006"], ["WsNvPeachReaction3"]],
		Kind.EFFORT: [["WsNvPeach_a05_02"], ["WsNvPeach_a05_01"], ["WsNvPeachExplorerAsk03", 0.0, 0.25, 1.0, 1.0]],
		Kind.THROW: [["WsNvPeach_b01_008"], ["WsNvPeachExplorerTalk04"], ["WsNvPeachExplorerTalk02"]],
		Kind.SCARED: [["WsNvPeachReaction2"]],
		Kind.FALL: [["WsNvPeachReaction1", 0.0, 0.58, 1.05, 0.55]],
		Kind.HURT: [["WsNvPeach_a05_08"], ["WsNvPeachReaction2"]],
	},
	Heroes.YOSHI: {
		Kind.JUMP: [["WsNvYoshiJump_ha"], ["WsNvYoshiJump_ho_2"], ["WsNvYoshiJump_ya"], ["WsNvYoshiJumpM_Yah"], ["WsNvYoshiJumpM_Ya"]],
		Kind.CHEER: [["WsNvYoshiJumpL_Yahoo"], ["WsNvYoshiJumpL_Fuhoo"], ["WsNvYoshiYoshi"]],
		Kind.EFFORT: [["WsNvYoshiWallKeep02"], ["WsNvYoshiJumpM_Fu"]],
		Kind.THROW: [["WsNvYoshiWallKeep03"], ["WsNvYoshiJumpS"], ["WsNvYoshiJumpM_Yah02"]],
		Kind.SCARED: [["WsNvYoshiJumpM_Fu02"]],
		Kind.FALL: [["WsNvYoshiJumpL_Fuhoo", 0.0, 0.94, 1.05, 0.6]],
		Kind.HURT: [["WsNvYoshiDamage"]],
		Kind.TONGUE: [["WsNvYoshiPeron"]],
		Kind.SWALLOW: [["WsNmYoshiSwallow"]],
		Kind.FLUTTER: [["WsNvYoshiHunbari01"], ["WsNvYoshiHunbari02"]],
	},
}
## O mesmo, para sons em que cabe uma fala propria: pulo duplo, "here we go", risada, fogo,
## morte, "mamma mia", afogamento, quique e "so long, Bowser"
const SPECIAL := {
	Heroes.LUIGI: {
		0x03: [["WsNvLuigi_Reaction_rc_LuV_i_06_03"], ["WsNvLuigi_Reaction_rc_LuV_i_06_04"]],
		0x0C: [["WsNvLuigi_HereWeGo_LU_10_06"], ["WsNvLuigi_LetsGo_rc_LuV_k_01_type4_LetsGo"]],
		0x11: [["WsNvLuigiNPC_Fufu"]],
		0x14: [["WsNvLuigi_Cold_LU_15_1_09"]],
		0x15: [["WsNvLuigi_UnHappy_LU_09_04"]],
		0x20: [["WsNvLuigi_Unhappy_rc_LuV_j_06_04"]],
		0x23: [["WsNvLuigi_UnHappy_rc_LuV_j_06_05"]],
		0x34: [["WsNvLuigi_Wow_LU_08_08"]],
		0x36: [["WsNvLuigi_WayToGo_LU_08_02"], ["WsNvLuigi_WayToGo_LU_08_11_02"]],
	},
	Heroes.PEACH: {
		0x03: [["WsNvPeachReaction1"], ["WsNvPeach_b01_008"]],
		0x0C: [["WsNvPeach_b03_005"], ["WsNvPeach_b04_002"], ["WsNvPeachExplorerTalk01"]],
		0x14: [["WsNvPeachReaction3"]],
		0x15: [["WsNvPeach_a05_06"]],
		0x20: [["WsNvPeachExplorerSad01"]],
		0x23: [["WsNvPeach_a05_05"]],
		0x34: [["WsNvPeachExplorerAsk03"]],
	},
}

const EDITOR_ROM := "res://../vendor/sm64ex/baserom.us.z64"
const EDITOR_FOLDER := "res://../build/voices_cache"
## O volume medio em que as falas ficam, perto do das do Mario no core
const LOUDNESS := 0.15
const FADE_IN := 0.006
const FADE_OUT := 0.035

## Para os testes; NONE e o que ficou calado enquanto a voz era lida
var said: Array[Kind] = []

# Valem para o jogo inteiro: o menu ja as prepara quando se escolhe o personagem
static var _lines := {} # Heroi -> { id do som -> [AudioStreamWAV] }
static var _tasks := {} # Heroi -> [tarefa, { id do som -> [AudioStreamWAV] }]

var _priority := 0
var _last := {} # Id do som -> a ultima, para nao repetir


static func _get_path(key: String, editor: String) -> String:
	if not GameFiles.is_external():
		return ProjectSettings.globalize_path(editor)
	var file := ConfigFile.new()
	file.load(SetupWizard.PATHS)
	return str(file.get_value("paths", key, ""))


func _exit_tree() -> void:
	for hero: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[hero][0])
	_tasks.clear()


static func has_voice(hero: int) -> bool:
	return not _lines.get(hero, {}).is_empty()


## Comeca a ler as falas de alguem, sem esperar.
static func prepare(hero: int) -> void:
	if hero != Heroes.MARIO and hero not in _lines and hero not in _tasks:
		var lines := {}
		_tasks[hero] = [WorkerThreadPool.add_task(_read.bind(hero, lines)), lines]


## Antes de cada tick: diz ao core de quem e a voz.
func before_tick(runtime: SM64Runtime, hero: int) -> void:
	prepare(hero)
	if hero in _tasks and WorkerThreadPool.is_task_completed(_tasks[hero][0]):
		WorkerThreadPool.wait_for_task_completion(_tasks[hero][0])
		_lines[hero] = _tasks[hero][1]
		_tasks.erase(hero)
		if not has_voice(hero):
			print("  %s com a voz do Mario: faltam a ROM ou os sons do Odyssey" % Heroes.NAMES[hero])
	# Enquanto le, ninguem fala: a voz do Mario so serve para quem nao tem outra
	runtime.set_own_voice(has_voice(hero) or hero in _tasks)


func after_tick(runtime: SM64Runtime, hero: int) -> void:
	for sound in runtime.take_voices():
		say(hero, sound >> 16 & 0xFF, sound >> 8 & 0xFF)


func say(hero: int, id: int, priority := 0x80) -> void:
	if hero in _tasks:
		said.append(Kind.NONE)
	var choices: Array = _lines.get(hero, {}).get(id, [])
	if choices.is_empty() or (playing and priority < _priority):
		return
	var choice := randi() % choices.size()
	if choices.size() > 1 and choice == _last.get(id, -1):
		choice = (choice + 1) % choices.size()
	_last[id] = choice
	_priority = priority
	stream = choices[choice]
	play()
	said.append(KINDS[id])
	if said.size() > 100:
		said.pop_front()


# Fora da linha principal

static func _read(hero: int, read_lines: Dictionary) -> void:
	var folder := (GameFiles.folder.path_join("sounds") if GameFiles.is_external() else ProjectSettings.globalize_path(EDITOR_FOLDER)).path_join("voices")
	_read_recorded(hero, folder, read_lines)
	if read_lines.is_empty() and hero in SPEAKERS:
		_read_mario(hero, folder, read_lines)


static func _read_mario(hero: int, folder: String, read_lines: Dictionary) -> void:
	var places := {}
	for id: int in MARIO:
		places["Mario%02X" % id] = MARIO[id]
	var names: Array[String] = []
	names.assign(places.keys())
	var sounds := OdysseySounds.load_or_read_effects("", folder, names)
	if sounds.is_empty():
		sounds = Sm64Voices.read(_get_path("rom", EDITOR_ROM), places)
		OdysseySounds.save(sounds, folder)
	if sounds.is_empty():
		return
	var speaker: Array = SPEAKERS[hero]
	for id: int in MARIO:
		var sound := sounds["Mario%02X" % id]
		var line: Array = MARIO[id]
		var wave := AudioStreamWAV.new()
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.mix_rate = VoiceChanger.RATE
		wave.data = VoiceChanger.change(VoiceChanger.play(sound.data, sound.mix_rate, line[2], line[3]),
				speaker[0], speaker[1], speaker[2], speaker[3])
		read_lines[id] = [cut(wave, 0.0, line[4] if line.size() > 4 else wave.get_length(), 1.0, 1.0)]
	for id: int in SAME:
		read_lines[id] = read_lines[SAME[id]]


static func _read_recorded(hero: int, folder: String, read_lines: Dictionary) -> void:
	var special: Dictionary = SPECIAL.get(hero, {})
	var names: Array[String] = []
	for lines: Array in LINES[hero].values() + special.values():
		for line: Array in lines:
			if line[0] not in names:
				names.append(line[0])
	var sounds := OdysseySounds.load_or_read_any(_get_path("romfs", MenuSounds.EDITOR_ROMFS), folder, names)
	var known := {}
	for kind: Kind in LINES[hero]:
		var pitch := YOSHI_PITCH if hero == Heroes.YOSHI and kind not in [Kind.TONGUE, Kind.SWALLOW] else 1.0
		known[kind] = _cut_all(LINES[hero][kind], sounds, pitch)
		# Sem as atualizacoes, a Peach ainda pode falar; o Luigi, nao
		if known[kind].is_empty() and kind == Kind.JUMP:
			return
	for id: int in KINDS:
		var lines: Array = _cut_all(special[id], sounds, 1.0) if id in special else []
		if lines.is_empty():
			lines = known.get(KINDS[id], [])
		if lines.is_empty() and id < 0xF0:
			lines = known[Kind.JUMP]
		if not lines.is_empty():
			read_lines[id] = lines


static func _cut_all(lines: Array, sounds: Dictionary[String, AudioStreamWAV], pitch: float) -> Array:
	return lines.filter(func(line: Array) -> bool: return line[0] in sounds).map(func(line: Array) -> AudioStreamWAV:
		var sound := sounds[line[0]]
		return cut(sound, 0.0, sound.get_length(), pitch, pitch) if line.size() == 1 else cut(sound, line[1], line[2], line[3] * pitch, line[4] * pitch))


## Um pedaco de uma fala, com o tom mudando do comeco ao fim e no volume das outras.
static func cut(sound: AudioStreamWAV, from: float, to: float, pitch: float, last_pitch: float) -> AudioStreamWAV:
	var channels := 2 if sound.stereo else 1
	var data := sound.data
	var frames := data.size() / (2 * channels)
	var end := mini(roundi(to * sound.mix_rate), frames) - 1
	var start := from * sound.mix_rate
	var position := start
	var samples := PackedFloat32Array()
	var energy := 0.0
	while position < end:
		var index := int(position)
		var a := data.decode_s16(index * 2 * channels) / 32768.0
		var b := data.decode_s16((index + 1) * 2 * channels) / 32768.0
		var sample := lerpf(a, b, position - index)
		samples.append(sample)
		energy += sample * sample
		position += lerpf(pitch, last_pitch, (position - start) / (end - start))
	var peak := 0.0
	for sample in samples:
		peak = maxf(peak, absf(sample))
	var gain := minf(LOUDNESS / maxf(sqrt(energy / maxi(samples.size(), 1)), 0.001), 0.95 / maxf(peak, 0.001))
	var fade_in := FADE_IN * sound.mix_rate
	var fade_out := FADE_OUT * sound.mix_rate
	var output := PackedByteArray()
	output.resize(samples.size() * 2)
	for i in samples.size():
		var level := gain * minf(minf(i / fade_in, (samples.size() - i) / fade_out), 1.0)
		output.encode_s16(i * 2, clampi(roundi(samples[i] * level * 32767.0), -32768, 32767))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = sound.mix_rate
	wave.data = output
	return wave
