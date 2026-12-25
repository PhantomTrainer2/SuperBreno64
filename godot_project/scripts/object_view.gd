class_name ObjectView
extends Node3D
## Desenha gObjectPool com um MultiMesh por tipo de objeto. O core preenche as
## instancias; aqui so se decide qual malha representa cada objeto.
##
## Os goombas usam o modelo animado do Odyssey (goomba_view.gd). Os outros
## personagens e itens usam placeholders. O restante (plataformas, pontes,
## partes do cenario) usa a geometria original do modelo.

const HIDDEN := -1

## Valores de include/model_ids.h que valem para todas as fases.
const KIND_BY_MODEL: Dictionary[int, StringName] = {
	0x17: &"tree", 0x18: &"pine", 0x19: &"snow_pine", 0x1A: &"pine", 0x1B: &"palm",
	0x1C: &"door", 0x1D: &"door", 0x1E: &"door", 0x1F: &"metal_door", 0x20: &"metal_door", 0x21: &"door",
	0x22: &"door", 0x23: &"door", 0x24: &"door", 0x25: &"door", 0x26: &"door", 0x27: &"door", 0x28: &"door",
	0x29: &"metal_door", 0x2A: &"door", 0x2B: &"door",
	0x74: &"yellow_coin", 0x75: &"yellow_coin", 0x76: &"blue_coin", 0x77: &"blue_coin",
	0xD7: &"red_coin", 0xD8: &"red_coin",
	0x78: &"heart", 0x79: &"star", 0x7A: &"star", 0x7C: &"sign",
	0x83: &"exclamation_outline", 0x85: &"cap", 0x86: &"cap", 0x87: &"cap", 0x88: &"cap", 0x89: &"exclamation_box",
	0x90: &"flame", 0x91: &"blue_flame", 0xB9: &"fish", 0xBB: &"butterfly",
	0xBC: &"bobomb", 0xBE: &"shell", 0xBF: &"koopa", 0xC0: &"goomba", 0xC2: &"amp", 0xC3: &"bobomb_buddy",
	0xC8: &"key", 0xCC: &"key", 0xD4: &"one_up", 0xDD: &"toad",
	0xD0: &"star_door", 0xD1: &"star_door", 0xD5: &"star_door", 0xD6: &"star_door",
}

## Trechos do nome do behavior, em ordem de prioridade. Os model_ids destes
## objetos mudam de significado de uma fase para outra.
const KIND_BY_BEHAVIOR: Array[Array] = [
	["ChainChomp", &"chain_chomp"], ["Goomba", &"goomba"], ["KingBobomb", &"bobomb"], ["Koopa", &"koopa"],
	["Boo", &"boo"], ["PiranhaPlant", &"piranha_plant"], ["Whomp", &"whomp"], ["Thwomp", &"thwomp"],
	["Grindel", &"thwomp"], ["Penguin", &"penguin"], ["TuxiesMother", &"penguin"], ["Bowser", &"bowser"],
	["Fish", &"fish"], ["Bub", &"fish"], ["Sushi", &"fish"], ["Bird", &"bird"], ["Klepto", &"bird"],
	["Hoot", &"bird"], ["Toad", &"toad"], ["Peach", &"toad"],
]

var _runtime: SM64Runtime
var _materials: MaterialFactory
var _batch_by_kind: Dictionary[StringName, int] = {}
var _batch_by_model: Dictionary[int, int] = {}
var goombas: GoombaView


func setup(runtime: SM64Runtime, materials: MaterialFactory) -> void:
	_runtime = runtime
	_materials = materials
	_runtime.set_object_classifier(_classify)
	if GoombaView.is_available():
		goombas = GoombaView.new()
		goombas.name = "Goombas"
		goombas.setup(runtime)
		add_child(goombas)


## Os model_ids mudam de significado a cada fase, entao os lotes recomecam.
func rebuild() -> void:
	for child in get_children():
		if child != goombas:
			child.queue_free()
	if goombas:
		goombas.batch = -1
	_batch_by_kind.clear()
	_batch_by_model.clear()
	_runtime.clear_object_batches()


func update(fraction: float, delta: float) -> void:
	_runtime.update_object_batches(fraction)
	if goombas:
		goombas.update(fraction, delta)


func _classify(behavior: StringName, model_id: int, animated: bool) -> int:
	if behavior == &"bhvMario":
		return HIDDEN

	var kind: StringName = KIND_BY_MODEL.get(model_id, &"")
	if kind == &"" and animated:
		kind = &"enemy"
		for entry in KIND_BY_BEHAVIOR:
			if behavior.contains(entry[0]):
				kind = entry[1]
				break
	if kind != &"":
		return _get_kind_batch(kind)
	return _get_model_batch(model_id)


func _get_kind_batch(kind: StringName) -> int:
	if not _batch_by_kind.has(kind) and kind == &"goomba" and goombas:
		goombas.batch = _runtime.add_object_batch(RID())
		_batch_by_kind[kind] = goombas.batch
	if not _batch_by_kind.has(kind):
		_batch_by_kind[kind] = _add_batch(PlaceholderMeshes.create(kind), String(kind))
	return _batch_by_kind[kind]


func _get_model_batch(model_id: int) -> int:
	if not _batch_by_model.has(model_id):
		var geometry := _runtime.get_model_geometry(model_id)
		if geometry.rooms.is_empty() or _is_sprite(geometry):
			# So billboards: fumaca, brilhos, respingos
			_batch_by_model[model_id] = _get_kind_batch(&"particle")
		else:
			var room: Dictionary = geometry.rooms[0]
			_materials.apply(room.mesh, room.materials, geometry.materials)
			_batch_by_model[model_id] = _add_batch(room.mesh, "Model%d" % model_id)
	return _batch_by_model[model_id]


## Um plano transparente de frente para Z: o jogo o vira para a camera pelo
## behavior, e nao pela malha.
func _is_sprite(geometry: Dictionary) -> bool:
	const LAYER_ALPHA := 4
	for room: Dictionary in geometry.rooms:
		if room.mesh.get_aabb().size.z > 0.001:
			return false
	return geometry.materials.all(func(material: Dictionary) -> bool: return material.layer >= LAYER_ALPHA)


func _add_batch(mesh: Mesh, batch_name: String) -> int:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	var instance := MultiMeshInstance3D.new()
	instance.name = batch_name.to_pascal_case()
	instance.multimesh = multimesh
	if mesh is QuadMesh:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return _runtime.add_object_batch(multimesh.get_rid())
