// Material PBR da geometria do SM64. material_factory.gd acrescenta antes deste
// arquivo o shader_type, o render_mode e os #define da variante:
//   ALPHA_TEST, TRANSPARENT, DECAL, TEXTURE_GEN   como o N64 desenha a surface
//   DETAIL      detalhe do Odyssey projetado nos tres eixos
//   SKIN        textura do Odyssey no lugar da original, com as UVs dela
//   RELIEF      relevo tirado da propria textura
//   WATER       agua corrente: ondas e riscos de espuma na direcao do fluxo
//   LAVA        crosta escura com veios incandescentes
//   UNLIT, BALL sprite sem luz; sprite iluminado como esfera
//   PAINTING    ondulacao dos quadros
//   BILLBOARD   sempre de frente para a camera

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D relief_texture : filter_linear_mipmap_anisotropic, repeat_enable, hint_normal;
uniform sampler2DArray detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray detail_normal : filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D wave_normal : filter_linear_mipmap_anisotropic, repeat_enable, hint_normal;

uniform sampler2DArray skin_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray skin_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float skin_layer = 0.0;
// xy = repeticoes por repeticao da original, zw = deslocamento
uniform vec4 skin_transform = vec4(1.0, 1.0, 0.0, 0.0);
// Quanto a cor media vai para a da textura original
uniform float skin_recolor = 0.0;
uniform float skin_bump = 1.0;
// Desenhos que respeitam o espelhamento e a borda da original
uniform bool skin_exact = false;
uniform bool skin_turn = false;

uniform bool texture_alpha = false;
// Por eixo: bit 0 = espelha, bit 1 = prende na borda (mesmos valores do N64)
uniform ivec2 wrap_mode = ivec2(0);
// Em repeticoes da textura por segundo
uniform vec2 scroll = vec2(0.0);
uniform float contrast = 1.0;

uniform vec3 mean_color : source_color = vec3(0.5);
uniform vec3 tint = vec3(1.0);
uniform float flatten_amount = 0.0;
uniform float saturation = 1.0;
uniform float base_roughness = 0.9;
uniform float base_metallic = 0.0;
uniform float base_specular = 0.25;
uniform float glow = 0.0;
uniform float leaf = 0.0;
uniform bool burning = false;
uniform float relief = 0.0;
uniform float detail_layer = 0.0;
uniform float detail_tiles = 0.3;
uniform float detail_color = 0.0;
uniform float detail_bump = 0.0;

// Sprites: centro e metade do tamanho da malha
uniform vec4 sprite_box = vec4(0.0, 0.0, 1.0, 1.0);

// Quadro: base no plano da tela e estado da onda, vindos do core
uniform mat4 painting_space = mat4(1.0);
uniform vec4 ripple = vec4(0.0); // amplitude, frequencia, tempo, alcance por tick
// Quanto o quadro andou desde que a malha foi montada: o de Dire, Dire Docks recua
uniform vec3 painting_shift = vec3(0.0);
uniform vec2 painting_size = vec2(1.0);
uniform vec2 ripple_origin = vec2(0.0);

#ifdef LAVA
#include "res://shaders/lava.gdshaderinc"
#endif

varying vec3 detail_position;
varying vec2 sprite_position;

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
#ifdef PAINTING
	VERTEX += painting_shift;
	// Os quadros sao uns 3 cm menores que o nicho, e o vazio aparecia em volta
	vec2 across = (painting_space * vec4(VERTEX, 1.0)).xy / painting_size - 0.5;
	VERTEX += transpose(mat3(painting_space)) * vec3(across * 0.1, 0.0);
#endif
	// Em metros, preso ao objeto: o detalhe nao desliza quando ele se move
	detail_position = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	sprite_position = (VERTEX.xy - sprite_box.xy) / sprite_box.zw;
#ifdef BILLBOARD
	mat4 facing = mat4(
			INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0].xyz),
			INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[1].xyz),
			INV_VIEW_MATRIX[2] * length(MODEL_MATRIX[2].xyz),
			MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * facing;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	if (IN_SHADOW_PASS) {
		// De frente para o sol, o plano cortaria o que aparece na tela: vai para tras
		VERTEX.z -= max(sprite_box.z, sprite_box.w);
	}
#endif
#ifdef DECAL
	// O N64 desenha decalques sobre a mesma superficie: aproxima da camera para
	// nao disputar a profundidade com ela
	vec3 camera = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	VERTEX += (camera - VERTEX) * 0.0015;
#endif
}

#ifdef DETAIL
void add_detail(vec2 uv, vec2 dx, vec2 dy, float weight, inout vec3 color, inout vec3 bump) {
	vec3 coordinate = vec3(uv, detail_layer);
	color += textureGrad(detail_albedo, coordinate, dx, dy).rgb * weight;
	bump += textureGrad(detail_normal, coordinate, dx, dy).rgb * weight;
}
#endif

void fragment() {
#if !defined(UNLIT) && !defined(BILLBOARD)
	// Algumas normais do SM64 nao combinam com a face; ai vale a da propria face
	vec3 face_normal = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	face_normal *= sign(dot(face_normal, VIEW));
	NORMAL = normalize(mix(face_normal, NORMAL, smoothstep(0.35, 0.75, dot(face_normal, NORMAL))));
#endif
#ifdef LIQUID
	{
		// As ondas nunca param, e e nelas que o reflexo aparece
		vec3 place = (painting_space * INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 one = texture(wave_normal, place.xy * 0.09 + vec2(0.017, 0.011) * TIME).xy;
		vec2 two = texture(wave_normal, place.yx * 0.21 + vec2(-0.023, 0.019) * TIME).xy;
		vec2 slope = (one + two * 0.6) * 2.0 - 1.6;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * (transpose(mat3(painting_space)) * vec3(slope * 0.55, 0.0)));
	}
#endif
#ifdef TEXTURE_GEN
	vec2 source_uv = normalize(NORMAL).xy * vec2(0.5, -0.5) + 0.5;
#else
	vec2 source_uv = UV;
#endif
#ifdef PAINTING
	vec2 canvas = (painting_space * INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xy;
	float reach = length(canvas - ripple_origin);
	float phase = ripple.z - reach / max(ripple.w, 0.001);
	float wave = 0.0;
	if (phase > 0.0 && ripple.x > 0.0) {
		wave = ripple.x * sin(ripple.y * TAU * phase);
	}
	// A moldura faz parte da textura, e fica parada
	vec2 inside = min(canvas, painting_size - canvas) / painting_size;
	wave *= smoothstep(0.06, 0.24, min(inside.x, inside.y));
	vec2 outward = (canvas - ripple_origin) / max(reach, 0.01) * wave;
	// O quadro sao duas texturas, uma sobre a outra, que nao se enxergam
	outward.y *= smoothstep(0.0, 0.12, abs(canvas.y / painting_size.y - 0.5));
	source_uv += outward * vec2(0.12, -0.12);
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * (transpose(mat3(painting_space)) * vec3(outward * 2.5, 0.0)));
#endif
	vec2 uv_dx = dFdx(source_uv);
	vec2 uv_dy = dFdy(source_uv);
	vec2 moved_uv = source_uv + scroll * TIME;
	vec2 half_texel = 0.5 / vec2(textureSize(albedo_texture, 0));
	vec2 wrapped_uv = vec2(
			wrap_coordinate(moved_uv.x, wrap_mode.x, half_texel.x),
			wrap_coordinate(moved_uv.y, wrap_mode.y, half_texel.y));
	// As derivadas vem do UV original, que nao tem saltos nas emendas
	vec4 texel = textureGrad(albedo_texture, wrapped_uv, uv_dx, uv_dy);

	vec3 shade = srgb_to_linear(COLOR.rgb);
	vec3 color = max(mean_color + (texel.rgb - mean_color) * (1.0 - flatten_amount) * contrast, vec3(0.0)) * tint;
	color = mix(vec3(dot(color, vec3(0.2126, 0.7152, 0.0722))), color, saturation);
	float roughness = base_roughness;
	float alpha = texture_alpha ? texel.a : 1.0;

#ifdef UNLIT
	ALBEDO = vec3(0.0);
	SPECULAR = 0.0;
	if (burning) {
		// A bola borrada do original vira labareda, na mesma cor
		vec2 flicker = texture(wave_normal, vec2(sprite_position.x * 0.12, sprite_position.y * 0.16 - TIME * 0.55)).xy - 0.5;
		float up = sprite_position.y * 0.5 + 0.5;
		float x = sprite_position.x + flicker.x * 2.4 * up;
		float width = mix(0.62, 0.02, pow(up, 1.4)) * smoothstep(0.0, 0.16, up) + 0.001;
		float inside = 1.0 - abs(x) / width;
		alpha = smoothstep(0.0, 0.35, inside + flicker.y * up);
		float core = smoothstep(0.25, 0.95, inside * (1.15 - up));
		shade = mix(shade * 1.3, shade + vec3(0.35, 0.4, 0.06), core);
	}
	// Cor forte nos vertices = fogo, que brilha; branco = fumaca
	float heat = max(shade.r, max(shade.g, shade.b)) - min(shade.r, min(shade.g, shade.b));
	EMISSION = color * shade * glow * (1.0 + heat * 1.5);
	ALPHA = alpha * COLOR.a;
#else

#ifdef SKIN
	vec3 skin_slope;
	{
		vec2 skin_uv = (skin_exact ? wrapped_uv : moved_uv) * skin_transform.xy + skin_transform.zw;
		vec2 skin_dx = uv_dx * skin_transform.xy;
		vec2 skin_dy = uv_dy * skin_transform.xy;
		if (skin_turn) {
			skin_uv = skin_uv.yx;
			skin_dx = skin_dx.yx;
			skin_dy = skin_dy.yx;
		}
		vec3 coordinate = vec3(skin_uv, skin_layer);
		vec4 skin = textureGrad(skin_albedo, coordinate, skin_dx, skin_dy);
		skin_slope = textureGrad(skin_normal, coordinate, skin_dx, skin_dy).xyz;
		if (skin_turn) {
			skin_slope.xy = 1.0 - skin_slope.yx;
		}
		// O menor mipmap e a cor media
		vec3 skin_mean = textureLod(skin_albedo, vec3(0.5, 0.5, skin_layer), 12.0).rgb;
		skin.rgb *= mix(vec3(1.0), mean_color / max(skin_mean, vec3(0.01)), skin_recolor);
		color = mix(color, skin.rgb * tint, skin.a);
		roughness += (skin_slope.b - 0.5) * 0.8;
	}
#endif

#if defined(RELIEF) || defined(SKIN)
	{
		// Base tangente pelas derivadas: a malha do SM64 nao tem tangentes
#ifdef SKIN
		vec3 slope = vec3(skin_slope.xy * 2.0 - 1.0, 0.0) * skin_bump;
		bool turns = skin_exact;
#else
		vec3 slope = (textureGrad(relief_texture, wrapped_uv, uv_dx, uv_dy).xyz * 2.0 - 1.0) * relief;
		bool turns = true;
#endif
		vec2 mirrored = vec2(
				(wrap_mode.x & 1) != 0 && mod(moved_uv.x, 2.0) > 1.0 ? -1.0 : 1.0,
				(wrap_mode.y & 1) != 0 && mod(moved_uv.y, 2.0) > 1.0 ? -1.0 : 1.0);
		slope.xy *= turns ? mirrored : vec2(1.0);
		vec3 px = cross(dFdy(VERTEX), NORMAL);
		vec3 py = cross(NORMAL, dFdx(VERTEX));
		vec3 tangent = px * uv_dx.x + py * uv_dy.x;
		vec3 bitangent = px * uv_dx.y + py * uv_dy.y;
		float size = max(dot(tangent, tangent), dot(bitangent, bitangent));
		if (size > 0.0) {
			NORMAL = normalize(NORMAL + (tangent * slope.x - bitangent * slope.y) * inversesqrt(size));
		}
	}
#endif

#ifdef DETAIL
	{
		vec3 position = detail_position * detail_tiles;
		vec3 dx = dFdx(position);
		vec3 dy = dFdy(position);
		vec3 facing = normalize(cross(dy, dx));
		vec3 weights = pow(abs(facing), vec3(6.0));
		weights /= weights.x + weights.y + weights.z;
		vec3 detail = vec3(0.0);
		vec3 bump_x = vec3(0.0);
		vec3 bump_y = vec3(0.0);
		vec3 bump_z = vec3(0.0);
		// Quase toda parede olha para um eixo so: os outros nao custam nada
		if (weights.x > 0.03) {
			add_detail(vec2(position.z, -position.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y), weights.x, detail, bump_x);
		}
		if (weights.y > 0.03) {
			add_detail(position.xz, dx.xz, dy.xz, weights.y, detail, bump_y);
		}
		if (weights.z > 0.03) {
			add_detail(vec2(position.x, -position.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y), weights.z, detail, bump_z);
		}
		// Uma segunda escala, maior, disfarca a repeticao ao longe
		vec2 wide_uv = weights.y > 0.5 ? position.xz : (weights.x > 0.5 ? position.zy : position.xy);
		vec3 wide = texture(detail_albedo, vec3(wide_uv * 0.137, detail_layer)).rgb;
		detail *= mix(vec3(1.0), wide * 4.0, 0.6);
		color *= mix(vec3(1.0), detail * 4.0, detail_color);

		vec3 offset = vec3(0.0);
		offset += vec3(0.0, bump_x.y * 2.0 - weights.x, bump_x.x * 2.0 - weights.x);
		offset += vec3(bump_y.x * 2.0 - weights.y, 0.0, weights.y - bump_y.y * 2.0);
		offset += vec3(bump_z.x * 2.0 - weights.z, bump_z.y * 2.0 - weights.z, 0.0);
		offset -= facing * dot(offset, facing);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * offset)
				/ length(MODEL_MATRIX[0].xyz) * detail_bump);
		roughness += (bump_x.b + bump_y.b + bump_z.b - 0.5) * 0.7;
	}
#endif

#ifdef WATER
	{
		// Mais rapido e esticado quanto mais em pe estiver a superficie
		vec3 facing = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
		float falling = 1.0 - smoothstep(0.3, 0.8, abs(facing.y));
		vec3 position = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 side = normalize(facing.xz + vec2(0.0001, 0.0));
		vec2 fall_uv = vec2(dot(position.xz, vec2(side.y, -side.x)) * 0.55, position.y * 0.07 + TIME * 0.38);
		vec2 pool_uv = position.xz * 0.16 + scroll * TIME * 0.6;
		vec2 one = mix(texture(wave_normal, pool_uv).xy, texture(wave_normal, fall_uv).xy, falling);
		vec2 two = mix(texture(wave_normal, pool_uv.yx * 2.3 - TIME * 0.05).xy,
				texture(wave_normal, fall_uv * vec2(2.7, 1.9) + 0.37).xy, falling);
		vec2 slope = one + two - 1.0;
		float streak = smoothstep(0.02, 0.3, slope.x + slope.y * 0.5) * falling;
		color = mix(mix(color, mean_color * tint, 0.7), vec3(0.93, 0.97, 1.0), streak * 0.75);
		roughness = mix(roughness, 0.5, streak);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, slope.y) * 0.45);
	}
#endif

#ifdef BALL
	{
		// O desenho da esfera ja vem com brilho pintado: fica so a cor
		float radius = dot(sprite_position, sprite_position);
		if (radius > 1.0) {
			discard;
		}
		color = mean_color;
		alpha = 1.0;
		NORMAL = normalize(vec3(sprite_position, sqrt(1.0 - radius)));
	}
#endif

	vec3 light = color * glow;
#ifdef LAVA
	{
		vec3 position = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 facing = abs(mat3(INV_VIEW_MATRIX) * NORMAL);
		// Nas quedas o fluxo desce; no chao, vagueia
		bool falls = facing.y < 0.6;
		vec2 place = falls ? vec2(position.x + position.z, position.y * 0.6) : position.xz;
		float hot;
		vec2 slope;
		lava(place, falls ? 2.2 : 0.0, TIME, color, light, hot, slope);
		shade = vec3(1.0);
		roughness = mix(0.8, 0.35, hot);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, slope.y));
	}
#endif

#ifdef LIQUID
	{
		// O desenho do original e o reflexo; aqui ele se soma ao do ambiente
		// O portal e azul; o outro e metal, que so tem claro e escuro
		float portal = smoothstep(0.05, 0.2, mean_color.b - mean_color.r);
		float gleam = dot(texel.rgb, vec3(0.2126, 0.7152, 0.0722));
		// As faixas claras e escuras de um cromado, que o ceu sozinho nao da
		vec3 bounce = reflect(-VIEW, NORMAL);
		float band = 0.5 + 0.5 * sin(bounce.x * 9.0 + bounce.y * 13.0);
		light = mix(vec3(0.9, 0.95, 1.0) * (gleam * 0.5 + pow(band, 3.0) * 0.55), texel.rgb * 0.75, portal);
		color = mix(vec3(0.62, 0.65, 0.7), mean_color * 1.2, portal);
		shade = vec3(1.0);
		roughness = mix(0.04, 0.2, portal);
	}
#endif

	ALBEDO = color * shade;
	ROUGHNESS = clamp(roughness, 0.04, 1.0);
	METALLIC = base_metallic;
	SPECULAR = base_specular;
	EMISSION = light;
	BACKLIGHT = color * leaf;
#ifdef TRANSPARENT
	ALPHA = alpha * COLOR.a;
#endif
#ifdef ALPHA_TEST
	ALPHA = alpha * COLOR.a;
	ALPHA_SCISSOR_THRESHOLD = 0.36;
#endif
#endif
}
