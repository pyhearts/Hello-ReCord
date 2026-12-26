shader_type canvas_item;
render_mode unshaded, blend_add;

// Seconds since the strike or release. A held key loops pulse from 0 to 1.
uniform float age = 0.0;
uniform float pulse = -1.0;
uniform float lane_seed = 0.0;
uniform bool wave_style = false;
uniform vec4 accent : source_color = vec4(0.212, 1.0, 0.447, 1.0);
const float REACH_SCALE = 0.8;
const float TAP_THICKNESS = 1.5;

// One narrow split spark per angular sector. Only its outer tip survives
// while the central star collapses.
float sparks(vec2 point, float travel) {
	float sector = (atan(point.y, point.x + 0.00001) / TAU + 0.5) * 24.0;
	float seed = fract((floor(sector) + lane_seed * 3.1) * 0.618034);
	float offset = fract(sector) - (0.24 + 0.52 * fract(seed * 13.7));
	float radius = length(point);
	float tip = 0.39 + 0.25 * seed + 0.095 * travel;
	float depth = tip - radius;
	float width = 0.22 * depth;
	float line = abs(abs(offset) * radius - width);
	float edge = 1.0 - smoothstep(0.002, 0.035, line);
	float segment = smoothstep(0.0, 0.04, depth) * (1.0 - smoothstep(0.14, 0.33, depth + travel * 0.25));
	return edge * segment * (0.23 + 0.54 * seed);
}

void fragment() {
	vec2 point = (UV * 2.0 - 1.0) / REACH_SCALE;
	vec2 p = abs(point);
	float far_axis = max(p.x, p.y);
	float near_axis = min(p.x, p.y);
	bool holding = pulse >= 0.0;
	float t = holding ? 0.0 : age;
	float size = max(0.001, 1.0 - smoothstep(0.014, 0.156, t));
	float along = near_axis / size;
	// Measure across the arms in original units so shorter rays don't thin the hold.
	float across = (far_axis - near_axis) * REACH_SCALE / (holding ? 1.0 : TAP_THICKNESS);
	float width = holding ? 0.292 : (wave_style ? 0.148 : 0.078);
	float d = across - size * width * exp(-3.35 * along);
	float aa = max(fwidth(d), 0.004);
	float reach = 1.0 - smoothstep(0.49, 0.97, far_axis / size);
	float core = (1.0 - smoothstep(-aa, aa, d)) * (1.0 - smoothstep(0.34, 0.59, along));
	float outer = max(0.0, d) * (holding ? 1.0 : 1.6);
	float rim = exp(-outer * 42.0) * reach;
	float glow = exp(-outer * 9.0) * reach * (1.0 - smoothstep(0.36, 0.93, along));
	float flash = smoothstep(0.035, 0.15, size);
	vec3 light = vec3(1.22) * core + accent.rgb * (1.18 * rim + 0.54 * glow);
	light += mix(accent.rgb, vec3(1.0), 0.45) * 0.65 * exp(-abs(d) * 58.0) * reach;
	light *= flash;

	float travel = holding ? 0.12 * pulse : smoothstep(0.018, 0.172, t);
	float energy = holding ? 0.70 + 0.30 * cos(TAU * pulse) : 0.55 * (1.0 - smoothstep(0.066, 0.183, t));
	light += mix(accent.rgb, vec3(1.0), 0.55) * sparks(point, travel) * energy;

	// The colored afterimage outlasts the white core.
	float afterglow = smoothstep(0.080, 0.140, t) * (1.0 - smoothstep(0.171, 0.260, t));
	float diamond = exp(-pow(6.5 * p.x + 4.9 * p.y, 2.0));
	float streak = exp(-24.0 * p.y) * (1.0 - smoothstep(0.0, 0.96, p.x));
	light += accent.rgb * 1.35 * afterglow * (diamond + 0.38 * streak);
	if (wave_style) {
		float energy_left = holding ? 0.8 + 0.2 * cos(pulse * TAU) : 1.0 - smoothstep(0.03, 0.205, t);
		float line = exp(-p.y * 52.0) * (1.0 - smoothstep(0.1, 1.0, p.x));
		float halo = exp(-dot(point, point) * 6.5);
		light += (accent.rgb * (0.56 * halo + 0.75 * line) + vec3(0.45 * line)) * energy_left;
	}
	COLOR = vec4(light, COLOR.a);
}
