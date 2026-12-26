shader_type spatial;
render_mode cull_back;
// Troca o vermelho do traje do Mario por outra cor, para quem nao tem os trajes do
// Odyssey. So o matiz muda: a luz e a sombra do tecido sao as da textura.

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec3 color : source_color = vec3(0.1, 0.6, 0.2);
uniform float rim_strength = 0.45;
uniform float rim_color = 0.7;

void fragment() {
	vec3 base = texture(albedo_map, UV).rgb;
	float high = max(base.r, max(base.g, base.b));
	float other = max(base.g, base.b);
	float red = smoothstep(0.35, 0.7, (base.r - other) / max(high, 0.001));
	// O couro dos sapatos e os botoes puxam para o amarelo; o tecido nao
	float hue = (base.g - base.b) / max(high - min(base.g, base.b), 0.001);
	red *= 1.0 - smoothstep(0.05, 0.12, hue);
	// O vermelho do Mario vale cerca de 0.75 no canal R; a razao preserva o tecido
	vec3 dyed = color * (base.r / 0.75) + vec3(other * 0.5);
	vec3 orm = texture(orm_map, UV).rgb;
	ALBEDO = mix(base, dyed, red);
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	RIM = rim_strength;
	RIM_TINT = rim_color;
}
