class_name HeroVoice
extends AudioStreamPlayer
## A voz de quem nao e o Mario. O core avisa cada fala que o Mario teria, e aqui toca uma do
## personagem: as da Peach vem da ROM do Mario 64 e as do Luigi e do Yoshi, do Odyssey, sempre
## dos arquivos do proprio jogador. Sem eles, continua a voz do Mario.
##
## Nem a Peach nem o Luigi tem gritos de pulo nesses jogos. O VoiceMaker pega as vogais das falas
## deles e diz com elas o que o Mario diria, com a duracao e a melodia dele.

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

## As vogais de quem imita o Mario: [fala, comeco, fim, corte dos agudos em Hz], em segundos. M e
## de boca fechada e H, o sopro. O tom "base", em Hz, fica no lugar do la de 440 Hz do Mario.
const VOWELS := {
	Heroes.LUIGI: {
		"base": 262.0,
		"A": ["WsNvLuigiNPC_Hey_02", 0.09, 0.25], "O": ["WsNvLuigiNPC_Hey_02", 0.4, 0.78],
		"U": ["WsNvLuigiNPC_Hey_03", 0.56, 0.68, 2800.0], "E": ["WsNvLuigiNPC_Hey_01", 0.06, 0.18],
		"I": ["WsNvLuigiNPC_Hey_01", 0.38, 0.48], "M": ["WsNvLuigiNPC_Hey_03", 0.56, 0.68, 700.0],
		"H": ["WsNvLuigiNPC_Hey_03", 0.0, 0.03],
	},
	Heroes.PEACH: {
		"base": 325.0,
		"A": ["PeachThanks", 0.34, 0.42], "O": ["PeachMario2", 0.13, 0.25],
		"U": ["PeachMario2", 0.36, 0.45, 2800.0], "E": ["PeachThankYou", 0.15, 0.22],
		"I": ["PeachThanks", 0.96, 1.02], "M": ["PeachMario2", 0.36, 0.45, 700.0],
		"H": ["PeachThanks", 0.24, 0.29],
	},
}

## Id do som -> como o Mario o diz: [segundo, vogal, semitons a partir de 440 Hz, volume], medido
## nas falas dele no core.
const MIMICS := {
	0x00: [[0.0, "I", -3, 0.2], [0.06, "I", 0, 0.6], [0.12, "A", 4, 1.0], [0.19, "A", 5.5, 1.0], [0.26, "A", 3, 0.5], [0.33, "A", -1, 0.0]],
	0x01: [[0.0, "U", -5, 0.2], [0.07, "U", -1, 0.6], [0.14, "A", 3, 1.0], [0.21, "A", 3.5, 1.0], [0.29, "A", 1, 0.5], [0.36, "A", -3, 0.0]],
	0x02: [[0.0, "H", -5, 0.2], [0.05, "U", -3, 0.6], [0.12, "U", 3, 0.9], [0.19, "U", 5.5, 1.0], [0.26, "U", 3.5, 0.6], [0.33, "U", 0, 0.0]],
	0x03: [[0.0, "H", 1, 0.3], [0.04, "U", 2.5, 1.0], [0.1, "U", 4.5, 0.8], [0.15, "U", 4, 0.0], [0.19, "H", 1, 0.2], [0.23, "U", 2, 0.8],
			[0.3, "U", 3.5, 1.0], [0.4, "U", 0.5, 0.6], [0.52, "U", -5, 0.3], [0.6, "U", -8, 0.0]],
	0x04: [[0.0, "I", 3, 0.3], [0.05, "I", 5.5, 0.8], [0.11, "A", 7, 1.0], [0.18, "A", 5, 0.7], [0.23, "A", 2, 0.1], [0.26, "H", 3, 0.3], [0.3, "U", 5, 0.8],
			[0.4, "U", 6.5, 1.0], [0.52, "U", 5, 0.8], [0.66, "U", 2, 0.5], [0.8, "U", -1, 0.3], [0.95, "U", -4, 0.0]],
	0x05: [[0.0, "O", -5, 0.4], [0.05, "A", -4, 1.0], [0.13, "A", -5, 0.9], [0.24, "O", -9, 0.5], [0.34, "O", -12, 0.0]],
	0x06: [[0.0, "M", -9, 0.4], [0.08, "M", -6, 0.9], [0.17, "U", -2, 0.7], [0.25, "O", 2, 1.0], [0.32, "O", 4, 0.8], [0.4, "O", 2, 0.0]],
	0x07: [[0.0, "U", -1, 0.4], [0.06, "U", 1, 0.8], [0.12, "A", 3, 1.0], [0.2, "A", 1.5, 0.9], [0.27, "A", -1, 0.4], [0.33, "A", -4, 0.0]],
	0x08: [[0.0, "U", -1, 0.3], [0.06, "U", 1, 0.5], [0.14, "O", 4, 0.9], [0.23, "O", 7, 1.0], [0.33, "A", 6, 0.8], [0.43, "A", 1, 0.5], [0.52, "O", -4, 0.3], [0.62, "O", -8, 0.0]],
	0x09: [[0.0, "I", -8, 0.2], [0.12, "I", -5, 0.5], [0.24, "E", -4, 0.5], [0.34, "O", -7, 0.6], [0.44, "A", -6, 1.0], [0.55, "A", -7, 0.9], [0.7, "O", -11, 0.0]],
	0x0A: [[0.0, "A", 2, 0.6], [0.05, "A", 5, 1.0], [0.14, "A", 5.5, 1.0], [0.26, "A", 4, 0.9], [0.36, "O", 1, 0.6], [0.45, "U", -5, 0.4], [0.54, "U", -9, 0.0]],
	0x0B: [[0.0, "U", 4, 0.3], [0.08, "U", 4.5, 0.5], [0.17, "O", 2, 0.7], [0.26, "O", -5, 1.0], [0.36, "U", -10, 0.8], [0.46, "U", -13, 0.4], [0.55, "H", -15, 0.0]],
	0x0C: [[0.0, "H", -8, 0.2], [0.06, "I", -7, 0.5], [0.18, "I", -5, 0.7], [0.27, "E", -4, 0.4], [0.33, "U", 1, 0.4], [0.4, "I", 5, 0.8], [0.49, "I", 7, 1.0],
			[0.54, "U", 7.5, 0.5], [0.6, "O", 8, 1.0], [0.72, "O", 6, 1.0], [0.88, "O", 3.5, 0.8], [1.05, "O", 1.5, 0.5], [1.25, "U", -2, 0.0]],
	0x10: [[0.0, "U", -3, 0.2], [0.09, "U", 2, 0.5], [0.17, "A", 6, 1.0], [0.3, "A", 6, 1.0], [0.44, "A", 3.5, 0.8], [0.58, "A", 4, 0.8], [0.74, "A", 2.5, 0.7],
			[0.9, "A", 2.5, 0.8], [1.02, "O", 2, 0.9], [1.15, "U", 1, 0.7], [1.3, "U", -2, 0.0]],
	0x11: [[0.0, "H", -9, 0.3], [0.05, "A", -7, 1.0], [0.12, "A", -8, 0.6], [0.16, "H", -4, 0.2], [0.22, "A", 0, 0.9], [0.31, "A", 0.5, 0.9], [0.36, "H", 0, 0.2],
			[0.42, "A", -0.5, 1.0], [0.51, "A", -2, 0.7], [0.56, "H", -4, 0.2], [0.62, "A", -5, 0.7], [0.72, "A", -8, 0.4], [0.82, "A", -12, 0.0]],
	0x13: [[0.0, "O", -5, 0.5], [0.05, "A", -4, 0.9], [0.12, "A", -4, 1.0], [0.2, "O", -7, 0.7], [0.29, "O", -11, 0.0]],
	0x14: [[0.0, "U", -1, 0.3], [0.07, "A", 4, 1.0], [0.18, "A", 5, 0.9], [0.27, "O", 2, 0.5], [0.36, "A", 6, 1.0], [0.48, "A", 4, 0.9], [0.57, "O", 1, 0.5],
			[0.66, "A", 5, 1.0], [0.78, "A", 3, 0.9], [0.87, "O", -1, 0.5], [0.96, "A", 2, 0.8], [1.1, "A", 0, 0.7], [1.25, "O", -4, 0.0]],
	0x15: [[0.0, "O", -9, 0.2], [0.08, "O", -5.5, 0.7], [0.2, "A", -4, 1.0], [0.36, "A", -4.5, 1.0], [0.52, "O", -7, 0.8], [0.68, "O", -10.5, 0.5], [0.85, "U", -14, 0.3], [1.05, "U", -18, 0.0]],
	0x1F: [[0.0, "H", 1, 0.3], [0.04, "U", 4, 0.6], [0.09, "U", 8.5, 1.0], [0.18, "U", 8, 1.0], [0.28, "U", 5, 0.7], [0.4, "U", 1, 0.4], [0.54, "U", -4, 0.0]],
	0x20: [[0.0, "M", -1, 0.5], [0.07, "A", 2, 1.0], [0.16, "A", -4, 0.8], [0.22, "M", -8, 0.4], [0.28, "A", -10, 0.7], [0.38, "A", -10, 0.6], [0.44, "M", -8, 0.4],
			[0.52, "I", -4, 0.8], [0.63, "I", -3, 0.8], [0.71, "A", -10, 0.7], [0.86, "A", -14, 0.4], [1.0, "A", -17, 0.0]],
	0x23: [[0.0, "O", -7, 0.3], [0.08, "U", -4, 0.9], [0.2, "U", -1, 0.6], [0.28, "M", -5, 0.2], [0.36, "O", -5, 0.9], [0.48, "O", -3, 0.8], [0.56, "M", -7, 0.2],
			[0.64, "U", -4, 0.8], [0.76, "U", -7, 0.6], [0.84, "M", -10, 0.2], [0.92, "O", -8, 0.6], [1.05, "U", -12, 0.3], [1.2, "U", -15, 0.0]],
	0x2E: [[0.0, "U", 2, 0.3], [0.05, "U", 5, 0.7], [0.12, "A", 8.5, 1.0], [0.2, "A", 7, 0.6], [0.25, "A", 4, 0.1], [0.28, "H", 4, 0.3], [0.33, "A", 6, 0.9],
			[0.43, "A", 5.5, 1.0], [0.55, "A", 2, 0.7], [0.68, "A", -1, 0.5], [0.82, "A", -4.5, 0.3], [0.98, "A", -7.5, 0.0]],
	0x2F: [[0.0, "I", 5, 0.4], [0.05, "I", 7.5, 1.0], [0.14, "I", 7, 0.8], [0.2, "I", 4, 0.1], [0.24, "M", 4, 0.1], [0.28, "I", 7, 0.9], [0.4, "I", 6, 1.0],
			[0.54, "I", 4.5, 0.8], [0.68, "I", 3, 0.6], [0.82, "I", 1, 0.4], [1.0, "I", -1, 0.0]],
	0x30: [[0.0, "M", -4, 0.3], [0.05, "O", -2, 1.0], [0.14, "O", -3, 1.0], [0.26, "O", -1, 0.8], [0.36, "U", -4, 0.6], [0.5, "U", -9, 0.0]],
	0x34: [[0.0, "U", -2, 0.4], [0.07, "U", 0.5, 1.0], [0.16, "O", 2, 1.0], [0.26, "O", 1, 0.8], [0.38, "I", 0.5, 0.6], [0.52, "I", -1, 0.0]],
	0x36: [[0.0, "H", -9, 0.5], [0.08, "O", -8.5, 0.9], [0.2, "O", -6, 0.8], [0.28, "M", -2, 0.4], [0.34, "O", 1.5, 1.0], [0.48, "O", -2, 0.8], [0.56, "A", -9, 0.6],
			[0.66, "M", -12, 0.3], [0.72, "A", -11, 0.9], [0.84, "U", -13, 0.7], [0.93, "H", -10, 0.3], [0.99, "E", 1, 0.9], [1.12, "E", 2.5, 0.7], [1.25, "E", -2, 0.0]],
}
## Sons que o Mario repete com outro nome
const SAME := {
	0x1E: 0x00, 0x21: 0x04, 0x22: 0x07, 0x24: 0x01, 0x2B: 0x04, 0x2C: 0x04, 0x2D: 0x04,
}

## O Yoshi do Odyssey e um filhote; aqui ele fala um pouco mais grave
const YOSHI_PITCH := 0.86
## O que o Yoshi diz em cada caso: [fala] inteira ou [fala, comeco, fim, tom no comeco, tom no fim]
const YOSHI := {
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
}

const EDITOR_ROM := "res://../vendor/sm64ex/baserom.us.z64"
const EDITOR_FOLDER := "res://../build/voices_cache"
## O volume medio em que as falas ficam, perto do das do Mario no core
const LOUDNESS := 0.15
const FADE_IN := 0.006
const FADE_OUT := 0.035

## Para os testes
var said: Array[Kind] = []

var _lines: Dictionary = {} # Heroi -> { id do som -> [AudioStreamWAV] }
var _reading := -1
var _task := -1
var _read_lines := {}
var _priority := 0
var _last := {} # Id do som -> a ultima, para nao repetir


static func _get_path(key: String, editor: String) -> String:
	if not GameFiles.is_external():
		return ProjectSettings.globalize_path(editor)
	var file := ConfigFile.new()
	file.load(SetupWizard.PATHS)
	return str(file.get_value("paths", key, ""))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func has_voice(hero: int) -> bool:
	return not _lines.get(hero, {}).is_empty()


## Antes de cada tick: diz ao core de quem e a voz.
func before_tick(runtime: SM64Runtime, hero: int) -> void:
	if hero != Heroes.MARIO and hero not in _lines and _task < 0:
		_reading = hero
		_task = WorkerThreadPool.add_task(_read.bind(hero))
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_lines[_reading] = _read_lines
		if _read_lines.is_empty():
			print("  %s com a voz do Mario: faltam a ROM ou os sons do Odyssey" % Heroes.NAMES[_reading])
	runtime.set_own_voice(has_voice(hero))


func after_tick(runtime: SM64Runtime, hero: int) -> void:
	for sound in runtime.take_voices():
		say(hero, sound >> 16 & 0xFF, sound >> 8 & 0xFF)


func say(hero: int, id: int, priority := 0x80) -> void:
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

func _read(hero: int) -> void:
	var names: Array[String] = []
	if hero in VOWELS:
		for vowel: Variant in VOWELS[hero].values():
			if vowel is Array and vowel[0] not in names:
				names.append(vowel[0])
	else:
		for lines: Array in YOSHI.values():
			for line: Array in lines:
				if line[0] not in names:
					names.append(line[0])
	var folder := (GameFiles.folder.path_join("sounds") if GameFiles.is_external() else ProjectSettings.globalize_path(EDITOR_FOLDER)).path_join("voices")
	var sounds: Dictionary[String, AudioStreamWAV]
	if hero == Heroes.PEACH:
		sounds = OdysseySounds.load_or_read_effects("", folder, names)
		if sounds.is_empty():
			sounds = Sm64Voices.read(_get_path("rom", EDITOR_ROM))
			OdysseySounds.save(sounds, folder)
	else:
		sounds = OdysseySounds.load_or_read_effects(_get_path("romfs", MenuSounds.EDITOR_ROMFS), folder, names)
	_read_lines = {}
	if sounds.is_empty():
		return
	if hero in VOWELS:
		var maker := VoiceMaker.new(VOWELS[hero], sounds)
		for id: int in MIMICS:
			var line := maker.say(MIMICS[id])
			_read_lines[id] = [cut(line, 0.0, line.get_length(), 1.0, 1.0)]
		for id: int in SAME:
			_read_lines[id] = _read_lines[SAME[id]]
		return
	var lines := {}
	for kind: Kind in YOSHI:
		var pitch := YOSHI_PITCH if kind not in [Kind.TONGUE, Kind.SWALLOW] else 1.0
		lines[kind] = YOSHI[kind].map(func(line: Array) -> AudioStreamWAV:
			var sound := sounds[line[0]]
			return cut(sound, 0.0, sound.get_length(), pitch, pitch) if line.size() == 1 else cut(sound, line[1], line[2], line[3] * pitch, line[4] * pitch))
	for id: int in KINDS:
		_read_lines[id] = lines[KINDS[id]]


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
