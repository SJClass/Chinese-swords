shader_type canvas_item;
// Light rays fanning out from the centre, fading towards the edge (the node rotates).
uniform vec4 ray_color : source_color = vec4(1.0, 0.84, 0.4, 0.22);
uniform float ray_count = 18.0;
uniform float ray_width : hint_range(0.05, 0.95) = 0.4;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p) * 2.0;
	float ang = atan(p.y, p.x) / TAU + 0.5;
	float band = step(fract(ang * ray_count), ray_width);
	float fade = smoothstep(1.0, 0.15, r) * smoothstep(0.0, 0.12, r);
	COLOR = vec4(ray_color.rgb, ray_color.a * band * fade);
}
