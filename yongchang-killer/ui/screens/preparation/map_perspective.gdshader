shader_type canvas_item;
render_mode unshaded;

uniform vec2 display_size = vec2(1920.0, 1080.0);
uniform vec2 cover_fraction = vec2(1.0);
uniform vec2 perspective_depth = vec2(0.0);
uniform vec2 projection_stretch = vec2(1.0);
uniform float lift_fraction = 0.0;
uniform vec2 shake_fraction = vec2(0.0);
uniform sampler2D clean_header : source_color, filter_linear;
uniform bool erase_baked_header = false;
varying vec2 rect_uv;
varying vec4 vertex_modulate;

void vertex() {
	vertex_modulate = COLOR;
	rect_uv = VERTEX / display_size;
}

// 露出的四条画边沿用原图的纸纹。
float paper_edge(float value) {
	if (value >= 0.001 && value <= 0.999) {
		return value;
	}
	float edge = value < 0.001 ? 0.001 : 0.999;
	float excess = abs(value - edge);
	float fold = 1.0 - abs(fract(excess * 22.0) * 2.0 - 1.0);
	return mix(edge, 1.0 - edge, fold * 0.016);
}

void fragment() {
	vec2 offset = ((rect_uv - 0.5) * 2.0 + vec2(0.0, lift_fraction) - shake_fraction) / projection_stretch;
	vec2 field_uv = (offset / (1.0 + dot(perspective_depth, offset))) * 0.5 + 0.5;
	vec2 source_uv = UV + (field_uv - rect_uv) * cover_fraction;
	vec2 sample_uv = vec2(paper_edge(source_uv.x), paper_edge(source_uv.y));
	vec4 map_art = texture(TEXTURE, sample_uv);
	if (erase_baked_header) {
		// The entire embedded top HUD is replaced in source coordinates, so it
		// cannot reappear when the map tilts or the live HUD breathes/moves in.
		float header = 1.0 - smoothstep(0.088, 0.097, sample_uv.y);
		map_art = mix(map_art, texture(clean_header, sample_uv), header);
	}
	COLOR = map_art * vertex_modulate;
}
