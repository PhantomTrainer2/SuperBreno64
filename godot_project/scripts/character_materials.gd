class_name CharacterMaterials
## Ajustes de material que o glTF nao carrega, comuns aos personagens do Odyssey.

## Contorno de luz: [intensidade, quanto usa da cor do material]
const RIM := Vector2(0.35, 0.4)
## Partes com pelo ou pano, em que o contorno do Odyssey e mais visivel.
const RIM_BY_MESH: Dictionary[StringName, Vector2] = {
	&"Cap": Vector2(0.5, 0.7), &"Hair": Vector2(0.5, 0.5), &"HairNoCap": Vector2(0.5, 0.5),
	&"Mustache": Vector2(0.4, 0.5), &"Body": Vector2(0.45, 0.7),
	# A pele fica laranja, como brasa, se o contorno for forte
	&"Face": Vector2(0.12, 0.2), &"Eyelid": Vector2(0.12, 0.2), &"EyelidClosed": Vector2(0.12, 0.2),
	&"Eyeball": Vector2.ZERO, &"Pupil": Vector2.ZERO,
}

static var _metal: StandardMaterial3D


static func prepare(mesh: MeshInstance3D) -> void:
	var rim: Vector2 = RIM_BY_MESH.get(mesh.name, RIM)
	for i in mesh.mesh.get_surface_count():
		var material := mesh.mesh.surface_get_material(i) as BaseMaterial3D
		material.rim_enabled = rim.x > 0.0
		material.rim = rim.x
		material.rim_tint = rim.y


static func get_metal() -> StandardMaterial3D:
	if _metal == null:
		_metal = StandardMaterial3D.new()
		_metal.albedo_color = Color(0.75, 0.78, 0.82)
		_metal.metallic = 1.0
		_metal.roughness = 0.18
	return _metal
