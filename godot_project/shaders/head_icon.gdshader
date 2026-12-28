shader_type spatial;
render_mode unshaded, cull_back;
// Desenho chapado para os icones: a cor da textura em dois tons, sem as luzes da cena.

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_mask = false;
const vec3 SUN = vec3(-0.35, 0.62, 0.70);

void fragment() {
	vec4 color = texture(albedo_map, UV);
	float light = dot(normalize(NORMAL), SUN);
	ALBEDO = color.rgb * mix(vec3(0.60, 0.56, 0.68), vec3(1.06), smoothstep(0.12, 0.26, light));
	ALPHA = has_mask ? color.a : 1.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
