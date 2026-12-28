class_name Versus
extends Node
## Os modos da partida em grupo: co-op, corrida, esconde-esconde, corrida na fase e
## Prop Hunt, o esconde-esconde em que os escondidos copiam os objetos da fase.
## O host guarda o estado e o manda inteiro a todos a cada mudanca; cada jogo aplica
## as regras no proprio core e avisa o host do que aconteceu nele.

## Modo, opcoes, fase da partida, placar ou resultado mudaram.
signal changed
signal phase_changed
## Algo a dizer a quem joga aqui
signal notice(text: String)
## Um escondido assobiou
signal whistled(id: int)

enum Mode { COOP, RACE, HIDE, LEVEL_RACE, PROP_HUNT }
enum Phase { LOBBY, PICK, LOADING, COUNTDOWN, HIDING, RUNNING, RESULTS }

## O co-op usa um dos saves do host, ou um jogo do zero que nao fica guardado
const UNSAVED := SaveSlots.COUNT

const MODE_NAMES: Array[String] = ["Co-op", "Corrida", "Esconde-Esconde", "Corrida na Fase", "Prop Hunt"]
const MINUTES: Array[int] = [2, 3, 5]
const COURSE_NAMES: Array[String] = [
	"Bob-omb Battlefield", "Whomp's Fortress", "Jolly Roger Bay", "Cool, Cool Mountain", "Big Boo's Haunt",
	"Hazy Maze Cave", "Lethal Lava Land", "Shifting Sand Land", "Dire, Dire Docks", "Snowman's Land",
	"Wet-Dry World", "Tall, Tall Mountain", "Tiny-Huge Island", "Tick Tock Clock", "Rainbow Ride",
]
const COURSE_LEVELS: Array[int] = [9, 24, 12, 5, 4, 7, 22, 8, 23, 10, 11, 36, 13, 14, 15]
const LEVEL_GROUNDS := 16
const LEVEL_CASTLE := 6
## Depois das 15 fases, lugares que so servem para se esconder: a partida os isola do
## resto do jogo, com as portas para fora trancadas e os quadros inativos.
const HIDEOUT_NAMES: Array[String] = ["Interior do Castelo", "Jardim do Castelo"]
const HIDEOUT_LEVELS: Array[int] = [LEVEL_CASTLE, LEVEL_GROUNDS]
const COURSE_DOCKS := 9
## As 6 estrelas da fase, em ordem, e a de 100 moedas
const STAGES := 7
## Neste ato a fase tem tudo: canhoes, tornados, a torre, o navio.
const HIDE_ACT := 6

const PICK_SECONDS := 30.0
const LOADING_SECONDS := 40.0
const COUNTDOWN_SECONDS := 3.0
const RESULTS_MSEC := 1500

## Metros entre quem bate, ou pega, e quem apanha: o alcance e mais o atraso da rede
const MAX_REACH := 12.0
## O mesmo para o Cappy, que voa ate 10 m
const MAX_CAP_REACH := 24.0
## Ate onde um escondido copia a aparencia de um objeto, em metros
const DISGUISE_REACH := 3.5
## Entre dois golpes do mesmo jogador no mesmo rival
const STRIKE_MSEC := 250
const TOUCH_MSEC := 600
const REPORT_MSEC := 500
const LEVEL_FINAL_BOWSER := 34
const MAX_STARS := 120

## Dano que um golpe pode causar, em fatias de energia
const MAX_DAMAGE := 3
const ACT_DISAPPEARED := 0x00001300
const ACT_GRAND_STAR := 0x00001909
const GROUP_MASK := 0x1C0
const GROUP_CUTSCENE := 0x100
## Abaixo disto o Mario morreu
const MIN_HEALTH := 1
## Tempo da queda de quem morreu sozinho, antes de passar a assistir
const DEATH_MSEC := 1500
## De quanto em quanto tempo cada escondido assobia, em segundos, e o primeiro assobio
const WHISTLE_SECONDS := Vector2(20, 30)
const FIRST_WHISTLE := Vector2(10, 25)
## Intocavel ou invulneravel
const FLAGS_PROTECTED := 0x00021000
## Chapeus especiais, que no jogo completo ja estariam liberados
const CAP_FLAGS := 0x0F
## Com a porta de cima aberta o submarino vai embora e aparecem os postes
const DOCKS_FLAGS := 0x80
## O castelo com todas as portas de dentro abertas: as chaves, as portas de estrela ja
## destrancadas e as estrelas secretas ja pegas, para os Toads nao pararem ninguem
const CASTLE_FLAGS := 0x7F10FCF0
## Menos a primeira de Dire, Dire Docks, que afasta o quadro que tapa o buraco do Bowser
const ALL_STARS := 0x7F

enum Arrival { NONE, WARP, TRAVEL, SETTLE, DONE }

# Estado da partida, igual para todos
var mode := Mode.COOP
var course := 1
var minutes := 3
## Indice do save do host, ou UNSAVED
var save := 0
var phase := Phase.LOBBY
## Quem participa
var ids: Array[int] = []
var seeker := 0
var caught: Array[int] = []
## Quem perdeu a vida ou saiu da fase no esconde-esconde
var dead: Array[int] = []
## Estrelas de cada um: id -> int
var scores: Dictionary[int, int] = {}
## Quem venceu; 0 = ninguem, ou os escondidos
var winner := 0
var race_id := ""

## Os testes encurtam
var hide_seconds := 30.0
var round_seconds := 0.0

## Proxima estrela da corrida na fase, de 0 a 7
var stage := 0
## Quem esta sendo assistido
var watched := 0
## A aparencia que este jogador copiou no Prop Hunt, como em SM64Runtime.find_look(), ou {}
var disguise := {}
## A camera deste jogador esta longe do personagem
var is_camera_free := false
## Os testes encurtam
var whistle_scale := 1.0

var _session: Session
var _remotes: RemotePlayers
var _deadline := 0
var _ready_ids: Array[int] = []
var _arrival := Arrival.NONE
var _settling := 0
var _rules := {}
var _had_rivals := false
var _strikes: Array[Array] = []
## Quantas vezes o Cappy de um amigo acertou este jogador e ainda nao teve efeito
var _caps := 0
var _fallen := false
## Quando este jogador perdeu a vida sozinho, em msec, ou 0
var _died_at := 0
## A carga da fase em que ele estava no tick anterior
var _generation := -1
## Onde ele chegou: [area, entrada]. So volta la quem morreu ou saiu da fase.
var _entry := Vector2i.ZERO
var _odd_tick := false
## Quem o cacador tocou: id -> msec ate quando avisar
var _touched: Dictionary[int, int] = {}
var _next_catch := 0
var _reported := -1
var _next_report := 0
var _next_request := 0
var _held_a := false
var _results_from := 0
## No host: [quem, em quem] -> msec do ultimo golpe, e id -> msec da ultima estrela
var _last_strikes: Dictionary[Array, int] = {}
var _last_scores: Dictionary[int, int] = {}
## No host: id -> msec do proximo assobio
var _next_whistles: Dictionary[int, int] = {}


func setup(session: Session, remotes: RemotePlayers) -> void:
	_session = session
	_remotes = remotes
	session.players_changed.connect(_on_players_changed)
	session.may_see = _may_see


func _process(_delta: float) -> void:
	_update_whistles()
	if _session.role != Session.Role.HOST or _deadline == 0 or Time.get_ticks_msec() < _deadline:
		return
	match phase:
		Phase.PICK: _start_in(randi_range(1, count_courses(mode)))
		Phase.LOADING: _begin()
		Phase.COUNTDOWN: _enter(Phase.RUNNING)
		Phase.HIDING: _enter(Phase.RUNNING, round_seconds if round_seconds > 0.0 else minutes * 60.0)
		Phase.RUNNING: _finish(0)


# Consultas

func is_playing() -> bool:
	return mode != Mode.COOP and phase >= Phase.LOADING and _session.get_my_id() in ids


## Os modos em que um cacador procura os outros.
func has_seeker() -> bool:
	return mode in [Mode.HIDE, Mode.PROP_HUNT]


func is_seeker() -> bool:
	return has_seeker() and seeker == _session.get_my_id()


func is_caught() -> bool:
	return is_playing() and _session.get_my_id() in caught


## O cacador, enquanto os outros se escondem
func is_blind() -> bool:
	return is_playing() and is_seeker() and phase in [Phase.LOADING, Phase.HIDING]


## A placa de boas-vindas da fase fecha sozinha: o cacador nem a veria, e todos a
## esperariam. As que o jogador abre, como as de madeira, sao cenas do Mario.
func is_skipping_dialog(runtime: SM64Runtime) -> bool:
	return is_playing() and runtime.get_ui_state().dialog_id >= 0 and (is_locked() or is_spectating() or (mode != Mode.RACE
			and runtime.has_mario() and runtime.get_mario().action & GROUP_MASK != GROUP_CUTSCENE))


func can_disguise() -> bool:
	return is_playing() and mode == Mode.PROP_HUNT and not is_seeker() and not is_caught() and not has_died() \
			and phase in [Phase.HIDING, Phase.RUNNING]


## Quem se esconde pode soltar a camera para ver onde o cacador esta.
func can_free_camera() -> bool:
	return is_playing() and has_seeker() and not is_seeker() and not is_caught() and not has_died() \
			and _arrival == Arrival.DONE and phase in [Phase.HIDING, Phase.RUNNING]


func has_died() -> bool:
	return _session.get_my_id() in dead


func is_locked() -> bool:
	return is_playing() and (phase in [Phase.LOADING, Phase.COUNTDOWN, Phase.RESULTS] or is_blind())


func is_spectating() -> bool:
	return is_caught() and _fallen


## Ainda a caminho da fase da partida
func is_traveling() -> bool:
	return is_playing() and _arrival in [Arrival.WARP, Arrival.TRAVEL]


func get_time_left() -> float:
	return maxf(_deadline - Time.get_ticks_msec(), 0.0) / 1000.0 if _deadline > 0 else 0.0


## Segundos inteiros que faltam, como em uma contagem.
func get_countdown() -> int:
	return ceili(get_time_left())


## O que a lista de jogadores diz de cada um, ou "" para dizer onde ele esta.
func get_status(id: int) -> String:
	if mode == Mode.COOP or phase < Phase.LOADING or id not in ids:
		return ""
	match mode:
		Mode.RACE: return "★ %d" % scores.get(id, 0)
		Mode.LEVEL_RACE: return "★ %d de %d" % [scores.get(id, 0), STAGES]
	return "Caçador" if id == seeker else "Morreu" if id in dead else "Pego" if id in caught else "Escondido"


## Quantos lugares um modo oferece.
static func count_courses(of_mode: Mode) -> int:
	return COURSE_LEVELS.size() + (HIDEOUT_LEVELS.size() if of_mode in [Mode.HIDE, Mode.PROP_HUNT] else 0)


static func get_course_names(of_mode: Mode) -> Array:
	return range(1, count_courses(of_mode) + 1).map(_get_place_name)


static func _get_place_name(number: int) -> String:
	return Roms.get_course_name(number) if number <= COURSE_LEVELS.size() else HIDEOUT_NAMES[number - COURSE_LEVELS.size() - 1]


## A partida e no castelo ou no jardim.
func is_hideout() -> bool:
	return has_seeker() and course > COURSE_LEVELS.size()


func get_level() -> int:
	if mode == Mode.RACE:
		return LEVEL_GROUNDS
	return HIDEOUT_LEVELS[course - COURSE_LEVELS.size() - 1] if is_hideout() else COURSE_LEVELS[mini(course, COURSE_LEVELS.size()) - 1]


func _get_entry_node() -> int:
	if not is_hideout():
		return SM64Runtime.ENTRY_NODE
	return SM64Runtime.ENTRY_NODE_CASTLE if get_level() == LEVEL_CASTLE else SM64Runtime.ENTRY_NODE_GROUNDS


## Quem pode comecar: todos os que ja tem cor.
func get_candidates() -> Array[int]:
	var list: Array[int] = []
	for id: int in _session.players:
		if PlayerColors.is_valid(_session.players[id].color):
			list.append(id)
	return list


func can_configure() -> bool:
	return _session.role == Session.Role.HOST and phase == Phase.LOBBY \
			and not _session.players.values().any(func(player: Dictionary) -> bool: return player.playing)


func can_start() -> bool:
	return can_configure() and mode != Mode.COOP and get_candidates().size() >= 2


## Corridas aceitam quem chega depois, ou quem volta.
func can_join_running() -> bool:
	return mode in [Mode.RACE, Mode.LEVEL_RACE] and phase in [Phase.LOADING, Phase.COUNTDOWN, Phase.RUNNING] \
			and _session.get_my_id() not in ids and PlayerColors.is_valid(_session.get_me().get("color", PlayerColors.NONE))


## Pasta do save desta partida: nenhum destes modos mexe no save de verdade.
func get_save_dir(base: String) -> String:
	if mode == Mode.RACE:
		# Quem cair e voltar a mesma corrida, com o mesmo apelido, continua de onde parou
		return "%s_race/%s_%08x" % [base, race_id, str(_session.get_me().name).hash()]
	return "%s_match_%d" % [base, _session.get_me().color]


# Preparo, no host

func configure(new_mode: Mode, new_course: int, new_minutes: int, new_save: int) -> void:
	if not can_configure():
		return
	mode = new_mode
	course = clampi(new_course, 1, count_courses(mode))
	minutes = new_minutes
	save = clampi(new_save, 0, UNSAVED)
	_broadcast()


func start() -> void:
	if not can_start():
		return
	ids = get_candidates()
	scores.clear()
	caught.clear()
	dead.clear()
	_last_strikes.clear()
	_last_scores.clear()
	winner = 0
	seeker = 0
	match mode:
		Mode.HIDE, Mode.PROP_HUNT:
			seeker = ids.pick_random()
			_enter(Phase.PICK, PICK_SECONDS)
		Mode.RACE:
			race_id = "%08x" % randi()
			_start_in(course)
		_:
			_start_in(course)


## A fase que o cacador escolheu.
func pick_course(new_course: int) -> void:
	if _session.role == Session.Role.HOST:
		_accept_course(_session.get_my_id(), new_course)
	else:
		_push_course.rpc_id(Session.HOST_ID, new_course)


@rpc("any_peer", "reliable")
func _push_course(new_course: int) -> void:
	_accept_course(_get_sender(), new_course)


func _accept_course(id: int, new_course: int) -> void:
	if _session.role == Session.Role.HOST and phase == Phase.PICK and id != 0 and id == seeker \
			and new_course >= 1 and new_course <= count_courses(mode):
		_start_in(new_course)


func _start_in(new_course: int) -> void:
	course = new_course
	_ready_ids.clear()
	_enter(Phase.LOADING, LOADING_SECONDS)
	_session.set_playing(ids)


func request_join() -> void:
	if can_join_running():
		_push_join.rpc_id(Session.HOST_ID)


@rpc("any_peer", "reliable")
func _push_join() -> void:
	var id := _get_sender()
	if _session.role == Session.Role.HOST and mode in [Mode.RACE, Mode.LEVEL_RACE] and id not in ids \
			and phase in [Phase.LOADING, Phase.COUNTDOWN, Phase.RUNNING] and id in get_candidates():
		ids.append(id)
		_broadcast()
		_session.set_playing(ids)


func _begin() -> void:
	if has_seeker():
		_enter(Phase.HIDING, hide_seconds)
	else:
		_enter(Phase.COUNTDOWN, COUNTDOWN_SECONDS)


func _finish(new_winner: int) -> void:
	if phase != Phase.RUNNING and phase != Phase.HIDING:
		return
	winner = new_winner
	_results_from = Time.get_ticks_msec()
	_enter(Phase.RESULTS)


## Encerra a partida para todos e volta ao lobby, sem fechar a sala.
func return_to_lobby() -> void:
	if _session.role != Session.Role.HOST or phase == Phase.LOBBY:
		return
	ids.clear()
	_enter(Phase.LOBBY)
	_session.set_playing(ids)


func _enter(new_phase: Phase, seconds := 0.0) -> void:
	phase = new_phase
	_deadline = Time.get_ticks_msec() + int(seconds * 1000.0) if seconds > 0.0 else 0
	_broadcast()
	phase_changed.emit()


func _on_players_changed() -> void:
	if not _session.is_active():
		_reset()
		return
	if _session.role != Session.Role.HOST:
		return
	# Quem acabou de chegar tambem precisa saber como esta a partida
	for id: int in ids.duplicate():
		if id not in _session.players:
			ids.erase(id)
			caught.erase(id)
			dead.erase(id)
			scores.erase(id)
	if has_seeker() and phase > Phase.LOBBY and phase < Phase.RESULTS:
		if seeker not in ids or ids.size() < 2:
			if phase in [Phase.PICK, Phase.LOADING]:
				return_to_lobby()
			else:
				_finish(0 if seeker not in ids else seeker)
			return
		if phase == Phase.RUNNING and caught.size() >= ids.size() - 1:
			_finish(seeker)
			return
	_broadcast()


func _reset() -> void:
	mode = Mode.COOP
	phase = Phase.LOBBY
	_deadline = 0
	ids.clear()
	caught.clear()
	dead.clear()
	scores.clear()
	save = 0
	seeker = 0
	winner = 0
	_arrival = Arrival.NONE


# Estado compartilhado

func _broadcast() -> void:
	var state := {
		mode = mode, course = course, minutes = minutes, save = save, phase = phase, ids = ids, seeker = seeker,
		caught = caught, dead = dead, scores = scores, winner = winner, race_id = race_id, time_left = get_time_left(),
	}
	for id: int in _session.players:
		if id != Session.HOST_ID:
			_sync.rpc_id(id, state)
	changed.emit()


@rpc("authority", "reliable")
func _sync(state: Dictionary) -> void:
	if not is_valid_state(state):
		return
	var before := phase
	mode = state.mode
	course = state.course
	minutes = state.minutes
	save = state.save
	phase = state.phase
	ids.assign(state.ids)
	seeker = state.seeker
	caught.assign(state.caught)
	dead.assign(state.get("dead", []))
	scores.assign(state.scores)
	winner = state.winner
	race_id = state.race_id
	_deadline = Time.get_ticks_msec() + int(state.time_left * 1000.0) if state.time_left > 0.0 else 0
	changed.emit()
	if phase != before:
		phase_changed.emit()


## Se o estado que o host mandou tem tudo, e cada coisa dentro do que o jogo aceita.
## race_id vira nome de pasta: so letras e numeros, para nunca sair da dos saves.
static func is_valid_state(state: Dictionary) -> bool:
	for limits: Array in [["mode", 0, Mode.size() - 1], ["course", 1, COURSE_LEVELS.size() + HIDEOUT_LEVELS.size()], ["minutes", 1, 60],
			["phase", 0, Phase.size() - 1], ["save", 0, UNSAVED], ["seeker", 0, 0x7FFFFFFF], ["winner", 0, 0x7FFFFFFF]]:
		var number: Variant = state.get(limits[0])
		if not number is int or number < limits[1] or number > limits[2]:
			return false
	for list: Variant in [state.get("ids"), state.get("caught"), state.get("dead", [])]:
		if not list is Array or list.size() > Session.MAX_PLAYERS or not list.all(func(id: Variant) -> bool: return id is int and id > 0):
			return false
	var points: Variant = state.get("scores")
	if not points is Dictionary or points.size() > Session.MAX_PLAYERS \
			or not points.keys().all(func(id: Variant) -> bool: return id is int) \
			or not points.values().all(func(score: Variant) -> bool: return score is int and score >= 0 and score <= MAX_STARS):
		return false
	var time: Variant = state.get("time_left")
	var id: Variant = state.get("race_id")
	return time is float and is_finite(time) and time >= 0.0 and time <= 7200.0 \
			and id is String and (id == "" or (id.length() == 8 and not RegEx.create_from_string("[^0-9a-f]").search(id)))


# No jogo de cada um

## Chame com o core recem-iniciado.
func begin(runtime: SM64Runtime) -> void:
	_rules = {}
	_strikes.clear()
	_caps = 0
	disguise = {}
	_touched.clear()
	_had_rivals = false
	_fallen = false
	_died_at = 0
	_reported = -1
	watched = 0
	if not is_playing():
		_arrival = Arrival.NONE
		return
	# F5 recomeca o core, mas nao tira as estrelas ja pegas nesta partida
	stage = stage if _arrival != Arrival.NONE else 0
	_arrival = Arrival.TRAVEL if mode == Mode.RACE else Arrival.WARP
	if mode != Mode.RACE:
		_unlock(runtime)


func end() -> void:
	disguise = {}
	_arrival = Arrival.NONE
	stage = 0


func _unlock(runtime: SM64Runtime) -> void:
	var flags := CAP_FLAGS
	if mode == Mode.LEVEL_RACE and course == COURSE_DOCKS and stage > 0:
		flags |= DOCKS_FLAGS
	var in_castle := is_hideout() and get_level() == LEVEL_CASTLE
	if in_castle:
		flags |= CASTLE_FLAGS
	var bytes := PackedByteArray()
	bytes.resize(maxi(runtime.get_progress().size(), Session.PROGRESS_SIZE))
	bytes.encode_u32(0, flags)
	if mode == Mode.LEVEL_RACE:
		bytes[Session.PROGRESS_STARS + course - 1] = (1 << stage) - 1
	elif in_castle:
		for i in COURSE_LEVELS.size():
			bytes[Session.PROGRESS_STARS + i] = ALL_STARS & ~1 if i + 1 == COURSE_DOCKS else ALL_STARS
	runtime.merge_progress(bytes)


## O input que vale neste tick: [analogico, botoes, extra]. transforming: o botao de
## transformar foi apertado agora; quem nao se disfarca soca com ele.
func filter_input(runtime: SM64Runtime, stick: Vector2, buttons: int, extra := 0, transforming := false) -> Array:
	var punch := SM64Runtime.EXTRA_PUNCH if transforming and Settings.uses_modern_movement() else 0
	if not is_playing():
		return [stick, buttons, extra | punch]
	var confirmed := buttons & (SM64Runtime.BUTTON_A | SM64Runtime.BUTTON_START) != 0
	var pressed := confirmed and not _held_a
	_held_a = confirmed
	if phase == Phase.RESULTS:
		# O tempo evita que um pulo de ultima hora feche o resultado
		if pressed and Time.get_ticks_msec() > _results_from + RESULTS_MSEC:
			return_to_lobby()
		return [Vector2.ZERO, 0, 0]
	if is_skipping_dialog(runtime):
		_odd_tick = not _odd_tick
		return [Vector2.ZERO, SM64Runtime.BUTTON_A if _odd_tick else 0, 0]
	if is_spectating():
		if pressed:
			_watch_next()
		return [Vector2.ZERO, 0, 0]
	if is_locked():
		return [Vector2.ZERO, 0, 0]
	if transforming and can_disguise():
		_change_disguise(runtime)
		punch = 0
	elif transforming and mode == Mode.PROP_HUNT and is_seeker() and punch == 0:
		buttons |= SM64Runtime.BUTTON_B
	return [stick, buttons, extra | punch]


## Copia o objeto mais perto; sem outro por perto, volta a ser o Mario.
func _change_disguise(runtime: SM64Runtime) -> void:
	var found := runtime.find_look(DISGUISE_REACH)
	if not found.is_empty() and found.kind != disguise.get("kind", -1):
		disguise = found
	elif disguise.is_empty():
		notice.emit("Chegue perto de um objeto para copiar a aparência dele.")
	else:
		disguise = {}


func before_tick(runtime: SM64Runtime) -> void:
	if not is_playing():
		_help_friends(runtime)
		return
	if not can_disguise():
		disguise = {}
	if _arrival == Arrival.WARP and runtime.has_mario():
		_apply_rules(runtime)
		if runtime.warp(get_level(), SM64Runtime.ENTRY_AREA, _get_entry_node()):
			_arrival = Arrival.TRAVEL
	for strike: Array in _strikes:
		runtime.receive_hit(strike[0], strike[1])
	_strikes.clear()
	if is_caught() and not _fallen:
		if _died_at == 0:
			_fall(runtime)
		elif Time.get_ticks_msec() > _died_at + DEATH_MSEC:
			_fallen = true
			watched = seeker
	_apply_rules(runtime)
	_send_rivals(runtime)
	if is_spectating():
		_follow_watched(runtime)


## No co-op, o Cappy de um faz o outro pular.
func _help_friends(runtime: SM64Runtime) -> void:
	var together := mode == Mode.COOP and _session.is_active()
	if not together and _rules.is_empty():
		return
	var flags := SM64Runtime.RULE_CAP_BOUNCE if together else 0
	if together and save == UNSAVED:
		flags |= SM64Runtime.RULE_SKIP_SAVE
	_set_rules(runtime, {level_num = 0, act = 0, star = SM64Runtime.STAR_ANY, flags = flags})
	_send_rivals(runtime, together)
	if _caps > 0:
		_caps = 0
		runtime.receive_cap()


func after_tick(runtime: SM64Runtime) -> void:
	if not is_playing():
		for id in runtime.take_cap_hits():
			if mode != Mode.COOP or id not in _session.players:
				continue
			if _session.role == Session.Role.HOST:
				_accept_cap(_session.get_my_id(), id)
			elif _session.role == Session.Role.CLIENT:
				_push_cap.rpc_id(Session.HOST_ID, id)
		return
	_arrive(runtime)
	var hits := runtime.take_hits()
	for id: int in hits:
		if phase != Phase.RUNNING or id not in ids:
			continue
		if has_seeker():
			_touched[id] = Time.get_ticks_msec() + TOUCH_MSEC
		elif id in _session.players:
			if _session.role == Session.Role.HOST:
				_accept_strike(_session.get_my_id(), id, hits[id])
			else:
				_push_strike.rpc_id(Session.HOST_ID, id, hits[id])
	_report_catches()
	if has_seeker():
		_check_death(runtime)
	if _arrival == Arrival.DONE:
		_check_score(runtime)


func _arrive(runtime: SM64Runtime) -> void:
	match _arrival:
		Arrival.TRAVEL:
			if runtime.has_mario() and runtime.get_level_info().level_num == get_level() \
					and runtime.get_mario().action & GROUP_MASK != GROUP_CUTSCENE and runtime.get_ui_state().dialog_id < 0:
				# Todos nascem no mesmo ponto: cada cor da um passo para um lado
				runtime.step_aside(int(_session.get_me().color) * 2)
				_arrival = Arrival.SETTLE
				_settling = 20
		Arrival.SETTLE:
			_settling -= 1
			if _settling <= 0:
				_arrival = Arrival.DONE
				_generation = runtime.get_level_info().generation
				var location := runtime.get_location()
				_entry = Vector2i(location.entry_area, location.entry_node)
				if _session.role == Session.Role.HOST:
					_accept_ready(_session.get_my_id())
				else:
					_push_ready.rpc_id(Session.HOST_ID)


@rpc("any_peer", "reliable")
func _push_ready() -> void:
	_accept_ready(_get_sender())


func _accept_ready(id: int) -> void:
	if _session.role != Session.Role.HOST or phase != Phase.LOADING or id not in ids:
		return
	if id not in _ready_ids:
		_ready_ids.append(id)
	if ids.all(func(player: int) -> bool: return player in _ready_ids):
		_begin()


func _apply_rules(runtime: SM64Runtime) -> void:
	var flags := SM64Runtime.RULE_SAFE if is_locked() else 0
	var rules := {level_num = 0, act = 0, star = SM64Runtime.STAR_ANY}
	match mode:
		Mode.LEVEL_RACE:
			rules = {level_num = get_level(), act = mini(stage + 1, 6), star = mini(stage, STAGES - 1)}
		Mode.HIDE, Mode.PROP_HUNT:
			rules = {level_num = get_level(), act = HIDE_ACT, star = SM64Runtime.STAR_NONE}
			if is_caught():
				flags = SM64Runtime.RULE_SPECTATE if _fallen or _died_at == 0 else 0
			elif is_seeker() and phase == Phase.RUNNING:
				# No Prop Hunt encostar nao basta: ele precisa atacar, e errar o alvo custa energia
				flags |= SM64Runtime.RULE_HUNT if mode == Mode.PROP_HUNT else SM64Runtime.RULE_TOUCH
	if not has_seeker() and phase == Phase.RUNNING:
		flags |= SM64Runtime.RULE_FIGHT
	if is_hideout():
		flags |= SM64Runtime.RULE_CLOSED
	if mode == Mode.PROP_HUNT:
		# Com moedas, o cacador recuperava a energia que perde ao errar
		flags |= SM64Runtime.RULE_NO_COINS
	rules.flags = flags
	_set_rules(runtime, rules)


func _set_rules(runtime: SM64Runtime, rules: Dictionary) -> void:
	if rules != _rules:
		_rules = rules
		runtime.set_rules(rules)


## Os rivais ficam onde esta tela os mostra: acerta quem o jogador ve que acertou.
func _send_rivals(runtime: SM64Runtime, friends := false) -> void:
	var rivals := PackedInt32Array()
	var positions := PackedVector3Array()
	var here := runtime.get_level_info()
	if friends or (is_playing() and phase == Phase.RUNNING and not is_caught()):
		for id: int in _remotes.views:
			var view := _remotes.views[id]
			var state := view.get_shown_state()
			if (not friends and (id not in ids or id in caught)) or state.is_empty() or not state.valid \
					or state.level_num != here.level_num or state.area_index != here.area_index:
				continue
			if not friends and not has_seeker() and (state.invincibility_timer > 0 or state.action & FLAGS_PROTECTED):
				continue
			rivals.append(id)
			positions.append(view.position)
	if not rivals.is_empty() or _had_rivals:
		_had_rivals = not rivals.is_empty()
		runtime.set_rivals(rivals, positions)


## Quem mandou a mensagem que esta chegando, ou 0 se ela deve ser ignorada.
func _get_sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if _session.accept(id) else 0


## Se dois jogadores estao mesmo perto, pelo que cada um disse de si.
func _are_close(a: int, b: int, reach := MAX_REACH) -> bool:
	var first: Dictionary = _session.states.get(a, {})
	var second: Dictionary = _session.states.get(b, {})
	return not first.is_empty() and not second.is_empty() and first.valid and second.valid and first.level_num == second.level_num \
			and first.area_index == second.area_index and first.model_position.distance_to(second.model_position) <= reach


## Enquanto conta de olhos fechados, o cacador nem recebe onde os outros se escondem.
func _may_see(from: int, to: int) -> bool:
	return not has_seeker() or to != seeker or from == seeker or phase not in [Phase.LOADING, Phase.HIDING]


@rpc("any_peer", "reliable")
func _push_strike(target: int, damage: int) -> void:
	_accept_strike(_get_sender(), target, damage)


func _accept_strike(by: int, target: int, damage: int) -> void:
	if _session.role != Session.Role.HOST or phase != Phase.RUNNING or mode not in [Mode.RACE, Mode.LEVEL_RACE] \
			or by not in ids or target not in ids or by == target or not _are_close(by, target):
		return
	var now := Time.get_ticks_msec()
	if now - _last_strikes.get([by, target], -STRIKE_MSEC) < STRIKE_MSEC:
		return
	_last_strikes[[by, target]] = now
	var from: Vector3 = _session.states[by].model_position
	if target == _session.get_my_id():
		_strike(from, damage)
	else:
		_strike.rpc_id(target, from, damage)


@rpc("authority", "reliable")
func _strike(from: Vector3, damage: int) -> void:
	if is_playing() and phase == Phase.RUNNING and mode in [Mode.RACE, Mode.LEVEL_RACE] and from.is_finite() \
			and from.length() < PlayerState.MAX_COORDINATE * 2.0 and _strikes.size() < 4:
		_strikes.append([from, clampi(damage, 1, MAX_DAMAGE)])


@rpc("any_peer", "reliable")
func _push_cap(target: int) -> void:
	_accept_cap(_get_sender(), target)


func _accept_cap(by: int, target: int) -> void:
	if _session.role != Session.Role.HOST or mode != Mode.COOP or by == target or not _is_in_game(by) or not _is_in_game(target) \
			or not _are_close(by, target, MAX_CAP_REACH):
		return
	var now := Time.get_ticks_msec()
	if now - _last_strikes.get([by, target], -STRIKE_MSEC) < STRIKE_MSEC:
		return
	_last_strikes[[by, target]] = now
	if target == _session.get_my_id():
		_receive_cap()
	else:
		_receive_cap.rpc_id(target)


@rpc("authority", "reliable")
func _receive_cap() -> void:
	if mode == Mode.COOP:
		_caps = 1


func _is_in_game(id: int) -> bool:
	return _session.players.get(id, {}).get("playing", false)


# Placar das corridas

func _check_score(runtime: SM64Runtime) -> void:
	if phase != Phase.RUNNING and phase != Phase.COUNTDOWN:
		return
	var score := 0
	var finished := false
	if mode == Mode.RACE:
		score = runtime.get_ui_state().stars
		finished = runtime.has_mario() and runtime.get_mario().action == ACT_GRAND_STAR
	elif mode == Mode.LEVEL_RACE:
		var stars := runtime.get_course_progress(course).x
		while stage < STAGES and stars & (1 << stage):
			stage += 1
			if course == COURSE_DOCKS and stage == 1:
				_unlock(runtime)
		score = stage
		finished = stage == STAGES
	else:
		return
	# O host soma uma estrela por vez; o que ele ainda nao confirmou e dito de novo
	var known: int = scores.get(_session.get_my_id(), -1)
	if known >= 0:
		finished = finished and score <= known + 1
		score = mini(score, known + 1)
	elif mode == Mode.LEVEL_RACE:
		finished = false
		score = 0
	var now := Time.get_ticks_msec()
	if (score == known and not finished) or (score == _reported and now < _next_report):
		return
	_reported = score
	_next_report = now + REPORT_MSEC
	if _session.role == Session.Role.HOST:
		_accept_score(_session.get_my_id(), score, finished)
	else:
		_push_score.rpc_id(Session.HOST_ID, score, finished)


@rpc("any_peer", "reliable")
func _push_score(score: int, finished: bool) -> void:
	_accept_score(_get_sender(), score, finished)


func _accept_score(id: int, score: int, finished: bool) -> void:
	if _session.role != Session.Role.HOST or id not in ids or mode not in [Mode.RACE, Mode.LEVEL_RACE]:
		return
	if not _is_plausible_score(id, score, finished):
		return
	if phase == Phase.RUNNING and finished:
		scores[id] = score
		_finish(id)
	elif phase < Phase.RESULTS and scores.get(id, -1) != score:
		scores[id] = score
		_broadcast()


## Uma estrela por vez, no ritmo de quem joga, e a vitoria so onde ela acontece.
func _is_plausible_score(id: int, score: int, finished: bool) -> bool:
	var before: int = scores.get(id, -1)
	if score < 0 or score > (MAX_STARS if mode == Mode.RACE else STAGES):
		return false
	# Quem chega ou volta comeca com o que ja tinha; na corrida pela fase, do zero
	var starting := before < 0 and (mode == Mode.RACE or score == 0)
	if not starting and score > before + 1:
		return false
	if finished and (score != STAGES if mode == Mode.LEVEL_RACE else _session.states.get(id, {}).get("level_num", 0) != LEVEL_FINAL_BOWSER):
		return false
	if score > maxi(before, 0) and not starting:
		var now := Time.get_ticks_msec()
		if now - _last_scores.get(id, -100000) < _session.star_seconds * 1000.0:
			return false
		_last_scores[id] = now
	return true


# Esconde-esconde

## O toque pode chegar ao host antes da posicao de quem tocou: insiste por um instante.
func _report_catches() -> void:
	var now := Time.get_ticks_msec()
	for id: int in _touched.keys():
		if id in caught or phase != Phase.RUNNING or now > _touched[id]:
			_touched.erase(id)
	if _touched.is_empty() or now < _next_catch:
		return
	_next_catch = now + 100
	for id: int in _touched:
		if _session.role == Session.Role.HOST:
			_accept_catch(_session.get_my_id(), id)
		else:
			_push_catch.rpc_id(Session.HOST_ID, id)


@rpc("any_peer", "reliable")
func _push_catch(id: int) -> void:
	_accept_catch(_get_sender(), id)


## Quem morre so perde com isso, entao o host acredita: se era o cacador, os escondidos
## vencem; se era um deles, conta como pego.
func _accept_death(id: int) -> void:
	if _session.role != Session.Role.HOST or not has_seeker() or phase not in [Phase.HIDING, Phase.RUNNING] \
			or id not in ids or id in caught or id in dead:
		return
	dead.append(id)
	if id == seeker:
		_finish(0)
	else:
		_add_caught(id)


func _accept_catch(by: int, id: int) -> void:
	if by == id:
		_accept_death(id)
		return
	if _session.role != Session.Role.HOST or not has_seeker() or phase != Phase.RUNNING or by != seeker \
			or id not in ids or id in caught or not _are_close(by, id):
		return
	_add_caught(id)


func _add_caught(id: int) -> void:
	caught.append(id)
	if caught.size() >= ids.size() - 1:
		_finish(seeker)
	else:
		_broadcast()


## De tempos em tempos cada escondido assobia, para o cacador ter por onde procurar. O
## host decide quando, e cada jogo toca o som de onde ve o jogador.
func _update_whistles() -> void:
	if phase != Phase.RUNNING or not has_seeker() or _session.role != Session.Role.HOST:
		_next_whistles.clear()
		return
	var now := Time.get_ticks_msec()
	for id: int in ids:
		if id == seeker or id in caught or id in dead:
			continue
		var is_first := id not in _next_whistles
		if not is_first and now < _next_whistles[id]:
			continue
		var wait := FIRST_WHISTLE if is_first else WHISTLE_SECONDS
		_next_whistles[id] = now + int(randf_range(wait.x, wait.y) * whistle_scale * 1000.0)
		if is_first:
			continue
		for player: int in ids:
			if player != Session.HOST_ID and player in _session.players:
				_whistle.rpc_id(player, id)
		_whistle(id)


@rpc("authority", "reliable")
func _whistle(id: int) -> void:
	if is_playing() and has_seeker() and phase == Phase.RUNNING and id in ids and id != seeker and id not in caught:
		whistled.emit(id)


## Sem energia, ou de volta a chegada: caiu no vazio ou saiu da fase. Nenhuma passagem
## de dentro leva a esse ponto, entao so se volta a ele assim.
func _check_death(runtime: SM64Runtime) -> void:
	if _arrival != Arrival.DONE or phase not in [Phase.HIDING, Phase.RUNNING] or is_caught() or has_died():
		return
	var now := Time.get_ticks_msec()
	if _died_at == 0 and runtime.has_mario():
		var here := runtime.get_level_info()
		if here.generation != _generation:
			_generation = here.generation
			var location := runtime.get_location()
			if Vector2i(location.entry_area, location.entry_node) == _entry:
				_died_at = now - DEATH_MSEC
		elif runtime.get_ui_state().health < MIN_HEALTH:
			_died_at = now
	if _died_at == 0 or now < _next_report:
		return
	# Insiste ate o host confirmar
	_next_report = now + REPORT_MSEC
	if _session.role == Session.Role.HOST:
		_accept_catch(_session.get_my_id(), _session.get_my_id())
	else:
		_push_catch.rpc_id(Session.HOST_ID, _session.get_my_id())


## O golpe do cacador, que sempre mata; depois o core tira o Mario de cena.
func _fall(runtime: SM64Runtime) -> void:
	var view: RemotePlayer = _remotes.views.get(seeker)
	if runtime.has_mario():
		runtime.receive_hit(view.position if view != null else runtime.get_mario().position, SM64Runtime.FATAL_DAMAGE)
	_fallen = true
	watched = seeker


## Quem pode ser assistido: o cacador e quem ainda nao foi pego.
func _get_watchable() -> Array[int]:
	var list: Array[int] = []
	for id: int in ids:
		if id not in caught and id in _remotes.views:
			list.append(id)
	return list


func _watch_next() -> void:
	var list := _get_watchable()
	if not list.is_empty():
		watched = list[(list.find(watched) + 1) % list.size()]


func get_watched_view() -> RemotePlayer:
	return _remotes.views.get(watched) if is_spectating() else null


## O Mario que saiu de cena acompanha quem e assistido, para a fase se manter viva ali.
func _follow_watched(runtime: SM64Runtime) -> void:
	if watched not in _get_watchable():
		_watch_next()
	var view := get_watched_view()
	if view == null or not runtime.has_mario() or runtime.get_mario().action != ACT_DISAPPEARED:
		return
	var state := view.get_shown_state()
	if state.is_empty() or not state.valid:
		return
	var here := runtime.get_level_info()
	if state.level_num == here.level_num and state.area_index == here.area_index:
		runtime.place_mario(view.position)
	elif Time.get_ticks_msec() > _next_request:
		_next_request = Time.get_ticks_msec() + 4000
		var spot: Dictionary = _session.spots.get(watched, {})
		var location := Places.get_location(spot.level_num, spot.area_index, spot.act) if spot else {}
		if location:
			runtime.join(location, spot.position)
