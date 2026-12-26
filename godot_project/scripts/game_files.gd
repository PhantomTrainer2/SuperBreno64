class_name GameFiles
## Onde estao os arquivos feitos a partir dos jogos do proprio jogador: o core
## (libsm64_core.dll) e os modelos e texturas do Odyssey. No editor eles ficam no
## projeto, importados. No jogo exportado, ficam em game_data, ao lado do executavel,
## e nada deles entra no .pck; quem os cria e o assistente (setup_wizard.gd).

## Muda quando os arquivos precisam ser refeitos por uma versao nova do jogo.
const VERSION := 1
const CORE := "libsm64_core.dll"
const MANIFEST := "setup.json"
## O core e refeito sem os modelos, e vice-versa
const PARTS: Array[String] = ["core", "models"]
## As da versao 1.0.0, que nao as escrevia no manifesto
const FIRST_PARTS := {core = "330822da59d853c9", models = "9e3d46a41e6cccb1"}

## Vazio no editor. --game-data=<pasta> usa outra pasta, em testes.
static var folder := _find_folder()
static var stale: Array[String] = []


static func _find_folder() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--game-data="):
			return argument.get_slice("=", 1).replace("\\", "/")
	return OS.get_executable_path().get_base_dir().path_join("game_data") if OS.has_feature("template") else ""


static func is_external() -> bool:
	return folder != ""


static func get_core() -> String:
	return folder.path_join(CORE) if is_external() else "res://bin/" + CORE


static func model(name: String) -> String:
	return folder.path_join("smo/%s.scn" % name) if is_external() else "res://assets/smo/%s.glb" % name


static func texture(name: String) -> String:
	return folder.path_join("smo/%s.res" % name) if is_external() else "res://assets/smo/%s.png" % name


## Uma das texturas em camadas, montada na placa de video.
static func load_layered(name: String) -> TextureLayered:
	var resource := load(texture(name))
	return resource.make_texture() if resource is LayeredImages else resource


static func read_manifest() -> Dictionary:
	if not is_external() or not FileAccess.file_exists(folder.path_join(MANIFEST)):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(MANIFEST)))
	return data if data is Dictionary else {}


## A assinatura do que gera cada parte de game_data, nesta versao do jogo. O pacote a leva em
## setup/parts.json (tools/package_release.ps1), e o assistente a copia para o manifesto.
static func read_parts() -> Dictionary:
	var path := OS.get_executable_path().get_base_dir().path_join("setup/parts.json")
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


## Diz o que impede o jogo de abrir, ou "" se esta tudo no lugar. Deixa em stale as partes
## que precisam ser refeitas.
static func find_problem(runtime: SM64Runtime) -> String:
	stale.clear()
	if not is_external():
		return ""
	var manifest := read_manifest()
	var files: Variant = manifest.get("files")
	if not files is Dictionary or files.is_empty():
		stale.assign(PARTS)
		return "O jogo ainda não foi construído neste computador."
	if manifest.get("version") != VERSION:
		stale.assign(PARTS)
		return "Esta versão do jogo precisa refazer os arquivos."
	var problem := ""
	for path: String in files:
		var file := FileAccess.open(folder.path_join(path), FileAccess.READ)
		if file == null or file.get_length() != int(files[path]):
			_add_stale("core" if path == CORE else "models")
			problem = "Falta ou está incompleto: %s" % path
	var made: Variant = manifest.get("parts", FIRST_PARTS)
	var wanted := read_parts()
	for part in PARTS:
		if wanted.has(part) and (not made is Dictionary or made.get(part) != wanted[part]):
			_add_stale(part)
			problem = "Esta atualização precisa refazer uma parte dos arquivos. Clique em Construir Jogo."
	runtime.set_core_path(get_core())
	if "core" not in stale and not runtime.is_setup_complete():
		_add_stale("core")
		problem = "%s não abre ou é de outra versão." % CORE
	return problem


static func _add_stale(part: String) -> void:
	if part not in stale:
		stale.append(part)
