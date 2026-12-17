shader_type canvas_item;
render_mode unshaded;

// One texel per 4 ms. Red stores peak amplitude, green stores RMS.
uniform sampler2D envelope : filter_nearest, repeat_disable;
uniform int bin_count;
uniform vec3 segments[64];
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
	vec2 amp = vec2(0.0);
	int width = textureSize(envelope, 0).x;
	for (int i = max(first, 0); i <= min(min(last, first + 32), bin_count - 1); i++) {
		amp = max(amp, texelFetch(envelope, ivec2(i % width, i / width), 0).rg);
	}
	float x = abs(UV.x * 2.0 - 1.0);
	vec4 wave = mix(outer, inner, smoothstep(0.0, 0.025, amp.g - x));
	wave.a *= smoothstep(0.0, 0.02, amp.r - x);
	COLOR = wave * COLOR;
}
