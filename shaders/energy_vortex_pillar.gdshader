shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 精修次世代体积能量束 / 螺旋等离子流着色器：
// 拉开暗部负空间与流丝高光对比，呈现丝绸般流动的精致元素质感，绝不白茫茫过曝！
uniform vec4 primary_color : source_color = vec4(0.56, 0.24, 0.96, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.24, 0.92, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 4.0) = 1.55;
uniform float scroll_speed : hint_range(-8.0, 8.0) = 2.4;
uniform float twist_amount : hint_range(-8.0, 8.0) = 2.6;
uniform float noise_scale : hint_range(1.0, 16.0) = 5.5;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.4;
uniform float edge_fade_v : hint_range(0.0, 0.5) = 0.24;
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.55;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.05 + vec2(13.7, 7.3);
		a *= 0.48;
	}
	return v;
}

void fragment() {
	float t = TIME * scroll_speed;
	vec2 uv_a = vec2(UV.x * noise_scale + UV.y * twist_amount, UV.y * noise_scale * 0.65 - t);
	vec2 uv_b = vec2(UV.x * noise_scale * 1.4 - UV.y * twist_amount * 0.7, UV.y * noise_scale * 0.9 - t * 1.35);

	float n1 = fbm(uv_a);
	float n2 = fbm(uv_b);
	// 拉高阈值留出深邃负空间，让能量流丝根根分明
	float plasma = smoothstep(0.40, 0.92, n1 * 0.60 + n2 * 0.55);
	float streaks = pow(0.5 + 0.5 * sin(UV.x * 31.4159 + n1 * 4.2 + UV.y * twist_amount * 3.14), 5.0);

	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(1.0 - ndv, fresnel_power);
	float v_fade = 1.0;
	if (edge_fade_v > 0.001) {
		v_fade = smoothstep(0.0, edge_fade_v, UV.y) * smoothstep(1.0, 1.0 - edge_fade_v, UV.y);
	}

	float energy = (plasma * 0.68 + streaks * 0.52 + fresnel * 0.45) * v_fade;
	if (energy < 0.015) {
		discard;
	}
	vec3 col = mix(primary_color.rgb, secondary_color.rgb, clamp(n2 * 0.85 + fresnel * 0.35, 0.0, 1.0));
	col += vec3(0.95, 0.93, 0.90) * smoothstep(0.85, 1.35, energy) * 0.30;

	ALBEDO = col * intensity;
	ALPHA = clamp(energy * alpha_scale, 0.0, 0.76);
}
