shader_type spatial;
// One material for a character's whole body: the skin textures, with the
// clothes painted on top. Where a garment is (sleeves, hems, waistband,
// shoes) is decided in the body's rest pose, which every vertex carries in
// CUSTOM0, so the edges stay clean straight lines however the body moves.
//
// This replaced a second, slightly larger copy of the body used for clothes:
// one skinned mesh per person instead of two.
//
// A garment colour with alpha 0 means "not wearing one".

uniform sampler2D skin_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap;
uniform bool has_normal = false;
uniform bool has_rough = false;
uniform vec4 skin_tint : source_color = vec4(1.0);
// Story-mode characters only (players cannot pick these): a skin tone
// multiplied into bare skin, and ink sleeve tattoos on the arms.
uniform vec4 skin_tone : source_color = vec4(1.0);
uniform float tattoo = 0.0;

uniform vec4 top_color : source_color = vec4(0.0);
uniform vec4 bottom_color : source_color = vec4(0.0);
uniform vec4 shoe_color : source_color = vec4(0.0);

// Landmarks of this body in the rest pose (set from the skeleton by avatar.gd)
uniform float neck_y = 1.52;
uniform float waist_y = 1.05;
uniform float sleeve_x = 0.40;
uniform float shoulder_x = 0.18;
uniform float leg_hem_y = 0.10;
uniform float ankle_y = 0.10;
uniform float top_hem_y = 0.98;
uniform float neck_r = 0.085;
uniform float denim = 0.0;
uniform float shoe_shine = 0.0;

varying vec3 rest;

// 0 = skin, 1 = top, 2 = bottom, 3 = shoes
float garment(vec3 p) {
	float ax = abs(p.x);
	if (top_color.a > 0.5 && p.y > top_hem_y && ax < sleeve_x) {
		bool neck = (p.y > neck_y - 0.02 && ax < neck_r) || length(vec2(p.x, p.y - neck_y)) < neck_r;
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

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Sleeve tattoos: flowing bands and swirls wrapped round the arms, worked out
// from the rest pose so they move with the skin. 1 = ink.
float ink(vec3 p) {
	float ax = abs(p.x);
	if (ax < shoulder_x + 0.02) {
		return 0.0;
	}
	float along = ax - shoulder_x;           // 0 at the shoulder, ~0.5 at the wrist
	if (along > 0.46) {
		return 0.0;                          // not on the hands
	}
	// a point on the arm's surface: distance along it, and angle around it
	float around = atan(p.z, p.y - (neck_y - 0.22));
	// tribal linework: flowing curves, with some shapes filled in solid
	float f = sin(along * 48.0 + 2.6 * sin(around * 2.0 + along * 14.0)) * cos(around * 3.0 - along * 9.0);
	float lines = 1.0 - smoothstep(0.06, 0.13, abs(f));
	float fill = smoothstep(0.72, 0.8, f);
	// clean edges where the sleeve tattoo starts and stops
	float sleeve = smoothstep(0.0, 0.02, along) * (1.0 - smoothstep(0.43, 0.46, along));
	return clamp(max(lines, fill), 0.0, 1.0) * sleeve;
}

void vertex() {
	rest = CUSTOM0.xyz;
}

void fragment() {
	vec3 skin = texture(skin_tex, UV).rgb;
	float rough = has_rough ? texture(rough_tex, UV).g : 0.6;
	float g = garment(rest);
	vec3 col = skin;
	float normal_depth = 1.0;
	if (g < 0.5) {
		col *= skin_tone.rgb;
		if (tattoo > 0.5) {
			float k = ink(rest);
			col = mix(col, col * vec3(0.12, 0.13, 0.17), k * 0.9);
			rough = mix(rough, 0.75, k);
		}
	}
	if (g > 0.5) {
		float ax = abs(rest.x);
		float edge = 1.0;
		normal_depth = 0.25;    // a hint of the body under the fabric, not abs through a shirt
		if (g < 1.5) {
			col = top_color.rgb;
			rough = 0.9;
			edge = min(min(rest.y - top_hem_y, sleeve_x - ax), length(vec2(rest.x, rest.y - neck_y)) - neck_r);
		} else if (g < 2.5) {
			col = bottom_color.rgb;
			rough = 0.92;
			edge = min(waist_y - rest.y, rest.y - leg_hem_y);
			if (denim > 0.5) {
				float weave = hash(vec2(floor(rest.x * 900.0), floor(rest.y * 60.0)));
				col *= 0.88 + 0.16 * weave;
				col = mix(col, col * 1.25 + 0.04, smoothstep(0.25, 0.0, abs(rest.y - (waist_y - 0.28))) * 0.35);
				rough = 1.0;
			}
			if (waist_y - rest.y < 0.035) {
				col *= 0.55;     // belt
			}
		} else {
			col = shoe_color.rgb;
			if (rest.y < 0.022) {
				col = mix(vec3(0.92), col, shoe_shine);   // sole
			}
			rough = mix(0.8, 0.25, shoe_shine);
			normal_depth = 0.0;
		}
		if (g < 2.5 && edge < 0.012) {
			col *= 0.72;    // hem
		}
	}
	ALBEDO = col * skin_tint.rgb;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
}
