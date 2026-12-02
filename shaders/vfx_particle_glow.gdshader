shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 精修次世代 GPU 粒子发光着色器（锐利纤细火星 + 细腻星点 + 高对比等离子，杜绝泛白光团！）：
uniform int shape_mode : hint_range(0, 3) = 0;
uniform vec4 tint_color : source_color = vec4(1.0, 0.85, 0.45, 1.0);
uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.88, 1.0);
uniform float hdr_boost : hint_range(0.4, 4.0) = 1.65;
uniform bool billboard_camera = true;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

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
	float mask = 0.0;
	float core = 0.0;

	if (shape_mode == 0) {
		// 0: 精致针尖星芒光点（紧凑高对比，外晕克制）
		float halo = exp(-r * r * 8.5) * 0.72;
		float star_x = exp(-abs(p.y) * 20.0) * exp(-abs(p.x) * 3.8) * 0.45;
		float star_y = exp(-abs(p.x) * 20.0) * exp(-abs(p.y) * 3.8) * 0.45;
		mask = clamp(halo + star_x + star_y, 0.0, 1.0) * smoothstep(1.0, 0.65, r);
		core = exp(-r * r * 26.0);
	} else if (shape_mode == 1) {
		// 1: 极细锐利金属火星拉丝（尖端微亮、色相饱满）
		float rx = abs(p.x) * 3.6;
		float ry = abs(p.y + 0.08) * 1.12;
		float d = length(vec2(rx, ry));
		float streak = exp(-d * d * 6.5) * smoothstep(1.0, 0.20, abs(p.y)) * smoothstep(0.55, 0.04, abs(p.x));
		mask = clamp(streak * 1.25, 0.0, 1.0);
		core = exp(-d * d * 24.0);
	} else if (shape_mode == 2) {
		// 2: 低饱和薄雾等离子云（留白通透）
		float n = noise2(p * 2.8 + vec2(TIME * 0.7, -TIME * 0.5));
		float n2 = noise2(p * 5.6 - vec2(TIME * 1.0, TIME * 0.4));
		float fbm = smoothstep(0.32, 0.88, n * 0.62 + n2 * 0.38);
		float radial = smoothstep(1.0, 0.25, r);
		mask = clamp(radial * fbm * 0.55, 0.0, 0.62);
		core = smoothstep(0.40, 0.0, r) * fbm * 0.45;
	} else {
		// 3: 精细晶棱菱钻碎片（锐利棱线高光）
		float diamond = abs(p.x) * 1.35 + abs(p.y) * 0.96;
		float shard = smoothstep(0.90, 0.76, diamond) * 0.72;
		float edge_glint = smoothstep(0.10, 0.015, abs(diamond - 0.80)) * 0.85;
		mask = clamp(shard + edge_glint, 0.0, 0.92);
		core = smoothstep(0.38, 0.0, diamond) * 0.55 + edge_glint * 0.45;
	}

	if (mask < 0.01) {
		discard;
	}

	vec3 base_c = COLOR.rgb * tint_color.rgb;
	vec3 final_c = mix(base_c, core_color.rgb, clamp(core * 0.62, 0.0, 1.0));
	ALBEDO = final_c * hdr_boost;
	ALPHA = clamp(mask * COLOR.a * tint_color.a * 0.82, 0.0, 0.90);
}
