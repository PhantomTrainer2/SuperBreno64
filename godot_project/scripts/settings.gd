class_name Settings
## Preferencias do jogador, guardadas entre execucoes.

const PATH := "user://settings.cfg"
const SECTION := "player"

static var nickname := ""
static var address := ""
static var port := Session.DEFAULT_PORT
static var color := PlayerColors.RED
static var vibration := true
## A camera que gira livre em volta do Mario, no lugar da do SM64
static var modern_camera := false
static var camera_speed := 1.0
static var invert_camera := false
## A ultima corrida criada por este jogador, para poder continuar outro dia.
static var race_id := ""
## Zona morta radial dos analogicos; so muda editando o arquivo.
static var stick_deadzone := 0.15
## Os testes nao mexem nas preferencias de quem joga.
static var persistent := true


static func load_file() -> void:
	var file := ConfigFile.new()
	if not persistent or file.load(PATH) != OK:
		return
	nickname = str(file.get_value(SECTION, "nickname", nickname))
	address = str(file.get_value(SECTION, "address", address))
	port = clampi(int(file.get_value(SECTION, "port", port)), 1, 65535)
	color = clampi(int(file.get_value(SECTION, "color", color)), 0, PlayerColors.COUNT - 1)
	race_id = str(file.get_value(SECTION, "race_id", race_id)).left(8)
	if race_id.length() != 8 or not race_id.is_valid_hex_number() or race_id.to_lower() != race_id:
		race_id = ""
	vibration = bool(file.get_value(SECTION, "vibration", vibration))
	modern_camera = bool(file.get_value(SECTION, "modern_camera", modern_camera))
	camera_speed = clampf(float(file.get_value(SECTION, "camera_speed", camera_speed)), 0.1, 5.0)
	invert_camera = bool(file.get_value(SECTION, "invert_camera", invert_camera))
	Bindings.load_from(file)
	stick_deadzone = clampf(float(file.get_value(SECTION, "stick_deadzone", stick_deadzone)), 0.0, 0.6)


static func save_file() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	for entry: Array in [["nickname", nickname], ["address", address], ["port", port], ["color", color],
			["vibration", vibration], ["race_id", race_id], ["stick_deadzone", stick_deadzone],
			["modern_camera", modern_camera], ["camera_speed", camera_speed], ["invert_camera", invert_camera]]:
		file.set_value(SECTION, entry[0], entry[1])
	Bindings.save_to(file)
	file.save(PATH)
