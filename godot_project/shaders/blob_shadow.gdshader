shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;

uniform float opacity = 0.85;

void vertex() {
	// Aproxima da camera para nao disputar a profundidade com o chao
	vec3 camera = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	VERTEX += normalize(camera - VERTEX) * 0.05;
}

void fragment() {
	float radius = length(UV - 0.5) * 2.0;
	ALBEDO = vec3(0.01, 0.01, 0.025);
	ALPHA = opacity * (1.0 - smoothstep(0.55, 1.0, radius));
}
