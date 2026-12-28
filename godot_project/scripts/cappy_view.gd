class_name CappyView
extends Node3D
## O Cappy longe da cabeca do Mario: o proprio bone que ele esta usando, com os olhos que o
## Odyssey poe nele, ou a Tiara da Peach. O core decide onde ele esta; aqui ele so gira.

## Voltas por segundo voando, as da animacao do Odyssey (FlyingWait)
const TURNS := 5.45
## SM64_CAP_ON_ENEMY
const ON_ENEMY := 4

static var _scenes: Dictionary[String, PackedScene] = {}

var _pivot := Node3D.new()
var _cap := MeshInstance3D.new()
var _eyes: Node3D
var _scale := 1.0
var _spin := 0.0


func _ready() -> void:
	top_level = true
	hide()
	add_child(_pivot)
	_pivot.add_child(_cap)


## hero: indice em Heroes
func dress(hero: int, classic := false) -> void:
	if _eyes != null:
		_eyes.free()
		_eyes = null
	hide()
	var look := Heroes.get_cap(hero, classic)
	if look.is_empty():
		return
	_cap.position = -look.base
	_scale = Heroes.SCALES[hero] * look.size
	if not ResourceLoader.exists(GameFiles.model(look.eyes)):
		return
	if look.eyes not in _scenes:
		_scenes[look.eyes] = load(GameFiles.model(look.eyes))
	_eyes = _scenes[look.eyes].instantiate()
	_eyes.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(look.tilt)).scaled(Vector3.ONE * look.eyes_size), look.place)
	_cap.add_child(_eyes)
	for mesh: MeshInstance3D in _eyes.find_children("*", "MeshInstance3D"):
		CharacterMaterials.prepare(mesh)


## cap: como em SM64Runtime.get_thrown_cap(); {} se ele esta na cabeca.
## worn: o bone do traje de agora
func update(cap: Dictionary, worn: MeshInstance3D, delta: float) -> void:
	visible = not cap.is_empty()
	if not visible:
		return
	_cap.mesh = worn.mesh
	_cap.material_override = worn.material_override
	_spin = 0.0 if cap.state == ON_ENEMY else fposmod(_spin + delta * TURNS * TAU, TAU)
	global_transform = Transform3D(Basis(Vector3.UP, cap.yaw + _spin).scaled(Vector3.ONE * _scale), cap.position)
