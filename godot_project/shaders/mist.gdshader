shader_type spatial;
render_mode cull_disabled, depth_draw_never, unshaded, shadows_disabled;
// Nevoa rasteira: um plano que se dissolve onde encosta nas coisas.

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 color : source_color = vec3(0.86, 0.9, 0.95);
uniform float opacity = 0.42;

varying vec3 world_position;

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

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_position.xz * 0.12;
	float cloud = noise(p + TIME * 0.05) * 0.55 + noise(p * 2.3 - TIME * 0.07) * 0.3 + noise(p * 4.9 + TIME * 0.04) * 0.15;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_texture, SCREEN_UV).r, 1.0);
	float thickness = distance(view.xyz / view.w, VERTEX);
	float near = smoothstep(0.5, 6.0, length(VERTEX));
	ALBEDO = color;
	ALPHA = opacity * smoothstep(0.25, 0.8, cloud) * smoothstep(0.0, 2.5, thickness) * near;
}
