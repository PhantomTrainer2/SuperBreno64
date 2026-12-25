extends Node
## Percurso de um jogador: Jardim -> Castelo -> quadro -> selecao de estrela ->
## Bob-omb Battlefield.

const LEVEL_CASTLE := 6
const LEVEL_BOB := 9

const TO_CASTLE_DOOR := [
	Vector2(-13.3, 30), Vector2(-4, 12), Vector2(0, 0), Vector2(0, -14), Vector2(0, -29), Vector2(-0.6, -34)]
const TO_BOB_ROOM := [Vector2(-10.2, 8), Vector2(-21, -4), Vector2(-31, -7.9), Vector2(-36, -7.9)]


func run(test: Node) -> void:
	var main: Main = test.main
	var pilot: TestPilot = test.pilot
	var runtime := main.runtime
	await test.wait(1.0)

	test.mark()
	await pilot.follow(TO_CASTLE_DOOR)
	if not test.check(await pilot.wait_for_level(LEVEL_CASTLE), "entrou no Castelo pela porta"):
		return
	await test.wait(2.0)
	test.report_hitches("Jardim -> Castelo")
	test.start_measuring()
	pilot.jumping = true
	var entered: bool = await pilot.follow(TO_BOB_ROOM)
	test.report_performance("Castelo")
	test.check(entered and runtime.get_visible_room() != 1, "passou pela porta da sala do quadro (sala %d)" % runtime.get_visible_room())
	pilot.jumping = false
	await pilot.follow([Vector2(-42, -4.6)])
	await test.wait(0.3)
	await test.capture(_shot(test, "castle"))
	await test.wait(1.0)
	test.mark()
	pilot.jumping = true
	await pilot.follow([Vector2(-56, -4.6)])
	pilot.jumping = false

	if not test.check(await pilot.wait_for_level(LEVEL_BOB, 20.0, SM64Runtime.BUTTON_A), "entrou no quadro de Bob-omb Battlefield"):
		print("    ", runtime.get_mario().position, runtime.get_level_info())
		return
	await test.wait(2.5)
	test.report_hitches("Castelo -> Bob-omb Battlefield")
	main.hud.toggle_debug()
	await test.wait(0.5)
	await test.capture(_shot(test, "bob"))
	await test.wait(1.0)
	test.start_measuring()
	await pilot.follow([Vector2(-60, 50), Vector2(-52, 43)], 6.0)
	test.report_performance("Bob-omb Battlefield")
	test.check(runtime.get_object_count() > 50, "%d objetos em %d lotes" % [
		runtime.get_object_count(), main.objects.get_child_count()])


func _shot(test: Node, suffix: String) -> String:
	return test.get_shot_path().replace(".png", "_%s.png" % suffix)
