class_name LevelView
extends Node3D
## Geometria estatica da area atual e placeholders de agua. A malha so e
## reconstruida quando o core carrega outra area.

const WATER_SHADER := preload("res://shaders/water.gdshader")
const GAS_COLOR := Color(0.75, 0.7, 0.15)

var materials := MaterialFactory.new()

var _rooms: Dictionary[int, MeshInstance3D] = {}
var _visible_room := -1
var _water: Array[MeshInstance3D] = []


func rebuild(runtime: SM64Runtime) -> void:
	clear()
	var geometry := runtime.get_area_geometry()
	for room: Dictionary in geometry.rooms:
		materials.apply(room.mesh, room.materials, geometry.materials)
		var instance := MeshInstance3D.new()
		instance.name = "Room%d" % room.room
		instance.mesh = room.mesh
		add_child(instance)
		_rooms[room.room] = instance
	_build_water(runtime.get_water_boxes())


func clear() -> void:
	for child in get_children():
		child.queue_free()
	_rooms.clear()
	_water.clear()
	_visible_room = -1


func tick(runtime: SM64Runtime) -> void:
	var visible_room := runtime.get_visible_room()
	if visible_room != _visible_room:
		_visible_room = visible_room
		for room in _rooms:
			_rooms[room].visible = room == 0 or room == visible_room

	var boxes := runtime.get_water_boxes()
	if boxes.size() != _water.size():
		_build_water(boxes)
	for i in boxes.size():
		_water[i].position.y = boxes[i].height


func _build_water(boxes: Array) -> void:
	for instance in _water:
		instance.queue_free()
	_water.clear()
	for box: Dictionary in boxes:
		var rect: Rect2 = box.rect
		var plane := PlaneMesh.new()
		plane.size = rect.size
		var material := ShaderMaterial.new()
		material.shader = WATER_SHADER
		if box.is_gas:
			material.set_shader_parameter(&"color", GAS_COLOR)
			material.set_shader_parameter(&"opacity", 0.45)
		plane.material = material
		var instance := MeshInstance3D.new()
		instance.name = "Water%d" % _water.size()
		instance.mesh = plane
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.position = Vector3(rect.get_center().x, box.height, rect.get_center().y)
		add_child(instance)
		_water.append(instance)
