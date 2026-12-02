shader_type canvas_item;
//
// mask_poly.gdshader —— 用多边形做蒙版（AE 蒙版路径）
// points 是 AE 图层坐标系里的原始点（原点 = 图层左上角，单位 = 像素）。
// 这里用 UV × 图层尺寸换算回同一坐标系，不依赖 VERTEX（纯色层是 1×1 贴图放大，空间不一致）。
//

uniform int count = 0;
uniform vec2 points[512];
uniform vec2 layer_size = vec2(1.0, 1.0);
uniform vec2 layer_anchor = vec2(0.0, 0.0);
// AE 的「反转」蒙版：多边形里裁掉、外面留下。以前导入器直接跳过这种蒙版，
// 结果整张 1920×1080 的图层原样铺出来（用户 2026-11-20 反馈的「鸭子.png 蒙版失效」）。
uniform bool inverted = false;

bool inside_polygon(vec2 p) {
	bool inside = false;
	int n = count;
	for (int i = 0; i < 512; i++) {
		if (i >= n) break;
		int j = i + 1;
		if (j >= n) j = 0;
		vec2 a = points[i];
		vec2 b = points[j];
		if (((a.y > p.y) != (b.y > p.y)) &&
			(p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)) {
			inside = !inside;
		}
	}
	return inside;
}

// ★ 2026-11-20：这里以前写的是 `COLOR = texture(TEXTURE, UV) * COLOR;`
//   —— canvas_item 的 fragment 里，COLOR 已经是「顶点色 × 贴图色」，
//   再乘一次贴图就是把颜色自乘（0.4 → 0.16），暗部塌掉、亮部几乎不变，
//   也就是用户看到的「对比度被严重拉高」。以前这个着色器只挂在 1×1 纯色层上
//   （贴图是白色，乘不乘都一样），所以一直没暴露；进入房间 第一次用在真实 PNG 上，
//   宫永照 / youjie / you / saki / 神代 / 鸭子 / 小白 立刻变色。
//   蒙版只需要 discard，颜色一律不要碰。

void fragment() {
	bool keep = true;
	if (count >= 3) {
		vec2 imgpos = UV * layer_size;
		keep = inside_polygon(imgpos);
		if (inverted) {
			keep = !keep;
		}
	} else if (inverted) {
		// 反转 + 没有多边形：AE 里等于「整层都不显示」
		keep = false;
	}
	if (!keep) {
		discard;
	}
}
