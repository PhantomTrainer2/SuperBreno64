shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;

uniform float opacity = 0.85;

// Nas sombras dos objetos: r = quadrada, a = opacidade. No Mario, a malha e branca.
varying vec4 instance_color;

void vertex() {
	instance_color = COLOR;
	// Aproxima da camera para nao disputar a profundidade com o chao
	vec3 camera = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	VERTEX += normalize(camera - VERTEX) * 0.05 / max(length(MODEL_MATRIX[0].xyz), 0.01);
}

void fragment() {
	vec2 position = abs(UV - 0.5) * 2.0;
	float shape = 1.0 - smoothstep(0.55, 1.0, length(position));
	if (instance_color.r > 0.5 && instance_color.g < 0.5) {
		shape = 1.0 - smoothstep(0.85, 1.0, max(position.x, position.y));
	}
	ALBEDO = vec3(0.01, 0.01, 0.025);
	ALPHA = opacity * instance_color.a * shape;
}
