shader_type canvas_item;
render_mode unshaded;

uniform sampler2D card_art : source_color, filter_linear, repeat_disable;
uniform vec2 card_size = vec2(400.0, 503.5714);
uniform vec4 rim_color : source_color = vec4(0.3, 0.7, 1.0, 1.0);
uniform vec4 core_color : source_color = vec4(0.9, 0.97, 1.0, 1.0);
uniform float age = 0.0;
uniform int style = 0;
uniform int rank = 0;
uniform float padding = 0.22;

float silhouette(vec2 uv) {
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 0.0;
	return texture(card_art, uv).a;
}

void fragment() {
	vec2 uv = UV * (1.0 + padding * 2.0) - padding;
	float original = silhouette(uv);
	float narrow = 0.0;
	float wide = 0.0;
	float far_mask = 0.0;
	float angle = atan((uv.y - 0.5) * 1.26, uv.x - 0.5);
	float flicker = sin(uv.y * 43.0 - age * 5.5) * sin(uv.x * 31.0 + age * 3.0);
	float radius = 6.0 + float(rank) * 1.0;
	if (style == 0) radius += 3.5 + flicker * 2.5;
	for (int i = 0; i < 20; i++) {
		float a = float(i) * 6.2831853 / 20.0;
		vec2 direction = vec2(cos(a), sin(a)) / card_size;
		narrow = max(narrow, silhouette(uv + direction * radius));
		wide += silhouette(uv + direction * (radius + 10.0)) / 20.0;
		far_mask += silhouette(uv + direction * (radius + 23.0)) / 20.0;
	}
	float outside = 1.0 - smoothstep(0.05, 0.95, original);
	float pulse = 0.92 + 0.08 * sin(age * 3.2);
	float flow = pow(max(0.0, cos(angle * 2.0 - age * 2.8)), 8.0);
	float band = narrow * 0.84 + wide * 0.16;
	float halo = wide * 0.32 + far_mask * 0.16;
	if (style == 1) {
		band = narrow * (0.38 + 0.60 * flow);
		halo = wide * 0.18 + far_mask * 0.06;
	}
	if (style == 2) {
		band = narrow * 0.64;
		halo = wide * 0.16 + far_mask * 0.06;
	}
	float reveal = smoothstep(0.0, 0.16, age);
	float alpha = clamp((band + halo) * outside * pulse * reveal, 0.0, 0.98);
	vec3 color = mix(rim_color.rgb, core_color.rgb, narrow * (style == 1 ? flow : 0.34));
	COLOR = vec4(color, alpha);
}
