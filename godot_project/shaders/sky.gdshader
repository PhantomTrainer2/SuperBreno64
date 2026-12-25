shader_type sky;

uniform vec3 top_color : source_color;
uniform vec3 horizon_color : source_color;
uniform vec3 ground_color : source_color;
uniform float clouds = 0.5;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
			mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

float cloud_density(vec2 p) {
	float value = 0.0;
	float weight = 0.5;
	for (int i = 0; i < 5; i++) {
		value += noise(p) * weight;
		p = p * 2.03 + 17.0;
		weight *= 0.5;
	}
	return smoothstep(0.62 - clouds * 0.28, 0.86 - clouds * 0.2, value);
}

void sky() {
	float height = EYEDIR.y;
	vec3 color = mix(horizon_color, top_color, pow(clamp(height, 0.0, 1.0), 0.55));
	if (height < 0.0) {
		color = mix(horizon_color, ground_color, smoothstep(0.0, 0.25, -height));
	}
	if (height > 0.01 && clouds > 0.0) {
		vec2 p = EYEDIR.xz / (height + 0.18) * 1.6;
		float density = cloud_density(p);
		// Mais densa na direcao do sol = parte de baixo sombreada
		float shade = clamp((cloud_density(p + LIGHT0_DIRECTION.xz * 0.12) - density) * 0.5 + 0.25 * density, 0.0, 1.0);
		vec3 lit = mix(vec3(1.25), top_color * 0.35 + 0.62, shade);
		color = mix(color, lit, density * smoothstep(0.02, 0.22, height) * 0.92);
	}
	if (LIGHT0_ENABLED) {
		float facing = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		color += LIGHT0_COLOR * pow(facing, 24.0) * 0.18;
		// O disco fica fora do cubemap: o sol ja ilumina como luz direcional
		if (!AT_CUBEMAP_PASS) {
			color += LIGHT0_COLOR * smoothstep(0.9993, 0.9997, facing) * 8.0;
		}
	}
	COLOR = color;
}
