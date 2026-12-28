class_name Sm64Voices
## Le da ROM americana do jogador as falas da Peach, que no jogo so tocam na carta e no
## final. Pode rodar fora da linha principal.

## Nome -> instrumento do banco de sons 10
const LINES := {
	"PeachLetter": 15, "PeachMario": 16, "PeachStars": 17, "PeachThanks": 18, "PeachThankYou": 19,
	"PeachSpecial": 20, "PeachCake": 21, "PeachForMario": 22, "PeachMario2": 23,
}
const BANK := 10
# Onde ficam os bancos e as amostras deles na ROM
const BANKS := 0x57B720
const SAMPLES := 0x593560
const RATE := 32000.0

const FRAME_BYTES := 9
const HALF := 8 # Amostras que saem de cada vez


## Devolve nome -> AudioStreamWAV, ou vazio se a ROM nao serve.
static func read(path: String) -> Dictionary[String, AudioStreamWAV]:
	var lines: Dictionary[String, AudioStreamWAV] = {}
	var rom := FileAccess.open(path, FileAccess.READ) if path != "" else null
	if rom == null or rom.get_length() < SAMPLES:
		return lines
	rom.big_endian = true
	rom.seek(BANKS)
	if rom.get_16() != 1 or rom.get_16() <= BANK:
		return lines
	# Ponteiros contados a partir do fim do cabecalho de 16 bytes do banco
	var bank := BANKS + _read_word(rom, BANKS + 4 + 8 * BANK) + 16
	var samples := SAMPLES + _read_word(rom, SAMPLES + 4 + 8 * BANK)
	for name: String in LINES:
		var instrument := bank + _read_word(rom, bank + 4 + 4 * LINES[name])
		var sample := bank + _read_word(rom, instrument + 16)
		rom.seek(instrument + 20)
		var tuning := rom.get_float()
		rom.seek(sample + 4)
		var start := samples + rom.get_32()
		rom.get_32() # Repeticao: nenhuma
		var book := bank + rom.get_32()
		var size := rom.get_32()
		rom.seek(book)
		if rom.get_32() != 2 or size > 0x40000:
			return {}
		var predictors := rom.get_32()
		var coefficients := PackedInt32Array()
		for i in predictors * 2 * HALF:
			var value := rom.get_16()
			coefficients.append(value - 0x10000 if value & 0x8000 else value)
		rom.seek(start)
		var wave := AudioStreamWAV.new()
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.mix_rate = roundi(tuning * RATE)
		wave.data = _decode(rom.get_buffer(size), coefficients)
		lines[name] = wave
	return lines


static func _read_word(rom: FileAccess, at: int) -> int:
	rom.seek(at)
	return rom.get_32()


## VADPCM: quadros de 9 bytes com 16 amostras, em duas metades, previstas pelas duas anteriores.
static func _decode(data: PackedByteArray, coefficients: PackedInt32Array) -> PackedByteArray:
	var frames := data.size() / FRAME_BYTES
	var output := PackedByteArray()
	output.resize(frames * 4 * HALF)
	var before := 0
	var last := 0
	var at := 0
	for frame in frames:
		var header := data[frame * FRAME_BYTES]
		var scale := header >> 4
		var book := (header & 15) * 2 * HALF
		for half in 2:
			var residuals := PackedInt32Array()
			for i in HALF:
				var pair := data[frame * FRAME_BYTES + 1 + half * 4 + (i >> 1)]
				var nibble := pair & 15 if i & 1 else pair >> 4
				residuals.append((nibble - 16 if nibble > 7 else nibble) << scale)
			var a := before
			var b := last
			for i in HALF:
				var sum := coefficients[book + i] * a + coefficients[book + HALF + i] * b + (residuals[i] << 11)
				for j in i:
					sum += coefficients[book + HALF + i - 1 - j] * residuals[j]
				var sample := clampi(sum >> 11, -32768, 32767)
				output.encode_s16(at, sample)
				at += 2
				before = last
				last = sample
	return output
