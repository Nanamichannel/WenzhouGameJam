shader_type canvas_item;
render_mode unshaded;

uniform sampler2D live_scene : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D previous_page : source_color, repeat_disable, filter_linear;
uniform float source_alpha = 1.0;
uniform float source_scale = 1.0;
uniform float map_scale = 1.0;
uniform float map_y = 0.0;
uniform float reveal = 0.0;
uniform float fold = 0.0;
uniform float age = 0.0;
uniform vec4 button_rect = vec4(0.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 paper = vec3(0.9294,0.8745,0.7804);
	vec2 old_uv = (uv-vec2(0.5))/source_scale+vec2(0.5);
	vec2 center = button_rect.xy+button_rect.zw*0.5;
	vec2 relative = (old_uv-button_rect.xy)/max(button_rect.zw,vec2(0.0001));
	if (age<0.18 && all(greaterThanEqual(relative,vec2(0.0))) && all(lessThanEqual(relative,vec2(1.0)))) {
		float press = sin(clamp(age/0.18,0.0,1.0)*3.14159265);
		old_uv = (old_uv-center)/(1.0-0.035*press)+center-vec2(0.0,0.0025*press);
	}
	float old_inside = step(0.0,old_uv.x)*step(old_uv.x,1.0)*step(0.0,old_uv.y)*step(old_uv.y,1.0);
	vec3 old_color = texture(previous_page,clamp(old_uv,vec2(0.0),vec2(1.0))).rgb;
	vec3 color = mix(paper,old_color,source_alpha*old_inside);
	float dist = abs(uv.x-0.5);
	float half_width = reveal*0.5;
	if (reveal>0.0 && dist<=half_width) {
		vec2 map_uv = (uv-vec2(0.5,0.5+map_y))/map_scale+vec2(0.5);
		float inside = step(0.0,map_uv.x)*step(map_uv.x,1.0)*step(0.0,map_uv.y)*step(map_uv.y,1.0);
		color = mix(paper,texture(live_scene,clamp(map_uv,vec2(0.0),vec2(1.0))).rgb,inside);
	}
	if (reveal>0.0 && reveal<1.0) {
		float width = (20.0+26.0*fold)*(1.0-smoothstep(0.85,1.0,reveal))/1920.0;
		float edge = abs(dist-half_width)/max(width,0.00001);
		float envelope = (1.0-smoothstep(0.65,1.0,edge))*(1.0-smoothstep(0.92,1.0,reveal));
		vec3 curl = mix(vec3(0.60,0.45,0.30),vec3(0.96,0.91,0.81),exp(-edge*edge*8.0));
		color = mix(color,curl,envelope*0.92);
	}
	COLOR = vec4(color,1.0);
}
