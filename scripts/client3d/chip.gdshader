shader_type spatial;
// A casino chip: coloured clay with white edge spots around the rim and a
// ring of inserts on the face. Drawn from the chip's own shape (no texture),
// so one small shader covers every denomination.

uniform vec4 base_color : source_color = vec4(0.8, 0.1, 0.1, 1.0);
uniform vec4 spot_color : source_color = vec4(0.96, 0.95, 0.90, 1.0);
uniform float radius = 0.07;
uniform float half_height = 0.008;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float r = length(lp.xz) / radius;
	float turns = (atan(lp.z, lp.x) / 6.2831853) + 0.5;
	vec3 col = base_color.rgb;
	bool side = r > 0.985 && abs(lp.y) < half_height * 0.97;
	if (side) {
		// six spots around the edge, with a thin line top and bottom
		if (fract(turns * 6.0) < 0.28) {
			col = spot_color.rgb;
		}
		if (abs(abs(lp.y) - half_height * 0.62) < half_height * 0.07) {
			col = mix(col, spot_color.rgb, 0.5);
		}
	} else {
		// face: dashed outer ring, thin inner ring, slightly darker centre
		if (r > 0.74 && r < 0.9 && fract(turns * 12.0 + 0.25) < 0.45) {
			col = spot_color.rgb;
		}
		if (abs(r - 0.62) < 0.025) {
			col = mix(col, spot_color.rgb, 0.85);
		}
		if (r < 0.6) {
			col *= 0.88;
		}
	}
	ALBEDO = col;
	ROUGHNESS = 0.42;
	SPECULAR = 0.45;
}
