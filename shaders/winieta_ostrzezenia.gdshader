shader_type canvas_item;

// Full-screen warning vignette: transparent in the middle, the colour
// gathering towards the edges and corners. main.gd pulses `strength`.
uniform vec4 color : source_color = vec4(1.0, 0.12, 0.08, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float inner = 0.42;
uniform float outer = 0.95;

void fragment() {
	vec2 centered = (UV - 0.5) * 2.0;
	float edge = smoothstep(inner, outer, length(centered) / 1.41421356 * 1.25);
	COLOR = vec4(color.rgb, color.a * edge * strength);
}
