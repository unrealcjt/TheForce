shader_type sky;
// 2026 暗黑奇幻动态天穹着色器 v2.0：
// 针尖高斯圆星海 + 无缝球面投影星云 + 多层银边风暴云 + 残月/星核晕环 + 炼金极光。

uniform vec3 zenith_color : source_color = vec3(0.014, 0.020, 0.048);
uniform vec3 mid_sky_color : source_color = vec3(0.046, 0.058, 0.118);
uniform vec3 horizon_color : source_color = vec3(0.135, 0.132, 0.210);
uniform vec3 ground_color : source_color = vec3(0.015, 0.018, 0.028);

uniform vec3 moon_direction = vec3(-0.38, 0.44, -0.81);
uniform vec3 moon_color : source_color = vec3(0.84, 0.90, 1.0);
uniform float moon_size : hint_range(0.01, 0.14) = 0.042;
uniform float moon_halo_strength : hint_range(0.0, 2.5) = 0.85;
uniform float moon_crescent : hint_range(0.0, 1.0) = 0.35;

uniform float cloud_density : hint_range(0.0, 1.0) = 0.62;
uniform float cloud_speed : hint_range(0.0, 0.2) = 0.018;
uniform vec3 cloud_dark_color : source_color = vec3(0.026, 0.032, 0.062);
uniform vec3 cloud_lit_color : source_color = vec3(0.30, 0.36, 0.54);

uniform float star_density : hint_range(0.0, 1.0) = 0.45;
uniform float nebula_strength : hint_range(0.0, 1.5) = 0.22;
uniform vec3 nebula_color_a : source_color = vec3(0.28, 0.14, 0.52);
uniform vec3 nebula_color_b : source_color = vec3(0.12, 0.42, 0.62);

uniform float aurora_strength : hint_range(0.0, 1.2) = 0.14;
uniform vec3 aurora_color : source_color = vec3(0.36, 0.22, 0.72);
uniform float sky_exposure : hint_range(0.3, 2.2) = 1.02;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.04 + vec2(13.1, 7.7);
		a *= 0.5;
	}
	return v;
}

vec3 star_layer(vec3 dir, float scale, float density, float t) {
	vec3 p = dir * scale;
	vec3 id = floor(p);
	vec3 f = fract(p) - 0.5;
	vec3 rnd = hash33(id);
	float thresh = mix(0.975, 0.84, density);
	if (rnd.x < thresh) {
		return vec3(0.0);
	}
	vec3 center = (rnd - 0.5) * 0.62;
	float d = length(f - center);
	// Pinpoint crisp circular star dot (zero blocky pixels)
	float star = exp(-d * d * 75.0) * smoothstep(thresh, 1.0, rnd.x);
	float twinkle = 0.78 + 0.22 * sin(t * (1.6 + rnd.y * 4.2) + rnd.z * 62.8);
	vec3 scol = mix(vec3(0.76, 0.86, 1.0), vec3(1.0, 0.90, 0.72), rnd.y);
	return scol * star * 1.45 * twinkle;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = dir.y;

	// 1. Deep multi-band atmospheric gradient
	float h_band = pow(1.0 - clamp(abs(y), 0.0, 1.0), 3.6);
	vec3 upper = mix(mid_sky_color, zenith_color, smoothstep(0.05, 0.76, y));
	upper = mix(upper, horizon_color, h_band * 0.85);
	vec3 lower = mix(horizon_color * 0.42, ground_color, smoothstep(0.0, 0.28, -y));
	vec3 col = mix(lower, upper, smoothstep(-0.04, 0.03, y));

	// 2. Moon / Celestial core + forward scattering halo
	vec3 mdir = normalize(moon_direction);
	float mdot = dot(dir, mdir);
	float m_ang = acos(clamp(mdot, -1.0, 1.0));
	float moon_disc = smoothstep(moon_size, moon_size * 0.82, m_ang);
	if (moon_crescent > 0.01 && moon_disc > 0.001) {
		vec3 offset_dir = normalize(mdir + vec3(moon_size * 0.62 * moon_crescent, moon_size * 0.25 * moon_crescent, 0.0));
		float cut_ang = acos(clamp(dot(dir, offset_dir), -1.0, 1.0));
		float cut_disc = smoothstep(moon_size * 0.94, moon_size * 0.78, cut_ang);
		moon_disc = clamp(moon_disc - cut_disc * (0.85 * moon_crescent), 0.0, 1.0);
	}
	float moon_halo = (exp(-m_ang * 6.8) * 0.48 + exp(-m_ang * 2.2) * 0.14) * moon_halo_strength;
	col += moon_color * moon_halo * smoothstep(-0.08, 0.12, y);

	// 3. Seamless dome-projected galactic nebula & pinpoint starfield
	if (y > -0.02) {
		float sky_vis = smoothstep(0.02, 0.26, y);
		vec2 sky_uv = dir.xz / (max(y, 0.0) + 0.42);
		if (nebula_strength > 0.01) {
			float n1 = fbm(sky_uv * 1.15 + vec2(0.0, TIME * 0.002));
			float n2 = fbm(sky_uv * 2.25 - vec2(TIME * 0.003, 1.7) + vec2(n1 * 0.7));
			float band = exp(-pow((dir.x * 0.55 + dir.y * 0.82 - 0.36 - (n1 - 0.5) * 0.42) * 3.2, 2.0));
			vec3 neb = mix(nebula_color_a, nebula_color_b, smoothstep(0.30, 0.72, n2));
			col += neb * band * (0.35 + 0.75 * n2) * nebula_strength * 0.72 * sky_vis;
		}
		if (star_density > 0.01) {
			col += star_layer(dir, 115.0, star_density * 0.85, TIME) * sky_vis;
			col += star_layer(dir, 210.0, star_density * 0.55, TIME) * 0.65 * sky_vis;
		}
		if (aurora_strength > 0.01) {
			float wave = fbm(sky_uv * 1.5 + vec2(TIME * 0.012, -TIME * 0.006));
			float curtain = smoothstep(0.48, 0.84, wave) * exp(-pow((y - 0.28) * 4.5, 2.0));
			col += aurora_color * curtain * aurora_strength * 0.75 * sky_vis;
		}
	}

	col += moon_color * moon_disc * 2.15 * smoothstep(-0.02, 0.08, y);

	// 4. Layered volumetric-feel storm clouds with lunar silver-lining
	if (y > 0.005 && cloud_density > 0.01) {
		vec2 dome_uv = dir.xz / (y + 0.26);
		vec2 drift = vec2(TIME * cloud_speed, TIME * cloud_speed * 0.42);
		float c_base = fbm(dome_uv * 0.68 + drift);
		float c_detail = fbm(dome_uv * 1.85 - drift * 1.35 + vec2(c_base * 0.65));
		float c_shape = c_base * 0.68 + c_detail * 0.32;
		float cov = smoothstep(1.0 - cloud_density * 0.82, 1.02 - cloud_density * 0.22, c_shape);
		cov *= smoothstep(0.01, 0.22, y);

		float edge_thin = smoothstep(0.0, 0.55, cov) * (1.0 - smoothstep(0.45, 0.95, cov));
		float silver = (pow(max(mdot, 0.0), 7.0) * 0.85 + pow(max(mdot, 0.0), 2.0) * 0.22) * (0.45 + 0.95 * edge_thin);
		vec3 c_col = mix(cloud_dark_color, cloud_lit_color, clamp(c_detail * 0.55 + silver, 0.0, 1.0));
		c_col += moon_color * silver * 0.48;
		col = mix(col, c_col, cov * 0.90);
	}

	float haze = pow(1.0 - clamp(abs(y), 0.0, 1.0), 8.5);
	col = mix(col, horizon_color * 0.90, haze * 0.45);

	COLOR = col * sky_exposure;
}
