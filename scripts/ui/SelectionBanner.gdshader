shader_type canvas_item;
render_mode unshaded;
uniform bool reverse = false;
void fragment() {
	vec2 p = UV * vec2(245.0,62.0);
	if(reverse) p.x = 245.0-p.x;
	COLOR.a *= step(p.x,219.0+max(0.0,p.y));
}
