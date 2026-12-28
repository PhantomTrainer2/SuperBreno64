class_name LevelView
extends Node3D
## Geometria estatica da area atual, quadros e agua. A malha so e
## reconstruida quando o core carrega outra area.

const WATER_SHADER := preload("res://shaders/water.gdshader")
const MIST_SHADER := preload("res://shaders/mist.gdshader")

const LAVA_SHADER := preload("res://shaders/lava.gdshader")

enum Water { NORMAL, GAS, MIST, LAVA }
const GAS_COLOR := Color(0.75, 0.7, 0.15)
const GAS_ABSORPTION := Vector3(0.1, 0.12, 0.5)

var materials := MaterialFactory.new()

var _rooms: Dictionary[int, MeshInstance3D] = {}
var _visible_room := -1
var _visible_parts := 0
var _water: Array[MeshInstance3D] = []
var _boxes: Array[Dictionary] = []


func rebuild(runtime: SM64Runtime) -> void:
	clear()
	materials.clear_paintings()
	var geometry := runtime.get_area_geometry()
	for room: Dictionary in geometry.rooms:
		materials.apply(room.mesh, room.materials, geometry.materials)
		var windows := CastleWindows.take(room.mesh, room.materials, geometry.materials)
		var instance := MeshInstance3D.new()
		instance.name = "Room%d" % room.room
		instance.mesh = room.mesh
		add_child(instance)
		if windows != null:
			instance.add_child(windows)
		_rooms[room.room] = instance
	materials.update_paintings(runtime.get_paintings())
	_build_water(runtime.get_water_boxes())


func clear() -> void:
	for child in get_children():
		child.queue_free()
	_rooms.clear()
	_water.clear()
	_boxes.clear()
	_visible_room = -1


func tick(runtime: SM64Runtime) -> void:
	var visible_room := runtime.get_visible_room()
	var visible_parts := runtime.get_visible_parts()
	if visible_room != _visible_room or visible_parts != _visible_parts:
		_visible_room = visible_room
		_visible_parts = visible_parts
		for room in _rooms:
			_rooms[room].visible = runtime.is_room_visible(room)

	materials.update_paintings(runtime.get_paintings())
	var boxes := runtime.get_water_boxes()
	_boxes.assign(boxes)
	if boxes.size() != _water.size():
		_build_water(boxes)
	for i in boxes.size():
		_water[i].position.y = boxes[i].height
		_water[i].visible = boxes[i].visible


## A caixa de agua que contem o ponto, ou vazio.
func find_water(point: Vector3) -> Dictionary:
	for box in _boxes:
		if box.kind < Water.MIST and point.y < box.height and (box.rect as Rect2).has_point(Vector2(point.x, point.z)):
			return box
	return {}


func _build_water(boxes: Array) -> void:
	for instance in _water:
		instance.queue_free()
	_water.clear()
	for box: Dictionary in boxes:
		var rect: Rect2 = box.rect
		var plane := PlaneMesh.new()
		plane.size = rect.size
		var material := ShaderMaterial.new()
		material.shader = MIST_SHADER if box.kind == Water.MIST else WATER_SHADER
		if box.kind == Water.LAVA:
			material.shader = LAVA_SHADER
			if ResourceLoader.exists(GameFiles.texture("lava")):
				material.set_shader_parameter(&"lava_texture", load(GameFiles.texture("lava")))
		if box.kind == Water.GAS:
			material.set_shader_parameter(&"deep_color", GAS_COLOR)
			material.set_shader_parameter(&"absorption", GAS_ABSORPTION)
			material.set_shader_parameter(&"foam_amount", 0.0)
		if box.kind != Water.LAVA and ResourceLoader.exists(GameFiles.texture("water_normal")):
			material.set_shader_parameter(&"wave_normal", load(GameFiles.texture("water_normal")))
		# Antes das outras transparencias, que podem estar na frente da agua
		if box.kind != Water.LAVA:
			material.render_priority = -1
		plane.material = material
		var instance := MeshInstance3D.new()
		instance.name = "Water%d" % _water.size()
		instance.mesh = plane
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.position = Vector3(rect.get_center().x, box.height, rect.get_center().y)
		add_child(instance)
		_water.append(instance)
