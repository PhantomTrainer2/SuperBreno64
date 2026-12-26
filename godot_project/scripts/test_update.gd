extends Node
## O botao Atualizar, com um servidor local no lugar do GitHub (--update-url=).
## Com --install, troca os arquivos de verdade: so em uma copia do jogo.

const GOOD := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"


func run(test: Node) -> void:
	var updater := Updater.new()
	add_child(updater)
	test.check(Updater.is_newer("1.10.0", "1.9.3") and Updater.is_newer("1.0.1", "1.0") and not Updater.is_newer("1.2.0", "1.2.0")
			and not Updater.is_newer("1.1.9", "1.2.0"), "a ordem das versoes")
	test.check(updater.read_index(_index("setup/a b.txt")) == "" and updater.version == "9.9.9", "aceita uma lista normal")
	for path: String in ["../fora.txt", "setup/../../fora.txt", "C:/fora.txt", "/fora.txt", "a\\..\\b", "game_data/setup.json",
			"GAME_DATA/setup.json", "update/new/x", "setup//x", "", ".. /x", "setup/x.", "a:b"]:
		test.check(updater.read_index(_index(path)) != "", "recusa o caminho \"%s\"" % path)
	for text: String in ["", "[]", "{}", _index("a").replace(GOOD, "curto"), _index("a").replace("x.zip", "../x.zip"), _index("a").replace("9.9.9", "nova")]:
		test.check(updater.read_index(text) != "", "recusa a lista \"%s\"" % text.left(30))

	if test.get_option("update-url", "") == "":
		return
	var menu: StartMenu = test.main.menu
	await test.wait(0.5)
	test.check(menu._update_button != null and menu._update_button.text == "Atualizar", "o botao aparece no menu")
	menu._update_button.pressed.emit()
	await _until(func() -> bool: return menu._updater.state != Updater.State.CHECKING, 20.0)
	print("  estado %s, versao %s, %s" % [Updater.State.keys()[menu._updater.state], menu._updater.version, menu._updater.error])
	await test.wait(0.3)
	await test.capture(test.get_option("shot", "update.png"))
	if test.get_option("install", "") == "":
		return
	test.check(menu._updater.state == Updater.State.AVAILABLE, "ha uma versao nova")
	menu.primary.pressed.emit()
	await _until(func() -> bool: return menu._updater.state == Updater.State.FAILED, 60.0)
	test.check(false, "o jogo deveria ter fechado: %s" % menu._updater.error)


func _index(path: String) -> String:
	return JSON.stringify({version = "9.9.9", notes = "", packs = [{name = "x.zip", size = 10, sha256 = GOOD, files = {path: GOOD}}]})


func _until(condition: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame
