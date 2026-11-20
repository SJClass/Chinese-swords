shader_type canvas_item;
// Diagonal (or straight) stripes for the result screen's top / bottom bars:
// camouflage bands on a victory, hazard stripes on a defeat.
uniform vec4 color_a : source_color = vec4(0.18, 0.23, 0.12, 1.0);
uniform vec4 color_b : source_color = vec4(0.23, 0.28, 0.15, 1.0);
uniform float stripe_width = 40.0;
uniform float angle_degrees = 0.0;
varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float a = radians(angle_degrees);
	float d = local_pos.x * cos(a) + local_pos.y * sin(a);
	COLOR = mod(d, stripe_width * 2.0) < stripe_width ? color_a : color_b;
	COLOR.a *= texture(TEXTURE, UV).a;
}
