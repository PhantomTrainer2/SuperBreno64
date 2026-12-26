class_name Boot
extends Node
## Primeira cena. Abre o jogo, ou o assistente se game_data ainda nao esta pronto.

const GAME := "res://main.tscn"

## O menu pediu para refazer os arquivos.
static var wants_setup := false


func _ready() -> void:
	var cook := _get_option("--cook=")
	if cook != "":
		var problem := AssetCooker.run(cook, _get_option("--out="))
		if problem != "":
			printerr("Erro: " + problem)
		get_tree().quit(0 if problem == "" else 1)
		return
	var runtime := SM64Runtime.new()
	var problem := GameFiles.find_problem(runtime)
	runtime.free()
	if problem == "" and not wants_setup:
		get_tree().change_scene_to_file.call_deferred(GAME)
		return
	var wizard := SetupWizard.new()
	wizard.reason = problem
	wizard.finished.connect(func() -> void:
		wants_setup = false
		get_tree().change_scene_to_file(GAME))
	add_child(wizard)


static func _get_option(prefix: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(prefix):
			return argument.trim_prefix(prefix)
	return ""
