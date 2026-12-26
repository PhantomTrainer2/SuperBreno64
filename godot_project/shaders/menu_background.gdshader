shader_type canvas_item;
// Fundo do menu inicial: vermelho do Odyssey com pontos de cartaz e uma faixa
// clara em diagonal, andando devagar.

uniform vec3 color : source_color = vec3(0.82, 0.06, 0.09);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 p = UV * aspect;
	vec3 result = mix(color * 0.9, color * 0.16, smoothstep(0.1, 1.7, length(p - vec2(1.35, 0.35))));

	// Pontos de meio-tom, maiores para o canto de baixo
	mat2 turn = mat2(vec2(0.866, 0.5), vec2(-0.5, 0.866));
	vec2 grid = turn * p * 26.0 + vec2(TIME * 0.12, 0.0);
	float radius = 0.46 * smoothstep(0.15, 1.5, p.y * 0.9 + p.x * 0.35);
	float dot_shape = length(fract(grid) - 0.5);
	float soft = fwidth(grid.x) * 1.2;
	result *= mix(0.72, 1.0, smoothstep(radius - soft, radius + soft, dot_shape));

	// Faixa diagonal atras do Mario
	float band = p.x * 0.93 + p.y * 0.36 - 1.42;
	float edge = fwidth(band);
	float stripe = smoothstep(-edge, edge, 0.3 - abs(band));
	result = mix(result, color * 1.25 + 0.03, stripe * 0.55);
	result += (1.0 - smoothstep(0.0, edge * 3.0, abs(abs(band) - 0.325))) * 0.25;

	result += (hash(FRAGCOORD.xy) - 0.5) / 255.0;
	COLOR = vec4(result, 1.0);
}
