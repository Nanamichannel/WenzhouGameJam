shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D front_art : source_color, filter_linear;
uniform sampler2D second_art : source_color, filter_linear;
uniform sampler2D third_art : source_color, filter_linear;
uniform vec4 front_rect;
uniform vec4 second_rect;
uniform vec4 third_rect;
uniform vec3 paper_opacity;
uniform bool has_third = false;
uniform bool bring_third = false;
uniform float transition : hint_range(0.0, 1.0) = 0.0;
varying vec2 paper_point;

void vertex() {
	paper_point = VERTEX;
}

vec4 paper(sampler2D art, vec4 bounds, float opacity) {
	vec2 uv = (paper_point - bounds.xy) / bounds.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return vec4(0.0);
	}
	vec4 sample_color = texture(art, uv);
	float alpha = sample_color.a * opacity;
	return vec4(sample_color.rgb * alpha, alpha);
}

vec4 over(vec4 top, vec4 under) {
	return top + under * (1.0 - top.a);
}

void fragment() {
	vec4 front = paper(front_art, front_rect, paper_opacity.x);
	vec4 second = paper(second_art, second_rect, paper_opacity.y);
	vec4 third = has_third ? paper(third_art, third_rect, paper_opacity.z) : vec4(0.0);
	vec4 previous_stack = over(front, over(second, third));
	vec4 next_stack = bring_third ? over(third, over(second, front)) : over(second, over(front, third));
	COLOR = mix(previous_stack, next_stack, transition);
}
