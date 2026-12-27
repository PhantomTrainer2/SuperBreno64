class_name CappyView
extends Node3D
## O Cappy longe da cabeca do Mario: o proprio bone que o Mario esta usando, com os olhos
## que o Odyssey poe nele. O core decide onde ele esta; aqui ele so gira.

const MODEL := "cappy_eyes"
## Meio da base do bone, e onde ficam os olhos, na malha do Mario em repouso
const BASE := Vector3(0, 1.13, -0.02)
const EYES := Vector3(0, 1.375, 0.235)
const EYES_TILT := -22.0
const EYES_SIZE := 1.15
## Voltas por segundo voando, as da animacao do Odyssey (FlyingWait)
const TURNS := 5.45
## SM64_CAP_ON_ENEMY
const ON_ENEMY := 4

static var _scene: PackedScene

var _pivot := Node3D.new()
var _cap := MeshInstance3D.new()
var _spin := 0.0


func _ready() -> void:
	top_level = true
	hide()
	add_child(_pivot)
	_cap.position = -BASE
	_pivot.add_child(_cap)
	if not ResourceLoader.exists(GameFiles.model(MODEL)):
		return
	if _scene == null:
		_scene = load(GameFiles.model(MODEL))
	var eyes := _scene.instantiate() as Node3D
	eyes.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(EYES_TILT)).scaled(Vector3.ONE * EYES_SIZE), EYES)
	_cap.add_child(eyes)
	for mesh: MeshInstance3D in eyes.find_children("*", "MeshInstance3D"):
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
	global_transform = Transform3D(Basis(Vector3.UP, cap.yaw + _spin).scaled(Vector3.ONE * MarioView.MODEL_SCALE), cap.position)
