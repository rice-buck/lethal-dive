class_name Shaders
extends RefCounted
## All custom shaders, as code strings, compiled once and cached.
## Material helpers return fresh ShaderMaterials (cheap) sharing the cached Shader.

static var _cache: Dictionary = {}

const CAUSTIC_FN := """
float caustic_layer(vec2 uv, float t) {
	vec2 p = mod(uv * 6.28318, 6.28318) - 250.0;
	vec2 i = p;
	float c = 1.0;
	float inten = 0.005;
	for (int n = 0; n < 4; n++) {
		float tt = t * (1.0 - (3.5 / float(n + 1)));
		i = p + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
		c += 1.0 / length(vec2(p.x / (sin(i.x + tt) / inten), p.y / (cos(i.y + tt) / inten)));
	}
	c /= 4.0;
	c = 1.17 - pow(c, 1.4);
	return pow(abs(c), 8.0);
}
float caustics(vec3 wp, float scale) {
	float t = TIME * 0.55;
	float c = caustic_layer(wp.xz * scale, t) + caustic_layer(wp.xz * scale * 1.37 + vec2(3.1, 1.7), t * 0.8);
	float under = clamp(-wp.y * 0.5, 0.0, 1.0);
	return min(c, 2.0) * under * exp(wp.y / 45.0);
}
"""


static func _shader(key: String, code: String) -> Shader:
	if _cache.has(key):
		return _cache[key]
	var s := Shader.new()
	s.code = code
	_cache[key] = s
	return s


static func _mat(key: String, code: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader(key, code)
	return m


# ------------------------------------------------------------------ reef surfaces (terrain, rock, coral)

static func reef(albedo: Color = Color.WHITE, roughness: float = 0.9, caustic: float = 0.55, sway: float = 0.0,
		sway_speed: float = 1.2, ripples: float = 0.0, emission: float = 0.0, cull_back: bool = true) -> ShaderMaterial:
	var key := "reef_cb" if cull_back else "reef_cd"
	var m := _mat(key, """
shader_type spatial;
render_mode %s;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 0.9;
uniform float caustic_strength = 0.55;
uniform float caustic_scale = 0.09;
uniform float sway = 0.0;
uniform float sway_speed = 1.2;
uniform float ripples = 0.0;
uniform float emission_strength = 0.0;
varying vec3 wpos;
varying vec3 wnorm;
%s
void vertex() {
	if (sway > 0.0) {
		vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float ph = origin.x * 0.37 + origin.z * 0.23;
		float h = max(VERTEX.y, 0.0);
		VERTEX.x += sin(TIME * sway_speed + ph) * sway * h * h;
		VERTEX.z += cos(TIME * sway_speed * 0.83 + ph * 1.3) * sway * 0.7 * h * h;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 base = albedo.rgb * COLOR.rgb;
	if (ripples > 0.0) {
		float r = sin(wpos.x * 2.3 + sin(wpos.z * 0.37) * 2.2 + sin(wpos.z * 1.7) * 0.4) * 0.5 + 0.5;
		base *= 1.0 - ripples * r * r;
	}
	ALBEDO = base;
	ROUGHNESS = roughness;
	float up = clamp(wnorm.y * 0.8 + 0.25, 0.0, 1.0);
	EMISSION = base * caustics(wpos, caustic_scale) * caustic_strength * up + base * emission_strength;
}
""" % ["cull_back" if cull_back else "cull_disabled", CAUSTIC_FN])
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("roughness", roughness)
	m.set_shader_parameter("caustic_strength", caustic)
	m.set_shader_parameter("sway", sway)
	m.set_shader_parameter("sway_speed", sway_speed)
	m.set_shader_parameter("ripples", ripples)
	m.set_shader_parameter("emission_strength", emission)
	return m


# ------------------------------------------------------------------ ocean surface

static func water() -> ShaderMaterial:
	return _mat("water", """
shader_type spatial;
render_mode cull_disabled, depth_draw_always, specular_schlick_ggx;
uniform vec3 deep_color : source_color = vec3(0.02, 0.17, 0.25);
uniform vec3 shallow_color : source_color = vec3(0.05, 0.42, 0.5);
uniform vec3 under_color : source_color = vec3(0.5, 0.82, 0.88);
uniform float wave_height = 0.25;
varying vec3 wp;
float h2(vec2 p, vec2 d, float f, float s, float t) { return sin(dot(p, normalize(d)) * f + t * s); }
float big_waves(vec2 p, float t) {
	return h2(p, vec2(1.0, 0.3), 0.16, 1.0, t) * 0.55 + h2(p, vec2(-0.4, 1.0), 0.23, 1.4, t) * 0.35;
}
float small_waves(vec2 p, float t) {
	return h2(p, vec2(0.7, -0.8), 0.6, 2.4, t) * 0.12 + h2(p, vec2(-1.0, -0.2), 1.3, 3.3, t) * 0.06
		+ h2(p, vec2(0.2, 1.0), 2.7, 4.1, t) * 0.03;
}
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += big_waves(w.xz, TIME) * wave_height;
	wp = w;
}
void fragment() {
	float e = 0.15;
	float t = TIME;
	float h = big_waves(wp.xz, t) * wave_height + small_waves(wp.xz, t) * wave_height;
	float hx = big_waves(wp.xz + vec2(e, 0.0), t) * wave_height + small_waves(wp.xz + vec2(e, 0.0), t) * wave_height;
	float hz = big_waves(wp.xz + vec2(0.0, e), t) * wave_height + small_waves(wp.xz + vec2(0.0, e), t) * wave_height;
	vec3 nw = normalize(vec3(h - hx, e, h - hz));
	vec3 nv = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	if (FRONT_FACING) {
		NORMAL = nv;
		float fres = pow(1.0 - clamp(dot(nv, VIEW), 0.0, 1.0), 4.0);
		float crest = smoothstep(0.18, 0.32, h);
		vec3 col = mix(shallow_color, deep_color, 0.45);
		col = mix(col, vec3(0.62, 0.8, 0.9), fres * 0.55);
		col = mix(col, vec3(0.85, 0.95, 1.0), crest * 0.25);
		ALBEDO = col;
		ALPHA = mix(0.8, 0.97, fres);
		ROUGHNESS = 0.04;
		SPECULAR = 0.9;
	} else {
		NORMAL = -nv;
		float sparkle = pow(max(nw.y, 0.0), 30.0);
		ALBEDO = under_color;
		EMISSION = under_color * (0.45 + sparkle * 0.4);
		ALPHA = 0.7;
		ROUGHNESS = 0.2;
	}
}
""")


# ------------------------------------------------------------------ creatures

static func shark() -> ShaderMaterial:
	return _mat("shark", """
shader_type spatial;
uniform vec3 back_color : source_color = vec3(0.33, 0.39, 0.45);
uniform vec3 belly_color : source_color = vec3(0.9, 0.9, 0.87);
uniform float phase = 0.0;
uniform float amp = 0.12;
uniform float body_len = 3.4;
varying float ly;
varying vec3 wpos;
%s
void vertex() {
	ly = VERTEX.y;
	float t = clamp((VERTEX.z + body_len * 0.12) / (body_len * 0.62), 0.0, 1.0);
	VERTEX.x += sin(phase - VERTEX.z * 1.9) * amp * t * t;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 base = mix(belly_color, back_color, smoothstep(-0.14, 0.05, ly)) * COLOR.rgb;
	ALBEDO = base;
	ROUGHNESS = 0.5;
	SPECULAR = 0.45;
	EMISSION = base * caustics(wpos, 0.09) * 0.35 * step(0.0, ly);
}
""" % CAUSTIC_FN)


static func fish() -> ShaderMaterial:
	return _mat("fish", """
shader_type spatial;
uniform float wiggle = 0.045;
void vertex() {
	float ph = INSTANCE_CUSTOM.x * 6.2831;
	float spd = 9.0 + INSTANCE_CUSTOM.y * 9.0;
	float t = clamp(VERTEX.z * 3.5 + 0.35, 0.0, 1.0);
	VERTEX.x += sin(TIME * spd + ph - VERTEX.z * 14.0) * wiggle * t;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.35;
	SPECULAR = 0.65;
}
""")


static func ray_wings() -> ShaderMaterial:
	return _mat("ray", """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 top_color : source_color = vec3(0.16, 0.18, 0.22);
uniform vec3 under_color : source_color = vec3(0.85, 0.85, 0.82);
uniform float span = 1.6;
uniform float flap_speed = 1.4;
varying float ny;
void vertex() {
	float k = pow(abs(VERTEX.x) / span, 1.5);
	float ph = MODEL_MATRIX[3].x * 0.1;
	VERTEX.y += sin(TIME * flap_speed + ph - abs(VERTEX.x) * 0.8) * 0.55 * k;
	ny = NORMAL.y;
}
void fragment() {
	vec3 c = FRONT_FACING ? top_color : under_color;
	ALBEDO = c * COLOR.rgb;
	ROUGHNESS = 0.6;
}
""")


static func kelp() -> ShaderMaterial:
	return _mat("kelp", """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base_color : source_color = vec3(0.16, 0.22, 0.06);
uniform vec3 tip_color : source_color = vec3(0.5, 0.55, 0.16);
uniform float height = 12.0;
varying float hy;
void vertex() {
	hy = VERTEX.y;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float ph = origin.x * 0.21 + origin.z * 0.17;
	float k = clamp(VERTEX.y / height, 0.0, 1.5);
	VERTEX.x += sin(TIME * 0.55 + ph + VERTEX.y * 0.2) * 0.9 * k * k + sin(TIME * 1.4 + ph * 2.0 + VERTEX.y * 0.6) * 0.06 * k;
	VERTEX.z += cos(TIME * 0.42 + ph * 1.7 + VERTEX.y * 0.17) * 0.6 * k * k;
}
void fragment() {
	float k = clamp(hy / height, 0.0, 1.0);
	ALBEDO = mix(base_color, tip_color, k) * COLOR.rgb;
	ROUGHNESS = 0.65;
	BACKLIGHT = vec3(0.3, 0.38, 0.1);
}
""")


static func jelly(tint: Color) -> ShaderMaterial:
	var m := _mat("jelly", """
shader_type spatial;
render_mode blend_add, cull_disabled, depth_draw_never, shadows_disabled, unshaded;
uniform vec4 tint : source_color = vec4(0.9, 0.4, 1.0, 1.0);
uniform float pulse_speed = 1.6;
varying float ly;
void vertex() {
	ly = VERTEX.y;
	float p = sin(TIME * pulse_speed + MODEL_MATRIX[3].x) * 0.5 + 0.5;
	VERTEX.xz *= 1.0 - p * 0.18 * smoothstep(-0.1, 0.25, VERTEX.y);
	VERTEX.y *= 1.0 + p * 0.12;
}
void fragment() {
	float f = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.5);
	ALBEDO = tint.rgb * (0.25 + f * 1.2) * COLOR.rgb;
}
""")
	m.set_shader_parameter("tint", tint)
	return m


# ------------------------------------------------------------------ boat

static func hull() -> ShaderMaterial:
	return _mat("hull", """
shader_type spatial;
uniform vec3 bottom_color : source_color = vec3(0.5, 0.11, 0.09);
uniform vec3 stripe_color : source_color = vec3(0.92, 0.92, 0.9);
uniform vec3 side_color : source_color = vec3(0.07, 0.24, 0.36);
uniform vec3 rail_color : source_color = vec3(0.93, 0.93, 0.9);
varying vec3 lp;
varying vec3 wp;
%s
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() { lp = VERTEX; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 c = side_color;
	if (lp.y < -0.12) { c = bottom_color; }
	else if (lp.y < 0.06) { c = stripe_color; }
	else if (lp.y > 1.22 && lp.y < 1.34) { c = rail_color; }
	else if (lp.y >= 1.34) { c = rail_color * 0.97; }
	float grime = hash(floor(lp.xz * vec2(3.0, 1.5) + floor(lp.y * 4.0))) * 0.08;
	float streak = smoothstep(0.95, 1.0, sin(lp.z * 9.0 + hash(vec2(floor(lp.z * 9.0 / 6.28), 1.0)) * 5.0)) * (1.0 - smoothstep(0.2, 1.2, lp.y)) * 0.18;
	c *= 1.0 - grime - streak * step(0.06, lp.y);
	ALBEDO = c;
	ROUGHNESS = lp.y < 0.0 ? 0.75 : 0.45;
	EMISSION = c * caustics(wp, 0.12) * 0.4;
}
""" % CAUSTIC_FN)


static func planks(wood: Color = Color(0.56, 0.41, 0.26)) -> ShaderMaterial:
	var m := _mat("planks", """
shader_type spatial;
uniform vec3 wood : source_color = vec3(0.56, 0.41, 0.26);
uniform float plank_width = 0.22;
uniform float plank_length = 2.4;
varying vec3 wp;
float hash(float n) { return fract(sin(n) * 43758.5453); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float pid = floor(wp.x / plank_width);
	float off = hash(pid) * 3.0;
	float seg = floor((wp.z + off) / plank_length);
	float v = hash(pid * 7.13 + seg * 3.7);
	float gx = fract(wp.x / plank_width);
	float gz = fract((wp.z + off) / plank_length);
	float gap = smoothstep(0.0, 0.03, gx) * (1.0 - smoothstep(0.97, 1.0, gx)) * smoothstep(0.0, 0.006, gz);
	float grain = sin(wp.z * 38.0 + sin(wp.x * 70.0 + pid) * 0.8) * 0.035;
	ALBEDO = wood * (0.78 + v * 0.32 + grain) * mix(0.35, 1.0, gap);
	ROUGHNESS = 0.8;
}
""")
	m.set_shader_parameter("wood", wood)
	return m


static func flag(color_a: Color, color_b: Color) -> ShaderMaterial:
	var m := _mat("flag", """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 color_a : source_color = vec3(0.9, 0.75, 0.1);
uniform vec3 color_b : source_color = vec3(0.1, 0.15, 0.3);
void vertex() {
	float k = UV.x;
	VERTEX.z += sin(TIME * 5.0 - UV.x * 7.0) * 0.12 * k + sin(TIME * 8.3 - UV.x * 13.0 + UV.y * 3.0) * 0.03 * k;
	VERTEX.y += sin(TIME * 4.0 - UV.x * 5.0) * 0.04 * k;
}
void fragment() {
	float band = step(0.5, fract(UV.y * 1.5));
	float diamond = step(abs(UV.x - 0.45) + abs(UV.y - 0.5), 0.22);
	ALBEDO = mix(mix(color_a, color_b, band), vec3(0.95), diamond);
	ROUGHNESS = 0.9;
}
""")
	m.set_shader_parameter("color_a", color_a)
	m.set_shader_parameter("color_b", color_b)
	return m


# ------------------------------------------------------------------ FX

static func light_shaft() -> ShaderMaterial:
	return _mat("shaft", """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float intensity = 0.22;
uniform vec3 tint : source_color = vec3(0.55, 0.9, 1.0);
uniform float visible_amount = 1.0;
varying vec4 ic;
void vertex() { ic = INSTANCE_CUSTOM; }
void fragment() {
	float edge = sin(UV.x * 3.14159);
	float fall = pow(1.0 - UV.y, 1.8);
	float shimmer = 0.55 + 0.45 * sin(TIME * (0.6 + ic.y) + ic.x * 20.0);
	float d = length(VERTEX);
	float near = smoothstep(1.5, 6.0, d) * (1.0 - smoothstep(35.0, 60.0, d));
	float a = edge * edge * fall * shimmer * intensity * ic.z * visible_amount * near;
	ALBEDO = tint * a;
}
""")


static func scan_wave() -> ShaderMaterial:
	return _mat("scan", """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float fade = 1.0;
uniform vec3 tint : source_color = vec3(0.3, 1.0, 0.6);
void fragment() {
	float f = 1.0 - abs(dot(NORMAL, VIEW));
	ALBEDO = tint * pow(f, 3.0) * fade * 0.9;
}
""")


static func glint() -> ShaderMaterial:
	return _mat("glint", """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
uniform float strength = 0.3;
varying float wy;
void vertex() { wy = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	float pulse = 0.55 + 0.45 * sin(TIME * 2.2 + wy * 3.0);
	float d = length(VERTEX);
	float near = 1.0 - smoothstep(10.0, 26.0, d);
	ALBEDO = vec3(0.6, 0.95, 1.0) * f * pulse * strength * step(wy, 0.0) * near;
}
""")


static func screen_underwater() -> ShaderMaterial:
	return _mat("screen_uw", """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.0;
uniform float hurt = 0.0;
uniform float low_air = 0.0;
uniform vec4 tint : source_color = vec4(0.1, 0.4, 0.5, 1.0);
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 off = vec2(sin(uv.y * 17.0 + TIME * 1.6), cos(uv.x * 13.0 + TIME * 1.25)) * 0.0018 * strength;
	vec3 col = texture(screen_tex, uv + off).rgb;
	float d = distance(uv, vec2(0.5));
	float vig = smoothstep(0.32, 0.85, d);
	col = mix(col, col * tint.rgb * 1.7, 0.1 * strength);
	col *= 1.0 - vig * (0.5 * strength + 0.12);
	float pulse = 0.5 + 0.5 * sin(TIME * 5.0);
	col *= 1.0 - low_air * vig * (0.4 + 0.3 * pulse);
	col = mix(col, vec3(0.55, 0.0, 0.0), hurt * (0.2 + vig * 0.65));
	COLOR = vec4(col, 1.0);
}
""")
