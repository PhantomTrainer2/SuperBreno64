shader_type sky;
// Ceus desenhados por formula, um por BACKGROUND_* do SM64 (lighting.gd).

uniform vec3 top_color : source_color;
uniform vec3 horizon_color : source_color;
uniform vec3 ground_color : source_color;
uniform vec3 cloud_color : source_color = vec3(1.0);
uniform float clouds = 0.5;
// Mar de nuvens abaixo do horizonte
uniform float cloud_sea = 0.0;
uniform float stars = 0.0;
// Montanhas ou dunas no horizonte: altura e o quanto sao pontudas
uniform float ridge_height = 0.0;
uniform float ridge_sharpness = 1.0;
uniform vec3 ridge_color : source_color = vec3(0.5);
uniform vec3 ridge_top_color : source_color = vec3(1.0);
// Clarao de baixo para cima (lava)
uniform vec3 glow_color : source_color = vec3(0.0);
// Raios de luz vindos da superficie
uniform float water_rays = 0.0;

float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
	return float((q.x ^ q.y) * 1597334673u) / 4294967295.0;
}

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
			mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float weight = 0.5;
	for (int i = 0; i < 5; i++) {
		value += noise(p) * weight;
		// Girar cada oitava esconde a grade do ruido
		p = mat2(vec2(1.62, 1.22), vec2(-1.22, 1.62)) * p + 17.0;
		weight *= 0.5;
	}
	return value;
}

float cloud_density(vec2 p) {
	return smoothstep(0.62 - clouds * 0.28, 0.86 - clouds * 0.2, fbm(p));
}

// O circulo no lugar do angulo evita a emenda em 180 graus
float ridge(vec2 direction, float scale, float seed) {
	float value = 0.0;
	float weight = 0.55;
	vec2 p = direction * scale + seed;
	for (int i = 0; i < 4; i++) {
		value += mix(noise(p), 1.0 - abs(noise(p) * 2.0 - 1.0), ridge_sharpness) * weight;
		p = p * 2.1 + 9.0;
		weight *= 0.45;
	}
	return value;
}

void sky() {
	float height = EYEDIR.y;
	vec3 color = mix(horizon_color, top_color, pow(clamp(height, 0.0, 1.0), 0.55));
	if (height < 0.0) {
		color = mix(horizon_color, ground_color, smoothstep(0.0, 0.35, -height));
	}
	if (stars > 0.0 && height > 0.0 && !AT_CUBEMAP_PASS) {
		vec2 p = EYEDIR.xz / (height + 0.4) * 60.0;
		vec2 cell = floor(p);
		float seed = hash(cell);
		float spot = length(fract(p) - vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.7 - 0.15);
		color += stars * step(0.9, seed) * smoothstep(0.09, 0.0, spot) * (seed - 0.88) * 12.0 * smoothstep(0.0, 0.3, height);
	}
	if (LIGHT0_ENABLED) {
		float facing = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		color += LIGHT0_COLOR * pow(facing, 24.0) * 0.18;
		// O disco fica fora do cubemap: o sol ja ilumina como luz direcional
		if (!AT_CUBEMAP_PASS) {
			color += LIGHT0_COLOR * smoothstep(0.9993, 0.9997, facing) * 8.0;
		}
	}
	if (height > 0.01 && clouds > 0.0) {
		vec2 p = EYEDIR.xz / (height + 0.18) * 1.6;
		float density = cloud_density(p);
		// Mais densa na direcao do sol = parte de baixo sombreada
		float shade = clamp((cloud_density(p + LIGHT0_DIRECTION.xz * 0.12) - density) * 0.5 + 0.25 * density, 0.0, 1.0);
		vec3 lit = mix(vec3(1.25), top_color * 0.35 + 0.62, shade) * cloud_color;
		color = mix(color, lit, density * smoothstep(0.02, 0.22, height) * 0.92);
	}
	if (ridge_height > 0.0 && height < ridge_height * 1.4) {
		vec2 direction = normalize(EYEDIR.xz);
		// Duas fileiras: a de tras some na neblina
		for (int i = 0; i < 2; i++) {
			float near = float(i);
			float crest = ridge(direction, 4.0 + near * 2.5, 3.0 + near * 21.0) * ridge_height * (1.2 - near * 0.5);
			float inside = smoothstep(crest, crest - 0.004, height);
			float lit = smoothstep(crest - ridge_height * 0.55, crest, height + (noise(direction * 90.0 + height * 60.0) - 0.5) * 0.05);
			vec3 rock = mix(ridge_color, ridge_top_color, lit);
			color = mix(color, mix(horizon_color, rock, 0.35 + near * 0.35), inside * smoothstep(-0.12, 0.02, height));
		}
	}
	if (cloud_sea > 0.0 && height < 0.02) {
		vec2 p = EYEDIR.xz / (0.12 - height) * 1.1;
		float puff = fbm(p);
		float bump = fbm(p + LIGHT0_DIRECTION.xz * 0.18) - puff;
		vec3 lit = mix(vec3(1.12), horizon_color * 0.55 + top_color * 0.25, clamp(0.42 + bump * 2.6, 0.0, 1.0)) * cloud_color;
		float cover = smoothstep(0.75 - cloud_sea * 0.6, 0.95 - cloud_sea * 0.5, puff);
		color = mix(color, lit, cover * smoothstep(0.02, -0.14, height));
	}
	if (glow_color != vec3(0.0)) {
		float smoke = fbm(EYEDIR.xz / (abs(height) + 0.25) * 2.2);
		color += glow_color * smoothstep(0.45, -0.1, height) * (0.35 + smoke * 1.1);
		color *= 0.55 + smoke * 0.8;
	}
	if (water_rays > 0.0 && height > 0.0) {
		vec2 direction = normalize(EYEDIR.xz);
		color += horizon_color * water_rays * smoothstep(0.45, 0.8, fbm(direction * 7.0)) * smoothstep(0.0, 0.5, height);
	}
	COLOR = color;
}
