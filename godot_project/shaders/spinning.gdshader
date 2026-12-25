shader_type spatial;
// Moedas: giram aqui porque no SM64 o giro e so um desenho animado.

uniform vec3 color : source_color = vec3(1.0, 0.78, 0.2);
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;

void vertex() {
	// Defasadas pela posicao, para uma fila de moedas ondular
	float angle = TIME * 4.0 + MODEL_MATRIX[3].x * 0.35 + MODEL_MATRIX[3].z * 0.35;
	mat2 spin = mat2(vec2(cos(angle), -sin(angle)), vec2(sin(angle), cos(angle)));
	VERTEX.xz = spin * VERTEX.xz;
	NORMAL.xz = spin * NORMAL.xz;
	TANGENT.xz = spin * TANGENT.xz;
	BINORMAL.xz = spin * BINORMAL.xz;
}

void fragment() {
	ALBEDO = color;
	NORMAL_MAP = texture(normal_texture, UV).xyz;
	METALLIC = 0.75;
	ROUGHNESS = 0.24;
	EMISSION = color * 0.22;
}
