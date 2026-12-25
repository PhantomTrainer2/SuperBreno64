shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;
// Superficie da agua: refrata e tinge o fundo conforme a profundidade, reflete o
// ceu nos angulos rasos e faz espuma onde encosta nas paredes.
//
// Cor, rugosidade e ondas sao as do material Water00 do Lake Kingdom: a 3 m de
// profundidade passam 14-20% do vermelho, 86-100% do verde e todo o azul.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D wave_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 deep_color : source_color = vec3(0.0, 0.27, 0.35);
// Quanto cada cor se perde por metro de agua
uniform vec3 absorption = vec3(0.6, 0.09, 0.06);
uniform float wave_height = 0.12;
uniform float foam_amount = 1.0;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 view_from_depth(vec2 uv, mat4 inverse_projection) {
	vec4 view = inverse_projection * vec4(uv * 2.0 - 1.0, texture(depth_texture, uv).r, 1.0);
	return view.xyz / view.w;
}

void fragment() {
	vec2 p = world_position.xz;
	vec2 a = texture(wave_normal, p * 0.11 + vec2(0.021, 0.013) * TIME).xy;
	vec2 b = texture(wave_normal, p.yx * 0.27 + vec2(-0.034, 0.027) * TIME).xy;
	vec2 c = texture(wave_normal, p * 0.023 + vec2(-0.004, 0.006) * TIME).xy;
	vec2 slope = (a + b * 0.7 + c * 1.3) * 2.0 - 3.0;
	float distance_to_eye = -VERTEX.z;
	// De longe as ondas so gerariam cintilacao
	slope *= wave_height / (1.0 + distance_to_eye * 0.03);
	vec3 up = mat3(VIEW_MATRIX) * normalize(vec3(slope.x, 1.0, slope.y));

	vec2 bent_uv = SCREEN_UV + slope * 0.035 / (1.0 + distance_to_eye * 0.06);
	if (FRONT_FACING) {
		NORMAL = up;
		vec3 behind = view_from_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
		float shore = distance(behind, VERTEX);
		vec3 bent = view_from_depth(bent_uv, INV_PROJECTION_MATRIX);
		// O que esta na frente da agua nao pode ser refratado
		if (bent.z > VERTEX.z) {
			bent_uv = SCREEN_UV;
			bent = behind;
		}
		float thickness = distance(bent, VERTEX);
		vec3 transmitted = exp(-absorption * thickness);
		float fresnel = 0.02 + 0.98 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
		fresnel *= 0.75 * smoothstep(0.0, 0.6, shore);

		float crest = smoothstep(0.42, 0.62, a.x * 0.5 + b.y * 0.5);
		float foam = foam_amount * smoothstep(0.55, 0.0, shore + crest * 0.35) * (0.45 + 0.55 * crest);

		ALBEDO = mix(deep_color * (1.0 - transmitted) * (1.0 - fresnel), vec3(0.9), foam);
		EMISSION = textureLod(screen_texture, bent_uv, 0.0).rgb * transmitted * (1.0 - fresnel) * (1.0 - foam);
		ROUGHNESS = mix(0.05, 0.8, foam);
		SPECULAR = 0.5 * smoothstep(0.0, 0.6, shore);
	} else {
		// Vista de baixo: um teto claro que ondula
		NORMAL = -up;
		float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		vec3 above = textureLod(screen_texture, bent_uv, 0.0).rgb;
		float sparkle = smoothstep(0.5, 0.75, a.x * 0.5 + b.y * 0.5);
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = mix(deep_color * 1.6, above * vec3(0.75, 0.95, 1.0), smoothstep(0.1, 0.6, facing)) + sparkle * 0.12;
	}
	ALPHA = 1.0;
}
