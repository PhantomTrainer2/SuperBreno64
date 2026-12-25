shader_type spatial;
// Moedas: no jogo a animacao e do modelo, que aqui e um placeholder.

void vertex() {
	float angle = TIME * 4.0;
	mat2 spin = mat2(vec2(cos(angle), -sin(angle)), vec2(sin(angle), cos(angle)));
	VERTEX.xz = spin * VERTEX.xz;
	NORMAL.xz = spin * NORMAL.xz;
}

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	METALLIC = 0.6;
	ROUGHNESS = 0.3;
	EMISSION = ALBEDO * 0.25;
}
