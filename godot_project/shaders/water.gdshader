shader_type spatial;
render_mode cull_disabled, depth_draw_never;

uniform vec3 color : source_color = vec3(0.05, 0.32, 0.55);
uniform float opacity = 0.72;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 wave_slope(vec2 position, vec2 direction, float frequency, float speed) {
	return direction * cos(dot(position, direction) * frequency + TIME * speed);
}

void fragment() {
	vec2 slope = wave_slope(world_position.xz, vec2(0.8, 0.6), 1.7, 1.1)
			+ wave_slope(world_position.xz, vec2(-0.5, 0.87), 2.9, 1.6)
			+ wave_slope(world_position.xz, vec2(0.26, -0.97), 5.3, 2.3) * 0.6;
	// As ondas somem ao longe, onde so gerariam cintilacao
	float fade = 1.0 / (1.0 + length(world_position - CAMERA_POSITION_WORLD) * 0.05);
	vec3 normal = normalize(vec3(-slope.x * 0.05 * fade, 1.0, -slope.y * 0.05 * fade));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz) * (FRONT_FACING ? 1.0 : -1.0);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = color;
	ROUGHNESS = 0.08;
	SPECULAR = 0.5;
	ALPHA = mix(opacity, 0.95, fresnel);
}
