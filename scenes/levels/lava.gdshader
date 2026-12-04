shader_type spatial;
// Lava procedural de prototipo: manchas que fluyen y brillan (sin texturas).
// Aquí: sustituir por el shader/texturas finales de lava + partículas de brasas.

uniform vec4 color_hot : source_color = vec4(1.0, 0.78, 0.25, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.35, 0.05, 1.0);
uniform vec4 color_dark : source_color = vec4(0.35, 0.05, 0.02, 1.0);
uniform float flow_speed = 0.12;
uniform float pattern_scale = 0.28;
uniform float emission_strength = 2.6;

varying vec2 world_xz;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		value += amplitude * noise(p);
		p *= 2.03;
		amplitude *= 0.5;
	}
	return value;
}

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float t = TIME * flow_speed;
	vec2 p = world_xz * pattern_scale;
	float n1 = fbm(p + vec2(t, t * 0.6));
	float n2 = fbm(p * 1.9 - vec2(t * 0.7, t));
	float heat = clamp(n1 * 0.65 + n2 * 0.45, 0.0, 1.0);
	vec3 col = mix(color_dark.rgb, color_mid.rgb, smoothstep(0.30, 0.55, heat));
	col = mix(col, color_hot.rgb, smoothstep(0.58, 0.80, heat));
	ALBEDO = col;
	ROUGHNESS = 0.55;
	EMISSION = col * emission_strength * (0.35 + heat);
}
