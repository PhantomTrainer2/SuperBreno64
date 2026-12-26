class_name SetupWizard
extends CanvasLayer
## Assistente da primeira execucao: pede a ROM e o RomFS do jogador, confere os programas
## necessarios e constroi game_data com setup/build_game_data.ps1, mostrando o andamento.
##
## Para automatizar: --rom=<arquivo> --romfs=<pasta> --build

signal finished

const ROM_SHA1 := "9bef1128717f958171a4afac3ed78ee2bb4e86ce"
const PATHS := "user://setup.cfg"
const WIDTH := 1500
const STAGES := {
	preparar = "Conferindo os arquivos…",
	baixar = "Baixando o código do sm64ex…",
	construir = "Compilando o Super Mario 64 e convertendo os modelos do Odyssey…",
	cozinhar = "Preparando os modelos para a placa de vídeo…",
	guardar = "Guardando os arquivos…",
	limpar = "Apagando os arquivos temporários…",
	pronto = "Pronto!",
	msys2 = "Instalando o MSYS2…",
	pacotes = "Instalando o MinGW64 e o Python…",
	blender = "Instalando o Blender 4.5…",
	instalado = "Tudo instalado!",
}
const GOOD := Color(0.45, 0.95, 0.5)

## Por que o jogo nao abriu direto; vazio quando ele esta pronto e o jogador quer refazer
var reason := ""

var _rom := ""
var _romfs := ""
var _rom_problem := ""
var _romfs_problem := ""
var _msys2 := ""
var _blender := ""
var _has_packages := false

var _pid := -1
var _building := false
var _error := ""
var _log_path := ""
var _log_position := 0
var _next_look := 0.0

var _rom_row: Row
var _romfs_row: Row
var _tools_row: Row
var _build: Button
var _leave: Button
var _status := UiStyle.label("", 28, UiStyle.GOLD)
var _bar := ProgressBar.new()
var _log := RichTextLabel.new()


## Uma etapa: marca de pronto, titulo, explicacao e botao.
class Row:
	var mark := UiStyle.dot(UiStyle.WHITE, 26)
	var detail := UiStyle.label("", 24, UiStyle.DIM)
	var button: Button
	var line := UiStyle.panel(UiStyle.DARK, 20, 28, 14)

	func _init(title: String, action: String, pressed: Callable) -> void:
		var row := UiStyle.row(22)
		line.add_child(row)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(mark)
		var texts := UiStyle.column(2)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(texts)
		texts.add_child(UiStyle.label(title, 30))
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texts.add_child(detail)
		button = UiStyle.button(action, 26)
		button.custom_minimum_size = Vector2(560, 60)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(pressed)
		row.add_child(button)

	func show_state(ready: bool, text: String, problem := false) -> void:
		detail.text = text
		detail.add_theme_color_override("font_color", UiStyle.GOLD if problem else Color(1, 1, 1, 0.75))
		mark.modulate = GOOD if ready else UiStyle.GOLD if problem else Color(0.6, 0.6, 0.6)


func _ready() -> void:
	StartMenu._bind_pad_button(&"ui_accept", JOY_BUTTON_A)
	get_tree().auto_accept_quit = false
	add_child(MenuSounds.new())
	var root := UiStyle.fill(Control.new()) as Control
	root.theme = UiStyle.get_theme()
	add_child(root)
	var background := ColorRect.new()
	background.material = ShaderMaterial.new()
	(background.material as ShaderMaterial).shader = load("res://shaders/menu_background.gdshader")
	root.add_child(UiStyle.fill(background))
	var center := CenterContainer.new()
	root.add_child(UiStyle.fill(center))
	var column := UiStyle.column(14)
	column.custom_minimum_size.x = WIDTH
	center.add_child(column)

	column.add_child(UiStyle.label("Configuração do jogo", 60))
	var about := UiStyle.label("O jogo é construído neste computador, a partir das suas próprias cópias de Super Mario 64 e Super Mario Odyssey. "
			+ "É preciso fazer isto só uma vez.", 26, Color(1, 1, 1, 0.9))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size.x = WIDTH
	column.add_child(about)

	_rom_row = Row.new("1. ROM do Super Mario 64", "Selecionar ROM do Mario 64 (.z64)", _choose_rom)
	_romfs_row = Row.new("2. RomFS do Super Mario Odyssey", "Selecionar pasta RomFS do Mario Odyssey", _choose_romfs)
	_tools_row = Row.new("3. Pré-requisitos", "Instalar pré-requisitos automaticamente", _install)
	for row: Row in [_rom_row, _romfs_row, _tools_row]:
		column.add_child(row.line)

	var actions := UiStyle.row(20)
	column.add_child(actions)
	_build = UiStyle.button("Construir Jogo", 38)
	_build.custom_minimum_size = Vector2(560, 78)
	_build.pressed.connect(_press_build)
	actions.add_child(_build)
	_leave = UiStyle.button("Sair" if reason != "" else "Voltar ao jogo", 32)
	_leave.custom_minimum_size = Vector2(300, 78)
	_leave.pressed.connect(_press_leave)
	actions.add_child(_leave)

	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(WIDTH, 38)
	column.add_child(_status)
	_bar.custom_minimum_size.y = 34
	_bar.add_theme_stylebox_override("background", UiStyle.box(UiStyle.DARK, 12, 4, 4))
	_bar.add_theme_stylebox_override("fill", UiStyle.box(UiStyle.RED, 12, 4, 4))
	_bar.add_theme_font_size_override("font_size", 22)
	column.add_child(_bar)
	_log.custom_minimum_size.y = 230
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.focus_mode = Control.FOCUS_NONE
	_log.add_theme_stylebox_override("normal", UiStyle.box(UiStyle.DARK, 16, 20, 12))
	_log.add_theme_font_size_override("normal_font_size", 19)
	_log.add_theme_color_override("default_color", Color(1, 1, 1, 0.8))
	column.add_child(_log)

	_load_paths()
	_find_tools()
	_refresh()
	if not DirAccess.dir_exists_absolute(_get_setup_folder()):
		_status.text = "Falta a pasta \"setup\" ao lado do jogo. Extraia o .zip inteiro antes de abrir."
	elif reason != "":
		_status.text = reason
	(_build if not _build.disabled else _rom_row.button).grab_focus()
	if OS.get_cmdline_user_args().has("--build") and not _build.disabled:
		_press_build()


static func _get_setup_folder() -> String:
	return OS.get_executable_path().get_base_dir().path_join("setup")


# Escolhas

func _load_paths() -> void:
	var file := ConfigFile.new()
	file.load(PATHS)
	_rom = str(file.get_value("paths", "rom", ""))
	_romfs = str(file.get_value("paths", "romfs", ""))
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--rom="):
			_rom = argument.trim_prefix("--rom=")
		elif argument.begins_with("--romfs="):
			_romfs = argument.trim_prefix("--romfs=")
	_rom_problem = check_rom(_rom)
	_romfs_problem = check_romfs(_romfs)


func _save_paths() -> void:
	var file := ConfigFile.new()
	file.set_value("paths", "rom", _rom)
	file.set_value("paths", "romfs", _romfs)
	file.save(PATHS)


## Diz o que ha de errado com a ROM, ou "".
static func check_rom(path: String) -> String:
	if path == "":
		return "É a versão americana (US), de 8 MB, tirada do seu cartucho."
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "O arquivo não abre: %s" % path
	if file.get_length() != 8 * 1024 * 1024:
		return "Não é a ROM americana (US) original: ela tem 8 MB."
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA1)
	var start := file.get_buffer(4)
	context.update(start)
	while file.get_position() < file.get_length():
		context.update(file.get_buffer(1 << 20))
	if context.finish().hex_encode() == ROM_SHA1:
		return ""
	if start.hex_encode() in ["37804012", "40123780"]:
		return "Esta ROM está em outro formato (.v64 ou .n64). Converta para .z64 e escolha de novo."
	return "Não é a ROM americana (US) original: a assinatura SHA-1 é diferente."


static func check_romfs(path: String) -> String:
	if path == "":
		return "A pasta com o conteúdo do jogo, tirada do seu console. Dentro dela há uma pasta ObjectData."
	for folder: String in [path, path.path_join("romfs")]:
		if DirAccess.dir_exists_absolute(folder.path_join("ObjectData")):
			return "" if FileAccess.file_exists(folder.path_join("ObjectData/Mario.szs")) \
					else "A pasta ObjectData está incompleta: falta Mario.szs."
	return "Não há uma pasta ObjectData em %s" % path


func _choose_rom() -> void:
	_open_dialog(FileDialog.FILE_MODE_OPEN_FILE, "ROM do Super Mario 64", _rom.get_base_dir(), func(path: String) -> void:
		_rom = path
		_rom_problem = check_rom(path))


func _choose_romfs() -> void:
	_open_dialog(FileDialog.FILE_MODE_OPEN_DIR, "RomFS do Super Mario Odyssey", _romfs, func(path: String) -> void:
		# Quem escolhe a propria ObjectData tambem acertou
		_romfs = path.get_base_dir() if path.get_file().to_lower() == "objectdata" else path
		_romfs_problem = check_romfs(_romfs))


func _open_dialog(mode: FileDialog.FileMode, title: String, folder: String, chosen: Callable) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.file_mode = mode
	dialog.title = title
	if folder != "":
		dialog.current_dir = folder
	if mode == FileDialog.FILE_MODE_OPEN_FILE:
		dialog.filters = PackedStringArray(["*.z64;ROM do Nintendo 64"])
	var done := func(path: String) -> void:
		chosen.call(path.replace("\\", "/"))
		_save_paths()
		_status.text = ""
		_refresh()
		dialog.queue_free()
	dialog.file_selected.connect(done)
	dialog.dir_selected.connect(done)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.7)


# Pre-requisitos

func _find_tools() -> void:
	_msys2 = ""
	_blender = ""
	for i in DirAccess.get_drive_count():
		var drive := DirAccess.get_drive_name(i)
		if _msys2 == "" and FileAccess.file_exists(drive + "/msys64/usr/bin/bash.exe"):
			_msys2 = drive + "/msys64"
		for programs: String in ["/Program Files", "/Programs", ""]:
			var path := drive + programs + "/Blender Foundation/Blender 4.5/blender.exe"
			if _blender == "" and FileAccess.file_exists(path):
				_blender = path
	_has_packages = _msys2 != "" and ["mingw64/bin/gcc.exe", "usr/bin/make.exe", "usr/bin/patch.exe", "usr/bin/python3.exe"].all(
			func(file: String) -> bool: return FileAccess.file_exists(_msys2.path_join(file)))


func _are_tools_ready() -> bool:
	return _has_packages and _blender != ""


func _refresh() -> void:
	var busy := _pid >= 0
	_rom_row.show_state(_rom_problem == "", _rom if _rom_problem == "" else _rom_problem, _rom != "" and _rom_problem != "")
	_romfs_row.show_state(_romfs_problem == "", _romfs if _romfs_problem == "" else _romfs_problem, _romfs != "" and _romfs_problem != "")
	var parts: Array[String] = []
	for part: Array in [["MSYS2", _msys2 != ""], ["MinGW64 e Python", _has_packages], ["Blender 4.5", _blender != ""],
			["Leitor BFRES", FileAccess.file_exists(_get_setup_folder().path_join("io_scene_bfres.zip"))]]:
		parts.append("%s: %s" % [part[0], "ok" if part[1] else "falta"])
	_tools_row.show_state(_are_tools_ready(), "   ".join(parts), not _are_tools_ready())
	_tools_row.button.disabled = busy or _are_tools_ready()
	_rom_row.button.disabled = busy
	_romfs_row.button.disabled = busy
	_build.disabled = busy or _rom_problem != "" or _romfs_problem != "" or not _are_tools_ready()
	_leave.text = "Cancelar" if busy else "Sair" if reason != "" else "Voltar ao jogo"


# Execucao

func _install() -> void:
	var arguments := ["-LogPath", GameFiles.folder.path_join("prerequisites.log")]
	if _msys2 != "":
		arguments.append_array(["-Msys2", _msys2])
	if not _has_packages:
		arguments.append("-Packages")
	if _blender == "":
		arguments.append("-Blender")
	_building = false
	_run("install_prerequisites.ps1", arguments, arguments[1])


func _press_build() -> void:
	if _build.text == "Jogar":
		get_tree().auto_accept_quit = true
		finished.emit()
		return
	_save_paths()
	_building = true
	_run("build_game_data.ps1", ["-Rom", _rom, "-RomFs", _romfs, "-Output", GameFiles.folder, "-Game", OS.get_executable_path(),
			"-Msys2", _msys2, "-Blender", _blender, "-Version", str(GameFiles.VERSION)]
			# Sem motivo, foi o jogador que pediu para refazer: tudo
			+ (["-Only", GameFiles.stale[0]] if reason != "" and GameFiles.stale.size() == 1 else []), GameFiles.folder.path_join("setup.log"))


func _run(script: String, arguments: Array, log_path: String) -> void:
	_log.clear()
	_error = ""
	_log_path = log_path
	_log_position = 0
	DirAccess.make_dir_recursive_absolute(log_path.get_base_dir())
	if FileAccess.file_exists(log_path):
		DirAccess.remove_absolute(log_path)
	_bar.value = 0
	_status.text = "Começando…"
	var command := ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", _get_setup_folder().path_join(script)]
	_pid = OS.create_process("powershell.exe", PackedStringArray(command + arguments))
	if _pid < 0:
		_status.text = "O PowerShell do Windows não abriu."
	_refresh()
	_leave.grab_focus()


func _process(delta: float) -> void:
	_next_look -= delta
	if _pid < 0 or _next_look > 0.0:
		return
	_next_look = 0.2
	var running := OS.is_process_running(_pid)
	_read_log()
	if not running:
		_end(OS.get_process_exit_code(_pid) == 0)


func _read_log() -> void:
	var file := FileAccess.open(_log_path, FileAccess.READ) if FileAccess.file_exists(_log_path) else null
	if file == null or file.get_length() <= _log_position:
		return
	file.seek(_log_position)
	var data := file.get_buffer(file.get_length() - _log_position)
	var end := data.rfind(0x0A) # A ultima linha pode estar pela metade
	if end < 0:
		return
	_log_position += end + 1
	for line in data.slice(0, end).get_string_from_utf8().split("\n"):
		line = line.strip_edges(false)
		if line.begins_with("@@erro "):
			_error = line.trim_prefix("@@erro ")
			_log.add_text(_error + "\n")
		elif line.begins_with("@@ "):
			_bar.value = line.get_slice(" ", 1).to_float()
			_status.text = STAGES.get(line.get_slice(" ", 2), "")
		else:
			_log.add_text(line + "\n")
	while _log.get_paragraph_count() > 400:
		_log.remove_paragraph(0)


func _end(worked: bool) -> void:
	_pid = -1
	_find_tools()
	if not worked:
		_status.text = "Não deu certo. %s" % (_error if _error != "" else "O registro está em %s" % _log_path)
	elif _building:
		var runtime := SM64Runtime.new()
		reason = GameFiles.find_problem(runtime)
		runtime.free()
		_status.text = "Pronto! O jogo já pode ser aberto." if reason == "" else reason
		_build.text = "Jogar" if reason == "" else "Construir Jogo"
	_refresh()
	print("  assistente: %s" % _status.text)
	(_build if not _build.disabled else _rom_row.button).grab_focus()
	if worked and _building and OS.get_cmdline_user_args().has("--build"):
		if reason == "":
			_press_build()
		else:
			get_tree().quit(1)
	elif not worked and OS.get_cmdline_user_args().has("--build"):
		get_tree().quit(1)


func _cancel() -> void:
	if _pid >= 0:
		# Com os filhos: o make e o Blender
		OS.execute("taskkill.exe", PackedStringArray(["/PID", str(_pid), "/T", "/F"]))
		if _building:
			# A pasta de trabalho do script tem uma copia da ROM. Os processos mortos
			# ainda seguram arquivos por um instante, por isso as tentativas
			var work := OS.get_environment("ProgramData").path_join("SuperBreno64/build").replace("/", "\\")
			for attempt in 20:
				OS.delay_msec(300)
				OS.execute("cmd.exe", PackedStringArray(["/c", "rd", "/s", "/q", work]))
				if not DirAccess.dir_exists_absolute(work):
					break
		_pid = -1


func _press_leave() -> void:
	if _pid >= 0:
		# Apagar a pasta de trabalho leva alguns segundos
		_status.text = "Cancelando…"
		await RenderingServer.frame_post_draw
		_cancel()
		_bar.value = 0
		_status.text = "Cancelado."
		_refresh()
		_rom_row.button.grab_focus()
	elif reason != "":
		get_tree().quit()
	else:
		get_tree().auto_accept_quit = true
		finished.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _pid >= 0:
			get_window().hide()
		_cancel()
		get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and _pid < 0:
		_find_tools() # O jogador pode ter instalado algo por fora
		_refresh()
