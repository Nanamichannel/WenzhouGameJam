shader_type canvas_item;
render_mode unshaded;
uniform sampler2D live_scene : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D previous_page : source_color, repeat_disable, filter_linear;
uniform vec4 window_origin = vec4(0.0791,0.3238,0.1826,0.1944);
uniform vec4 button_rect = vec4(0.0);
uniform float age = 0.0;
uniform bool scene_ready = false;

void fragment(){
	vec2 uv=SCREEN_UV;
	vec2 old_uv=uv;
	vec2 relative=(uv-button_rect.xy)/max(button_rect.zw,vec2(0.0001));
	if(age<0.18 && all(greaterThanEqual(relative,vec2(0.0))) && all(lessThanEqual(relative,vec2(1.0)))){
		float press=sin(clamp(age/0.18,0.0,1.0)*3.14159265);
		vec2 center=button_rect.xy+button_rect.zw*0.5;
		old_uv=(uv-center)/(1.0-0.028*press)+center-vec2(0.0,0.0025*press);
	}
	vec4 color=texture(previous_page,clamp(old_uv,vec2(0.0),vec2(1.0)));
	float progress=smoothstep(0.10,0.88,age);
	vec4 bounds=mix(window_origin,vec4(0.0,0.0,1.0,1.0),progress);
	vec2 map_uv=(uv-bounds.xy)/max(bounds.zw,vec2(0.0001));
	bool inside=all(greaterThanEqual(map_uv,vec2(0.0))) && all(lessThanEqual(map_uv,vec2(1.0)));
	float edge=1.0-smoothstep(0.70,1.0,progress);
	vec2 nearest=clamp(uv,bounds.xy,bounds.xy+bounds.zw);
	float distance_px=length((uv-nearest)/SCREEN_PIXEL_SIZE);
	if(!inside && edge>0.0){
		float shadow=exp(-distance_px*distance_px/180.0)*0.28*edge;
		color.rgb=mix(color.rgb,vec3(0.26,0.16,0.07),shadow);
	}
	if(inside){
		color=scene_ready ? texture(live_scene,map_uv) : texture(previous_page,window_origin.xy+map_uv*window_origin.zw);
		float border=min(min(map_uv.x*bounds.z, (1.0-map_uv.x)*bounds.z)/SCREEN_PIXEL_SIZE.x,min(map_uv.y*bounds.w,(1.0-map_uv.y)*bounds.w)/SCREEN_PIXEL_SIZE.y);
		color.rgb=mix(vec3(0.50,0.30,0.13),color.rgb,smoothstep(0.0,max(0.0001,3.0*edge),border));
	}
	COLOR=vec4(color.rgb,1.0);
}
