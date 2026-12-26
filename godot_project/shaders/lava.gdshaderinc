// Lava das cavernas do Reino da Lua. lava_texture guarda as texturas LavaHot do Odyssey:
// R = calor, G = distorcao, BA = normal. Gerada por tools/smo/detail.py.

uniform sampler2D lava_texture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;

// flow: metros por segundo ao longo de uv.y, para as quedas
void lava(vec2 place, float flow, float time, out vec3 crust, out vec3 heat_light, out float hot, out vec2 slope) {
	vec2 uv = place * 0.075;
	uv.y += time * flow * 0.075;
	// As duas camadas deslizam devagar, puxadas pela mesma distorcao
	float pull = texture(lava_texture, uv * 0.43 + vec2(0.0031, -0.0043) * time).g - 0.34;
	vec2 drift = vec2(pull, -pull) * 0.55;
	vec4 near = texture(lava_texture, uv + drift + vec2(0.0065, 0.0047) * time);
	vec4 wide = texture(lava_texture, uv.yx * 0.37 - drift * 0.6 + vec2(-0.0037, 0.0052) * time);
	float swirl = texture(lava_texture, uv * 0.8 - drift + vec2(-0.008, 0.003) * time).g;
	hot = clamp(near.r * 1.15 + (wide.r - 0.23) * 0.9 + (swirl - 0.34) * 1.7 + 0.04, 0.0, 1.0);
	hot *= 0.94 + 0.06 * sin(time * 0.9 + place.x * 0.23 + place.y * 0.17);
	slope = (near.ba + wide.ba - 1.0) * 1.6 + vec2(dFdx(hot), dFdy(hot)) * 0.5;
	crust = mix(vec3(0.035, 0.012, 0.01), vec3(0.25, 0.03, 0.005), smoothstep(0.05, 0.35, hot));
	// Preto, vermelho, laranja e amarelo, conforme o calor
	heat_light = vec3(0.3, 0.012, 0.0) * smoothstep(0.03, 0.22, hot);
	heat_light += vec3(0.95, 0.16, 0.005) * smoothstep(0.16, 0.5, hot);
	heat_light += vec3(0.8, 0.42, 0.04) * smoothstep(0.5, 0.95, hot);
}
