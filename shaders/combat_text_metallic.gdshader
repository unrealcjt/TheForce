shader_type canvas_item;
// 暗黑古典奇幻金属质感文字着色器（CombatTextMetallic）：
// 仅对字形主体（高亮度 fill pass）施加三段竖向金属/炼金渐变与斜向流光扫过，
// 完整保留暗色细描边与柔和投影，彻底告别廉价纯色描边字！

uniform vec4 top_color : source_color = vec4(1.0, 0.97, 0.88, 1.0);
uniform vec4 mid_color : source_color = vec4(0.86, 0.72, 0.42, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.52, 0.36, 0.16, 1.0);
uniform vec4 sheen_color : source_color = vec4(1.0, 0.99, 0.94, 1.0);
uniform vec2 label_size = vec2(140.0, 36.0);
uniform float sheen_progress : hint_range(-0.6, 1.8) = -0.5;
uniform float sheen_strength : hint_range(0.0, 1.2) = 0.55;

varying vec2 v_norm;

void vertex() {
	v_norm = VERTEX / max(label_size, vec2(1.0, 1.0));
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float lum = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	// 仅主体字形渲染通道为纯白（lum > 0.7），描边与阴影通道为极暗炭黑（lum < 0.15）
	float is_fill = smoothstep(0.28, 0.68, lum);

	float vy = clamp(v_norm.y, 0.0, 1.0);
	vec3 grad_upper = mix(top_color.rgb, mid_color.rgb, smoothstep(0.10, 0.54, vy));
	vec3 grad_rgb = mix(grad_upper, bottom_color.rgb, smoothstep(0.50, 0.92, vy));

	// 斜向精细金属高光扫过（起手弹出瞬间掠过字面）
	float diag = v_norm.x * 0.82 + v_norm.y * 0.28;
	float sheen_band = exp(-pow((diag - sheen_progress) / 0.11, 2.0)) * sheen_strength;
	vec3 fill_rgb = mix(grad_rgb, sheen_color.rgb, clamp(sheen_band, 0.0, 0.85));

	vec3 final_rgb = mix(COLOR.rgb, fill_rgb, is_fill);
	COLOR = vec4(final_rgb, tex.a * COLOR.a);
}
