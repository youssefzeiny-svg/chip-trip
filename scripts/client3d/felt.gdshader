shader_type spatial;
// Poker felt on the oval table top: cloth weave from a real fabric normal map,
// a gold betting line, a soft darker edge, and a little sheen.
// The mesh is a unit cylinder scaled into an oval, so length(VERTEX.xz) is
// 0 in the middle and 1 at the edge of the felt.

uniform vec4 felt_color : source_color = vec4(0.05, 0.32, 0.18, 1.0);
uniform vec4 line_color : source_color = vec4(0.85, 0.70, 0.35, 1.0);
uniform sampler2D weave : hint_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_weave = false;

varying vec3 lp;
varying vec3 wp;

void vertex() {
	lp = VERTEX;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float r = length(lp.xz);
	vec3 col = felt_color.rgb;
	// darker towards the rail, a touch lighter under the lamp
	col *= mix(1.08, 0.72, smoothstep(0.35, 1.0, r));
	// the betting line
	float line = 1.0 - smoothstep(0.004, 0.009, abs(r - 0.74));
	col = mix(col, line_color.rgb, line * 0.85);
	ALBEDO = col;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	if (has_weave) {
		NORMAL_MAP = texture(weave, wp.xz * 4.0).rgb;
		NORMAL_MAP_DEPTH = 0.6;
	}
	// velvet-like sheen at grazing angles
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = felt_color.rgb * rim * 0.25;
}
