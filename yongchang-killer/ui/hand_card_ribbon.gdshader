shader_type canvas_item;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	// 三张占位图的深色手写字压在飘带和底栏上，保留较浅的纸色和棕色轮廓。
	float band = step(0.27, UV.x) * step(UV.x, 0.73) * step(0.60, UV.y) * step(UV.y, 0.77);
	float badge = step(0.38, UV.x) * step(UV.x, 0.62) * step(0.80, UV.y) * step(UV.y, 0.90);
	float ink = (1.0 - smoothstep(0.20, 0.48, art.r)) * (1.0 - smoothstep(0.15, 0.35, art.g));
	art.rgb = mix(art.rgb, vec3(0.91, 0.79, 0.54), ink * max(band, badge));
	COLOR = art * tint;
}
