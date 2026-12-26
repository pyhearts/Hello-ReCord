shader_type canvas_item;

uniform float radius : hint_range(0.0, 6.0) = 3.0;
uniform float outline_width : hint_range(0.0, 3.0) = 2.0;
uniform vec4 outer_outline : source_color = vec4(0.40, 0.42, 0.44, 1.0);
uniform vec4 inner_outline : source_color = vec4(0.09, 0.21, 0.41, 1.0);
instance uniform bool inner_lane = false;
instance uniform bool fx_overlap = false;
instance uniform bool selected = false;
varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 half_size = 0.5 * local_pos / max(UV, vec2(0.00001));
	vec2 corner = abs(local_pos - half_size) - half_size + radius;
	float dist = length(max(corner, vec2(0.0))) + min(max(corner.x, corner.y), 0.0) - radius;
	float aa = max(0.001, 0.5 * fwidth(dist));
	vec4 outline = inner_lane ? inner_outline : outer_outline;
	float width = outline_width + (fx_overlap ? 1.0 : 0.0);
	if (fx_overlap) outline.rgb *= 0.58;
	if (selected) outline.rgb = vec3(0.85, 1.0, 1.0);
	float border = smoothstep(-width - aa, -width + aa, dist);
	COLOR.rgb = mix(COLOR.rgb, outline.rgb, border * outline.a);
	COLOR.a *= 1.0 - smoothstep(-aa, aa, dist);
}
