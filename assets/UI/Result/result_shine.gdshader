shader_type canvas_item;
// Gold title: a light band sweeps across the text over and over (canvas space, so it
// runs across all the letters as one).
uniform vec4 shine_color : source_color = vec4(1.0, 0.97, 0.78, 1.0);
uniform float band_width = 90.0;
uniform float period = 1800.0;
uniform float speed = 600.0;
uniform float slant = 0.35;
varying vec2 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float x = mod(world_pos.x + world_pos.y * slant - TIME * speed, period);
	float s = 1.0 - smoothstep(0.0, band_width, abs(x - period * 0.5));
	c.rgb = mix(c.rgb, shine_color.rgb, s * 0.85);
	COLOR = c;
}
