shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
// A lava plana das caixas de agua: o interior do vulcao de Lethal Lava Land.

#include "res://shaders/lava.gdshaderinc"

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 crust;
	vec3 light;
	float hot;
	vec2 slope;
	lava(world_position.xz, 0.0, TIME, crust, light, hot, slope);
	ALBEDO = crust;
	EMISSION = light;
	ROUGHNESS = mix(0.8, 0.35, hot);
	SPECULAR = 0.3;
	NORMAL = normalize(mat3(VIEW_MATRIX) * vec3(slope.x, 1.0, slope.y));
}
