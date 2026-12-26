shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;
// Placa arredondada atras do apelido, sempre virada para a camera.

uniform vec3 color : source_color = vec3(1.0, 0.0, 0.0);
uniform vec2 size = vec2(1.0, 0.3);

const float BORDER = 0.022;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = abs((UV - 0.5) * size);
	float radius = size.y * 0.5;
	float edge = length(max(p - (size * 0.5 - radius), 0.0)) - radius;
	float soft = fwidth(edge);
	float border = smoothstep(-BORDER - soft, -BORDER, edge);
	ALBEDO = mix(vec3(0.012, 0.014, 0.02), color, border);
	ALPHA = (1.0 - smoothstep(-soft, 0.0, edge)) * mix(0.72, 1.0, border);
}
