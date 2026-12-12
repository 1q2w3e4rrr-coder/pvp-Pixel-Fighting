shader_type canvas_item;
render_mode unshaded;
uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_nearest;

void fragment() {
	vec3 base = textureLod(backdrop, SCREEN_UV, 0.0).rgb;
	vec3 source = COLOR.rgb;
	vec3 dark = 2.0 * base * source;
	vec3 light = 1.0 - 2.0 * (1.0 - base) * (1.0 - source);
	COLOR.rgb = mix(dark, light, step(vec3(0.5), source));
}
