shader_type spatial;
// Clothes painted as a second skin. The mesh is a copy of the body pushed out
// a few millimetres; this shader keeps only the parts a garment covers and
// throws the rest away. "Where" is decided in the body's rest pose (arms
// straight out, the T-pose), which each vertex carries in CUSTOM0, so hems
// and sleeves stay clean straight lines however the body is posed.
//
// A colour with alpha 0 means "not wearing one".

uniform vec4 top_color : source_color = vec4(0.0);
uniform vec4 bottom_color : source_color = vec4(0.0);
uniform vec4 shoe_color : source_color = vec4(0.0);

// Landmarks of this body in the rest pose (set from the skeleton by avatar.gd)
uniform float neck_y = 1.52;      // base of the neck
uniform float waist_y = 1.05;     // waistband
uniform float sleeve_x = 0.40;    // how far along the arm the sleeve goes
uniform float shoulder_x = 0.18;
uniform float leg_hem_y = 0.10;   // lower edge of the pants / shorts
uniform float ankle_y = 0.10;     // top edge of the shoes
uniform float top_hem_y = 0.98;   // lower edge of the top
uniform float neck_r = 0.085;     // neckline radius
uniform float denim = 0.0;        // 1 = jeans look
uniform float shoe_shine = 0.0;   // 1 = polished leather

varying vec3 rest;

// 0 = nothing, 1 = top, 2 = bottom, 3 = shoes
float garment(vec3 p) {
	float ax = abs(p.x);
	if (top_color.a > 0.5 && p.y > top_hem_y && ax < sleeve_x) {
		// leave the neck and head bare, with a round neckline
		bool neck = (p.y > neck_y - 0.02 && ax < neck_r) || length(vec2(p.x, p.y - neck_y)) < neck_r;
		// a tank top stops at the shoulder: leave the arm bare from the armpit out
		if (!neck) {
			return 1.0;
		}
	}
	if (shoe_color.a > 0.5 && p.y < ankle_y) {
		return 3.0;
	}
	if (bottom_color.a > 0.5 && p.y < waist_y && p.y > leg_hem_y) {
		return 2.0;
	}
	return 0.0;
}

void vertex() {
	rest = CUSTOM0.xyz;
	float g = garment(rest);
	float push = 0.004;
	if (g == 1.0) { push = 0.012; }
	if (g == 2.0) { push = 0.008; }
	if (g == 3.0) { push = 0.013; }
	VERTEX += NORMAL * push;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float g = garment(rest);
	if (g < 0.5) {
		discard;
	}
	float ax = abs(rest.x);
	vec3 col;
	float rough = 0.9;
	float edge = 1.0;   // distance to the nearest hem, for a darker band there
	if (g < 1.5) {
		col = top_color.rgb;
		edge = min(min(rest.y - top_hem_y, sleeve_x - ax), length(vec2(rest.x, rest.y - neck_y)) - neck_r);
	} else if (g < 2.5) {
		col = bottom_color.rgb;
		edge = min(waist_y - rest.y, rest.y - leg_hem_y);
		if (denim > 0.5) {
			// faint vertical weave and a little wear, so jeans do not look like plain pants
			float weave = hash(vec2(floor(rest.x * 900.0), floor(rest.y * 60.0)));
			col *= 0.88 + 0.16 * weave;
			col = mix(col, col * 1.25 + 0.04, smoothstep(0.25, 0.0, abs(rest.y - (waist_y - 0.28))) * 0.35);
			rough = 1.0;
		}
		// belt line
		if (waist_y - rest.y < 0.035) {
			col *= 0.55;
		}
	} else {
		col = shoe_color.rgb;
		// a pale sole along the bottom
		if (rest.y < 0.022) {
			col = mix(vec3(0.92), col, shoe_shine);
		}
		rough = mix(0.8, 0.25, shoe_shine);
	}
	if (g < 2.5 && edge < 0.012) {
		col *= 0.72;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.0;
}
