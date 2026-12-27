extends Node
## Selecionar ROM: um patch .ips feito aqui muda so o titulo da ROM original, o que da uma
## "hackrom" com outra assinatura, que roda em libsm64_rom.dll.

const FOLDER := "user://test_roms"

var _test: Node
var _main: Main


func run(test: Node) -> void:
	_test = test
	_main = test.main
	var menu := _main.menu
	await _test.wait(0.5)
	_test.check(not Roms.is_hack() and Roms.get_core() == GameFiles.get_core(), "a original vem escolhida, no core de sempre")
	DirAccess.make_dir_recursive_absolute(FOLDER)

	menu._show_page(StartMenu.Page.ROMS)
	_write("lixo.z64", PackedByteArray([1, 2, 3, 4]))
	await menu.add_rom(FOLDER.path_join("lixo.z64"))
	_test.check("não é uma ROM" in menu._message.text and Roms.hacks.is_empty(), "um arquivo qualquer e recusado: %s" % menu._message.text)
	var other := PackedByteArray([0x80, 0x37, 0x12, 0x40])
	other.resize(1 << 20)
	_write("outro_jogo.z64", other)
	await menu.add_rom(FOLDER.path_join("outro_jogo.z64"))
	_test.check("não funciona aqui" in menu._message.text and Roms.hacks.is_empty(), "e a ROM de outro jogo tambem: %s" % menu._message.text)
	_write("ruim.ips", "PATCH".to_ascii_buffer() + PackedByteArray([0, 0, 32, 0, 50, 65]))
	await menu.add_rom(FOLDER.path_join("ruim.ips"))
	_test.check("corrompido" in menu._message.text and Roms.hacks.is_empty(), "e um patch cortado: %s" % menu._message.text)

	var title := "TESTE".to_ascii_buffer()
	_write("Um_Hack.ips", "PATCH".to_ascii_buffer() + PackedByteArray([0, 0, 0x20, 0, title.size()]) + title + "EOF".to_ascii_buffer())
	await menu.add_rom(FOLDER.path_join("Um_Hack.ips"))
	if not _test.check(Roms.is_hack() and Roms.get_title() == "Um Hack" and menu.page == StartMenu.Page.TITLE, "um patch bom vira uma ROM escolhida: %s" % menu._message.text):
		return
	var id := Roms.selected
	_write("Um_Hack.bps", _make_bps(0x20, title))
	await menu.add_rom(FOLDER.path_join("Um_Hack.bps"))
	_test.check(Roms.selected == id and Roms.hacks.size() == 1, "o mesmo patch em .bps da a mesma ROM: %s" % menu._message.text)
	var broken := _make_bps(0x20, title)
	broken[30] ^= 1
	_write("Ruim.bps", broken)
	await menu.add_rom(FOLDER.path_join("Ruim.bps"))
	_test.check("corrompido" in menu._message.text and Roms.selected == id, "e um .bps estragado e recusado: %s" % menu._message.text)
	menu._show_page(StartMenu.Page.ROMS)
	await _test.wait(0.4)
	await _test.capture(_test.get_shot_path().replace(".png", "_roms.png"))

	menu._pick_rom("")
	_test.check(not Roms.is_hack(), "volta a original")
	Main._erase_save(_main.save_dir)
	menu._pick_rom(id)
	Main._erase_save(Roms.get_save_dir(_main.save_dir))
	menu.solo_chosen.emit(StartMenu.Solo.NEW_GAME)
	await _test.wait(2.0)
	_test.check(_main.runtime.is_running() and _main.runtime.has_mario() and "libsm64_rom" in _main.runtime.get_core_path(), "e o hack roda no motor das hackroms")
	_test.check(_main.get_meta(&"save_dir") == _main.save_dir + "_" + id.left(12), "com o proprio save")
	_main.quit_to_menu()
	await _test.wait(0.5)
	menu._pick_rom("")
	menu.solo_chosen.emit()
	await _test.wait(1.5)
	_test.check(_main.runtime.has_mario() and "libsm64_core" in _main.runtime.get_core_path() and _main.get_meta(&"save_dir") == _main.save_dir, "a original volta ao dela")
	_main.quit_to_menu()

	var patched: String = Roms.hacks[id].path
	Roms.selected = id
	Roms.remove(id)
	_test.check(not Roms.is_hack() and Roms.hacks.is_empty() and not FileAccess.file_exists(patched), "tirar da lista apaga so o que veio do patch")
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	DirAccess.remove_absolute(FOLDER)


## Um patch .bps que so troca os bytes de um lugar da ROM original.
func _make_bps(at: int, bytes: PackedByteArray) -> PackedByteArray:
	var source := SM64Runtime.read_rom(Roms._find_original())
	var target := source.duplicate()
	for i in bytes.size():
		target[at + i] = bytes[i]
	var patch := "BPS1".to_ascii_buffer()
	for number: int in [source.size(), target.size(), 0, (at - 1) << 2, (bytes.size() - 1) << 2 | 1]:
		patch.append_array(_make_number(number))
	patch.append_array(bytes)
	patch.append_array(_make_number((source.size() - at - bytes.size() - 1) << 2))
	patch.append_array(_get_crc(source))
	patch.append_array(_get_crc(target))
	patch.append_array(_get_crc(patch))
	return patch


func _make_number(number: int) -> PackedByteArray:
	var result := PackedByteArray()
	while true:
		var low := number & 0x7F
		number >>= 7
		if number == 0:
			result.append(low | 0x80)
			return result
		result.append(low)
		number -= 1
	return result


## O CRC-32 vem no fim do que o gzip comprime.
func _get_crc(data: PackedByteArray) -> PackedByteArray:
	var packed := data.compress(FileAccess.COMPRESSION_GZIP)
	return packed.slice(packed.size() - 8, packed.size() - 4)


func _write(file_name: String, data: PackedByteArray) -> void:
	var file := FileAccess.open(FOLDER.path_join(file_name), FileAccess.WRITE)
	file.store_buffer(data)
