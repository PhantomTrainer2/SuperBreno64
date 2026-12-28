class_name Settings
## Preferencias do jogador, guardadas entre execucoes.

const PATH := "user://settings.cfg"
const SECTION := "player"

static var nickname := ""
static var address := ""
static var port := Session.DEFAULT_PORT
static var color := PlayerColors.RED
## Indice em Heroes
static var hero := Heroes.MARIO
static var vibration := true
## A camera que gira livre em volta do Mario, no lugar da do SM64
static var modern_camera := false
## O movimento no estilo do Odyssey, com o Cappy, no lugar do do SM64
static var modern_movement := false
static var camera_speed := 1.0
static var invert_camera := false
## Zona morta radial dos analogicos; so muda editando o arquivo.
static var stick_deadzone := 0.15
## Na speedrun valem o movimento e a camera escolhidos na largada, ate ela acabar:
## [movimento moderno, camera moderna], ou vazio
static var locked: Array[bool] = []
## O ultimo dos 4 saves escolhido em cada ROM
static var slots: Dictionary = {}
## Os testes nao mexem nas preferencias de quem joga.
static var persistent := true


static func get_slot() -> int:
	var slot: Variant = slots.get(Roms.selected, 0)
	return clampi(slot, 0, SaveSlots.COUNT - 1) if slot is int else 0


static func set_slot(slot: int) -> void:
	slots[Roms.selected] = slot
	save_file()


static func uses_modern_movement() -> bool:
	return locked[0] if locked else modern_movement


static func uses_modern_camera() -> bool:
	return locked[1] if locked else modern_camera


static func load_file() -> void:
	var file := ConfigFile.new()
	if not persistent or file.load(PATH) != OK:
		return
	nickname = str(file.get_value(SECTION, "nickname", nickname))
	address = str(file.get_value(SECTION, "address", address))
	port = clampi(int(file.get_value(SECTION, "port", port)), 1, 65535)
	color = clampi(int(file.get_value(SECTION, "color", color)), 0, PlayerColors.COUNT - 1)
	hero = clampi(int(file.get_value(SECTION, "hero", hero)), 0, Heroes.COUNT - 1)
	vibration = bool(file.get_value(SECTION, "vibration", vibration))
	modern_camera = bool(file.get_value(SECTION, "modern_camera", modern_camera))
	modern_movement = bool(file.get_value(SECTION, "modern_movement", modern_movement))
	camera_speed = clampf(float(file.get_value(SECTION, "camera_speed", camera_speed)), 0.1, 5.0)
	invert_camera = bool(file.get_value(SECTION, "invert_camera", invert_camera))
	var saved_slots: Variant = file.get_value(SECTION, "slots", {})
	slots = saved_slots if saved_slots is Dictionary else {}
	Bindings.load_from(file)
	stick_deadzone = clampf(float(file.get_value(SECTION, "stick_deadzone", stick_deadzone)), 0.0, 0.6)


static func save_file() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	for entry: Array in [["nickname", nickname], ["address", address], ["port", port], ["color", color], ["hero", hero],
			["vibration", vibration], ["slots", slots], ["stick_deadzone", stick_deadzone],
			["modern_camera", modern_camera], ["modern_movement", modern_movement], ["camera_speed", camera_speed], ["invert_camera", invert_camera]]:
		file.set_value(SECTION, entry[0], entry[1])
	Bindings.save_to(file)
	file.save(PATH)
