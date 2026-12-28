class_name VoiceMaker
## Faz uma voz dizer o que ela nunca gravou: recorta os periodos das vogais de uma fala e os
## emenda com outra duracao e outra melodia (PSOLA). O timbre fica o da pessoa, sem o efeito de
## fita acelerada. Pode rodar fora da linha principal.

const RATE := 32000
## Frequencias que se procuram nas falas
const LOWEST := 150.0
const HIGHEST := 620.0
const NOISE_GRAIN := 0.006
## A melodia do Mario vai longe demais para uma voz mais calma
const MELODY := 0.75

var _vowels := {} # Letra -> Vowel
var _base := 0.0
var _random := RandomNumberGenerator.new()


class Vowel:
	var samples: PackedFloat32Array
	var rate: float
	## Onde comeca cada periodo, em amostras, e quanto ele dura
	var marks: PackedFloat32Array
	var periods: PackedFloat32Array
	var gain: float


## voice: {base = tom em Hz de quem fala, letra = [fala, comeco, fim, corte dos agudos em Hz]}. H e o sopro.
func _init(voice: Dictionary, sounds: Dictionary[String, AudioStreamWAV]) -> void:
	_base = voice.base
	_random.seed = 64
	for letter: String in voice:
		if letter == "base":
			continue
		var line: Array = voice[letter]
		_vowels[letter] = _read_vowel(sounds[line[0]], line[1], line[2], line[3] if line.size() > 3 else 0.0, letter == "H")


## points: [segundo, letra, semitons, volume], em ordem. Entre dois pontos tudo desliza, tambem a vogal.
func say(points: Array) -> AudioStreamWAV:
	var length: float = points.back()[0]
	var output := PackedFloat32Array()
	output.resize(ceili((length + 0.02) * RATE))
	var time := 0.0
	var next := 0
	var turn := 0
	while time < length:
		while next + 2 < points.size() and points[next + 1][0] <= time:
			next += 1
		var from: Array = points[next]
		var to: Array = points[next + 1]
		var amount := clampf((time - from[0]) / maxf(to[0] - from[0], 0.001), 0.0, 1.0)
		var tone := lerpf(from[2], to[2], amount) * MELODY
		var level := lerpf(from[3], to[3], amount)
		# A voz de ninguem e uma nota parada
		var period := 1.0 / (_base * pow(2.0, tone / 12.0) * _random.randf_range(0.994, 1.006))
		var blend := smoothstep(0.0, 1.0, amount)
		if from[1] == "H" and to[1] == "H":
			period = NOISE_GRAIN
		if from[1] == to[1]:
			_add(output, _vowels[from[1]], time, period, level, turn)
		else:
			_add(output, _vowels[from[1]], time, period, level * (1.0 - blend), turn)
			_add(output, _vowels[to[1]], time, period, level * blend, turn)
		time += period
		turn += 1
	var data := PackedByteArray()
	data.resize(output.size() * 2)
	var peak := 0.001
	for sample in output:
		peak = maxf(peak, absf(sample))
	for i in output.size():
		data.encode_s16(i * 2, roundi(output[i] / peak * 30000.0))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.data = data
	return wave


func _add(output: PackedFloat32Array, vowel: Vowel, time: float, period: float, level: float, turn: int) -> void:
	if level < 0.01 or vowel.marks.is_empty():
		return
	# Vai e volta pela vogal, para nao repetir sempre o mesmo pedaco
	var count := vowel.marks.size()
	var place := pingpong(turn, count - 1) if count > 1 else 0.0
	var index := int(place)
	var half := vowel.periods[index] / vowel.rate
	var scale := level * vowel.gain * minf(period / half, 1.0)
	var center := time * RATE
	var step := vowel.rate / RATE
	var reach := half * RATE
	var mark := vowel.marks[index]
	for i in range(maxi(ceili(center - reach), 0), mini(floori(center + reach), output.size() - 1) + 1):
		var away := i - center
		var at := mark + away * step
		var before := int(at)
		if before < 0 or before + 1 >= vowel.samples.size():
			continue
		var sample := lerpf(vowel.samples[before], vowel.samples[before + 1], at - before)
		output[i] += sample * scale * (0.5 + 0.5 * cos(PI * away / reach))


static func _read_vowel(sound: AudioStreamWAV, from: float, to: float, cutoff: float, noise: bool) -> Vowel:
	var vowel := Vowel.new()
	vowel.rate = sound.mix_rate
	var channels := 2 if sound.stereo else 1
	var data := sound.data
	# Com folga dos dois lados, para as janelas do primeiro e do ultimo periodo
	var margin := int(0.02 * vowel.rate)
	var first := int(from * vowel.rate) - margin
	var count := int((to - from) * vowel.rate) + 2 * margin
	vowel.samples.resize(count)
	for i in count:
		var at := (first + i) * 2 * channels
		vowel.samples[i] = data.decode_s16(at) / 32768.0 if at >= 0 and at + 1 < data.size() else 0.0
	if cutoff > 0.0:
		vowel.samples = _soften(_soften(vowel.samples, cutoff, vowel.rate), cutoff, vowel.rate)
	var energy := 0.0
	for i in range(margin, count - margin):
		energy += vowel.samples[i] * vowel.samples[i]
	vowel.gain = 0.1 / maxf(sqrt(energy / maxi(count - 2 * margin, 1)), 0.0001)
	if noise:
		var grain := NOISE_GRAIN * vowel.rate
		var spot := float(margin)
		while spot < count - margin:
			vowel.marks.append(spot)
			vowel.periods.append(grain)
			spot += grain * 0.37
		return vowel
	_find_marks(vowel, margin, count - margin)
	return vowel


## Um filtro passa-baixa de primeira ordem, ida e volta, para nao atrasar a onda.
static func _soften(samples: PackedFloat32Array, cutoff: float, rate: float) -> PackedFloat32Array:
	var amount := 1.0 - exp(-TAU * cutoff / rate)
	var output := samples.duplicate()
	var last := 0.0
	for i in output.size():
		last += (output[i] - last) * amount
		output[i] = last
	last = 0.0
	for i in range(output.size() - 1, -1, -1):
		last += (output[i] - last) * amount
		output[i] = last
	return output


static func _find_marks(vowel: Vowel, start: int, end: int) -> void:
	# O pulso da voz se ve melhor sem os agudos
	var smooth := _soften(vowel.samples, HIGHEST * 1.3, vowel.rate)
	var spot := float(start)
	var period := _find_period(smooth, start, vowel.rate)
	# O pico mais alto do primeiro periodo; os outros ficam a um periodo de distancia
	var best := start
	for i in range(start, mini(start + int(period), end)):
		if smooth[i] > smooth[best]:
			best = i
	spot = best
	while spot < end:
		vowel.marks.append(spot)
		period = _find_period(smooth, int(spot), vowel.rate)
		vowel.periods.append(period)
		var expected := spot + period
		var reach := int(period * 0.18)
		best = int(expected)
		for i in range(int(expected) - reach, int(expected) + reach + 1):
			if i > 0 and i + 1 < smooth.size() and smooth[i] > smooth[best]:
				best = i
		if best + 1 >= smooth.size() or best < 1:
			return
		# A ponta da parabola que passa pelos tres pontos: o pico cai entre duas amostras
		var bend := smooth[best - 1] - 2.0 * smooth[best] + smooth[best + 1]
		spot = best + (clampf(0.5 * (smooth[best - 1] - smooth[best + 1]) / bend, -0.5, 0.5) if absf(bend) > 1e-9 else 0.0)


## O periodo, em amostras, em volta de um ponto: o deslocamento em que a onda mais se parece com ela mesma.
static func _find_period(samples: PackedFloat32Array, center: int, rate: float) -> float:
	var shortest := int(rate / HIGHEST)
	var longest := int(rate / LOWEST)
	var stride := maxi(1, int(rate / 22050.0))
	var window := longest
	var begin := clampi(center - window, 0, maxi(samples.size() - window - longest - 1, 0))
	var scores := PackedFloat32Array()
	var highest := 0.0
	for lag in range(shortest, longest + 1):
		var product := 0.0
		var a := 0.0
		var b := 0.0
		for i in range(begin, mini(begin + window, samples.size() - lag), stride):
			product += samples[i] * samples[i + lag]
			a += samples[i] * samples[i]
			b += samples[i + lag] * samples[i + lag]
		var score := product / maxf(sqrt(a * b), 1e-9)
		scores.append(score)
		highest = maxf(highest, score)
	# O primeiro pico quase tao alto quanto o maior: os multiplos do periodo tambem se parecem
	for i in range(1, scores.size() - 1):
		if scores[i] >= highest * 0.93 and scores[i] >= scores[i - 1] and scores[i] >= scores[i + 1]:
			return shortest + i
	return shortest + scores.find(highest)
