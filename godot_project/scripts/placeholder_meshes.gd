class_name PlaceholderMeshes
extends RefCounted
## Malhas provisorias dos objetos, em metros e com a frente em +Z, como no SM64.
## Cada uma e uma unica surface com cor por vertice: um draw call por tipo.

const RED := Color(0.85, 0.1, 0.1)
const YELLOW := Color(1.0, 0.8, 0.1)
const BLUE := Color(0.15, 0.35, 0.95)
const GREEN := Color(0.2, 0.6, 0.15)
const WHITE := Color(0.95, 0.95, 0.95)
const BLACK := Color(0.08, 0.08, 0.1)
const WOOD := Color(0.5, 0.3, 0.14)
const SKIN := Color(0.95, 0.75, 0.55)
const GRAY := Color(0.55, 0.55, 0.6)

static var _solid_material: StandardMaterial3D
static var _coin_material: ShaderMaterial

var _positions := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


static func create(kind: StringName) -> Mesh:
	var b := PlaceholderMeshes.new()
	match kind:
		&"yellow_coin": return b._coin(YELLOW)
		&"red_coin": return b._coin(RED)
		&"blue_coin": return b._coin(BLUE)
		&"star": b._star(YELLOW)
		&"tree":
			b._cylinder(0.25, 0.3, 2.2, Vector3(0, 1.1, 0), WOOD)
			b._sphere(1.5, Vector3(0, 3.2, 0), GREEN)
			b._sphere(1.1, Vector3(0, 4.5, 0), GREEN.lightened(0.12))
		&"pine", &"snow_pine":
			var leaf := GREEN.darkened(0.25) if kind == &"pine" else Color(0.85, 0.92, 1.0)
			b._cylinder(0.22, 0.28, 1.4, Vector3(0, 0.7, 0), WOOD)
			b._cylinder(0.5, 1.6, 1.8, Vector3(0, 2.1, 0), leaf)
			b._cylinder(0.0, 1.2, 2.2, Vector3(0, 3.9, 0), leaf.lightened(0.08))
		&"palm":
			b._cylinder(0.18, 0.28, 4.2, Vector3(0, 2.1, 0), WOOD.lightened(0.2))
			for i in 6:
				var turn := Basis(Vector3.UP, TAU * i / 6.0) * Basis(Vector3.RIGHT, 0.35)
				b._box(Vector3(0.45, 0.08, 1.9), Transform3D(turn, Vector3(0, 4.3, 0) + turn.z * 0.9), GREEN)
		&"door", &"star_door", &"metal_door":
			var panel := WOOD if kind == &"door" else GRAY if kind == &"metal_door" else Color(0.75, 0.6, 0.3)
			b._box(Vector3(1.5, 2.5, 0.2), _at(0, 1.25, 0), panel)
			for side: float in [-1.0, 1.0]:
				b._box(Vector3(1.1, 0.9, 0.06), _at(0, 1.85, 0.1 * side), panel.lightened(0.15))
				b._box(Vector3(1.1, 0.9, 0.06), _at(0, 0.65, 0.1 * side), panel.lightened(0.15))
				b._sphere(0.08, Vector3(0.6, 1.2, 0.15 * side), YELLOW)
		&"goomba":
			b._sphere(0.42, Vector3(0, 0.55, 0), WOOD, Vector3(1.0, 0.8, 0.95))
			b._cylinder(0.2, 0.24, 0.3, Vector3(0, 0.22, 0), SKIN)
			b._eyes(0.15, 0.6, 0.36, 0.09)
			b._feet(0.16, 0.13, BLACK)
		&"bobomb", &"bobomb_buddy":
			var body := BLACK if kind == &"bobomb" else Color(0.8, 0.2, 0.4)
			b._sphere(0.45, Vector3(0, 0.6, 0), body)
			b._cylinder(0.08, 0.12, 0.2, Vector3(0, 1.1, 0), YELLOW)
			b._eyes(0.14, 0.66, 0.4, 0.09)
			b._feet(0.18, 0.13, YELLOW)
		&"koopa":
			b._sphere(0.4, Vector3(0, 0.65, -0.05), GREEN, Vector3(1, 1, 0.8))
			b._sphere(0.35, Vector3(0, 0.62, 0.1), Color(1, 0.95, 0.7), Vector3(0.9, 1, 0.8))
			b._sphere(0.25, Vector3(0, 1.2, 0.15), YELLOW)
			b._eyes(0.09, 1.25, 0.36, 0.06)
			b._feet(0.17, 0.13, YELLOW)
		&"shell": b._sphere(0.5, Vector3(0, 0.25, 0), GREEN, Vector3(1, 0.55, 1.1))
		&"chain_chomp":
			b._sphere(1.0, Vector3(0, 1.0, 0), BLACK)
			b._eyes(0.35, 1.35, 0.8, 0.22)
			b._box(Vector3(1.2, 0.2, 0.3), _at(0, 0.75, 0.85), WHITE)
		&"boo":
			b._sphere(0.6, Vector3(0, 0.6, 0), WHITE)
			b._sphere(0.09, Vector3(0.18, 0.75, 0.53), BLACK)
			b._sphere(0.09, Vector3(-0.18, 0.75, 0.53), BLACK)
		&"piranha_plant":
			b._cylinder(0.12, 0.12, 1.0, Vector3(0, 0.5, 0), GREEN)
			b._sphere(0.5, Vector3(0, 1.3, 0.1), RED)
			b._box(Vector3(0.7, 0.08, 0.5), _at(0, 1.3, 0.38), WHITE)
		&"whomp":
			b._box(Vector3(2.2, 3.0, 0.7), _at(0, 1.7, 0), GRAY)
			b._eyes(0.45, 2.3, 0.32, 0.2)
		&"thwomp":
			b._box(Vector3(2.4, 2.9, 1.6), _at(0, 1.45, 0), Color(0.35, 0.45, 0.65))
			b._eyes(0.5, 1.9, 0.75, 0.22)
		&"toad":
			b._cylinder(0.2, 0.3, 0.6, Vector3(0, 0.4, 0), BLUE)
			b._sphere(0.26, Vector3(0, 0.85, 0), SKIN)
			b._sphere(0.45, Vector3(0, 1.15, 0), WHITE, Vector3(1, 0.75, 1))
			b._sphere(0.18, Vector3(0, 1.2, 0.33), RED)
			b._feet(0.13, 0.1, WOOD)
		&"penguin":
			b._sphere(0.45, Vector3(0, 0.6, 0), Color(0.15, 0.25, 0.6), Vector3(1, 1.3, 0.9))
			b._sphere(0.38, Vector3(0, 0.55, 0.12), WHITE, Vector3(0.9, 1.2, 0.8))
			b._box(Vector3(0.2, 0.08, 0.25), _at(0, 0.9, 0.48), YELLOW)
			b._eyes(0.13, 1.02, 0.34, 0.07)
		&"bowser":
			b._sphere(1.3, Vector3(0, 1.8, -0.2), GREEN.darkened(0.3))
			b._sphere(1.1, Vector3(0, 1.7, 0.2), YELLOW.darkened(0.1))
			b._sphere(0.7, Vector3(0, 3.1, 0.7), YELLOW)
			b._cylinder(0.0, 0.15, 0.6, Vector3(0.4, 3.8, 0.6), WHITE)
			b._cylinder(0.0, 0.15, 0.6, Vector3(-0.4, 3.8, 0.6), WHITE)
			b._eyes(0.25, 3.35, 1.25, 0.14)
			b._feet(0.7, 0.45, YELLOW)
		&"enemy":
			b._sphere(0.5, Vector3(0, 0.55, 0), Color(0.55, 0.25, 0.7))
			b._eyes(0.17, 0.7, 0.42, 0.11)
			b._feet(0.2, 0.14, BLACK)
		&"fish":
			b._sphere(0.3, Vector3.ZERO, Color(0.2, 0.7, 0.9), Vector3(0.4, 0.7, 1.3))
			b._box(Vector3(0.05, 0.35, 0.2), _at(0, 0, -0.45), Color(0.15, 0.5, 0.8))
		&"butterfly":
			b._box(Vector3(0.35, 0.02, 0.22), Transform3D(Basis(Vector3.BACK, 0.5), Vector3(0.16, 0.1, 0)), YELLOW)
			b._box(Vector3(0.35, 0.02, 0.22), Transform3D(Basis(Vector3.BACK, -0.5), Vector3(-0.16, 0.1, 0)), YELLOW)
		&"bird":
			b._sphere(0.2, Vector3.ZERO, WHITE, Vector3(0.6, 0.6, 1.3))
			b._box(Vector3(1.0, 0.04, 0.25), _at(0, 0.05, 0), WHITE.darkened(0.2))
		&"sign":
			b._box(Vector3(0.14, 0.8, 0.1), _at(0, 0.4, -0.05), WOOD)
			b._box(Vector3(1.0, 0.65, 0.1), _at(0, 0.85, 0.05), WOOD.lightened(0.25))
			for line in 3:
				b._box(Vector3(0.7, 0.05, 0.02), _at(0, 1.02 - line * 0.16, 0.11), WOOD.darkened(0.4))
		&"exclamation_box", &"exclamation_outline":
			b._box(Vector3(1.04, 1.04, 1.04), _at(0, 0.52, 0), YELLOW if kind == &"exclamation_box" else GRAY)
			for i in 4:
				var turn := Basis(Vector3.UP, TAU * i / 4.0)
				b._box(Vector3(0.16, 0.42, 0.04), Transform3D(turn, Vector3(0, 0.62, 0) + turn.z * 0.53), WHITE)
				b._box(Vector3(0.16, 0.14, 0.04), Transform3D(turn, Vector3(0, 0.24, 0) + turn.z * 0.53), WHITE)
		&"heart": b._sphere(0.4, Vector3(0, 0.4, 0), Color(1.0, 0.25, 0.45))
		&"one_up":
			b._cylinder(0.2, 0.24, 0.35, Vector3(0, 0.18, 0), SKIN)
			b._sphere(0.4, Vector3(0, 0.5, 0), Color(0.1, 0.75, 0.2), Vector3(1, 0.75, 1))
			b._sphere(0.14, Vector3(0, 0.6, 0.3), WHITE)
		&"cap":
			b._sphere(0.35, Vector3(0, 0.2, 0), RED, Vector3(1, 0.6, 1))
			b._box(Vector3(0.45, 0.05, 0.3), _at(0, 0.1, 0.35), RED.darkened(0.15))
		&"key":
			b._cylinder(0.3, 0.3, 0.12, Vector3(0, 0.9, 0), YELLOW)
			b._box(Vector3(0.12, 0.8, 0.1), _at(0, 0.4, 0), YELLOW)
			b._box(Vector3(0.3, 0.12, 0.1), _at(0.15, 0.1, 0), YELLOW)
		&"amp":
			b._sphere(0.45, Vector3.ZERO, BLACK)
			b._eyes(0.16, 0.08, 0.4, 0.09)
			b._box(Vector3(1.3, 0.05, 0.05), Transform3D(), YELLOW)
			b._box(Vector3(0.05, 1.3, 0.05), Transform3D(), YELLOW)
		&"flame", &"blue_flame":
			var fire := Color(1.0, 0.45, 0.05) if kind == &"flame" else BLUE.lightened(0.2)
			b._cylinder(0.0, 0.3, 0.7, Vector3(0, 0.5, 0), fire)
			b._sphere(0.3, Vector3(0, 0.25, 0), fire.lightened(0.3))
		&"particle": return _create_puff()
		_: b._box(Vector3(0.6, 0.6, 0.6), _at(0, 0.3, 0), Color(1, 0, 1))
	return b._commit(_get_solid_material())


## Fumaca, brilhos e respingos: uma mancha macia sempre virada para a camera.
static func _create_puff() -> Mesh:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.55))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.4)
	quad.material = material
	return quad


static func _get_solid_material() -> StandardMaterial3D:
	if _solid_material == null:
		_solid_material = StandardMaterial3D.new()
		_solid_material.vertex_color_use_as_albedo = true
		_solid_material.vertex_color_is_srgb = true
		_solid_material.roughness = 0.65
	return _solid_material


static func _at(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


func _coin(color: Color) -> ArrayMesh:
	var facing := Basis(Vector3.RIGHT, PI / 2.0)
	_add(_cylinder_mesh(0.3, 0.3, 0.08), Transform3D(facing, Vector3(0, 0.32, 0)), color)
	_box(Vector3(0.08, 0.3, 0.1), _at(0, 0.32, 0), color.darkened(0.35))
	if _coin_material == null:
		_coin_material = ShaderMaterial.new()
		_coin_material.shader = preload("res://shaders/spinning.gdshader")
	return _commit(_coin_material)


func _star(color: Color) -> void:
	var outline := PackedVector3Array()
	for i in 10:
		var angle := PI / 2.0 + TAU * i / 10.0
		var radius := 0.8 if i % 2 == 0 else 0.4
		outline.append(Vector3(cos(angle), sin(angle), 0) * radius)
	for side: float in [1.0, -1.0]:
		var tip := Vector3(0, 0, 0.25 * side)
		for i in 10:
			var a := outline[i]
			var b := outline[(i + 1) % 10]
			if side > 0.0:
				_triangle(tip, b, a, color)
			else:
				_triangle(tip, a, b, color)
	_sphere(0.07, Vector3(0.15, 0.1, 0.22), BLACK, Vector3(0.8, 1.6, 0.8))
	_sphere(0.07, Vector3(-0.15, 0.1, 0.22), BLACK, Vector3(0.8, 1.6, 0.8))


func _eyes(x: float, y: float, z: float, radius: float) -> void:
	for side: float in [-1.0, 1.0]:
		_sphere(radius, Vector3(x * side, y, z), WHITE, Vector3(0.8, 1.2, 0.6))
		_sphere(radius * 0.5, Vector3(x * side, y, z + radius * 0.5), BLACK, Vector3(0.8, 1.2, 0.6))


func _feet(x: float, radius: float, color: Color) -> void:
	for side: float in [-1.0, 1.0]:
		_sphere(radius, Vector3(x * side, radius * 0.7, radius * 0.5), color, Vector3(0.9, 0.7, 1.4))


func _sphere(radius: float, center: Vector3, color: Color, stretch := Vector3.ONE) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	_add(mesh, Transform3D(Basis.from_scale(stretch), center), color)


func _box(size: Vector3, transform: Transform3D, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_add(mesh, transform, color)


func _cylinder(top: float, bottom: float, height: float, center: Vector3, color: Color) -> void:
	_add(_cylinder_mesh(top, bottom, height), Transform3D(Basis.IDENTITY, center), color)


func _cylinder_mesh(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 16
	mesh.rings = 1
	return mesh


func _triangle(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (c - a).cross(b - a).normalized()
	for corner: Vector3 in [a, b, c]:
		_indices.append(_positions.size())
		_positions.append(corner)
		_normals.append(normal)
		_colors.append(color)


func _add(mesh: PrimitiveMesh, transform: Transform3D, color: Color) -> void:
	var arrays := mesh.get_mesh_arrays()
	var first := _positions.size()
	var normal_basis := transform.basis.inverse().transposed()
	for position: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		_positions.append(transform * position)
		_colors.append(color)
	for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
		_normals.append((normal_basis * normal).normalized())
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		_indices.append(first + index)


func _commit(material: Material) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _positions
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh
