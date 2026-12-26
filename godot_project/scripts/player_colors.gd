class_name PlayerColors
## As quatro cores da partida em grupo e o traje do Odyssey de cada uma.

const RED := 0
const GREEN := 1
const YELLOW := 2
const PURPLE := 3
const COUNT := 4
const NONE := -1

const NAMES: Array[String] = ["Vermelho", "Verde", "Amarelo", "Roxo"]
const COSTUMES: Array[String] = ["Mario", "Luigi", "Wario", "Waluigi"]
const COLORS: Array[Color] = [
	Color(0.92, 0.1, 0.13), Color(0.16, 0.72, 0.25), Color(1.0, 0.8, 0.1), Color(0.6, 0.28, 0.92),
]
## So as pecas que mudam; o vermelho e o proprio mario.glb.
const MODELS: Array[String] = [
	"", "res://assets/smo/mario_green.glb", "res://assets/smo/mario_yellow.glb", "res://assets/smo/mario_purple.glb",
]

## Trajes que valem para qualquer cor: o do easter egg e o do bone de metal.
const RETRO_MODEL := "res://assets/smo/mario_64.glb"
const METAL_MODEL := "res://assets/smo/mario_metal.glb"


static func is_valid(color: int) -> bool:
	return color >= 0 and color < COUNT


static func get_color(color: int) -> Color:
	return COLORS[color] if is_valid(color) else Color(0.6, 0.6, 0.65)
