class_name Roms
## As ROMs que o jogador escolheu: a original, que roda no core feito do sm64ex, e as
## hackroms, que rodam o proprio codigo em libsm64_rom.dll. Os arquivos ficam onde estao;
## so o que sai de um patch e guardado, em user://roms. Nenhuma ROM passa pela rede.

const PATH := "user://roms.cfg"
const PATCHED := "user://roms"
const ORIGINAL_NAME := "Super Mario 64 (original)"
const ENGINE := "libsm64_rom.dll"
const NAME_LENGTH := 40

## Fases com nome, das 15 do jogo as secretas
const COURSES := 24
## Onde a ROM comeca so para se ler o que ha nela
const TRIAL := "user://rom_trial"

## id (SHA-1) -> {name, path, courses}, na ordem em que entraram
static var hacks: Dictionary[String, Dictionary] = {}
## Id da escolhida, ou "" para a original
static var selected := ""
## Os testes nao mexem na lista de quem joga.
static var persistent := true


static func load_file() -> void:
	var file := ConfigFile.new()
	if not persistent or file.load(PATH) != OK:
		return
	hacks.clear()
	for id in file.get_sections():
		if id.length() == 40 and file.has_section_key(id, "path"):
			hacks[id] = {name = clean_name(str(file.get_value(id, "name", ""))), path = str(file.get_value(id, "path")),
				courses = _clean_courses(file.get_value(id, "courses", []))}
	select(str(file.get_value("roms", "selected", "")))


static func save_file() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	file.set_value("roms", "selected", selected)
	for id in hacks:
		file.set_value(id, "name", hacks[id].name)
		file.set_value(id, "path", hacks[id].path)
		file.set_value(id, "courses", hacks[id].courses)
	file.save(PATH)


static func is_hack() -> bool:
	return selected != ""


## Uma ROM que saiu do lugar nao pode ser escolhida.
static func select(id: String) -> bool:
	if id != "" and (id not in hacks or not FileAccess.file_exists(hacks[id].path)):
		selected = ""
		return false
	selected = id
	return true


static func get_title(id := selected) -> String:
	return hacks[id].name if id in hacks else ORIGINAL_NAME


## O nome de uma fase (1 a 24) na ROM escolhida.
static func get_course_name(course: int) -> String:
	if is_hack():
		var courses: Array = hacks[selected].courses
		return courses[course - 1] if course <= courses.size() and courses[course - 1] != "" else "Fase %d" % course
	return Versus.COURSE_NAMES[course - 1] if course <= Versus.COURSE_NAMES.size() else ""


static func get_id() -> PackedByteArray:
	return selected.hex_decode() if is_hack() else get_original_id()


static func get_original_id() -> PackedByteArray:
	return SetupWizard.ROM_SHA1.hex_decode()


## Cada ROM tem os seus saves.
static func get_save_dir(base: String) -> String:
	return base + "_" + selected.left(12) if is_hack() else base


static func get_core() -> String:
	return get_engine() if is_hack() else GameFiles.get_core()


static func get_engine() -> String:
	return OS.get_executable_path().get_base_dir().path_join(ENGINE) if OS.has_feature("template") else "res://bin/" + ENGINE


static func get_file() -> String:
	return hacks[selected].path if is_hack() else ""


## Guarda e escolhe uma ROM, ou a que resulta de um patch. Devolve o que deu errado, ou "".
static func add(path: String) -> String:
	var title := clean_name(path.get_file().get_basename())
	var is_patch := path.get_extension().to_lower() in ["bps", "ips"]
	var rom: PackedByteArray
	if is_patch:
		var original := _find_original()
		if original == "":
			return "Para usar um patch, o jogo precisa da sua ROM original. Escolha-a em \"Reconstruir / Alterar ROMs\"."
		var result: Variant = SM64Runtime.apply_patch(SM64Runtime.read_rom(original), path)
		if result is String:
			return "Não deu para usar %s: %s." % [path.get_file(), result]
		rom = result
	else:
		rom = SM64Runtime.read_rom(path)
	if rom.is_empty():
		return "%s não é uma ROM do Nintendo 64." % path.get_file()
	var id := _hash(rom)
	if id == SetupWizard.ROM_SHA1:
		selected = ""
		save_file()
		return ""
	if is_patch:
		DirAccess.make_dir_recursive_absolute(PATCHED)
		path = PATCHED.path_join(id.left(12) + ".z64")
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null or not file.store_buffer(rom):
			return "Não deu para guardar a ROM do patch. Há espaço no disco?"
		file.close()
	var problem := SM64Runtime.find_rom_problem(get_engine(), path)
	var courses := []
	if problem == "":
		var trial: Variant = _try_out(path)
		if trial is String:
			problem = trial
		else:
			courses = trial
	if problem != "":
		if is_patch:
			DirAccess.remove_absolute(path)
		return "%s não funciona aqui: %s." % [title, problem]
	hacks[id] = {name = title, path = path, courses = courses}
	selected = id
	save_file()
	return ""


## Comeca a ROM por um instante, longe dos saves: os nomes das fases, ou o que a impede de rodar.
static func _try_out(path: String) -> Variant:
	DirAccess.make_dir_recursive_absolute(TRIAL)
	var runtime := SM64Runtime.new()
	runtime.set_core_path(get_engine())
	runtime.set_rom_path(path)
	var result: Variant = ""
	if runtime.init_core(true, TRIAL, 16.0 / 9.0):
		for i in 30:
			runtime.set_input(Vector2.ZERO, 0)
			runtime.step_frame()
	if runtime.is_running():
		result = range(1, COURSES + 1).map(func(course: int) -> String: return UiStyle.course_title(runtime, course))
		result = _clean_courses(result)
	else:
		result = "ela não passou do começo (%s)" % runtime.get_last_error()
	runtime.shutdown_core()
	runtime.free()
	for file in DirAccess.get_files_at(TRIAL):
		DirAccess.remove_absolute(TRIAL.path_join(file))
	DirAccess.remove_absolute(TRIAL)
	return result


static func _clean_courses(names: Variant) -> Array:
	return (names as Array).slice(0, COURSES).map(func(text: Variant) -> String:
		return clean_name(str(text)) if str(text).strip_edges() != "" else "") if names is Array else []


## Tira da lista. O arquivo do jogador fica onde esta; o que veio de um patch e apagado.
static func remove(id: String) -> void:
	if id not in hacks:
		return
	if (hacks[id].path as String).begins_with(PATCHED + "/"):
		DirAccess.remove_absolute(hacks[id].path)
	hacks.erase(id)
	if selected == id:
		selected = ""
	save_file()


## O nome tambem chega pela rede.
static func clean_name(text: String) -> String:
	var result := ""
	for character in text.replace("_", " ").strip_edges():
		if character.unicode_at(0) >= 32 and character not in ["[", "]"]:
			result += character
	return result.left(NAME_LENGTH).strip_edges() if result.strip_edges() != "" else "ROM sem nome"


static func _hash(data: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA1)
	context.update(data)
	return context.finish().hex_encode()


static func _find_original() -> String:
	var file := ConfigFile.new()
	file.load(SetupWizard.PATHS)
	for path: String in [str(file.get_value("paths", "rom", "")), ProjectSettings.globalize_path("res://").path_join("../vendor/sm64ex/baserom.us.z64")]:
		if path != "" and SetupWizard.check_rom(path) == "":
			return path
	return ""
