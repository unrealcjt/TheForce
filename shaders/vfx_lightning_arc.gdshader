shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
// 2026 次世代连续分叉高压等离子闪电着色器：
// 驱动 VfxMeshFactory.get_lightning_ribbon_mesh() 三面交叉连续丝带，
// 配合 24fps 频闪骨骼抖动与 vfx_lightning_sheet.png 呈现真实多级分支放电，彻底消灭圆柱拼接感！

uniform sampler2D lightning_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec4 arc_color : source_color = vec4(0.24, 0.78, 1.0, 1.0);
uniform vec4 core_color : source_color = vec4(0.95, 0.98, 1.0, 1.0);
uniform float intensity : hint_range(0.5, 5.0) = 2.6;
uniform float alpha_scale : hint_range(0.0, 1.0) = 1.0;
uniform float seed_offset : hint_range(0.0, 100.0) = 0.0;
uniform float strike_progress : hint_range(0.0, 1.0) = 0.2;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	// 24fps discrete lightning snap-jitter along bolt height (looks genuinely high-voltage!)
	float snap_t = floor(TIME * 24.0) + seed_offset;
	float h_env = sin(UV.y * 3.14159265);
	float jx = (hash11(floor(UV.y * 10.0) + snap_t * 3.1) - 0.5) * 0.72 * h_env;
	float jz = (hash11(floor(UV.y * 10.0) + snap_t * 7.3 + 19.0) - 0.5) * 0.72 * h_env;
	VERTEX.x += jx;
	VERTEX.z += jz;
}

void fragment() {
	// Flip / shift sheet across frames so every bolt looks uniquely forked
	float snap_t = floor(TIME * 22.0) + seed_offset;
	float flip = step(0.5, hash11(snap_t * 1.7)) * 2.0 - 1.0;
	float u = flip > 0.0 ? UV.x : (1.0 - UV.x);
	float v = UV.y;

	// Instant sky-to-ground strike propagation (reaches ground on frame 1-2!)
	float reach = smoothstep(0.0, 0.05, strike_progress + 0.02);
	float head_mask = smoothstep(reach + 0.05, reach - 0.02, v);
	if (head_mask < 0.01) {
		discard;
	}

	vec4 lt = texture(lightning_tex, vec2(u, v + hash11(snap_t) * 0.10));
	float v_env = smoothstep(0.0, 0.08, v) * smoothstep(1.0, 0.96, v);

	// Soft ground contact blend
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vp.xyz /= vp.w;
	float depth_diff = max(0.0, (-vp.z) - (-VERTEX.z));
	float d_fade = clamp(depth_diff / 0.35, 0.25, 1.0);

	float flicker = 0.80 + 0.20 * hash11(snap_t * 5.1);
	// Sharpen core & tighten ozone corona so bolt is razor-crisp high-voltage plasma (never thick white blur)
	float crisp_core = pow(lt.r, 1.45);
	float crisp_inner = pow(lt.g, 1.35);
	float tight_corona = pow(lt.b, 1.85) * 0.62;
	float alpha = clamp((crisp_core + crisp_inner * 0.85 + tight_corona * 0.45), 0.0, 1.0) * v_env * head_mask * d_fade * alpha_scale * flicker;
	if (alpha < 0.015) {
		discard;
	}

	vec3 ozone = arc_color.rgb * (tight_corona * 0.90 + crisp_inner * 1.45);
	vec3 plasma = core_color.rgb * (crisp_core * 2.15 + crisp_inner * 0.35);
	ALBEDO = (ozone + plasma) * intensity * flicker;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
