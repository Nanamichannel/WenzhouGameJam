shader_type canvas_item;
render_mode unshaded, blend_add;

uniform float entrance : hint_range(0.0, 1.0) = 0.0;
uniform int light_kind = 1; // Scroll lantern / initial-pick red fill.

void fragment() {
	vec2 uv = UV;
	float front = mix(-0.35, 1.4, entrance);
	float reveal = 1.0 - smoothstep(front - 0.3, front, uv.y);
	float fade_in = smoothstep(0.0, 0.25, entrance);
	if (light_kind == 1) {
		float width = mix(0.19, 0.62, uv.y);
		float beam = exp(-pow((uv.x - 0.5) / width, 2.0));
		float light = beam * mix(0.18, 0.035, uv.y) * reveal * fade_in;
		COLOR = vec4(vec3(1.0, 0.43, 0.12) * light, 1.0);
	} else {
		vec2 from_source = vec2(uv.x + 0.08, (1.0 - uv.y) * 0.8);
		float beam = exp(-pow((uv.x - (1.0 - uv.y) * 0.48) / 0.44, 2.0));
		float red_reveal = 1.0 - smoothstep(front - 0.3, front, length(from_source));
		float light = beam * exp(-length(from_source) * 1.6) * 0.12 * red_reveal * fade_in;
		COLOR = vec4(vec3(1.0, 0.16, 0.12) * light, 1.0);
	}
}
