shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// 2026 次世代写实物理粒子着色器（VFX v4.0）：
// 统一 blend_mix 管线：同时支持黑体冷却金属火星、深度软体积暗黑烟尘与尖锐暗金属/晶棱碎片！
// 彻底告别飘在暗黑 PBR 场景上的廉价荧光白球！

uniform int shape_mode : hint_range(0, 3) = 0;
uniform sampler2D cloud_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec4 tint_color : source_color = vec4(1.0, 0.72, 0.32, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.86, 1.0);
uniform float hdr_boost : hint_range(0.4, 4.0) = 1.85;
uniform bool billboard_camera = true;
uniform float soft_depth : hint_range(0.05, 2.5) = 0.48;

void vertex() {
	if (billboard_camera) {
		vec3 scale_vec = vec3(
			length(MODEL_MATRIX[0].xyz),
			length(MODEL_MATRIX[1].xyz),
			length(MODEL_MATRIX[2].xyz)
		);
		mat4 bb = mat4(
			INV_VIEW_MATRIX[0] * scale_vec.x,
			INV_VIEW_MATRIX[1] * scale_vec.y,
			INV_VIEW_MATRIX[2] * scale_vec.z,
			MODEL_MATRIX[3]
		);
		MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);

	// Depth-soft blend for volumetric dust/smoke and large flares
	float d_fade = 1.0;
	if (shape_mode == 2 || soft_depth > 0.25) {
		float raw_depth = texture(depth_tex, SCREEN_UV).r;
		vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
		vp.xyz /= vp.w;
		float depth_diff = max(0.0, (-vp.z) - (-VERTEX.z));
		d_fade = clamp(depth_diff / max(soft_depth, 0.05), 0.0, 1.0);
	}

	if (shape_mode == 0) {
		// 0: Crisp incandescent ember mote / anamorphic spark star
		float halo = exp(-r * r * 11.0) * 0.75;
		float cross_h = exp(-abs(p.y) * 24.0) * exp(-abs(p.x) * 3.2) * 0.42;
		float cross_v = exp(-abs(p.x) * 24.0) * exp(-abs(p.y) * 4.5) * 0.28;
		float mask = clamp(halo + cross_h + cross_v, 0.0, 1.0) * smoothstep(1.0, 0.60, r);
		if (mask < 0.015) {
			discard;
		}
		float core = exp(-r * r * 30.0);
		vec3 c = mix(COLOR.rgb * tint_color.rgb, core_color.rgb, clamp(core * 0.80, 0.0, 1.0));
		ALBEDO = c * hdr_boost;
		ALPHA = clamp(mask * COLOR.a * tint_color.a * d_fade, 0.0, 0.95);
	} else if (shape_mode == 1) {
		// 1: Velocity-stretched incandescent forged-steel spark (blackbody cooling via COLOR.a)
		float rx = abs(p.x) * 4.2;
		float ry = abs(p.y + 0.06) * 1.08;
		float d = length(vec2(rx, ry));
		float streak = exp(-d * d * 7.5) * smoothstep(1.0, 0.14, abs(p.y)) * smoothstep(0.50, 0.02, abs(p.x));
		if (streak < 0.015) {
			discard;
		}
		float core = exp(-d * d * 28.0);
		// As spark ages (COLOR.a drops), it cools from white-gold -> rich ember -> dark burnt orange
		float life_heat = clamp(COLOR.a, 0.0, 1.0);
		vec3 cool_ember = tint_color.rgb * 0.55;
		vec3 mid_spark = tint_color.rgb * 1.15;
		vec3 base_c = mix(cool_ember, mid_spark, life_heat);
		vec3 final_c = mix(base_c, core_color.rgb, clamp(core * (0.45 + 0.55 * life_heat), 0.0, 1.0));
		ALBEDO = final_c * hdr_boost;
		ALPHA = clamp(streak * life_heat * tint_color.a * 0.96, 0.0, 1.0);
	} else if (shape_mode == 2) {
		// 2: Dark-fantasy volumetric impact smoke / ash cloud with lit elemental underbelly (NO white fog balls!)
		if (r > 1.0) {
			discard;
		}
		vec4 cld = texture(cloud_tex, UV * 1.15 + vec2(TIME * 0.08, -TIME * 0.12));
		float puff = cld.a * smoothstep(1.0, 0.22, r);
		if (puff < 0.02) {
			discard;
		}
		// Pseudo-3D directional smoke shading: dark charcoal top, softly underlit by elemental tint at bottom
		float underlit = smoothstep(0.4, -0.75, p.y) * (0.35 + 0.65 * cld.r);
		vec3 charcoal = vec3(0.032, 0.035, 0.048);
		vec3 ash_mid = vec3(0.11, 0.12, 0.15);
		vec3 lit_belly = tint_color.rgb * (0.38 * hdr_boost);
		vec3 col = mix(charcoal, ash_mid, cld.r * 0.65);
		col += lit_belly * underlit * 0.65;
		ALBEDO = col;
		ALPHA = clamp(puff * COLOR.a * tint_color.a * d_fade * 0.76, 0.0, 0.82);
	} else {
		// 3: Sharp dark metallic / crystalline debris shard with hot edge glint
		float diamond = abs(p.x) * 1.42 + abs(p.y) * 0.94;
		float shard = smoothstep(0.88, 0.74, diamond);
		if (shard < 0.02) {
			discard;
		}
		float edge_glint = smoothstep(0.11, 0.015, abs(diamond - 0.78));
		vec3 dark_body = mix(vec3(0.06, 0.065, 0.09), tint_color.rgb * 0.45, 0.55);
		vec3 rim_c = mix(tint_color.rgb, core_color.rgb, 0.55) * hdr_boost;
		ALBEDO = mix(dark_body, rim_c, clamp(edge_glint * 0.92 + smoothstep(0.32, 0.0, diamond) * 0.35, 0.0, 1.0));
		ALPHA = clamp(shard * COLOR.a * tint_color.a * 0.94, 0.0, 1.0);
	}
}
