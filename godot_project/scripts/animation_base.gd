class_name AnimationBase
## O Godot mistura rotacoes como desvios de uma pose de base. Sem a animacao RESET ele usa o
## repouso do esqueleto, que nos modelos do Odyssey fica a quase meia volta das poses do jogo:
## dois desvios assim se anulam no meio da transicao, e o personagem vira de cabeca para baixo.


## Usa o primeiro quadro de clip como base. A biblioteca e compartilhada: basta uma vez por modelo.
static func apply(player: AnimationPlayer, clip: StringName) -> void:
	if not player.has_animation(clip) or player.has_animation(&"RESET"):
		return
	var source := player.get_animation(clip)
	var base := Animation.new()
	base.length = 0.001
	for track in source.get_track_count():
		var type := source.track_get_type(track)
		if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
			continue
		var path := source.track_get_path(track)
		var added := base.add_track(type)
		base.track_set_path(added, path)
		match type:
			Animation.TYPE_POSITION_3D:
				base.position_track_insert_key(added, 0.0, source.position_track_interpolate(track, 0.0))
			Animation.TYPE_ROTATION_3D:
				base.rotation_track_insert_key(added, 0.0, source.rotation_track_interpolate(track, 0.0))
			Animation.TYPE_SCALE_3D:
				base.scale_track_insert_key(added, 0.0, source.scale_track_interpolate(track, 0.0))
	player.get_animation_library(&"").add_animation(&"RESET", base)


## Tira o comeco de uma animacao, em segundos. Tambem vale uma vez por modelo.
static func trim(player: AnimationPlayer, clip: StringName, start: float) -> void:
	if not player.has_animation(clip) or player.get_animation(clip).has_meta(&"trimmed"):
		return
	var animation := player.get_animation(clip)
	animation.set_meta(&"trimmed", true)
	for track in animation.get_track_count():
		var type := animation.track_get_type(track)
		var first: Variant
		match type:
			Animation.TYPE_POSITION_3D:
				first = animation.position_track_interpolate(track, start)
			Animation.TYPE_ROTATION_3D:
				first = animation.rotation_track_interpolate(track, start)
			Animation.TYPE_SCALE_3D:
				first = animation.scale_track_interpolate(track, start)
			_:
				continue
		var keys: Array = [[0.0, first]]
		for key in animation.track_get_key_count(track):
			var time := animation.track_get_key_time(track, key) - start
			if time > 0.001:
				keys.append([time, animation.track_get_key_value(track, key)])
		for key in range(animation.track_get_key_count(track) - 1, -1, -1):
			animation.track_remove_key(track, key)
		for key: Array in keys:
			animation.track_insert_key(track, key[0], key[1])
	animation.length -= start


## Cria outra animacao com o fim de uma, que vai e volta sem parar.
static func add_ending(player: AnimationPlayer, clip: StringName, ending: StringName, start: float) -> void:
	if not player.has_animation(clip) or player.has_animation(ending):
		return
	var animation: Animation = player.get_animation(clip).duplicate(true)
	animation.loop_mode = Animation.LOOP_PINGPONG
	player.get_animation_library(&"").add_animation(ending, animation)
	trim(player, ending, start)


## Cria outra animacao, que se repete, com um trecho de uma.
static func add_part(player: AnimationPlayer, clip: StringName, part: StringName, start: float, end: float) -> void:
	if not player.has_animation(clip) or player.has_animation(part):
		return
	var animation: Animation = player.get_animation(clip).duplicate(true)
	animation.length = end
	animation.loop_mode = Animation.LOOP_LINEAR
	player.get_animation_library(&"").add_animation(part, animation)
	if start > 0.0:
		trim(player, part, start)


## Cria outra animacao que so se afasta um pouco (keep, de 0 a 1) da pose do instante at, menos
## nos ossos cujo nome comeca com um de free, que se movem como antes.
static func add_calm(player: AnimationPlayer, clip: StringName, calm: StringName, at: float, keep: float, free: Array[String]) -> void:
	if not player.has_animation(clip) or player.has_animation(calm):
		return
	var animation: Animation = player.get_animation(clip).duplicate(true)
	for track in animation.get_track_count():
		var type := animation.track_get_type(track)
		var bone := String(animation.track_get_path(track).get_concatenated_subnames())
		if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D] \
				or free.any(func(prefix: String) -> bool: return bone.begins_with(prefix)):
			continue
		var pose: Variant = animation.rotation_track_interpolate(track, at) if type == Animation.TYPE_ROTATION_3D \
				else animation.position_track_interpolate(track, at)
		for key in animation.track_get_key_count(track):
			var value: Variant = animation.track_get_key_value(track, key)
			animation.track_set_key_value(track, key, pose.slerp(value, keep) if type == Animation.TYPE_ROTATION_3D else pose.lerp(value, keep))
	player.get_animation_library(&"").add_animation(calm, animation)


## Cria outra animacao com a pose inicial de uma e alguns ossos dobrados para cima ou para baixo.
## bends: {osso: graus}; times: [segundos, quanto da dobra, de 0 a 1]
static func add_bend(player: AnimationPlayer, clip: StringName, bent: StringName, bends: Dictionary, times: Array) -> void:
	if not player.has_animation(clip) or player.has_animation(bent):
		return
	var source := player.get_animation(clip)
	var animation := Animation.new()
	animation.length = times[-1][0]
	for track in source.get_track_count():
		var type := source.track_get_type(track)
		var path := source.track_get_path(track)
		var added := animation.add_track(type)
		animation.track_set_path(added, path)
		var angle: float = bends.get(String(path.get_concatenated_subnames()), 0.0)
		var first: Variant = source.track_get_key_value(track, 0)
		if type != Animation.TYPE_ROTATION_3D or angle == 0.0:
			animation.track_insert_key(added, 0.0, first)
			continue
		for i in times.size() - 1:
			for step in 8:
				var amount := smoothstep(0.0, 1.0, step / 8.0)
				var turn := deg_to_rad(angle * lerpf(times[i][1], times[i + 1][1], amount))
				animation.rotation_track_insert_key(added, lerpf(times[i][0], times[i + 1][0], step / 8.0),
						(first as Quaternion) * Quaternion(Vector3.BACK, turn))
		animation.rotation_track_insert_key(added, animation.length, first)
	player.get_animation_library(&"").add_animation(bent, animation)
