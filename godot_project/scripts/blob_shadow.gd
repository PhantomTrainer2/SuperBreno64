class_name BlobShadow
extends MeshInstance3D
## Sombra redonda no piso logo abaixo do Mario, como no SM64: mostra onde ele vai
## cair, em qualquer direcao do sol. O piso vem do core.

const RADIUS := 0.62
const FULL_ALPHA := 0.85
## Altura em que a sombra chega ao menor tamanho e a menor opacidade.
const FADE_HEIGHT := 9.0

## Quanto do personagem se ve, nos teleportes
var solid := 1.0
var _material := ShaderMaterial.new()
var _has_floor := false
var _floor := Plane(Vector3.UP, 0.0)


func _ready() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * RADIUS * 2.0
	_material.shader = load("res://shaders/blob_shadow.gdshader")
	quad.material = _material
	mesh = quad
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func tick(mario: Dictionary) -> void:
	_has_floor = mario.has_floor
	if _has_floor:
		var center: Vector3 = mario.model_position
		_floor = Plane(mario.floor_normal, Vector3(center.x, mario.floor_height, center.z))


## position: a do modelo, ja interpolada.
func follow(position_on_screen: Vector3) -> void:
	visible = _has_floor
	if not _has_floor:
		return
	# Altura do plano do piso exatamente sob o modelo
	var normal := _floor.normal
	var ground := (_floor.d - normal.x * position_on_screen.x - normal.z * position_on_screen.z) / normal.y
	var height := maxf(position_on_screen.y - ground, 0.0)
	var fade := clampf(height / FADE_HEIGHT, 0.0, 1.0)
	global_transform = Transform3D(
			Basis(Quaternion(Vector3.UP, normal)).scaled(Vector3.ONE * lerpf(1.0, 0.55, fade)),
			Vector3(position_on_screen.x, ground, position_on_screen.z))
	_material.set_shader_parameter("opacity", lerpf(FULL_ALPHA, FULL_ALPHA * 0.75, fade) * solid)
