class_name HeroVoice
extends AudioStreamPlayer
## A voz de quem nao e o Mario. O core avisa cada fala que o Mario teria, e aqui toca uma do
## personagem: as da Peach vem da ROM do Mario 64 e as do Luigi e do Yoshi, do Odyssey, sempre
## dos arquivos do proprio jogador. Sem eles, continua a voz do Mario.
##
## Nem a Peach nem o Luigi tem gritos de pulo nesses jogos: os deles sao pedacos das falas.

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

const HEY1 := "WsNvLuigiNPC_Hey_01"
const HEY2 := "WsNvLuigiNPC_Hey_02"
const HEY3 := "WsNvLuigiNPC_Hey_03"

## Para cada personagem, o que ele pode dizer: [fala, comeco, fim, tom no comeco, tom no fim],
## em segundos. So o nome e a fala inteira.
const LINES: Array[Dictionary] = [
	{},
	{
		Kind.JUMP: [[HEY1, 0.0, 0.24, 1.15, 1.25], [HEY3, 0.0, 0.36, 1.35, 1.42], [HEY1, 0.0, 0.32, 1.0, 1.1]],
		Kind.CHEER: [[HEY2, 0.0, 0.88, 1.12, 1.15], [HEY3, 0.36, 0.98, 1.18, 1.2], [HEY1, 0.0, 0.5, 1.1, 1.12]],
		Kind.EFFORT: [[HEY3, 0.04, 0.3, 0.95, 0.85], [HEY3, 0.04, 0.2, 1.1, 1.0]],
		Kind.THROW: [[HEY1, 0.0, 0.18, 1.2, 1.2], [HEY3, 0.0, 0.3, 1.5, 1.45]],
		Kind.SCARED: [[HEY2, 0.0, 0.5, 1.3, 1.0]],
		Kind.FALL: [[HEY2, 0.0, 0.88, 1.35, 0.65]],
		Kind.HURT: [[HEY3, 0.0, 0.33, 1.5, 0.9], [HEY1, 0.0, 0.36, 1.25, 0.8]],
	},
	{
		Kind.JUMP: [["PeachMario2", 0.09, 0.31, 1.0, 1.06], ["PeachThanks", 0.92, 1.18, 1.1, 1.15],
				["PeachSpecial", 0.0, 0.13, 1.05, 1.15], ["PeachThanks", 0.26, 0.43, 1.15, 1.2]],
		Kind.CHEER: [["PeachMario2", 0.0, 0.49, 1.05, 1.05], ["PeachMario", 0.0, 0.36, 1.08, 1.08], ["PeachForMario", 0.2, 0.62, 1.5, 1.45]],
		Kind.EFFORT: [["PeachSpecial", 0.0, 0.13, 0.95, 0.85], ["PeachForMario", 0.09, 0.23, 1.35, 1.25]],
		Kind.THROW: [["PeachThanks", 0.0, 0.14, 1.25, 1.25], ["PeachThanks", 0.26, 0.42, 1.22, 1.18], ["PeachSpecial", 0.2, 0.29, 1.3, 1.25]],
		Kind.SCARED: [["PeachMario2", 0.09, 0.49, 1.12, 0.85]],
		Kind.FALL: [["PeachMario2", 0.09, 0.49, 1.0, 0.45]],
		Kind.HURT: [["PeachStars", 0.21, 0.47, 1.15, 0.9], ["PeachThanks", 0.92, 1.2, 1.1, 0.75]],
	},
	{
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
]

const EDITOR_ROM := "res://../vendor/sm64ex/baserom.us.z64"
const EDITOR_FOLDER := "res://../build/voices_cache"
## O volume medio em que as falas ficam, perto do das do Mario no core
const LOUDNESS := 0.15
const FADE_IN := 0.006
const FADE_OUT := 0.035

## Para os testes
var said: Array[Kind] = []

var _lines: Dictionary = {} # Heroi -> { Kind -> [AudioStreamWAV] }
var _reading := -1
var _task := -1
var _read_lines := {}
var _priority := 0
var _last := {} # Kind -> a ultima, para nao repetir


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
		say(hero, KINDS.get(sound >> 16 & 0xFF, Kind.NONE), sound >> 8 & 0xFF)


func say(hero: int, kind: Kind, priority := 0x80) -> void:
	var choices: Array = _lines.get(hero, {}).get(kind, [])
	if choices.is_empty() or (playing and priority < _priority):
		return
	var choice := randi() % choices.size()
	if choices.size() > 1 and choice == _last.get(kind, -1):
		choice = (choice + 1) % choices.size()
	_last[kind] = choice
	_priority = priority
	stream = choices[choice]
	play()
	said.append(kind)
	if said.size() > 100:
		said.pop_front()


# Fora da linha principal

func _read(hero: int) -> void:
	var names: Array[String] = []
	for kind: Kind in LINES[hero]:
		for line: Array in LINES[hero][kind]:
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
	for kind: Kind in LINES[hero]:
		_read_lines[kind] = LINES[hero][kind].map(func(line: Array) -> AudioStreamWAV:
			var sound := sounds[line[0]]
			return cut(sound, 0.0, sound.get_length(), 1.0, 1.0) if line.size() == 1 else cut(sound, line[1], line[2], line[3], line[4]))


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
