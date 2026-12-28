class_name RemotePlayers
extends Node3D
## Um boneco para cada jogador da partida que ja entrou no jogo.

var views: Dictionary[int, RemotePlayer] = {}

var names_hidden := false

var _session: Session


func setup(session: Session) -> void:
	_session = session
	session.players_changed.connect(_on_players_changed)
	session.state_received.connect(_on_state_received)


func animate(delta: float, info: Dictionary, can_show: bool) -> void:
	visible = can_show
	for view: RemotePlayer in views.values():
		view.animate(delta, info)


## Os disfarces e os inimigos que os outros controlam, para SM64Runtime.set_puppets().
func get_puppets() -> Array[Dictionary]:
	var puppets: Array[Dictionary] = []
	for id: int in views:
		var puppet := views[id].get_puppet(id) if visible else {}
		if puppet:
			puppets.append(puppet)
	return puppets


func _on_players_changed() -> void:
	for id: int in views.keys():
		if id not in _session.players or not _session.players[id].playing:
			views[id].queue_free()
			views.erase(id)


func _on_state_received(id: int, state: Dictionary) -> void:
	# Quem ainda esta no lobby nao precisa dos bonecos
	if not _session.get_me().get("playing", false):
		return
	if id not in views:
		var player: Dictionary = _session.players[id]
		var view := RemotePlayer.new()
		views[id] = view
		add_child(view)
		view.setup(player.name, player.color, player.hero)
	views[id].show_name(not names_hidden)
	views[id].add_state(state)
