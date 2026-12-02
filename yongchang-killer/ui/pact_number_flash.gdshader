shader_type canvas_item;
render_mode unshaded;

uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec2 digit_size = vec2(21.0, 27.0);
varying vec4 item_tint;

void vertex() {
	// Make room outside the glyph for a halo, without changing UI layout.
	item_tint = COLOR;
	VERTEX += (UV * 2.0 - 1.0) * 9.0;
	UV = (UV - 0.5) * (vec2(1.0) + 18.0 / digit_size) + 0.5;
}

vec4 glyph(sampler2D tex, vec2 uv) {
	return texture(tex, clamp(uv, vec2(0.0), vec2(1.0)))
		* step(0.0, uv.x) * step(uv.x, 1.0)
		* step(0.0, uv.y) * step(uv.y, 1.0);
}

void fragment() {
	vec4 ink = glyph(TEXTURE, UV);
	float halo = 0.0;
	for (int i = 0; i < 12; i++) {
		float angle = float(i) * 6.2831853 / 12.0;
		vec2 direction = vec2(cos(angle), sin(angle)) / digit_size;
		halo += glyph(TEXTURE, UV + direction * 2.5).a * 0.055;
		halo += glyph(TEXTURE, UV + direction * 5.0).a * 0.025;
	}
	float glow_alpha = clamp(halo, 0.0, 0.85) * flash_amount;
	float alpha = ink.a + glow_alpha * (1.0 - ink.a);
	vec3 gold = vec3(1.0, 0.72, 0.12);
	vec3 face = mix(ink.rgb, vec3(1.0, 0.85, 0.32), flash_amount);
	vec3 rgb = (face * ink.a + gold * glow_alpha * (1.0 - ink.a)) / max(alpha, 0.0001);
	// Fragment COLOR already includes the dark texture; use vertex tint instead.
	COLOR = vec4(rgb, alpha) * item_tint;
}
