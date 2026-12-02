shader_type canvas_item;
// mask_tex.gdshader —— 用 mask_rig 产出的遮罩纹理裁掉本层。
//
// ★ 2026-11-26 重写坐标换算：以前用 SCREEN_UV + 画布尺寸，只要窗口/DPI/拉伸
//   一变，遮罩就整体错位（现场：150% 缩放时「蒙版丢失」）。
//   现在改成**完全在合成坐标里算**：遮罩纹理就是合成空间（comp_size），
//   本层每个像素在合成里的位置 = 节点位置 + (offset + UV*贴图尺寸) * scale。
//   这些量和屏幕、窗口、DPI 全都无关。

uniform sampler2D mask_tex : hint_default_white, filter_linear, repeat_disable;
uniform bool invert = false;
uniform bool parity = false;
uniform float feather = 0.0;
uniform bool overlay_visible = false;
uniform sampler2D overlay_tex : source_color, filter_linear, repeat_disable;
uniform vec4 overlay_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 overlay_region = vec4(0.0, 0.0, 1.0, 1.0);
varying vec4 layer_tint;

void vertex() {
	layer_tint = COLOR;
}

// 由 mask_apply.gd 每帧写入（都在合成像素坐标系里）
uniform vec2 comp_size = vec2(1920.0, 1080.0);   // 合成尺寸
uniform vec2 sprite_pos = vec2(0.0, 0.0);        // 本层在合成里的位置
uniform vec2 sprite_offset = vec2(0.0, 0.0);     // Sprite 的 offset（贴图像素）
uniform vec2 sprite_size = vec2(1920.0, 1080.0); // 贴图尺寸
uniform vec2 sprite_scale = vec2(1.0, 1.0);      // 本层缩放

vec2 comp_uv(vec2 uv) {
	vec2 p_local = sprite_offset + uv * sprite_size;      // 层内像素
	vec2 p_comp = sprite_pos + p_local * sprite_scale;    // 合成像素
	return p_comp / max(comp_size, vec2(1.0, 1.0));
}

float mask_at(vec2 uv) {
	if (feather <= 0.00002) {
		return texture(mask_tex, uv).a;
	}
	float sum = 0.0;
	float wsum = 0.0;
	for (int i = 0; i < 8; i++) {
		float ang = float(i) * 0.7853982;
		vec2 off = vec2(cos(ang), sin(ang)) * feather;
		sum += texture(mask_tex, uv + off).a;
		sum += texture(mask_tex, uv + off * 0.5).a * 1.6;
		wsum += 2.6;
	}
	sum += texture(mask_tex, uv).a;
	wsum += 1.0;
	return sum / wsum;
}

void fragment() {
	if (overlay_visible) {
		vec2 local = (UV * sprite_size - overlay_bounds.xy) / overlay_bounds.zw;
		if (all(greaterThanEqual(local, vec2(0.0))) && all(lessThanEqual(local, vec2(1.0)))) {
			vec4 detail = texture(overlay_tex, overlay_region.xy + local * overlay_region.zw);
			vec4 paper = texture(TEXTURE, UV);
			float paper_alpha = paper.a * (1.0 - detail.a);
			float alpha = detail.a + paper_alpha;
			COLOR = vec4((detail.rgb * detail.a + paper.rgb * paper_alpha) / max(alpha, 0.00001), alpha) * layer_tint;
		}
	}
	float a = mask_at(comp_uv(UV));
	float m = a;
	if (parity) {
		float n = a * 8.0;
		float odd = mod(floor(n + 0.5), 2.0);
		m = odd > 0.5 ? 0.0 : 1.0;
	}
	if (invert) {
		m = 1.0 - m;
	}
	COLOR.a *= m;
}
