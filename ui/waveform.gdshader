shader_type canvas_item;
render_mode unshaded;

// 4 ms per texel: peak, RMS, local contrast, attack strength.
uniform sampler2D envelope : filter_nearest, repeat_disable;
uniform sampler2D layers : filter_nearest, repeat_disable;
// Mix, melody, bass, drums, or all four aligned to the key lanes.
uniform int view = 0;
uniform bool emphasis = true;
uniform float threshold = 0.0;
uniform int bin_count;
uniform vec3 segments[128];
uniform int segment_count;
uniform float height_px;
uniform vec4 outer : source_color = vec4(0.49, 0.79, 0.67, 0.28);
uniform vec4 inner : source_color = vec4(0.68, 0.88, 0.56, 0.36);

void fragment() {
	float y = UV.y * height_px;
	vec3 seg = segments[0];
	for (int j=1; j<segment_count; j++) {
		if (segments[j].x < y) { break; }
		seg = segments[j];
	}
	float bins_per_pixel = seg.z;
	float pos = seg.y + (seg.x-y)*bins_per_pixel;
	int first = int(floor(pos - bins_per_pixel * 0.5));
	int last = int(floor(pos + bins_per_pixel * 0.5));
	vec4 amp = vec4(0.0);
	float column = UV.x * 4.0;
	int part = view == 4 ? min(int(column), 3) : view;
	int width = textureSize(envelope, 0).x;
	for (int i = max(first, 0); i <= min(min(last, first + 32), bin_count - 1); i++) {
		ivec2 coord = ivec2(i % width, i / width);
		if (part == 0) {
			amp = max(amp, texelFetch(envelope, coord, 0));
		} else {
			amp = max(amp, texelFetch(layers, coord, 0));
		}
	}
	float x = abs((view == 4 ? fract(column) : UV.x) * 2.0 - 1.0);
	if (view == 4) { x *= 1.07; }
	if (part > 0) {
		vec3 tint = part == 1 ? vec3(0.38,0.82,1.0) : (part == 2 ? vec3(0.79,0.65,1.0) : vec3(1.0,0.64,0.38));
		int flags = int(round(amp.a*255.0));
		bool hit = emphasis && (flags & (1 << part)) != 0 && (threshold == 0.0 || (flags & 1) != 0);
		float level = amp[part-1];
		level *= 0.52 + 0.48*level;
		if (hit) { level = min(1.0, level + 0.12); }
		float body = smoothstep(0.0, 0.035, level * 0.69 - x);
		float opacity = (0.26 + 0.24*body + 0.26*level + (hit ? 0.24 : 0.0)) * smoothstep(0.0, 0.025, level-x);
		COLOR *= vec4(tint, opacity);
	} else if (emphasis) {
		float attack = amp.a * step(threshold, amp.a);
		float level = 0.22 * amp.g + 0.65 * amp.b * amp.b;
		amp.r = min(1.0, 0.23 * amp.r + level + 0.43 * attack);
		amp.g = level + 0.24 * attack;
		vec3 tint = mix(vec3(0.29, 0.78, 0.78), vec3(0.56, 0.95, 0.86), smoothstep(0.0, 0.025, amp.g - x));
		float opacity = 0.24 + 0.18 * smoothstep(0.0, 0.025, amp.g - x) + 0.48 * attack;
		COLOR *= vec4(tint, opacity * smoothstep(0.0, 0.02, amp.r - x));
	} else {
		vec4 wave = mix(outer, inner, smoothstep(0.0, 0.025, amp.g - x));
		wave.a *= smoothstep(0.0, 0.02, amp.r - x);
		COLOR *= wave;
	}
}
