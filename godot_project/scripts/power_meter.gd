class_name PowerMeter
extends Control
## Energia do Mario: um anel de 8 fatias em volta de um coracao. Como no SM64,
## some quando a energia esta cheia.

const SEGMENTS := 8
const RADIUS := 62.0
const THICKNESS := 17.0
const GAP := 0.09
const FULL_SECONDS := 1.5

var _health := SEGMENTS
var _shown := float(SEGMENTS)
var _full_time := FULL_SECONDS
var _forced := false
var _pulse := 0.0
var _number := UiStyle.label("8", 40)


func _init() -> void:
	custom_minimum_size = Vector2.ONE * (RADIUS + THICKNESS) * 2.0


func _ready() -> void:
	pivot_offset = size / 2.0
	modulate.a = 0.0
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiStyle.fill(_number)
	_number.offset_top = -6
	_number.offset_bottom = -6
	add_child(_number)


## forced mantem o anel visivel, como o jogo faz debaixo d'agua.
func set_health(health: int, forced: bool) -> void:
	_forced = forced
	if health == _health:
		return
	if health < _health:
		_pulse = 1.0
	_health = health
	_full_time = 0.0
	_number.text = str(health)


func _process(delta: float) -> void:
	if _health == SEGMENTS:
		_full_time += delta
	var wanted := _forced or _health < SEGMENTS or _full_time < FULL_SECONDS
	modulate.a = move_toward(modulate.a, 1.0 if wanted else 0.0, delta * 5.0)
	visible = modulate.a > 0.0
	if not visible:
		return
	_shown = move_toward(_shown, _health, delta * 8.0)
	_pulse = move_toward(_pulse, 0.0, delta * 2.5)
	var beat := sin(Time.get_ticks_msec() * 0.012) * 0.05 if _health <= 2 else 0.0
	scale = Vector2.ONE * (1.0 + _pulse * 0.25 + beat)
	queue_redraw()


func _draw() -> void:
	var center := size / 2.0
	draw_circle(center, RADIUS + THICKNESS * 0.75, Color(0.03, 0.03, 0.05, 0.55), true, -1.0, true)
	var color := Color(0.35, 0.87, 0.42)
	if _shown <= 2.0:
		color = Color(0.96, 0.2, 0.16)
	elif _shown <= 4.0:
		color = Color(1.0, 0.76, 0.16)
	for i in SEGMENTS:
		var from := -PI / 2.0 + TAU * i / SEGMENTS + GAP / 2.0
		var to := from + TAU / SEGMENTS - GAP
		draw_arc(center, RADIUS, from, to, 14, Color(1, 1, 1, 0.16), THICKNESS, true)
		var part := clampf(_shown - i, 0.0, 1.0)
		if part > 0.0:
			draw_arc(center, RADIUS, from, lerpf(from, to, part), 14, color, THICKNESS, true)
	var heart := Vector2.ONE * RADIUS * 1.62
	draw_texture_rect(UiStyle.HEART, Rect2(center - heart / 2.0, heart), false)
