shader_type canvas_item;
render_mode unshaded;
uniform float phase = 0.0;
uniform float turn = 0.0;
uniform vec2 sprite_extent = vec2(210.0, 100.0);
uniform vec3 background_key = vec3(0.0);
uniform bool remove_background = false;
uniform bool animate = true;

void fragment() {
	vec2 p = (UV - 0.5) * 256.0;
	float c = cos(turn), s = sin(turn);
	p = mat2(vec2(c, -s), vec2(s, c)) * p;
	if (animate) {
		float tail = 1.0 - smoothstep(-90.0, 85.0, p.x);
		p.y += sin(p.x * 0.075 + phase * 6.283185) * 2.4 * tail;
		p.y *= 1.0 + 0.035 * sin(phase * 6.283185);
	}
	vec2 uv = p / sprite_extent + 0.5;
	vec4 sample_color = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0)));
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	if (remove_background) {
		vec3 energy = max(sample_color.rgb - background_key, vec3(0.0));
		float alpha = max(max(energy.r, energy.g), energy.b);
		sample_color = vec4(energy / max(alpha, 0.001), sample_color.a * smoothstep(0.025, 0.16, alpha));
	}
	float pulse = animate ? 0.90 + 0.10 * sin(phase * 6.283185) : 1.0;
	COLOR = vec4(sample_color.rgb * pulse, sample_color.a * inside);
}
