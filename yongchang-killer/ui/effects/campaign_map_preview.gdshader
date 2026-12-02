shader_type canvas_item;
render_mode unshaded;
uniform sampler2D clean_header : source_color;
uniform bool erase_baked_header = true;
void fragment(){
	vec4 color=texture(TEXTURE,UV);
	if(erase_baked_header && UV.y<0.09)color=texture(clean_header,UV);
	COLOR=color*COLOR;
}
