shader_type canvas_item;
render_mode unshaded;
uniform float progress : hint_range(0.0,1.0) = 1.0;
varying vec4 item_color;
void vertex() { item_color = COLOR; }
void fragment() {
	// InsFzBar flips barmc vertically and changes scrollRect.height.
	vec4 fill = texture(TEXTURE,vec2(UV.x,1.0-UV.y));
	fill.a *= step(1.0-progress,UV.y);
	COLOR = item_color * fill;
}
