shader_type canvas_item;
render_mode unshaded;

uniform float level : hint_range(0, 1) = 0.0;
uniform float target : hint_range(0, 1) = 0.7;
uniform float trail : hint_range(0, 1) = 0.0;

void fragment() {
	float height = 1.0 - UV.y;
	float x = abs(UV.x - 0.5) * 2.0;
	// Fifty slanted cells. The fill and threshold stay horizontal.
	float cell = fract(height * 50.0 - (UV.x - 0.5) * 0.28);
	float mask = smoothstep(0.035, 0.135, min(cell, 1.0 - cell));
	float edge = 1.0 - smoothstep(0.72, 0.8, x);
	vec3 base = vec3(0.028, 0.055, 0.07);
	vec3 empty = height > target ? vec3(0.23, 0.32, 0.21) : vec3(0.145, 0.202, 0.21);
	vec3 warm = mix(vec3(1.0, 0.38, 0.29), vec3(1.0, 0.87, 0.43), height);
	vec3 lime = mix(vec3(0.32, 0.87, 0.60), vec3(0.88, 1.0, 0.38), height);
	vec3 lit = level > target ? lime : warm;
	float on = step(height, level);
	float loss = step(height, trail) * (1.0 - on);
	vec3 light = lit * on + vec3(1.0, 0.18, 0.18) * loss;
	vec3 cell_color = empty * (1.0 - on - loss) + light * (1.0 - 0.23 * x * x);
	vec3 color = mix(base, cell_color, mask * edge) + light * 0.12;
	// A bright cap keeps small changes visible even between cells.
	float tip = abs(height - level) * 550.0;
	float shine = 1.0 - smoothstep(0.5, 2.0, tip);
	if (level > 0.0) {
		color += lit * 0.22 * (1.0 - smoothstep(0.0, 12.0, tip));
		color = mix(color, vec3(1.0, 1.0, 0.94), shine);
	}
	COLOR = vec4(color, 1.0);
}
