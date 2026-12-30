shader_type spatial;
// Procedural measurement grid for the test ground.
// Minor lines every 1 m, major lines every 10 m, world axes highlighted
// (X = red, Z = blue). No textures needed, so it is cheap on mobile and
// gives an exact sense of scale when evaluating the character.

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_color : source_color = vec3(0.34, 0.35, 0.37);
uniform vec3 minor_line_color : source_color = vec3(0.26, 0.27, 0.29);
uniform vec3 major_line_color : source_color = vec3(0.18, 0.19, 0.2);
uniform vec3 axis_x_color : source_color = vec3(0.75, 0.2, 0.2);
uniform vec3 axis_z_color : source_color = vec3(0.2, 0.35, 0.8);
uniform float minor_spacing = 1.0;
uniform float major_spacing = 10.0;
uniform float line_width = 1.2;
uniform float fade_distance = 250.0;
uniform float surface_roughness : hint_range(0.0, 1.0) = 0.85;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 coord, float spacing, float width) {
	vec2 c = coord / spacing;
	vec2 d = fwidth(c);
	vec2 g = abs(fract(c - 0.5) - 0.5) / max(d, vec2(1e-5));
	return 1.0 - clamp(min(g.x, g.y) / width, 0.0, 1.0);
}

void fragment() {
	vec2 p = world_pos.xz;
	float dist = length(world_pos - (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	float fade = 1.0 - smoothstep(fade_distance * 0.4, fade_distance, dist);

	vec3 col = base_color;
	col = mix(col, minor_line_color, grid_line(p, minor_spacing, line_width) * fade * 0.8);
	col = mix(col, major_line_color, grid_line(p, major_spacing, line_width * 1.5) * fade);

	vec2 aw = fwidth(p) * 2.0;
	float ax = 1.0 - clamp(abs(p.y) / max(aw.y, 1e-5), 0.0, 1.0); // X axis (z == 0)
	float az = 1.0 - clamp(abs(p.x) / max(aw.x, 1e-5), 0.0, 1.0); // Z axis (x == 0)
	col = mix(col, axis_x_color, ax * fade);
	col = mix(col, axis_z_color, az * fade);

	ALBEDO = col;
	ROUGHNESS = surface_roughness;
	METALLIC = 0.0;
}
