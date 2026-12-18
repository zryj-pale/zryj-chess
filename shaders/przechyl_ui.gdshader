shader_type canvas_item;

// Fake-3D tilt for a flat Control (buttons, cards). Every vertex the Control
// draws - its stylebox and each glyph quad of its text - is rotated about the
// Control's centre and projected with a perspective divide, so the whole
// thing leans like a physical card. Driven per frame by ui_efekty.gd.
//
// Only vertices move: solid styleboxes and small glyph quads hide the affine
// (non-perspective) interpolation inside each triangle.

uniform vec2 rozmiar = vec2(100.0, 100.0);
// Tilt in radians: x leans around the vertical axis (left/right edge
// recedes), y around the horizontal one (top/bottom edge recedes).
uniform vec2 przechyl = vec2(0.0);
uniform float skala = 1.0;
// Where the light sits, in 0..1 of the rect, and how bright the sheen is.
uniform vec2 blask_punkt = vec2(0.5);
uniform float blask = 0.0;

varying vec2 lokalnie;

void vertex() {
	lokalnie = VERTEX / rozmiar;
	vec2 srodek = rozmiar * 0.5;
	vec2 p = (VERTEX - srodek) * skala;
	float z = -(p.x * sin(przechyl.x) + p.y * sin(przechyl.y));
	p *= vec2(cos(przechyl.x), cos(przechyl.y));
	float odleglosc = max(rozmiar.x, rozmiar.y) * 3.0;
	p *= odleglosc / (odleglosc - z);
	VERTEX = p + srodek;
}

void fragment() {
	if (blask > 0.0) {
		float d = distance(lokalnie, blask_punkt);
		float plama = smoothstep(0.85, 0.0, d);
		// A faint diagonal streak on top, like light on foil.
		float smuga = smoothstep(0.12, 0.0, abs(dot(lokalnie - blask_punkt, normalize(vec2(1.0, -1.0)))));
		COLOR.rgb += (plama * 0.35 + smuga * 0.12) * blask * COLOR.a;
	}
}
