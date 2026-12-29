extends Node
## Ataca uma sala de verdade, aberta por esta janela, com clientes adulterados no mesmo
## processo: sem codigo, sem criptografia, calados, inundando, mandando lixo e fingindo
## ser o host. Nada pode entrar, travar o jogo ou mexer no save.

const PORT := 27175
const CODE := "ABC234"
const S := Session.HOST_ID

var _test: Node
var _main: Main
var _session: Session
var _versus: Versus
var _trees: Array[Node] = []
var _connected: Array[int] = []


func run(test: Node) -> void:
	_test = test
	_main = test.main
	_session = _main.session
	_versus = _main.versus
	_main.save_dir = "user://sm64_save_test_security"
	_main.guest_save_dir = _main.save_dir + "_%d"
	SaveSlots.erase(_main.save_dir)
	_session.test_code = CODE
	multiplayer.peer_connected.connect(func(id: int) -> void: _connected.append(id))
	_check_validators()
	_test.check(_session.host("Breno", PORT, PlayerColors.RED) == OK, "sala aberta")
	await _knock()
	await _guess_codes()
	await _fake_host()
	await _other_rom()
	await _attack_from_inside()
	await _attack_match()
	await _stall()
	await _flood()
	_session.leave()
	SaveSlots.erase(_main.save_dir)


# Sem rede: o que cada lado aceita

func _check_validators() -> void:
	var codes := {}
	for i in 200:
		codes[RoomLock.create_code()] = true
	_test.check(codes.size() == 200 and codes.keys().all(func(code: String) -> bool: return RoomLock.clean_code(code) == code), "200 codigos diferentes")
	_test.check(RoomLock.clean_code(" abc-234 ") == CODE, "o codigo aceita minusculas, espacos e traco")
	var open := ["8.8.8.8", "172.32.0.1", "100.128.0.1", "192.169.0.1", "2001:4860:4860::8888", "", "fd.example"]
	var home := ["127.0.0.1", "192.168.0.7", "10.1.2.3", "26.44.1.9", "25.1.1.1", "172.16.0.1", "100.100.1.1", "::1", "fe80::1", "0:0:0:0:0:0:0:1"]
	_test.check(not open.slice(0, 6).any(RoomLock.is_private_address) and home.all(RoomLock.is_private_address), "so redes privadas")

	var good := {mode = 1, course = 1, minutes = 5, save = 0, phase = 0, ids = [1], seeker = 0, caught = [], dead = [], scores = {1: 3},
		winner = 0, race_id = "0123abcd", time_left = 3.0}
	_test.check(Versus.is_valid_state(good), "um estado de partida normal passa")
	var bad := {mode = [99, -1, "x"], course = [0, 18, 1.5], minutes = [0, 1 << 40], phase = [77, null], ids = [[1, 2, 3, 4, 5], ["x"], {}],
		scores = [{1: -1}, {1: 999}, {"a": 1}, []], race_id = ["../../..", "..\\..\\x", "0123abcg", "0123ABCD0", 7, "0123abc\n"], time_left = [NAN, INF, -1.0, "x"],
		save = [5, -1, true, null], seeker = ["1", -4], winner = [-1, []], caught = [[0], 3], dead = [[0], [1, 2, 3, 4, 5], 3]}
	var passed := []
	for key: String in bad:
		for value: Variant in bad[key]:
			var state := good.duplicate(true)
			state[key] = value
			if Versus.is_valid_state(state):
				passed.append([key, value])
		var missing := good.duplicate(true)
		missing.erase(key)
		if key != "dead" and Versus.is_valid_state(missing):
			passed.append([key, "ausente"])
	_test.check(passed.is_empty(), "e nenhum dos adulterados %s" % [passed])

	var player := {name = "Luisa", color = 1, hero = 2, playing = false}
	_test.check(Session.check_players({1: player}).size() == 1, "uma lista de jogadores normal passa")
	for list: Dictionary in [{1: {}}, {1: 5}, {"a": player}, {-1: player}, {1: {name = 3, color = 1, hero = 0, playing = false}},
			{1: {name = "a", color = 50, hero = 0, playing = false}}, {1: {name = "a", color = 1, hero = 4, playing = false}},
			{1: {name = "a", color = 1, hero = "1", playing = false}}, {1: {name = "a", color = 1, playing = false}}, {1: player, 2: player, 3: player, 4: player, 5: player}]:
		_test.check(Session.check_players(list).is_empty(), "lista adulterada recusada")
	var dirty := "  Ma\u202Erio\u200B\n\t" + "x".repeat(5000)
	_test.check(Session.clean_name(dirty).length() <= Session.NAME_LENGTH and Session.clean_name(dirty).begins_with("Mariox"), "apelido limpo e curto")

	seed(7)
	var kept := 0
	for i in 20000:
		var bytes := PackedByteArray()
		bytes.resize(PlayerState.SIZE if i % 4 else randi() % 200)
		for j in bytes.size():
			bytes[j] = randi() & 255
		var state := PlayerState.decode(bytes)
		if state.get("valid", false):
			kept += 1
			if not state.model_position.is_finite() or state.model_position.abs().max_axis_index() < 0 or absf(state.model_position.y) > 327.0 \
					or not state.velocity.is_finite() or state.area_index > 7 or state.act > 6 \
					or state.ability > 2:
				_test.check(false, "estado adulterado passou: %s" % state)
				return
	_test.check(true, "20000 estados de lixo: nada fora da faixa (%d plausiveis)" % kept)


# Do lado de fora

func _knock() -> void:
	# Quem nao fala DTLS nem chega ao aperto de maos
	var plain := ENetMultiplayerPeer.new()
	plain.create_client("127.0.0.1", PORT)
	var plain_api := SceneMultiplayer.new()
	plain_api.multiplayer_peer = plain
	# Quem fala, mas nunca responde ao desafio
	var silent := ENetMultiplayerPeer.new()
	silent.create_client("127.0.0.1", PORT)
	silent.host.dtls_client_setup("127.0.0.1", TLSOptions.client_unsafe())
	var silent_api := SceneMultiplayer.new()
	silent_api.auth_callback = func(_id: int, _data: PackedByteArray) -> void: pass
	silent_api.auth_timeout = 60.0
	silent_api.multiplayer_peer = silent
	var lost := [false]
	silent_api.server_disconnected.connect(func() -> void: lost[0] = true)
	silent_api.peer_authentication_failed.connect(func(_id: int) -> void: lost[0] = true)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 9000 and not lost[0]:
		plain_api.poll()
		silent_api.poll()
		await get_tree().process_frame
	_test.check(_connected.is_empty() and _session.players.size() == 1, "sem criptografia, ninguem conecta")
	_test.check(lost[0], "quem fica calado e desligado (%.1f s)" % ((Time.get_ticks_msec() - start) / 1000.0))
	plain.close()
	silent.close()
	_session._strikes.clear()


func _guess_codes() -> void:
	for i in Session.MAX_STRIKES:
		var guess := _create_intruder("Chute%d" % i, "ZZZZZ%s" % RoomLock.ALPHABET[i])
		await _until(func() -> bool: return guess.reasons.size() > 0, 6.0)
		_test.check(guess.reasons.size() == 1 and "Código" in guess.reasons[0], "codigo errado recusado: %s" % [guess.reasons])
	_test.check(_connected.is_empty() and _session.players.size() == 1, "e ninguem entrou")
	var late := _create_intruder("Tarde", CODE)
	await _until(func() -> bool: return late.reasons.size() > 0, 8.0)
	_test.check(late.reasons.size() == 1 and _session.players.size() == 1, "depois de %d erros o endereco espera: %s" % [Session.MAX_STRIKES, late.reasons])
	_session._strikes.clear()
	_clear_trees()


## Um host que nao sabe o codigo e diz que ele esta certo.
func _fake_host() -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_server(PORT + 1, 4)
	var crypto := Crypto.new()
	var key := crypto.generate_rsa(2048)
	peer.host.dtls_server_setup(TLSOptions.server(key, crypto.generate_self_signed_certificate(key)))
	var api := SceneMultiplayer.new()
	var seen: Array[PackedByteArray] = []
	api.auth_callback = func(id: int, data: PackedByteArray) -> void:
		seen.append(data)
		api.send_auth(id, PackedByteArray([Session.RIGHT_CODE]) + crypto.generate_random_bytes(RoomLock.PROOF_SIZE))
		api.complete_auth(id)
	api.peer_authenticating.connect(func(id: int) -> void:
		var hello := Session.MAGIC.to_ascii_buffer()
		hello.append(Session.PROTOCOL)
		api.send_auth(id, hello + RoomLock.create_nonce() + RoomLock.create_nonce()))
	api.multiplayer_peer = peer
	var victim := _create_intruder("Vitima", CODE, PORT + 1)
	var deadline := Time.get_ticks_msec() + 6000
	while Time.get_ticks_msec() < deadline and victim.reasons.is_empty():
		api.poll()
		await get_tree().process_frame
	_test.check(victim.reasons.size() == 1 and not victim.session.is_active(), "um host falso nao engana o convidado: %s" % [victim.reasons])
	_test.check(seen.size() == 1 and CODE.to_ascii_buffer().hex_encode() not in seen[0].hex_encode(), "e nunca ve o codigo")
	peer.close()
	_clear_trees()


## Com o codigo certo e outra ROM, cada lado fica sabendo qual carregar.
func _other_rom() -> void:
	var hack := "um hack".sha1_buffer()
	var guest := _create_intruder("Outra", CODE)
	guest.session.rom = [hack, "Um hack"]
	await _until(func() -> bool: return guest.reasons.size() > 0, 8.0)
	_test.check(guest.reasons.size() == 1 and "original" in guest.reasons[0], "quem tem uma hackrom nao entra na sala da original: %s" % [guest.reasons])
	var own := _session.rom
	_session.rom = [hack, "Um [b]hack\n"]
	var late := _create_intruder("Original", CODE)
	await _until(func() -> bool: return late.reasons.size() > 0, 8.0)
	_test.check(late.reasons.size() == 1 and "\"Um bhack\"" in late.reasons[0], "e o contrario diz o nome do hack: %s" % [late.reasons])
	var blind := _create_intruder("Sem codigo", "ZZZZZZ")
	await _until(func() -> bool: return blind.reasons.size() > 0, 8.0)
	_test.check(blind.reasons.size() == 1 and "Código" in blind.reasons[0], "sem o codigo, ninguem sabe qual e: %s" % [blind.reasons])
	_session.rom = own
	_session._strikes.clear()
	_test.check(_connected.is_empty() and _session.players.size() == 1, "e nenhum entrou")
	_clear_trees()


# Com o codigo certo, mas adulterado

func _attack_from_inside() -> void:
	_main.menu.game_entered.emit()
	await _until(func() -> bool: return _main.runtime.is_running() and _main.runtime.has_mario(), 15.0)
	await _until(func() -> bool: return not _session.progress.is_empty(), 5.0)
	var evil := _create_intruder("Mallory\u202E", CODE)
	if not _test.check(await _until(func() -> bool: return _session.players.size() == 2, 8.0), "com o codigo certo, entra %s" % [evil.reasons]):
		return
	var id: int = _session.players.keys()[1]
	_test.check(_session.players[id].name == "Mallory", "com o apelido limpo")
	var api := evil.session.multiplayer as SceneMultiplayer
	_test.check(not api.server_relay and not (multiplayer as SceneMultiplayer).server_relay
			and not (multiplayer as SceneMultiplayer).allow_object_decoding, "sem atalho entre clientes e sem objetos na rede")

	var before := _session.progress.duplicate()
	var full := PackedByteArray()
	full.resize(Session.PROGRESS_SIZE)
	full.fill(255)
	var session: Session = evil.session
	# Antes de entrar no jogo
	session._push_progress.rpc_id(S, full)
	session._push_state.rpc_id(S, _create_state(1, Vector3.ZERO))
	for color: int in [PlayerColors.RED, 99, -7, 1 << 40]:
		session._request_color.rpc_id(S, color)
	session._request_entry.rpc_id(S)
	session._hello.rpc_id(S, "Outro", 99)
	await _test.wait(0.6)
	_test.check(_session.progress == before and id not in _session.states and _session.players[id] == {name = "Mallory", color = PlayerColors.NONE, hero = Heroes.MARIO, playing = false},
			"sem cor valida nao entra em jogo, nem mexe em nada")

	session.request_color(PlayerColors.GREEN)
	await _until(func() -> bool: return _session.players[id].color == PlayerColors.GREEN, 3.0)
	session._request_entry.rpc_id(S)
	await _until(func() -> bool: return _session.players[id].playing, 3.0)
	session._push_state.rpc_id(S, _create_state(2, Vector3(3, 9, 3)))
	_test.check(await _until(func() -> bool: return id in _session.states, 3.0), "um estado normal chega")
	for state: PackedByteArray in [PackedByteArray(), PackedByteArray([1, 2, 3]), full, _create_state(3, Vector3(NAN, 0, 0)),
			_create_state(4, Vector3(0, 1e9, 0)), _create_state(1, Vector3(5, 5, 5))]:
		session._push_state.rpc_id(S, state)
	for bytes: PackedByteArray in [full, PackedByteArray(), full.slice(3)]:
		session._push_progress.rpc_id(S, bytes)
	# Uma estrela so, mas de uma fase onde ele nao esta
	var star := before.duplicate()
	star[Session.PROGRESS_STARS + 4] |= 1
	session._push_progress.rpc_id(S, star)
	await _test.wait(0.6)
	_test.check(_session.states[id].tick == 2, "estados invalidos ou antigos sao ignorados")
	_test.check(_session.progress == before and _main.runtime.get_ui_state().stars == 0, "o save do host nao aceita estrelas inventadas")

	# Tipos errados, e o que so o host pode mandar
	session.rpc_id(S, &"_push_state", "texto")
	session.rpc_id(S, &"_request_color", {a = 1})
	session.rpc_id(S, &"_push_progress")
	session._sync_players.rpc_id(S, {})
	session._sync_progress.rpc_id(S, full, 1)
	evil.versus._sync.rpc_id(S, {race_id = "../.."})
	evil.versus._strike.rpc_id(S, Vector3.ZERO, 8)
	await _test.wait(0.6)
	_test.check(_session.players.size() == 2 and _session.progress == before and _versus.phase == Versus.Phase.LOBBY, "ordens de host vindas de um cliente nao valem")
	_test.check(_main.runtime.is_running(), "o jogo do host segue")
	_test.check(session.code == CODE and _session.players.values().all(func(player: Dictionary) -> bool: return not player.has("code")), "a lista nao leva o codigo")
	_clear_trees()
	await _until(func() -> bool: return _session.players.size() == 1, 5.0)


func _attack_match() -> void:
	var evil := _create_intruder("Mallory", CODE)
	await _until(func() -> bool: return _session.players.size() == 2, 8.0)
	var id: int = _session.players.keys()[1]
	evil.session.request_color(PlayerColors.GREEN)
	await _until(func() -> bool: return _session.players[id].color == PlayerColors.GREEN, 3.0)
	evil.session._request_entry.rpc_id(S)
	await _until(func() -> bool: return _session.players[id].playing, 3.0)
	var me := _session.get_my_id()
	# A corrida como o host a ve; o atacante esta do outro lado do jardim
	_versus.set_process(false)
	_versus.mode = Versus.Mode.RACE
	_versus.phase = Versus.Phase.RUNNING
	_versus.ids = [me, id]
	_versus.scores = {me: 0, id: 0}
	_versus.winner = 0
	var here: Vector3 = _main.runtime.get_mario().position
	var level: int = _main.runtime.get_level_info().level_num
	evil.session._push_state.rpc_id(S, _create_state(2, here + Vector3(60, 0, 0), level))
	await _until(func() -> bool: return id in _session.states, 3.0)
	_versus._strikes.clear()
	var struck := [0]
	evil.versus._push_strike.rpc_id(S, me, 8)
	evil.versus._push_strike.rpc_id(S, id, 8)
	evil.versus._push_strike.rpc_id(S, 12345, 8)
	await _test.wait(0.3)
	_test.check(_versus._last_strikes.is_empty(), "golpe de longe, em si mesmo ou em ninguem nao vale")
	evil.session._push_state.rpc_id(S, _create_state(3, here + Vector3(1, 0, 0), level))
	await _until(func() -> bool: return _session.states[id].tick == 3, 3.0)
	for i in 30:
		evil.versus._push_strike.rpc_id(S, me, 100000)
	await _until(func() -> bool: return not _versus._last_strikes.is_empty(), 2.0)
	struck[0] = _versus._last_strikes.size()
	_test.check(struck[0] == 1, "de perto vale, um por vez")
	for score: int in [120, -5, 1 << 40, 2]:
		evil.versus._push_score.rpc_id(S, score, false)
	evil.versus._push_score.rpc_id(S, 1, true)
	await _test.wait(0.5)
	_test.check(_versus.scores == {me: 0, id: 0} and _versus.winner == 0 and _versus.phase == Versus.Phase.RUNNING, "placar inventado e vitoria falsa recusados: %s" % _versus.scores)
	evil.versus._push_score.rpc_id(S, 1, false)
	_test.check(await _until(func() -> bool: return _versus.scores[id] == 1, 2.0), "uma estrela por vez conta")

	_versus.mode = Versus.Mode.HIDE
	_versus.seeker = id
	_versus.caught = []
	_test.check(_versus._may_see(me, id), "o cacador ve os outros na cacada")
	evil.session._push_state.rpc_id(S, _create_state(4, here + Vector3(60, 0, 0), level))
	await _until(func() -> bool: return _session.states[id].tick == 4, 3.0)
	evil.versus._push_catch.rpc_id(S, me)
	evil.versus._push_course.rpc_id(S, 999)
	await _test.wait(0.4)
	_test.check(_versus.caught.is_empty(), "ninguem e pego de longe")
	_versus.phase = Versus.Phase.HIDING
	_test.check(not _versus._may_see(me, id) and _versus._may_see(id, me), "enquanto conta, o cacador nem recebe as posicoes")
	_versus.phase = Versus.Phase.PICK
	_versus.seeker = me
	evil.versus._push_course.rpc_id(S, 3)
	await _test.wait(0.4)
	_test.check(_versus.phase == Versus.Phase.PICK, "quem nao e o cacador nao escolhe a fase")
	_versus.phase = Versus.Phase.LOBBY
	_versus.mode = Versus.Mode.COOP
	_versus.ids = []
	_versus.seeker = 0
	_versus.scores = {}
	_versus._strikes.clear()
	_versus.set_process(true)
	_clear_trees()
	await _until(func() -> bool: return _session.players.size() == 1, 5.0)


## O host trava, e tudo o que um amigo mandou enquanto isso chega de uma vez: ele nao inundou nada.
func _stall() -> void:
	var friend := _create_intruder("Amigo", CODE)
	await _until(func() -> bool: return _session.players.size() == 2, 8.0)
	var id: int = _session.players.keys().filter(func(player: int) -> bool: return player != S)[0]
	var here: Vector3 = _main.runtime.get_mario().position
	var state := _create_state(1000, here, _main.runtime.get_level_info().level_num)
	for freeze in 4:
		OS.delay_msec(2500)
		for i in 200:
			friend.session._push_state.rpc_id(S, state)
		await _test.wait(0.6)
	_test.check(id in _session.players and _session._budgets[id][3] == 0.0,
			"4 travamentos de 2,5 s do host nao contam contra o amigo (%s)" % [_session._budgets.get(id)])
	_clear_trees()
	await _until(func() -> bool: return _session.players.size() == 1, 5.0)


func _flood() -> void:
	var evil := _create_intruder("Inundador", CODE)
	await _until(func() -> bool: return _session.players.size() == 2, 8.0)
	_test.mark()
	var sent := 0
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and _session.players.size() == 2:
		for i in 20:
			if evil.session.is_active():
				evil.session._request_color.rpc_id(S, i)
				sent += 1
		await get_tree().process_frame
	_test.check(_session.players.size() == 1, "quem inunda a sala e desligado (%d mensagens)" % sent)
	_test.report_hitches("inundacao")
	_test.check(_main.runtime.is_running() and _main.runtime.has_mario(), "e o jogo do host continua")
	_clear_trees()
	_session._strikes.clear()
	var friend := _create_intruder("Amiga", CODE)
	_test.check(await _until(func() -> bool: return _session.players.size() == 2, 8.0), "um amigo com o codigo ainda entra %s" % [friend.reasons])
	_clear_trees()
	await _test.wait(0.5)


# Apoio

## Outro jogador, em outra arvore multiplayer: {session, versus, reasons}.
func _create_intruder(nickname: String, code: String, port := PORT) -> Dictionary:
	var root := Node.new()
	var parent := Node.new()
	var session := Session.new()
	var versus := Versus.new()
	root.name = "Intruder%d" % (Engine.get_process_frames() + _trees.size())
	parent.name = "Main"
	session.name = "Session"
	versus.name = "Versus"
	parent.add_child(session)
	parent.add_child(versus)
	versus.set_process(false)
	versus.setup(session, null)
	get_tree().set_multiplayer(SceneMultiplayer.new(), "/root/" + root.name)
	get_tree().root.add_child(root)
	root.add_child(parent)
	_trees.append(root)
	var reasons: Array[String] = []
	session.ended.connect(func(reason: String) -> void: reasons.append(reason))
	session.join("127.0.0.1", port, nickname, code)
	return {session = session, versus = versus, reasons = reasons}


func _clear_trees() -> void:
	for root in _trees:
		var path := root.get_path()
		root.get_node("Main/Session").leave()
		get_tree().root.remove_child(root)
		root.free()
		get_tree().set_multiplayer(null, path)
	_trees.clear()


## O estado do proprio host, com outro numero, lugar e fase.
func _create_state(tick: int, position: Vector3, level := 0) -> PackedByteArray:
	var bytes := PlayerState.encode(PlayerState.read(_main.runtime, {}), _main.runtime, tick)
	var own: Vector3 = _main.runtime.get_mario().model_position
	var start := _find_vector(bytes, own)
	for axis in 3:
		bytes.encode_float(start + axis * 4, position[axis])
	if level > 0:
		_test.check(PlayerState.decode(bytes).level_num == level, "estado de teste na mesma fase")
	return bytes


func _find_vector(bytes: PackedByteArray, value: Vector3) -> int:
	for start in bytes.size() - 11:
		if is_equal_approx(bytes.decode_float(start), value.x) and is_equal_approx(bytes.decode_float(start + 4), value.y) \
				and is_equal_approx(bytes.decode_float(start + 8), value.z):
			return start
	return 0


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()
