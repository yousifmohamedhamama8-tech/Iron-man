shader_type spatial;
// Mobile-optimized animated ion/plasma thruster jet cone shader.
// Renders white-cyan core fading into electric blue plasma with flicker & Fresnel fade.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec4 core_color : source_color = vec4(0.85, 0.98, 1.0, 1.0);
uniform vec4 outer_color : source_color = vec4(0.15, 0.72, 1.0, 1.0);
uniform vec4 heat_color : source_color = vec4(1.0, 0.65, 0.25, 1.0);
uniform float intensity : hint_range(0.0, 2.5) = 1.0;
uniform float scroll_speed = 18.0;
uniform float heat_mix : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	float v = clamp(UV.y, 0.0, 1.0);
	// Tip fade at v=1, nozzle brightness at v=0
	float length_fade = pow(max(1.0 - v, 0.0), 1.35);
	float n1 = noise(vec2(UV.x * 6.0, UV.y * 8.0 - TIME * scroll_speed));
	float n2 = noise(vec2(UV.x * 12.0 + 3.1, UV.y * 14.0 - TIME * scroll_speed * 1.45));
	float flicker = 0.72 + 0.38 * (n1 * 0.65 + n2 * 0.35);
	float fres = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.65);

	vec3 edge_col = mix(outer_color.rgb, heat_color.rgb, heat_mix * smoothstep(0.2, 0.85, v));
	vec3 col = mix(edge_col, core_color.rgb, smoothstep(0.45, 0.0, v) * 0.85 + fres * 0.35);
	float alpha = clamp(length_fade * flicker * (0.45 + 0.55 * fres) * intensity, 0.0, 1.0);
	ALBEDO = col * (1.2 + intensity * 1.8) * flicker;
	ALPHA = alpha;
}
