class_name ShaderWarmUp
extends Node3D
## Desenha uma vez, atras da tela preta, tudo o que o jogo vai precisar. A placa de video so
## monta um shader quando ele aparece pela primeira vez, e isso leva ate um segundo: sem
## isto, o primeiro ground pound ou a primeira explosao travavam o jogo. O resultado fica no
## cache do Godot, entao so a primeira execucao demora.

signal progressed(done: int, total: int)

const SHADERS: Array[String] = [
	"res://shaders/water.gdshader", "res://shaders/mist.gdshader", "res://shaders/lava.gdshader",
	"res://shaders/spinning.gdshader", "res://shaders/blob_shadow.gdshader",
	"res://shaders/costume_recolor.gdshader",
]
## Longe de qualquer fase
const PLACE := Vector3(0, -4000, 0)
## Quanto tempo montar shaders antes de deixar a tela se atualizar
const SLICE_MSEC := 60


func run() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	global_position = PLACE
	camera.position.z = 6.0
	camera.make_current()
	var variants := MaterialFactory.get_known_variants()
	var total := variants.size() + SHADERS.size()
	var quad := _make_quad()
	var started := Time.get_ticks_msec()
	for i in total:
		var material := ShaderMaterial.new()
		material.shader = MaterialFactory.get_variant(variants[i]) if i < variants.size() else load(SHADERS[i - variants.size()])
		_show(quad, material, Vector3(i % 10 - 4.5, i / 10 - 2.5, 0) * 0.5)
		if Time.get_ticks_msec() - started > SLICE_MSEC or i == total - 1:
			progressed.emit(i + 1, total)
			await RenderingServer.frame_post_draw
			started = Time.get_ticks_msec()
	# As versoes finais sao montadas em outras threads nos quadros seguintes
	for i in 3:
		await RenderingServer.frame_post_draw
	queue_free()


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
