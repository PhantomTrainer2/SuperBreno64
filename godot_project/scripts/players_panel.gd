class_name PlayersPanel
extends VBoxContainer
## Lista lateral da partida: cor, apelido e onde cada um esta.

## level_num -> fase (1 a 25), para o nome que o proprio jogo usa
const COURSES: Dictionary[int, int] = {
	9: 1, 24: 2, 12: 3, 5: 4, 4: 5, 7: 6, 22: 7, 8: 8, 23: 9, 10: 10, 11: 11, 36: 12, 13: 13, 14: 14, 15: 15,
	17: 16, 19: 17, 21: 18, 27: 19, 28: 20, 29: 21, 18: 22, 31: 23, 20: 24,
}
const PLACES: Dictionary[int, String] = {
	6: "Castelo", 16: "Jardim do Castelo", 26: "Pátio do Castelo", 25: "Final",
	30: "Bowser 1", 33: "Bowser 2", 34: "Bowser 3",
}

var _key := ""


static func get_place_name(runtime: SM64Runtime, level_num: int) -> String:
	if level_num in COURSES:
		return UiStyle.course_title(runtime, COURSES[level_num])
	return PLACES.get(level_num, "…")


func _init() -> void:
	add_theme_constant_override("separation", 6)


func tick(runtime: SM64Runtime, session: Session, versus: Versus) -> void:
	visible = session.is_active()
	if not visible:
		return
	var rows := []
	for id: int in session.players:
		var player: Dictionary = session.players[id]
		var level: int = session.states.get(id, {}).get("level_num", 0)
		rows.append([player.name, player.color, level if player.playing else -1, id == session.get_my_id(),
				versus.get_status(id)])
	var key := str(rows)
	if key == _key:
		return
	_key = key
	UiStyle.clear(self)
	for row: Array in rows:
		add_child(_build_row(runtime, row[0], row[1], row[2], row[3], row[4], versus.mode == Versus.Mode.RACE))


func _build_row(runtime: SM64Runtime, nickname: String, color: int, level: int, is_me: bool, status: String,
		with_place: bool) -> Control:
	var panel := UiStyle.panel(Color(0.035, 0.04, 0.06, 0.62), 14, 14, 6)
	var line := UiStyle.row(12)
	line.alignment = BoxContainer.ALIGNMENT_BEGIN
	panel.add_child(line)
	line.add_child(UiStyle.dot(PlayerColors.get_color(color), 22))
	var texts := UiStyle.column(-4)
	line.add_child(texts)
	texts.add_child(UiStyle.label(nickname, 22, UiStyle.GOLD if is_me else UiStyle.WHITE, false))
	var place := "No lobby" if level < 0 else get_place_name(runtime, level)
	if status != "":
		place = "%s  ·  %s" % [status, place] if with_place else status
	texts.add_child(UiStyle.label(place, 17, Color(1, 1, 1, 0.75), false))
	return panel
