shader_type canvas_item;
render_mode unshaded;
varying vec4 item_color;
void vertex() { item_color = COLOR; }
// qbar_facemc mc_025: original six mask vertices, in pixels (twips / 20).
void fragment() {
	vec2 p = UV * vec2(56.0,39.0);
	vec2 v[6] = {vec2(0.5,18.9),vec2(14.0,1.0),vec2(42.35,1.0),vec2(54.4,20.0),vec2(42.7,37.5),vec2(13.15,37.5)};
	float inside = 1.0;
	for(int i=0;i<6;i++) {
		vec2 e=v[(i+1)%6]-v[i]; vec2 q=p-v[i];
		inside *= step(0.0,e.x*q.y-e.y*q.x);
	}
	// AssetManager.getFighterFace uses a 50 x 50 bitmap at ct's origin.
	vec4 face = texture(TEXTURE,p/50.0);
	face.a *= inside * step(p.x,50.0);
	COLOR = item_color * face;
}
