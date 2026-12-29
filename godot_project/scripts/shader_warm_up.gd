class_name ShaderWarmUp
extends Node3D
## Desenha uma vez, atras da tela preta, tudo o que o jogo vai precisar. A placa de video so
## monta um shader quando ele aparece pela primeira vez, e isso leva ate um segundo: sem
## isto, o primeiro ground pound ou a primeira explosao travavam o jogo. O resultado fica no
## cache do Godot, entao so a primeira execucao demora.
## Os personagens e os itens tambem passam por aqui, mas so uma vez por versao do jogo e por
## placa de video: carregar todos leva alguns segundos.

signal progressed(done: int, total: int)

const SHADERS: Array[String] = [
	"res://shaders/water.gdshader", "res://shaders/mist.gdshader", "res://shaders/lava.gdshader",
	"res://shaders/spinning.gdshader", "res://shaders/blob_shadow.gdshader",
	"res://shaders/costume_recolor.gdshader",
]
## Longe de qualquer fase
const PLACE := Vector3(0, -4000, 0)
## Com que versao e placa os modelos ja foram montados
const MARK := "user://graphics.txt"
## Quanto tempo montar shaders antes de deixar a tela se atualizar
const SLICE_MSEC := 60
## Na primeira vez cada shader leva um segundo ou mais: poucos por quadro, para a janela responder
const FIRST_SLICE := 2


## samples: funcoes que devolvem um Node3D cada, para mostrar por um quadro
func run(samples: Array[Callable]) -> void:
	var camera := Camera3D.new()
	add_child(camera)
	global_position = PLACE
	camera.position.z = 6.0
	camera.make_current()
	var variants := MaterialFactory.get_known_variants()
	var shaders := variants.size() + SHADERS.size()
	var mark := "%s|%s|%s" % [ProjectSettings.get_setting("application/config/version"), RenderingServer.get_video_adapter_name(),
			RenderingServer.get_video_adapter_api_version()]
	var needs_models := FileAccess.get_file_as_string(MARK) != mark if FileAccess.file_exists(MARK) else true
	var total := shaders + (samples.size() + 1 + Heroes.COUNT * (PlayerColors.COUNT + 1) if needs_models else 0)
	var quad := _make_quad()
	if needs_models:
		progressed.emit(0, total)
		await RenderingServer.frame_post_draw
	var started := Time.get_ticks_msec()
	for i in shaders:
		var material := ShaderMaterial.new()
		material.shader = MaterialFactory.get_variant(variants[i]) if i < variants.size() else load(SHADERS[i - variants.size()])
		_show(quad, material, Vector3(i % 10 - 4.5, i / 10 - 2.5, 0) * 0.5)
		if Time.get_ticks_msec() - started > SLICE_MSEC or i == shaders - 1 or (needs_models and i % FIRST_SLICE == 0):
			progressed.emit(i + 1, total)
			await RenderingServer.frame_post_draw
			started = Time.get_ticks_msec()
	if needs_models:
		await _show_models(samples, shaders, total)
		var file := FileAccess.open(MARK, FileAccess.WRITE)
		if file != null:
			file.store_string(mark)
	# As versoes finais sao montadas em outras threads nos quadros seguintes
	for i in 3:
		await RenderingServer.frame_post_draw
	queue_free()


func _show_models(samples: Array[Callable], done: int, total: int) -> void:
	if ResourceLoader.exists(GameFiles.model(CastleWindows.MODEL)):
		samples.append(func() -> Node3D: return ObjectView.make_lot(CastleWindows.get_mesh()))
	for sample in samples:
		var node: Node3D = sample.call()
		add_child(node)
		node.position.z = -6.0
		await RenderingServer.frame_post_draw
		node.queue_free()
		done += 1
		progressed.emit(done, total)
	for hero in Heroes.COUNT:
		if not Heroes.exists(hero):
			continue
		# Com o apelido em cima, como os amigos
		var player := RemotePlayer.new()
		player.setup("A", PlayerColors.RED, hero)
		add_child(player)
		player.position.z = -2.0
		player.show()
		for look in PlayerColors.COUNT + 1:
			if look < PlayerColors.COUNT:
				player.mario.costume = look
			else:
				player.mario.retro = true
			player.mario.show_everything()
			await RenderingServer.frame_post_draw
			done += 1
			progressed.emit(done, total)
		# O contador de vidas e os menus desenham em outro formato de imagem
		await HeadIcon.draw(player.mario, self)
		player.queue_free()


## Sozinha e repetida: as fases usam malhas comuns, e os objetos, MultiMesh.
func _show(quad: ArrayMesh, material: ShaderMaterial, place: Vector3) -> void:
	var single := MeshInstance3D.new()
	single.mesh = quad
	single.material_override = material
	single.position = place
	add_child(single)
	var several := MultiMeshInstance3D.new()
	several.multimesh = MultiMesh.new()
	several.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	several.multimesh.use_colors = true
	several.multimesh.mesh = quad
	several.multimesh.instance_count = 1
	several.multimesh.set_instance_transform(0, Transform3D.IDENTITY)
	several.multimesh.set_instance_color(0, Color.WHITE)
	several.material_override = material
	several.position = place + Vector3(0, 0, 0.2)
	add_child(several)
	# As aguas e as sombras sao planos do Godot, com outros dados por vertice
	if material.shader.resource_path != "":
		var plane := MeshInstance3D.new()
		plane.mesh = PlaneMesh.new()
		(plane.mesh as PlaneMesh).size = Vector2.ONE * 0.4
		plane.material_override = material
		plane.position = place
		plane.rotation.x = PI / 2.0
		add_child(plane)
		var planes := several.duplicate() as MultiMeshInstance3D
		planes.multimesh = several.multimesh.duplicate()
		planes.multimesh.mesh = plane.mesh
		planes.rotation.x = PI / 2.0
		add_child(planes)


## Com os mesmos dados de vertice das malhas de SM64Runtime.
static func _make_quad() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0.4, 0), Vector3(0.4, 0, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.DOWN, Vector2.RIGHT])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
