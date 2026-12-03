shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// 2026 次世代空间折射冲击波 / 黑洞引力透镜 / 焦土裂纹冲击贴花着色器：
// mode = 0: 折射空气冲击波壳（弹反/重砸/聚变爆破外环，真实扭曲背景建筑与雨水）
// mode = 1: 黑洞引力透镜事件视界（中心绝对吞光黑核 + 强菲涅尔空间弯折光环）
// mode = 2: 地面焦土裂纹冲击贴花（深炭焦痕 + 冷却熔岩/电离龟裂纹）

uniform int fx_mode : hint_range(0, 2) = 0;
uniform sampler2D voronoi_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec4 primary_color : source_color = vec4(0.95, 0.45, 0.18, 1.0);
uniform vec4 secondary_color : source_color = vec4(1.0, 0.92, 0.72, 1.0);
uniform float distortion_strength : hint_range(0.0, 0.15) = 0.055;
uniform float rim_intensity : hint_range(0.0, 4.0) = 1.65;
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.90;
uniform float progress : hint_range(0.0, 1.0) = 0.35;
uniform float soft_depth : hint_range(0.05, 2.5) = 0.55;

void fragment() {
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vp.xyz /= vp.w;
	float depth_diff = max(0.0, (-vp.z) - (-VERTEX.z));
	float d_fade = clamp(depth_diff / max(soft_depth, 0.001), 0.0, 1.0);

	if (fx_mode == 0) {
		// 0: Realistic kinetic air-shock ripple (turbulent invisible-edged distortion, ZERO soap-bubble rim!)
		float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
		vec4 cn = texture(cloud_tex, UV * 2.4 + vec2(TIME * 1.1, -TIME * 1.4));
		float rim = pow(1.0 - ndv, 2.0);
		// Break up sphere silhouette with turbulence so it reads as kinetic heat/pressure wave, never a glass ball
		float ring_band = smoothstep(0.14, 0.52, rim) * (1.0 - smoothstep(0.68, 0.96, rim)) * (0.45 + 0.85 * cn.r);
		vec2 offset = normalize(NORMAL.xy + vec2(0.0001)) * (ring_band * distortion_strength * alpha_scale);
		vec3 bg = texture(screen_tex, clamp(SCREEN_UV + offset, vec2(0.002), vec2(0.998))).rgb;

		vec3 bg_r = texture(screen_tex, clamp(SCREEN_UV + offset * 1.26, vec2(0.002), vec2(0.998))).rgb;
		vec3 bg_b = texture(screen_tex, clamp(SCREEN_UV + offset * 0.74, vec2(0.002), vec2(0.998))).rgb;
		vec3 chroma_bg = vec3(bg_r.r, bg.g, bg_b.b);

		// Very subtle broken ember shimmer only where turbulence peaks (no continuous circle outline!)
		float edge_glow = ring_band * smoothstep(0.42, 0.92, cn.g) * rim_intensity * 0.34 * alpha_scale;
		vec3 glow_col = mix(primary_color.rgb, secondary_color.rgb, clamp(cn.g, 0.0, 1.0)) * edge_glow;
		float a = clamp((ring_band * 0.88 + edge_glow * 0.35) * d_fade * alpha_scale, 0.0, 0.92);
		if (a < 0.01) {
			discard;
		}
		ALBEDO = chroma_bg + glow_col;
		ALPHA = a;
	} else if (fx_mode == 1) {
		// 1: Interstellar / Elden Ring Gravitational Lensing Black Hole Singularity
		float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
		float r_edge = 1.0 - ndv;
		// Pitch-black light-devouring event horizon core (ndv > 0.64)
		float horizon_core = smoothstep(0.58, 0.72, ndv);
		// Einstein ring gravitational lensing halo (0.20 < ndv < 0.66)
		float lens_zone = smoothstep(0.04, 0.34, ndv) * (1.0 - horizon_core);
		float photon_ring = exp(-pow((ndv - 0.61) * 18.0, 2.0));

		vec4 swirl = texture(cloud_tex, vec2(atan(NORMAL.y, NORMAL.x) * 0.48 + TIME * 0.65, ndv * 2.4 - TIME * 0.45));
		// Tangential + inward gravitational bending of background sky & architecture!
		vec2 rad_dir = normalize(NORMAL.xy + vec2(0.0001));
		vec2 tang_dir = vec2(-rad_dir.y, rad_dir.x);
		vec2 lens_off = (rad_dir * -1.0 + tang_dir * 0.42) * distortion_strength * lens_zone * (1.0 + photon_ring * 1.4);
		vec3 lensed_bg = texture(screen_tex, clamp(SCREEN_UV + lens_off, vec2(0.002), vec2(0.998))).rgb;

		vec3 ring_col = mix(primary_color.rgb, secondary_color.rgb, clamp(photon_ring * 0.75 + swirl.g * 0.45, 0.0, 1.0));
		vec3 col = mix(lensed_bg, vec3(0.005, 0.003, 0.012), horizon_core);
		col += ring_col * (photon_ring * 1.45 + lens_zone * swirl.g * 0.55) * rim_intensity;

		float a = clamp((horizon_core + lens_zone * 0.94 + photon_ring) * alpha_scale, 0.0, 1.0);
		if (a < 0.01) {
			discard;
		}
		ALBEDO = col;
		ALPHA = a;
	} else {
		// 2: Scorched-earth impact crater & glowing cooling fissures decal
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		if (r > 1.0) {
			discard;
		}
		float radial_fade = smoothstep(1.0, 0.18, r);
		vec4 vor = texture(voronoi_tex, UV * 1.85);
		vec4 cld = texture(cloud_tex, UV * 1.6);

		// Expanding radial crack wave front + lingering charred soot crater
		float blast_ring = smoothstep(0.16, 0.02, abs(r - mix(0.18, 0.92, progress))) * (1.0 - progress * 0.85);
		float scorch = radial_fade * (0.48 + 0.52 * cld.r) * (1.0 - smoothstep(0.55, 1.0, progress));
		float cracks = vor.g * smoothstep(0.92, 0.14, r) * (0.35 + 0.65 * (1.0 - progress));
		float heat = clamp(cracks * 1.35 + blast_ring * (0.65 + 0.55 * vor.g), 0.0, 1.0);

		float a = clamp((scorch * 0.62 + heat * 0.92) * alpha_scale, 0.0, 0.92);
		if (a < 0.01) {
			discard;
		}
		vec3 soot = vec3(0.02, 0.02, 0.026);
		vec3 molten = mix(primary_color.rgb, secondary_color.rgb, smoothstep(0.35, 0.92, heat)) * rim_intensity;
		ALBEDO = mix(soot, molten, smoothstep(0.12, 0.68, heat));
		ALPHA = a;
	}
}
