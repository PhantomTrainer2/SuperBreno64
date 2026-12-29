class_name HeroVoice
extends AudioStreamPlayer
## A voz de quem nao e o Mario. O core avisa cada fala que o Mario teria, e aqui toca a do
## personagem, sempre feita dos arquivos do proprio jogador. Sem eles, continua a voz do Mario.
##
## O Yoshi tem as falas dele no Odyssey. O Luigi e a Peach nao tem gritos em nenhum dos dois
## jogos: dizem as do Mario 64, com a voz trocada pelo VoiceChanger. O timbre da Peach vem do
## que ela diz na carta e no final do Mario 64.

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
## melodia varia, timbre em dB de grave a agudo]. Medido nas falas da Peach no Mario 64 e nas do
## Luigi no Odyssey e nos desenhos.
const SPEAKERS := {
	Heroes.LUIGI: [0.94, 390.0, 0.97, [-1.0, 4.0, 0.0, -2.0, 1.5, 0.0, 0.0]],
	Heroes.PEACH: [1.0, 470.0, 0.75, []],
}
## As gravacoes da Peach na ROM: [banco, instrumento]
const PEACH := {
	"PeachLetter": [10, 15], "PeachMario": [10, 16], "PeachStars": [10, 17], "PeachThanks": [10, 18],
	"PeachThankYou": [10, 19], "PeachSpecial": [10, 20], "PeachCake": [10, 21], "PeachForMario": [10, 22],
	"PeachMario2": [10, 23],
}
## A garganta dela perto da do Mario, e quanto do timbre vem direto das gravacoes
const PEACH_TRACT := 1.17
const PEACH_LIKENESS := 0.75

## O Yoshi fala quase como no Odyssey, so um pouco menos agudo
const YOSHI_PITCH := 0.95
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
	if hero in SPEAKERS:
		_read_mario(hero, folder, read_lines)
	else:
		_read_yoshi(folder, read_lines)


static func _read_mario(hero: int, folder: String, read_lines: Dictionary) -> void:
	var places := {}
	for id: int in MARIO:
		places["Mario%02X" % id] = MARIO[id]
	if hero == Heroes.PEACH:
		places.merge(PEACH)
	var names: Array[String] = []
	names.assign(places.keys())
	var sounds := OdysseySounds.load_or_read_effects("", folder, names)
	if sounds.is_empty():
		sounds = Sm64Voices.read(_get_path("rom", EDITOR_ROM), places)
		OdysseySounds.save(sounds, folder)
	if sounds.is_empty():
		return
	var speaker: Array = SPEAKERS[hero]
	var said_lines := MARIO.keys().map(func(id: int) -> PackedByteArray:
		var sound := sounds["Mario%02X" % id]
		return VoiceChanger.change(VoiceChanger.play(sound.data, sound.mix_rate, MARIO[id][2], MARIO[id][3]),
				speaker[0], speaker[1], speaker[2], speaker[3]))
	if hero == Heroes.PEACH:
		var recorded := PEACH.keys().map(func(name: String) -> PackedByteArray:
			return VoiceChanger.play(sounds[name].data, sounds[name].mix_rate, 0.0, 0.0))
		said_lines = VoiceChanger.imitate(said_lines, recorded, PEACH_TRACT, PEACH_LIKENESS)
	for i in said_lines.size():
		var id: int = MARIO.keys()[i]
		var line: Array = MARIO[id]
		var wave := AudioStreamWAV.new()
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.mix_rate = VoiceChanger.RATE
		wave.data = said_lines[i]
		read_lines[id] = [cut(wave, 0.0, line[4] if line.size() > 4 else wave.get_length(), 1.0, 1.0)]
	for id: int in SAME:
		read_lines[id] = read_lines[SAME[id]]


static func _read_yoshi(folder: String, read_lines: Dictionary) -> void:
	var names: Array[String] = []
	for lines: Array in YOSHI.values():
		for line: Array in lines:
			if line[0] not in names:
				names.append(line[0])
	var sounds := OdysseySounds.load_or_read_effects(_get_path("romfs", MenuSounds.EDITOR_ROMFS), folder, names)
	if sounds.is_empty():
		return
	var lines := {}
	for kind: Kind in YOSHI:
		var pitch := YOSHI_PITCH if kind not in [Kind.TONGUE, Kind.SWALLOW] else 1.0
		lines[kind] = YOSHI[kind].map(func(line: Array) -> AudioStreamWAV:
			var sound := sounds[line[0]]
			return cut(sound, 0.0, sound.get_length(), pitch, pitch) if line.size() == 1 else cut(sound, line[1], line[2], line[3] * pitch, line[4] * pitch))
	for id: int in KINDS:
		read_lines[id] = lines[KINDS[id]]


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
