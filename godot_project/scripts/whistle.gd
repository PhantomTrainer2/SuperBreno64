class_name Whistle
extends AudioStreamPlayer3D
## O assobio de quem se esconde: sai de onde ele esta, e o som e feito aqui mesmo.

const RATE := 32000
const SECONDS := 0.95
## Ate onde o cacador ouve, em metros, e a distancia em que ele soa no volume cheio
const REACH := 75.0
const NEAR := 9.0
## Cada cor assobia em um tom, para dar para distinguir dois escondidos
const PITCHES: Array[float] = [1.0, 0.89, 1.12, 0.8]

static var _sound: AudioStreamWAV


## Assobia uma vez em um lugar e some. Quem assobia ouve o seu mais baixo, sem direcao.
static func play_at(parent: Node, place: Vector3, color: int, own := false) -> Whistle:
	var whistle := Whistle.new()
	whistle.stream = get_sound()
	whistle.pitch_scale = PITCHES[posmod(color, PITCHES.size())]
	whistle.max_distance = REACH
	whistle.unit_size = NEAR
	whistle.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	whistle.attenuation_filter_cutoff_hz = 20500.0
	whistle.panning_strength = 1.6
	whistle.volume_db = 4.0
	whistle.max_db = 4.0
	if own:
		whistle.panning_strength = 0.0
		whistle.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		whistle.max_distance = 0.0
		whistle.volume_db = -12.0
	whistle.finished.connect(whistle.queue_free)
	parent.add_child(whistle)
	whistle.global_position = place
	whistle.play()
	return whistle


## "Fiu-fiuuu": um sopro curto que sobe e outro mais longo que sobe e desce.
static func get_sound() -> AudioStreamWAV:
	if _sound != null:
		return _sound
	var data := PackedByteArray()
	var count := int(RATE * SECONDS)
	data.resize(count * 2)
	var random := RandomNumberGenerator.new()
	random.seed = 64
	var phase := 0.0
	var breath := 0.0
	for i in count:
		var time := float(i) / RATE
		var pitch := 0.0
		var level := 0.0
		if time < 0.24:
			var part := time / 0.24
			pitch = lerpf(1250.0, 2350.0, smoothstep(0.0, 1.0, part))
			level = smoothstep(0.0, 0.12, part) * (1.0 - smoothstep(0.75, 1.0, part))
		elif time > 0.32:
			var part := (time - 0.32) / (SECONDS - 0.32)
			pitch = 1500.0 + 1000.0 * sin(PI * pow(part, 0.75)) - 350.0 * part + 14.0 * sin(time * TAU * 6.0)
			level = smoothstep(0.0, 0.08, part) * (1.0 - smoothstep(0.55, 1.0, part))
		phase = fmod(phase + pitch / RATE, 1.0)
		breath = lerpf(breath, random.randf_range(-1.0, 1.0), 0.45)
		var wave := sin(phase * TAU) + 0.07 * sin(phase * TAU * 2.0) + 0.1 * breath
		data.encode_s16(i * 2, int(clampf(wave * level * 0.62, -1.0, 1.0) * 32767.0))
	_sound = AudioStreamWAV.new()
	_sound.format = AudioStreamWAV.FORMAT_16_BITS
	_sound.mix_rate = RATE
	_sound.data = data
	return _sound
