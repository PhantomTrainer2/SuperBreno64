// Material da geometria do SM64. material_factory.gd acrescenta antes deste
// arquivo o shader_type, o render_mode e os #define da variante:
//   ALPHA_TEST, TRANSPARENT, DECAL, TEXTURE_GEN

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform bool texture_alpha = false;
// Por eixo: bit 0 = espelha, bit 1 = prende na borda (mesmos valores do N64)
uniform ivec2 wrap_mode = ivec2(0);

vec3 srgb_to_linear(vec3 color) {
	return mix(pow((color + 0.055) / 1.055, vec3(2.4)), color / 12.92, lessThan(color, vec3(0.04045)));
}

float wrap_coordinate(float coordinate, int mode, float half_texel) {
	if ((mode & 2) != 0) {
		return clamp(coordinate, half_texel, 1.0 - half_texel);
	}
	if ((mode & 1) != 0) {
		return 1.0 - abs(mod(coordinate, 2.0) - 1.0);
	}
	return coordinate;
}

void vertex() {
#ifdef DECAL
	// O N64 desenha decalques sobre a mesma superficie: aproxima da camera para
	// nao disputar a profundidade com ela
	vec3 camera = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	VERTEX += (camera - VERTEX) * 0.0015;
#endif
}

void fragment() {
#ifdef TEXTURE_GEN
	vec2 source_uv = normalize(NORMAL).xy * vec2(0.5, -0.5) + 0.5;
#else
	vec2 source_uv = UV;
#endif
	vec2 half_texel = 0.5 / vec2(textureSize(albedo_texture, 0));
	vec2 wrapped_uv = vec2(
			wrap_coordinate(source_uv.x, wrap_mode.x, half_texel.x),
			wrap_coordinate(source_uv.y, wrap_mode.y, half_texel.y));
	// As derivadas vem do UV original, que nao tem saltos nas emendas
	vec4 texel = textureGrad(albedo_texture, wrapped_uv, dFdx(source_uv), dFdy(source_uv));

	ALBEDO = texel.rgb * srgb_to_linear(COLOR.rgb);
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;

	float alpha = texture_alpha ? texel.a : 1.0;
#ifdef TRANSPARENT
	ALPHA = alpha * COLOR.a;
#endif
#ifdef ALPHA_TEST
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
#endif
}
