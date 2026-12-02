shader_type spatial;
render_mode diffuse_toon, specular_toon;

uniform vec4 albedo_color : source_color = vec4(0.24, 0.26, 0.34, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.08, 0.08, 0.14, 1.0);
uniform vec4 rim_color : source_color = vec4(0.55, 0.65, 0.95, 1.0);
uniform float rim_power : hint_range(1.0, 8.0) = 3.2;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.55;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 5.0) = 0.0;
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.85, 0.65, 1.0);

void fragment() {
	vec3 base_col = mix(albedo_color.rgb, flash_color.rgb, flash_amount);
	ALBEDO = base_col;
	ROUGHNESS = 0.72;
	METALLIC = 0.15;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	vec3 rim = rim_color.rgb * fresnel * rim_strength;
	EMISSION = emission_color.rgb * emission_energy + rim + flash_color.rgb * (flash_amount * 1.15);
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float band = smoothstep(-0.08, 0.02, ndotl) * 0.55 + smoothstep(0.38, 0.48, ndotl) * 0.45;
	vec3 lit = mix(shadow_tint.rgb, ALBEDO, band);
	DIFFUSE_LIGHT += lit * LIGHT_COLOR * ATTENUATION;
}
