shader_type spatial;
render_mode specular_schlick_ggx;
// Mario metalico: como no SM64, reflete um ambiente pintado, que aparece em
// qualquer fase; o reflexo do ceu sumiria nas cavernas e nos interiores.

void fragment() {
	vec3 bounce = reflect(-VIEW, normalize(NORMAL));
	vec3 world = (INV_VIEW_MATRIX * vec4(bounce, 0.0)).xyz;
	float horizon = smoothstep(-0.12, 0.1, world.y);
	vec3 ground = mix(vec3(0.03, 0.03, 0.035), vec3(0.2, 0.19, 0.18), smoothstep(-1.0, 0.0, world.y));
	vec3 sky = mix(vec3(0.62, 0.66, 0.7), vec3(0.16, 0.2, 0.27), smoothstep(0.0, 0.9, world.y));
	vec3 studio = mix(ground, sky, horizon);
	// Uma faixa de luz por cima, que corre pelo corpo quando ele se mexe
	studio += vec3(0.75) * smoothstep(0.1, 0.0, abs(bounce.y - 0.62)) * smoothstep(0.9, 0.2, abs(bounce.x));
	ALBEDO = vec3(0.72, 0.74, 0.77);
	METALLIC = 0.8;
	ROUGHNESS = 0.22;
	EMISSION = studio * 0.55;
}
