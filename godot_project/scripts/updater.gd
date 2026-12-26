class_name Updater
extends Node
## Atualiza o jogo exportado pela pagina de versoes do GitHub.
##
## Cada versao traz update.json, com os arquivos do jogo e o SHA-256 de cada um, repartidos em
## pacotes .zip. So descem os pacotes com algum arquivo diferente do que ja esta aqui. Quem
## troca os arquivos e setup/apply_update.ps1, com o jogo fechado. game_data nunca e tocada:
## se a versao nova pedir, o assistente refaz a parte que mudou.

signal changed

enum State { IDLE, CHECKING, CURRENT, AVAILABLE, DOWNLOADING, FAILED }

const SOURCE := "https://github.com/PhantomTrainer2/SuperBreno64/releases/latest/download/"
const INDEX := "update.json"
const MAX_INDEX := 1 << 20

var state := State.IDLE
var version := "" # A mais nova
var notes := ""
var error := ""
var progress := 0.0

var _packs: Array[Dictionary] = []
var _request: HTTPRequest
var _done_bytes := 0
var _total_bytes := 0


static func is_supported() -> bool:
	return OS.has_feature("template") or _get_option("--update-folder=") != ""


static func get_version() -> String:
	return ProjectSettings.get_setting("application/config/version")


## A pasta do jogo. --update-folder= e --update-url= trocam a pasta e a origem, em testes.
static func get_folder() -> String:
	var folder := _get_option("--update-folder=")
	return folder if folder != "" else OS.get_executable_path().get_base_dir()


static func is_newer(candidate: String, current: String) -> bool:
	var a := candidate.split(".")
	var b := current.split(".")
	for i in maxi(a.size(), b.size()):
		var left := a[i].to_int() if i < a.size() else 0
		var right := b[i].to_int() if i < b.size() else 0
		if left != right:
			return left > right
	return false


## O indice vem da internet: so vale caminho dentro da pasta do jogo, e nunca game_data.
static func is_safe_path(path: String) -> bool:
	if path == "" or path.length() > 200 or path.contains("\\") or path.contains(":") or path.begins_with("/"):
		return false
	for part in path.split("/"):
		if part in ["", ".", ".."] or part.ends_with(".") or part.ends_with(" "):
			return false
	return path.get_slice("/", 0).to_lower() not in ["game_data", "update"]


## Le update.json; devolve "" ou o que ha de errado nele.
func read_index(text: String) -> String:
	const BAD := "A lista de atualização veio com defeito."
	_packs.clear()
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or not data.get("version") is String or not data.get("packs") is Array:
		return BAD
	var pattern := RegEx.create_from_string("^[0-9]+(\\.[0-9]+){1,3}$")
	var name_pattern := RegEx.create_from_string("^[A-Za-z0-9_-]+\\.zip$")
	var hash_pattern := RegEx.create_from_string("^[0-9a-f]{64}$")
	if pattern.search(data.version) == null:
		return BAD
	for pack: Variant in data.packs:
		if not pack is Dictionary or not pack.get("name") is String or not pack.get("sha256") is String \
				or not pack.get("size") is float or not pack.get("files") is Dictionary:
			return BAD
		if name_pattern.search(pack.name) == null or hash_pattern.search(pack.sha256) == null or pack.files.is_empty():
			return BAD
		for path: Variant in pack.files:
			if not path is String or not is_safe_path(path) or not pack.files[path] is String or hash_pattern.search(pack.files[path]) == null:
				return BAD
		_packs.append(pack)
	version = data.version
	notes = str(data.get("notes", "")).left(1500)
	return ""


func check() -> void:
	if state in [State.CHECKING, State.DOWNLOADING]:
		return
	_set_state(State.CHECKING)
	var answer := await _fetch(INDEX, "", 15.0)
	if answer.code == 404:
		version = get_version() # Nada publicado ainda
		_set_state(State.CURRENT)
		return
	if answer.code != 200:
		_fail("Não foi possível procurar atualizações. Você está conectado à internet?")
		return
	var problem := read_index((answer.body as PackedByteArray).get_string_from_utf8())
	if problem != "":
		_fail(problem)
		return
	_set_state(State.AVAILABLE if is_newer(version, get_version()) else State.CURRENT)


## Baixa, confere e fecha o jogo para trocar os arquivos.
func install() -> void:
	if state != State.AVAILABLE:
		return
	progress = 0.0
	_set_state(State.DOWNLOADING)
	await get_tree().process_frame
	var problem := await _download()
	if problem == "" and not _apply():
		problem = "O PowerShell do Windows não abriu."
	if problem != "":
		_remove(get_folder().path_join("update"))
		_fail(problem)
		return
	get_tree().quit()


func _download() -> String:
	var folder := get_folder()
	var work := folder.path_join("update")
	_remove(work)
	if DirAccess.make_dir_recursive_absolute(work.path_join("new")) != OK:
		return "Não dá para gravar na pasta do jogo. Mova o jogo para uma pasta sua."
	var needed := _packs.filter(func(pack: Dictionary) -> bool: return pack.files.keys().any(
			func(path: String) -> bool: return FileAccess.get_sha256(folder.path_join(path)) != pack.files[path]))
	if needed.is_empty():
		return "Os arquivos já são os da versão nova. Feche e abra o jogo."
	_done_bytes = 0
	_total_bytes = 0
	for pack: Dictionary in needed:
		_total_bytes += int(pack.size)
	for pack: Dictionary in needed:
		var archive := work.path_join(pack.name)
		var answer := await _fetch(pack.name, archive, 0.0)
		if answer.code != 200:
			return "O download parou no meio. Tente de novo."
		if FileAccess.get_sha256(archive) != pack.sha256:
			return "O download veio com defeito. Tente de novo."
		_done_bytes += int(pack.size)
		var zip := ZIPReader.new()
		if zip.open(archive) != OK:
			return "O download veio com defeito. Tente de novo."
		for path: String in pack.files:
			var target := work.path_join("new").path_join(path)
			DirAccess.make_dir_recursive_absolute(target.get_base_dir())
			var file := FileAccess.open(target, FileAccess.WRITE)
			if file == null or not file.store_buffer(zip.read_file(path)):
				return "Não foi possível gravar a atualização. Há espaço no disco?"
			file.close()
			if FileAccess.get_sha256(target) != pack.files[path]:
				return "O download veio com defeito. Tente de novo."
		zip.close()
		DirAccess.remove_absolute(archive)
	return ""


func _apply() -> bool:
	var folder := get_folder()
	return OS.create_process("powershell.exe", PackedStringArray(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
			"-File", folder.path_join("setup/apply_update.ps1"), "-Folder", folder, "-GameProcess", str(OS.get_process_id())])) >= 0


## file vazio: a resposta volta em body.
func _fetch(name: String, file: String, timeout: float) -> Dictionary:
	_request = HTTPRequest.new()
	_request.use_threads = true
	_request.timeout = timeout
	_request.download_file = file
	if file == "":
		_request.body_size_limit = MAX_INDEX
	add_child(_request)
	var source := _get_option("--update-url=")
	var result := [HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray()]
	if _request.request((source if source != "" else SOURCE) + name) == OK:
		result = await _request.request_completed
	_request.queue_free()
	_request = null
	return {code = result[1] if result[0] == HTTPRequest.RESULT_SUCCESS else 0, body = result[3]}


func _process(_delta: float) -> void:
	if state == State.DOWNLOADING and _request != null and _total_bytes > 0:
		progress = float(_done_bytes + _request.get_downloaded_bytes()) / _total_bytes


func _set_state(new_state: State) -> void:
	state = new_state
	changed.emit()


func _fail(text: String) -> void:
	error = text
	_set_state(State.FAILED)


## Apaga so a pasta de trabalho da atualizacao.
static func _remove(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name in DirAccess.get_directories_at(folder):
		_remove(folder.path_join(name))
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)


static func _get_option(prefix: String) -> String:
	return Boot._get_option(prefix)
