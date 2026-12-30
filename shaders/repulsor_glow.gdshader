shader_type spatial;
// Soft additive energy halo/sphere shader for repulsors, charge orbs, projectiles & shockwaves.
render_mode unshaded, blend_add, depth_draw_never, cull_back;

uniform vec4 glow_color : source_color = vec4(0.35, 0.92, 1.0, 1.0);
uniform vec4 hot_color : source_color = vec4(0.92, 0.99, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 5.0) = 1.6;
uniform float pulse_speed = 6.0;
uniform float rim_power = 2.2;

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float core = pow(ndv, rim_power);
	float pulse = 0.9 + 0.1 * sin(TIME * pulse_speed);
	vec3 col = mix(glow_color.rgb, hot_color.rgb, core);
	ALBEDO = col * intensity * pulse;
	ALPHA = clamp((0.25 + 0.75 * core) * min(intensity, 1.0), 0.0, 1.0);
}
