shader_type canvas_item;
render_mode unshaded;
uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_nearest;
uniform int mode = 0;

void fragment() {
	vec4 src = COLOR;
	vec3 d = texture(backdrop, SCREEN_UV).rgb;
	vec3 s = src.rgb;
	vec3 blended = 1.0 - (1.0 - s) * (1.0 - d);
	if (mode == 1) blended = min(s,d);
	if (mode == 2) blended = max(s,d);
	if (mode == 3) blended = s*d;
	if (mode == 4) blended = mix(2.0*d*s,1.0-2.0*(1.0-s)*(1.0-d),step(vec3(0.5),s));
	if (mode == 5) blended = mix(2.0*d*s,1.0-2.0*(1.0-s)*(1.0-d),step(vec3(0.5),d));
	if (mode == 6) blended = abs(s-d);
	if (mode == 7) blended = max(d-s,vec3(0.0));
	if (mode == 8) blended = 1.0-d;
	COLOR = vec4(blended,src.a);
}
