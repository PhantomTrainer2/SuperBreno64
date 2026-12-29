class_name Session
extends Node
## Partida em grupo por ENet (UDP direto por IP: Radmin VPN, LAN ou o mesmo PC).
## Cada um simula o proprio jogo; pela rede passam so o estado do Mario, a 30 Hz,
## e o progresso do save. O host decide as cores e soma o progresso de todos.
##
## Seguranca: o trafego vai cifrado (DTLS) e so entra quem prova conhecer o codigo da
## sala (RoomLock). Cada cliente fala apenas com o host, que confere tamanho, faixa e
## ritmo de tudo antes de usar ou repassar; nenhum objeto e decodificado da rede. E os
## clientes conferem o que vem do host do mesmo jeito.

signal players_changed
signal state_received(id: int, state: Dictionary)
## O host recusou a cor pedida: alguem chegou antes.
signal color_refused(color: int)
signal entry_accepted
signal progress_changed
## by: quem pegou; course: 1 a 25, ou 0 para as estrelas do castelo.
signal star_collected(by: int, course: int)
## A partida acabou sem o jogador pedir. reason ja vem pronto para mostrar.
signal ended(reason: String)

enum Role { NONE, HOST, CLIENT }

## Muda sempre que as mensagens abaixo mudarem.
const PROTOCOL := 10
const MAX_PLAYERS := 4
const DEFAULT_PORT := 27015
const HOST_ID := 1
const NAME_LENGTH := 14
const CONNECT_SECONDS := 8.0
const AUTH_SECONDS := 5.0
## Codigos errados, ou conexoes largadas no meio, ate um endereco ficar de fora
const MAX_STRIKES := 5
const STRIKE_MSEC := 60000
const MAGIC := "SM64"
## A assinatura da ROM de cada um, que precisa ser a mesma. A ROM nunca e enviada.
const ROM_ID_SIZE := 20
const WRONG_CODE := 0
const RIGHT_CODE := 1
## Mensagens por segundo de cada jogador, e quantas podem vir juntas depois de um engasgo
const STATE_RATE := Vector2(45, 120)
const OTHER_RATE := Vector2(10, 60)
## Recusadas ate a conexao ser encerrada, e quantas sao perdoadas por segundo
const MAX_REFUSED := 300
const FORGIVEN_RATE := 10.0
## Travado por mais que isto, o host recebe de uma vez o que os outros mandaram enquanto isso
const STALL_MSEC := 500
## Segundos sem sinal de vida ate um jogador sair da sala. Montar os graficos de uma fase nova
## pode travar um PC mais fraco por varios segundos, e a rede tambem oscila.
const SILENCE_SECONDS := 20.0
const ALIVE_MSEC := 1000
## O prazo da propria ENet, so para quem nem chegou a entrar: ela o confere em intervalos que
## dobram, e poderia levar um minuto
const ENET_SECONDS := Vector2(25, 40)
const COURSES := 25
## Bytes de SM64Progress: flags, estrelas por fase e recordes de moedas. Ha hackroms com mais fases.
const PROGRESS_STARS := 4
const PROGRESS_SCORES := 15
const PROGRESS_SIZE := PROGRESS_STARS + COURSES + PROGRESS_SCORES
const MAX_PROGRESS_SIZE := PROGRESS_STARS + 128 + PROGRESS_SCORES

var role := Role.NONE
## id -> {name: String, color: int, hero: int, playing: bool}, na ordem de chegada
var players: Dictionary = {}
## Ultimo estado de cada um: id -> PlayerState.decode()
var states: Dictionary = {}
## Soma do progresso de todos; vazio ate alguem comecar a jogar.
var progress := PackedByteArray()
## Ultimo lugar firme onde cada um pisou: id -> {level_num, area_index, act, position}
var spots: Dictionary = {}
## O que os amigos digitam para entrar; so o host conhece aqui.
var code := ""
## Os testes combinam um codigo antes
var test_code := ""
## [assinatura, nome] da ROM com que se cria a sala, ou se entra nela
var rom := []
## func(de, para) -> bool: o host nao repassa o que alguem nao deveria saber.
var may_see := Callable()
## Segundos entre duas estrelas do mesmo jogador; os testes encurtam.
var star_seconds := 1.5

var _tick := 0
var _next_push := 0
var _pushed := PackedByteArray()
var _connect_deadline := 0
var _salt := PackedByteArray()
var _key := PackedByteArray()
## No host, id -> numero sorteado para quem ainda nao provou o codigo; no cliente, os dois
var _nonces: Dictionary = {}
## endereco -> [quantas, msec da ultima]
var _strikes: Dictionary[String, Array] = {}
var _addresses: Dictionary[int, String] = {}
## id -> [saldo de estados, saldo do resto, msec, recusadas, msec do ultimo travamento do host]
var _budgets: Dictionary[int, Array] = {}
## Quando foi o quadro anterior deste jogo; e o ultimo travamento dele: [msec em que comecou, em que terminou]
var _last_frame := 0
var _stall := Vector2i.ZERO
## id -> msec do ultimo sinal de vida
var _heard: Dictionary[int, int] = {}
var _next_alive := 0
var _last_star: Dictionary[int, int] = {}


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	var api := multiplayer as SceneMultiplayer
	api.peer_authenticating.connect(_on_peer_authenticating)
	api.peer_authentication_failed.connect(_on_authentication_failed)
	multiplayer.connection_failed.connect(_end.bind("Não foi possível conectar ao host."))
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	leave()


func _process(_delta: float) -> void:
	_note_stall()
	_last_frame = Time.get_ticks_msec()
	_check_silence()
	if _connect_deadline > 0 and Time.get_ticks_msec() > _connect_deadline:
		_end("O host não respondeu. Confira o IP, a porta e o firewall.")


func is_active() -> bool:
	return role != Role.NONE and get_my_id() in players


func get_my_id() -> int:
	return multiplayer.get_unique_id() if role != Role.NONE else 0


func get_me() -> Dictionary:
	return players.get(get_my_id(), {})


## Quem esta com a cor, ou 0.
func get_owner_of(color: int) -> int:
	for id: int in players:
		if players[id].color == color:
			return id
	return 0


# Entrar e sair

func host(nickname: String, port: int, color: int, hero := Heroes.MARIO) -> Error:
	leave()
	rom = [Roms.get_id(), Roms.get_title()]
	var peer := ENetMultiplayerPeer.new()
	# Vagas de sobra para poder dizer a quem chega que a sala esta cheia
	var error := peer.create_server(port, MAX_PLAYERS * 2)
	if error != OK:
		return error
	# Um certificado novo por sala; quem o cliente e de verdade, o codigo diz
	var crypto := Crypto.new()
	var private_key := crypto.generate_rsa(2048)
	error = peer.host.dtls_server_setup(TLSOptions.server(private_key, crypto.generate_self_signed_certificate(private_key, "CN=SM64Room")))
	if error != OK:
		peer.close()
		return error
	code = test_code if test_code != "" else RoomLock.create_code()
	_salt = RoomLock.create_nonce()
	_key = RoomLock.derive_key(code, _salt)
	_secure_api()
	multiplayer.multiplayer_peer = peer
	role = Role.HOST
	players[HOST_ID] = {name = clean_name(nickname), color = color, hero = hero, playing = false}
	players_changed.emit()
	return OK


func join(address: String, port: int, nickname: String, room_code: String) -> Error:
	leave()
	rom = [Roms.get_id(), Roms.get_title()]
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error == OK:
		error = peer.host.dtls_client_setup(address, TLSOptions.client_unsafe())
	if error != OK:
		peer.close()
		return error
	code = RoomLock.clean_code(room_code)
	_secure_api()
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT
	_connect_deadline = Time.get_ticks_msec() + int(CONNECT_SECONDS * 1000.0)
	set_meta(&"nickname", clean_name(nickname))
	return OK


func leave() -> void:
	if role == Role.NONE:
		return
	role = Role.NONE
	_connect_deadline = 0
	players.clear()
	states.clear()
	spots.clear()
	code = ""
	_key = PackedByteArray()
	for table: Dictionary in [_nonces, _addresses, _budgets, _last_star, _heard]:
		table.clear()
	progress = PackedByteArray()
	_pushed = PackedByteArray()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players_changed.emit()


func _end(reason: String) -> void:
	if role == Role.NONE:
		return
	leave()
	ended.emit(reason)


func _on_connected() -> void:
	_configure_peer(HOST_ID)
	_hello.rpc_id(HOST_ID, str(get_meta(&"nickname")), Settings.hero)


func _on_peer_disconnected(id: int) -> void:
	if role != Role.HOST:
		return
	for table: Dictionary in [states, spots, _nonces, _addresses, _budgets, _last_star, _heard]:
		table.erase(id)
	if players.erase(id):
		_broadcast_players()


# Quem pode entrar

func _secure_api() -> void:
	var api := multiplayer as SceneMultiplayer
	api.allow_object_decoding = false
	# Ninguem alcanca outro jogador sem passar pelo host
	api.server_relay = false
	api.auth_timeout = AUTH_SECONDS
	api.auth_callback = _on_auth_received


func _on_peer_authenticating(id: int) -> void:
	if role != Role.HOST:
		return
	var address := (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(id).get_remote_address()
	_addresses[id] = address
	if not RoomLock.is_private_address(address) or _is_barred(address):
		(multiplayer as SceneMultiplayer).disconnect_peer(id)
		return
	_nonces[id] = RoomLock.create_nonce()
	var hello := MAGIC.to_ascii_buffer()
	hello.append(PROTOCOL)
	(multiplayer as SceneMultiplayer).send_auth(id, hello + _salt + _nonces[id])


func _on_auth_received(id: int, data: PackedByteArray) -> void:
	if role == Role.HOST:
		_check_visitor(id, data)
	elif role == Role.CLIENT and id == HOST_ID:
		_answer_host(data)


func _check_visitor(id: int, data: PackedByteArray) -> void:
	var api := multiplayer as SceneMultiplayer
	if id not in _nonces:
		return
	var nonce: PackedByteArray = _nonces[id]
	# Uma tentativa por conexao
	_nonces.erase(id)
	var visitor_nonce := data.slice(0, RoomLock.NONCE_SIZE)
	var rom_start := RoomLock.NONCE_SIZE + RoomLock.PROOF_SIZE
	if data.size() == rom_start + ROM_ID_SIZE \
			and RoomLock.is_proof(data.slice(RoomLock.NONCE_SIZE, rom_start), RoomLock.prove(_key, "client", nonce, visitor_nonce)):
		# So quem sabe o codigo fica sabendo qual e a ROM
		api.send_auth(id, PackedByteArray([RIGHT_CODE]) + RoomLock.prove(_key, "host", nonce, visitor_nonce)
				+ rom[0] + (rom[1] as String).to_utf8_buffer())
		if data.slice(rom_start) == rom[0]:
			api.complete_auth(id)
		else:
			_drop_later(id)
		return
	_add_strike(_addresses.get(id, ""))
	api.send_auth(id, PackedByteArray([WRONG_CODE]))
	_drop_later(id)


func _answer_host(data: PackedByteArray) -> void:
	var api := multiplayer as SceneMultiplayer
	if _nonces.is_empty():
		var start := MAGIC.length() + 1
		if data.size() <= MAGIC.length() or data.slice(0, MAGIC.length()) != MAGIC.to_ascii_buffer() or data[MAGIC.length()] != PROTOCOL \
				or data.size() != start + RoomLock.NONCE_SIZE * 2:
			_end.call_deferred("O host usa outra versão do jogo.")
			return
		var salt := data.slice(start, start + RoomLock.NONCE_SIZE)
		_nonces = {host = data.slice(start + RoomLock.NONCE_SIZE), client = RoomLock.create_nonce()}
		_key = RoomLock.derive_key(code, salt)
		api.send_auth(HOST_ID, _nonces.client + RoomLock.prove(_key, "client", _nonces.host, _nonces.client) + rom[0])
		return
	var rom_start := 1 + RoomLock.PROOF_SIZE
	var name_start := rom_start + ROM_ID_SIZE
	if data.size() > name_start and data.size() <= name_start + Roms.NAME_LENGTH * 4 and data[0] == RIGHT_CODE \
			and RoomLock.is_proof(data.slice(1, rom_start), RoomLock.prove(_key, "host", _nonces.host, _nonces.client)):
		var rom_id := data.slice(rom_start, name_start)
		if rom_id == rom[0]:
			api.complete_auth(HOST_ID)
		elif rom_id == SetupWizard.ROM_SHA1.hex_decode():
			_end.call_deferred("Esta sala usa o Super Mario 64 original. Escolha essa ROM no menu para entrar.")
		else:
			_end.call_deferred("Esta sala usa a hackrom \"%s\". Carregue a hackrom correta no menu para entrar."
					% Roms.clean_name(data.slice(name_start).get_string_from_utf8()))
	else:
		_end.call_deferred("Código da sala errado. Confira com o host.")


func _on_authentication_failed(id: int) -> void:
	if role == Role.HOST:
		if id in _nonces:
			_add_strike(_addresses.get(id, ""))
		_nonces.erase(id)
		_addresses.erase(id)
	else:
		_end.call_deferred("O host recusou a conexão. Confira o código e tente de novo em um minuto.")


func _on_server_disconnected() -> void:
	if role == Role.CLIENT and _nonces.is_empty():
		_end("O host não está aceitando este computador. Espere um minuto e tente de novo.")
	else:
		_end("A conexão com o host terminou.")


func _is_barred(address: String) -> bool:
	var strikes: Array = _strikes.get(address, [0, 0])
	if Time.get_ticks_msec() - strikes[1] > STRIKE_MSEC:
		_strikes.erase(address)
		return false
	return strikes[0] >= MAX_STRIKES


func _add_strike(address: String) -> void:
	_strikes[address] = [(_strikes[address][0] if address in _strikes else 0) + 1, Time.get_ticks_msec()]


## Os avisos precisam chegar antes de a conexao fechar.
func _drop_later(id: int) -> void:
	await get_tree().create_timer(1.0).timeout
	if role == Role.HOST and id in _addresses:
		_disconnect(id)


func _disconnect(id: int) -> void:
	(multiplayer as SceneMultiplayer).disconnect_peer(id)
	# disconnect_peer() nao avisa quem a chama
	_on_peer_disconnected(id)


## Se uma mensagem que acabou de chegar pode ser usada: de um jogador da sala, sem
## inundar. Quem insiste e desligado.
func accept(id: int, is_state := false) -> bool:
	return role == Role.HOST and id in players and _spend(id, is_state)


func _note_stall() -> void:
	var now := Time.get_ticks_msec()
	if _last_frame > 0 and now - _last_frame > STALL_MSEC:
		_stall = Vector2i(_last_frame, now)


## Cada um avisa uma vez por segundo que continua ali; quem se cala por tempo demais sai.
func _check_silence() -> void:
	if not is_active():
		return
	var now := _last_frame
	if now >= _next_alive:
		_next_alive = now + ALIVE_MSEC
		for id: int in players if role == Role.HOST else [HOST_ID]:
			if id != get_my_id() and id in multiplayer.get_peers():
				_alive.rpc_id(id)
	# Travado, este PC nao ouviu ninguem: a espera recomeca
	if _stall.y > now - STALL_MSEC:
		_heard.clear()
	for id: int in players.keys() if role == Role.HOST else [HOST_ID]:
		if id == get_my_id() or now - _heard.get_or_add(id, now) <= SILENCE_SECONDS * 1000.0:
			continue
		if role == Role.HOST:
			_disconnect(id)
		else:
			_end("O host parou de responder.")
			return


@rpc("any_peer", "unreliable")
func _alive() -> void:
	var id := multiplayer.get_remote_sender_id()
	if id == HOST_ID or accept(id, true):
		_heard[id] = Time.get_ticks_msec()


func _spend(id: int, is_state: bool) -> bool:
	var now := Time.get_ticks_msec()
	if id not in _budgets:
		_budgets[id] = [STATE_RATE.y, OTHER_RATE.y, now, 0.0, 0]
	var budget := _budgets[id]
	var seconds: float = (now - budget[2]) / 1000.0
	budget[0] = maxf(budget[0], minf(budget[0] + seconds * STATE_RATE.x, STATE_RATE.y))
	budget[1] = maxf(budget[1], minf(budget[1] + seconds * OTHER_RATE.x, OTHER_RATE.y))
	budget[2] = now
	budget[3] = maxf(budget[3] - seconds * FORGIVEN_RATE, 0.0)
	# Quem travou foi este PC: o acumulado nao e culpa de quem mandou
	_note_stall()
	if budget[4] != _stall.x and now - _stall.y < STALL_MSEC:
		budget[4] = _stall.x
		var stalled := minf((_stall.y - _stall.x) / 1000.0, ENET_SECONDS.y)
		budget[0] = STATE_RATE.y + stalled * STATE_RATE.x
		budget[1] = OTHER_RATE.y + stalled * OTHER_RATE.x
	var kind := 0 if is_state else 1
	if budget[kind] >= 1.0:
		budget[kind] -= 1.0
		return true
	budget[3] += 1.0
	if budget[3] >= MAX_REFUSED and id in _addresses:
		_add_strike(_addresses[id])
		_disconnect(id)
	return false


## Um jogador que fechou sem avisar ou perdeu a rede sai da sala depois de um tempo; os outros
## nao perdem nada.
func _configure_peer(id: int) -> void:
	var peer := (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(id)
	if peer != null:
		peer.set_timeout(32, int(ENET_SECONDS.x * 1000.0), int(ENET_SECONDS.y * 1000.0))
		# Depois de um engasgo, a ENet descartaria quase todas as posicoes por alguns
		# segundos para aliviar a rede; sao poucos KB/s, entao nada e descartado
		peer.throttle_configure(5000, 2, 0)


@rpc("any_peer", "reliable")
func _hello(nickname: String, hero: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if role != Role.HOST or id in players or not _spend(id, false):
		return
	if players.size() >= MAX_PLAYERS:
		_on_room_full.rpc_id(id)
		_drop_later(id)
	else:
		_configure_peer(id)
		players[id] = {name = _unique_name(clean_name(nickname)), color = PlayerColors.NONE,
				hero = hero if Heroes.is_valid(hero) else Heroes.MARIO, playing = false}
		if not progress.is_empty():
			_sync_progress.rpc_id(id, progress, 0)
		_broadcast_players()


@rpc("authority", "reliable")
func _on_room_full() -> void:
	_end("A sala já tem %d jogadores." % MAX_PLAYERS)


func _broadcast_players() -> void:
	for id: int in players:
		if id != HOST_ID:
			_sync_players.rpc_id(id, players)
	players_changed.emit()


@rpc("authority", "reliable")
func _sync_players(list: Dictionary) -> void:
	_connect_deadline = 0
	var was_playing: bool = get_me().get("playing", false)
	var checked := check_players(list)
	if get_my_id() not in checked:
		_end("O host enviou dados inválidos.")
		return
	players = checked
	for table: Dictionary in [states, spots]:
		for id: int in table.keys():
			if id not in players:
				table.erase(id)
	players_changed.emit()
	if not was_playing and get_me().get("playing", false):
		entry_accepted.emit()


## A lista do host so com o que se espera dela, ou {}.
static func check_players(list: Dictionary) -> Dictionary:
	var checked := {}
	if list.size() > MAX_PLAYERS:
		return {}
	for id: Variant in list:
		var player: Variant = list[id]
		if not id is int or id < 1 or not player is Dictionary:
			return {}
		var nickname: Variant = player.get("name")
		var color: Variant = player.get("color")
		var hero: Variant = player.get("hero")
		var playing: Variant = player.get("playing")
		if not nickname is String or not color is int or not hero is int or not playing is bool or not Heroes.is_valid(hero) \
				or (color != PlayerColors.NONE and not PlayerColors.is_valid(color)):
			return {}
		checked[id] = {name = clean_name(nickname), color = color, hero = hero, playing = playing}
	return checked


static func clean_name(nickname: String) -> String:
	var cleaned := ""
	for character in nickname.left(NAME_LENGTH * 4).strip_edges():
		var unicode := character.unicode_at(0)
		# Controles, e os invisiveis que trocam a direcao do texto ou imitam outro nome
		var hidden := unicode < 32 or (unicode >= 127 and unicode < 160) or (unicode >= 0x200B and unicode <= 0x200F) \
				or (unicode >= 0x2028 and unicode <= 0x202E) or (unicode >= 0x2060 and unicode <= 0x206F) or unicode == 0xFEFF
		if not hidden:
			cleaned += character
	cleaned = cleaned.left(NAME_LENGTH).strip_edges()
	return cleaned if cleaned != "" else "Jogador"


func _unique_name(nickname: String) -> String:
	var candidate := nickname
	var number := 2
	while players.values().any(func(player: Dictionary) -> bool: return player.name == candidate):
		candidate = "%s %d" % [nickname.left(NAME_LENGTH - 2), number]
		number += 1
	return candidate


# Cores e entrada: o host decide, na ordem em que os pedidos chegam

func request_color(color: int) -> void:
	if role == Role.HOST:
		_assign_color(HOST_ID, color)
	elif role == Role.CLIENT:
		_request_color.rpc_id(HOST_ID, color)


@rpc("any_peer", "reliable")
func _request_color(color: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if accept(id):
		_assign_color(id, color)


func _assign_color(id: int, color: int) -> void:
	if id not in players or players[id].playing or not PlayerColors.is_valid(color):
		return
	var owner_id := get_owner_of(color)
	if owner_id == id:
		return
	if owner_id == 0:
		players[id].color = color
		_broadcast_players()
	elif id == HOST_ID:
		color_refused.emit(color)
	else:
		_refuse_color.rpc_id(id, color)


@rpc("authority", "reliable")
func _refuse_color(color: int) -> void:
	color_refused.emit(color)


## O personagem pode se repetir na sala: a cor e que separa um do outro.
func request_hero(hero: int) -> void:
	if role == Role.HOST:
		_assign_hero(HOST_ID, hero)
	elif role == Role.CLIENT:
		_request_hero.rpc_id(HOST_ID, hero)


@rpc("any_peer", "reliable")
func _request_hero(hero: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if accept(id):
		_assign_hero(id, hero)


func _assign_hero(id: int, hero: int) -> void:
	if id in players and not players[id].playing and Heroes.is_valid(hero) and players[id].hero != hero:
		players[id].hero = hero
		_broadcast_players()


## So entra quem tem cor; a resposta vem em entry_accepted.
func request_entry() -> void:
	if role == Role.HOST:
		_accept_entry(HOST_ID)
	elif role == Role.CLIENT:
		_request_entry.rpc_id(HOST_ID)


@rpc("any_peer", "reliable")
func _request_entry() -> void:
	var id := multiplayer.get_remote_sender_id()
	if accept(id):
		_accept_entry(id)


func _accept_entry(id: int) -> void:
	if id in players and not players[id].playing and PlayerColors.is_valid(players[id].color):
		players[id].playing = true
		_broadcast_players()
		if id == HOST_ID:
			entry_accepted.emit()


## Os modos de disputa comecam e terminam para todos juntos; so o host chama.
func set_playing(ids: Array[int]) -> void:
	var was_playing: bool = get_me().get("playing", false)
	for id: int in players:
		players[id].playing = id in ids
	_broadcast_players()
	if not was_playing and HOST_ID in ids:
		entry_accepted.emit()


# Estado dos jogadores, a cada tick

func send_state(mario: Dictionary, runtime: SM64Runtime, retro := false) -> void:
	if not is_active():
		return
	_tick += 1
	var bytes := PlayerState.encode(mario, runtime, _tick, retro)
	var id := get_my_id()
	states[id] = PlayerState.decode(bytes)
	if role == Role.HOST:
		_relay(id, bytes)
	else:
		_push_state.rpc_id(HOST_ID, bytes)


@rpc("any_peer", "unreliable")
func _push_state(bytes: PackedByteArray) -> void:
	var id := multiplayer.get_remote_sender_id()
	# So segue adiante o que tambem serviria aqui
	if accept(id, true) and players[id].playing and _receive_state(id, bytes):
		_relay(id, bytes)


func _relay(from: int, bytes: PackedByteArray) -> void:
	for id: int in players:
		if id != from and id != HOST_ID and players[id].playing and (not may_see.is_valid() or may_see.call(from, id)):
			_relay_state.rpc_id(id, from, bytes)


@rpc("authority", "unreliable")
func _relay_state(from: int, bytes: PackedByteArray) -> void:
	_receive_state(from, bytes)


func _receive_state(from: int, bytes: PackedByteArray) -> bool:
	if from not in players or from == get_my_id():
		return false
	var state := PlayerState.decode(bytes)
	# Os pacotes podem chegar fora de ordem
	if state.is_empty() or state.tick <= states.get(from, {tick = -1}).tick:
		return false
	states[from] = state
	if state.valid and state.has_floor and state.action & Main.GROUP_MASK in [0, Main.GROUP_MOVING] \
			and absf(state.model_position.y - state.floor_height) < 0.2:
		spots[from] = {level_num = state.level_num, area_index = state.area_index, act = state.act, position = state.model_position}
	state_received.emit(from, state)
	return true


# Progresso

## Compara o save do core com o da partida; chame a cada tick.
func check_progress(current: PackedByteArray) -> void:
	if not is_active() or not _is_progress(current):
		return
	var total := combine_progress(progress, current)
	if total == progress:
		return
	if role == Role.HOST:
		_adopt_progress(total, HOST_ID)
	elif total != _pushed or Time.get_ticks_msec() > _next_push:
		# Vale tambem aqui quando o host confirmar; se ele recusar, tenta de novo
		_pushed = total
		_next_push = Time.get_ticks_msec() + 2000
		_push_progress.rpc_id(HOST_ID, current)


@rpc("any_peer", "reliable")
func _push_progress(bytes: PackedByteArray) -> void:
	var id := multiplayer.get_remote_sender_id()
	if accept(id) and players[id].playing and _is_progress(bytes):
		var total := combine_progress(progress, bytes)
		if _is_plausible(total, id):
			_adopt_progress(total, id)


## O save do host e de verdade: um convidado so acrescenta o que acabou de fazer, uma
## estrela por vez, na fase onde esta. Isso tambem impede um cliente adulterado de encher
## o save dos outros.
func _is_plausible(total: PackedByteArray, id: int) -> bool:
	var before := progress
	if before.is_empty():
		before = PackedByteArray()
		before.resize(total.size())
	var stars := 0
	var others := _count_bits(total.decode_u32(0) & 0xFFFFFF & ~before.decode_u32(0))
	var level: int = states.get(id, {}).get("level_num", 0)
	for course in range(_count_courses(total) + 1):
		var gained := _count_bits(get_stars(total, course) & ~get_stars(before, course))
		stars += gained
		if course > 0:
			others += _count_bits(total[PROGRESS_STARS + course - 1] & 0x80 & ~before[PROGRESS_STARS + course - 1])
		# Num hack, qualquer fase pode ter as estrelas de qualquer curso
		if gained > 0 and rom[0] == Roms.get_original_id() and PlayersPanel.COURSES.get(level, 0) != course:
			return false
	if stars > 1 or others > 4:
		return false
	if stars == 1:
		var now := Time.get_ticks_msec()
		if now - _last_star.get(id, -100000) < star_seconds * 1000.0:
			return false
		_last_star[id] = now
	return true


static func _count_bits(value: int) -> int:
	var count := 0
	while value != 0:
		count += value & 1
		value >>= 1
	return count


func _adopt_progress(total: PackedByteArray, by: int) -> void:
	if total == progress:
		return
	for id: int in players:
		if id != HOST_ID:
			_sync_progress.rpc_id(id, total, by)
	_apply_progress(total, by)


@rpc("authority", "reliable")
func _sync_progress(total: PackedByteArray, by: int) -> void:
	if _is_progress(total):
		_apply_progress(total, by)


func _apply_progress(total: PackedByteArray, by: int) -> void:
	var before := progress
	progress = total
	progress_changed.emit()
	if by == 0 or before.is_empty():
		return
	var collected: Array[int] = []
	for course in range(_count_courses(total) + 1):
		if get_stars(total, course) & ~get_stars(before, course):
			collected.append(course)
	# Varias de uma vez sao um save que chegou, e nao alguem que as pegou agora
	if collected.size() == 1:
		star_collected.emit(by, collected[0])


## Todos tem a mesma ROM, e por isso o mesmo tamanho.
func _is_progress(bytes: PackedByteArray) -> bool:
	if not progress.is_empty():
		return bytes.size() == progress.size()
	return bytes.size() == PROGRESS_SIZE or (rom[0] != Roms.get_original_id() and bytes.size() > PROGRESS_SIZE and bytes.size() <= MAX_PROGRESS_SIZE)


static func _count_courses(bytes: PackedByteArray) -> int:
	return bytes.size() - PROGRESS_STARS - PROGRESS_SCORES


## Estrelas de uma fase (1 em diante) ou do castelo (0).
static func get_stars(bytes: PackedByteArray, course: int) -> int:
	return bytes[3 if course == 0 else PROGRESS_STARS + course - 1] & 0x7F


## Uniao: toda estrela, porta e canhao de um ou de outro, e o maior recorde.
static func combine_progress(a: PackedByteArray, b: PackedByteArray) -> PackedByteArray:
	if a.is_empty():
		return b
	var total := a.duplicate()
	var scores := a.size() - PROGRESS_SCORES
	for i in a.size():
		total[i] = a[i] | b[i] if i < scores else maxi(a[i], b[i])
	return total


# Enderecos

## IPs deste PC que os amigos podem usar, o da Radmin VPN primeiro:
## [{address: String, network: String}, ...]
static func find_addresses() -> Array[Dictionary]:
	var radmin: Array[Dictionary] = []
	var local: Array[Dictionary] = []
	for interface: Dictionary in IP.get_local_interfaces():
		for address: String in interface.addresses:
			if address.begins_with("26.") and address.is_valid_ip_address():
				radmin.append({address = address, network = "Radmin VPN"})
			elif _is_private(address):
				local.append({address = address, network = "Rede local"})
	return radmin + local


static func _is_private(address: String) -> bool:
	if address.begins_with("192.168.") or address.begins_with("10."):
		return true
	var parts := address.split(".")
	return parts.size() == 4 and parts[0] == "172" and parts[1].to_int() >= 16 and parts[1].to_int() <= 31
