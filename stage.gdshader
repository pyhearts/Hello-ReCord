shader_type canvas_item;
render_mode unshaded;
uniform vec3 tint : source_color = vec3(0.33,0.51,0.36);
uniform float energy = 1.0;
void fragment(){
	vec2 uv = UV;
	float t = TIME * 0.25;
	float y = uv.y + 0.11*sin(uv.x*5.0+t) - 0.08*cos(uv.x*9.0-t) - 0.1*uv.x;
	float glow = exp(-3.3*length((uv-vec2(0.2,0.44))*vec2(1.25,1.0)));
	vec3 color = vec3(0.033,0.054,0.067) + tint*(glow*0.65 + 0.06);
	float d = abs(y-0.48);
	float line = abs(fract((y+0.55*d*d)*48.0)-0.5);
	float curves = (1.0-smoothstep(0.0,0.08,line))*exp(-6.0*d);
	color += tint*energy*(0.46*curves+0.14*exp(-8.0*d));
	vec2 dot_uv = fract(uv*vec2(80.0,45.0));
	color += vec3(0.065)*step(length(dot_uv-0.5),0.055);
	COLOR=vec4(color,1.0);
}
