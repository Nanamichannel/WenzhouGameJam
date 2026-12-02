shader_type canvas_item;
render_mode unshaded;
uniform float frame_opacity : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec4 pixel = texture(TEXTURE, UV);
	float excess = pixel.g - max(pixel.r, pixel.b);
	float key = smoothstep(0.12, 0.35, excess);
	pixel.g = mix(pixel.g, min(pixel.g, max(pixel.r, pixel.b) + 0.05), key);
	COLOR = vec4(pixel.rgb, pixel.a * (1.0 - key) * frame_opacity);
}
