class_name Crosshair
extends Control
## Mira do canhao: quatro setas em volta do centro, como no jogo original.

const DISTANCE := 34.0
const LENGTH := 46.0
const HALF_WIDTH := 20.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var center := size / 2.0
	for i in 4:
		var out := Vector2.RIGHT.rotated(i * PI / 2.0)
		var side := out.orthogonal() * HALF_WIDTH
		var tip := center + out * DISTANCE
		var base := tip + out * LENGTH
		var arrow := PackedVector2Array([tip, base + side, base - side])
		draw_colored_polygon(arrow, Color(1, 1, 1, 0.85))
		draw_polyline(arrow + PackedVector2Array([tip]), Color(0.05, 0.05, 0.08, 0.9), 5.0, true)
	draw_circle(center, 5.0, Color(0.9, 0.12, 0.12))


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
