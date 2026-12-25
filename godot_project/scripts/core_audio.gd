class_name CoreAudio
extends AudioStreamPlayer
## Toca o PCM de 32 kHz do core. O jogo produz audio no ritmo do relogio do
## sistema e a placa de som consome no dela: a velocidade e ajustada em ate 0,5%
## para manter o buffer cheio, o que evita estalos sem alterar o tom.

const SAMPLE_RATE := 32000.0
const TARGET_LATENCY := 0.085
const MAX_LATENCY := 0.14
const MAX_RATE_CHANGE := 0.005

var _playback: AudioStreamGeneratorPlayback
var _capacity := 0
var _fill := 0.0
var _skips := 0


func start() -> void:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = SAMPLE_RATE
	generator.buffer_length = 0.25
	stream = generator
	play()
	_playback = get_stream_playback()
	_capacity = _playback.get_frames_available()
	_fill = TARGET_LATENCY * SAMPLE_RATE
	_prime()
	_skips = _playback.get_skips()


func stop_core() -> void:
	stop()
	_playback = null


## Chamar depois de cada tick, que e quando ha audio novo.
func tick(runtime: SM64Runtime) -> void:
	if _playback == null:
		return
	if _get_buffered() == 0:
		_prime()
	if _get_buffered() < MAX_LATENCY * SAMPLE_RATE:
		runtime.push_audio(_playback)
	else:
		# Sobra de um engasgo do jogo: descarta para nao atrasar o som
		runtime.discard_audio()

	_fill = lerpf(_fill, _get_buffered(), 0.05)
	var error := _fill / (TARGET_LATENCY * SAMPLE_RATE) - 1.0
	pitch_scale = 1.0 + clampf(error, -1.0, 1.0) * MAX_RATE_CHANGE


## Quantas vezes o buffer esvaziou desde start(). Cada uma pode gerar um estalo.
func get_underruns() -> int:
	return _playback.get_skips() - _skips if _playback != null else 0


func get_latency_ms() -> float:
	return _fill / SAMPLE_RATE * 1000.0


func _get_buffered() -> int:
	return _capacity - _playback.get_frames_available()


func _prime() -> void:
	var silence := PackedVector2Array()
	silence.resize(int(TARGET_LATENCY * SAMPLE_RATE))
	_playback.push_buffer(silence)
