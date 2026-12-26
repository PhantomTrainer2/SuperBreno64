class_name GameFiles
## Onde estao os arquivos feitos a partir dos jogos do proprio jogador: o core
## (libsm64_core.dll) e os modelos e texturas do Odyssey. No editor eles ficam no
## projeto, importados. No jogo exportado, ficam em game_data, ao lado do executavel,
## e nada deles entra no .pck; quem os cria e o assistente (setup_wizard.gd).

## Muda quando os arquivos precisam ser refeitos por uma versao nova do jogo.
const VERSION := 1
const CORE := "libsm64_core.dll"
const MANIFEST := "setup.json"

## Vazio no editor. --game-data=<pasta> usa outra pasta, em testes.
static var folder := _find_folder()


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


## Diz o que impede o jogo de abrir, ou "" se esta tudo no lugar.
static func find_problem(runtime: SM64Runtime) -> String:
	if not is_external():
		return ""
	var manifest := read_manifest()
	var files: Variant = manifest.get("files")
	if not files is Dictionary or files.is_empty():
		return "O jogo ainda não foi construído neste computador."
	if manifest.get("version") != VERSION:
		return "Esta versão do jogo precisa refazer os arquivos."
	for path: String in files:
		var file := FileAccess.open(folder.path_join(path), FileAccess.READ)
		if file == null or file.get_length() != int(files[path]):
			return "Falta ou está incompleto: %s" % path
	runtime.set_core_path(get_core())
	if not runtime.is_setup_complete():
		return "%s não abre ou é de outra versão." % CORE
	return ""
