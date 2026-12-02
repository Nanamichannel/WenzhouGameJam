shader_type canvas_item;
render_mode unshaded;

varying float opacity;

void vertex() {
	opacity = COLOR.a;
}

void fragment() {
	float mask = smoothstep(0.025, 0.95, texture(TEXTURE, UV).r);
	COLOR = vec4(1.0, 1.0, 1.0, mask * opacity);
}
