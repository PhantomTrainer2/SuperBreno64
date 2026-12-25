shader_type canvas_item;
// Fundo da selecao de estrela: raios girando devagar e brilhos que sobem.

uniform vec3 color : source_color = vec3(0.2, 0.5, 0.3);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 p = (UV - vec2(0.5, 0.48)) * aspect;
	float distance_to_center = length(p);
	float ray = smoothstep(-0.25, 0.25, sin(atan(p.y, p.x) * 16.0 + TIME * 0.25));
	vec3 result = mix(color * 1.25, color * 0.22, smoothstep(0.0, 1.05, distance_to_center));
	result += color * ray * 0.16 * smoothstep(0.05, 0.6, distance_to_center);

	vec2 grid = UV * aspect * 9.0 + vec2(0.0, TIME * 0.35);
	vec2 cell = floor(grid);
	vec2 offset = vec2(hash(cell), hash(cell + 17.0)) * 0.7 + 0.15;
	float twinkle = 0.5 + 0.5 * sin(TIME * 2.0 + hash(cell + 5.0) * 6.28);
	float glow = smoothstep(0.09 * hash(cell + 31.0), 0.0, length(fract(grid) - offset));
	result += glow * twinkle * 0.45;
	// Contra faixas nos degrades escuros
	result += (hash(FRAGCOORD.xy) - 0.5) / 255.0;
	COLOR = vec4(result, 1.0);
}
