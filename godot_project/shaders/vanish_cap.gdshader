shader_type spatial;
render_mode depth_draw_always, shadows_disabled;
// Mario invisivel: deixa ver a cena atraves dele, um pouco torta, com um brilho no
// contorno para o jogador nao se perder. Escreve a profundidade, entao os dentes e os
// olhos nao aparecem por dentro da cabeca. Nos teleportes, solid vai de 1 a 0 e volta.

uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;

instance uniform float solid : hint_range(0.0, 1.0) = 0.3;

void fragment() {
	vec3 normal = normalize(NORMAL);
	float edge = pow(1.0 - clamp(dot(normal, VIEW), 0.0, 1.0), 2.5);
	vec3 behind = textureLod(screen, SCREEN_UV - normal.xy * vec2(1.0, -1.0) * 0.012 * min((1.0 - solid) / 0.7, 1.0) * min(solid / 0.3, 1.0), 0.0).rgb;
	ALBEDO = texture(albedo_map, UV).rgb * tint * solid;
	ROUGHNESS = 0.5;
	SPECULAR = 0.3;
	EMISSION = behind * (1.0 - solid) + vec3(0.45, 0.7, 1.0) * edge * 0.55 * min(solid / 0.3, 1.0) * (1.0 - solid) / 0.7;
}
