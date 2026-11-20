shader_type canvas_item;
// Greys out and darkens what is behind it (the battlefield on a defeat).
uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float darken : hint_range(0.0, 1.0) = 0.3;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 o = mix(c, vec3(g), amount * 0.85) * (1.0 - darken * amount);
	COLOR = vec4(o, 1.0);
}
