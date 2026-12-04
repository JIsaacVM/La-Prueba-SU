shader_type canvas_item;
// Transición "estrella negra": todo es negro salvo el interior de una estrella de 5 puntas.
// radius grande = pantalla visible; radius 0 = pantalla cubierta de negro.
// Borde rosa brillante estilo Steven Universe.

uniform float radius : hint_range(0.0, 4.0) = 4.0;
uniform float rotation = 0.0;
uniform float aspect = 1.7777;
uniform vec4 cover_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.55, 0.8, 1.0);
uniform float rim_width = 0.025;

// Distancia con signo a una estrella de 5 puntas (Inigo Quilez, licencia MIT).
float sd_star5(vec2 p, float r, float rf) {
	const vec2 k1 = vec2(0.809016994375, -0.587785252292);
	const vec2 k2 = vec2(-0.809016994375, -0.587785252292);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = rf * vec2(-k1.y, k1.x) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

void fragment() {
	if (radius <= 0.001) {
		COLOR = cover_color;
	} else {
		vec2 p = (UV - vec2(0.5)) * vec2(aspect, 1.0);
		p.y = -p.y; // la punta de la estrella hacia arriba
		float c = cos(rotation);
		float s = sin(rotation);
		p = mat2(vec2(c, -s), vec2(s, c)) * p;
		float d = sd_star5(p, radius, 0.5);
		float aa = fwidth(d) + 0.001;
		float outside = smoothstep(-aa, aa, d);
		float rim = 1.0 - smoothstep(0.0, rim_width + aa, abs(d));
		vec4 col = mix(vec4(cover_color.rgb, 0.0), cover_color, outside);
		col = mix(col, rim_color, rim * rim_color.a);
		col.a = max(outside * cover_color.a, rim * rim_color.a);
		COLOR = col;
	}
}
