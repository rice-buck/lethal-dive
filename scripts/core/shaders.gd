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
float caustics(vec3 cw, float scale) {
	float t = TIME * 0.55;
	float c = caustic_layer(cw.xz * scale, t) + caustic_layer(cw.xz * scale * 1.37 + vec2(3.1, 1.7), t * 0.8);
	float under = clamp(-cw.y * 0.5, 0.0, 1.0);
	return min(c, 2.0) * under * exp(cw.y / 45.0);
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
uniform vec3 deep_color : source_color = vec3(0.01, 0.1, 0.18);
uniform vec3 shallow_color : source_color = vec3(0.03, 0.3, 0.4);
uniform vec3 under_color : source_color = vec3(0.5, 0.82, 0.88);
uniform float wave_height = 0.25;
// How far you can see into the water from above (metres for light to fall to ~37%). The reef is
// shallow and clear; the wreck and the Blue Hole are deep, dark and murky: you can't see the bottom.
uniform float clarity = 2.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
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
		// How much water lies between the surface and whatever is behind it.
		float d = texture(depth_tex, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
#else
		vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
#endif
		vec4 vpos = INV_PROJECTION_MATRIX * ndc;
		vpos.xyz /= vpos.w;
		float thick = max(length(vpos.xyz) - length(VERTEX), 0.0);
		float transmit = exp(-thick / max(clarity, 0.05));
		// The body of the water: blue-green in clear water, near black-green in murky water.
		vec3 body = mix(deep_color, shallow_color, clamp(clarity / 10.0, 0.0, 1.0) * 0.8 + 0.15);
		vec3 col = mix(body, vec3(0.45, 0.62, 0.75), fres * 0.5);
		col = mix(col, vec3(0.85, 0.95, 1.0), crest * 0.2);
		ALBEDO = col;
		ALPHA = clamp(mix(1.0 - transmit * 0.92, 1.0, fres * 0.7), 0.0, 1.0);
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


## In-world screen (watch, tablet, ship/bell displays, terminal): shows a SubViewport texture,
## glows, with scanlines, a slight curve-darkening at the edges and a faint flicker.
static func crt_screen() -> ShaderMaterial:
	return _mat("crt_screen", """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D screen_tex : source_color, filter_linear;
uniform float scanlines = 0.35;
uniform float brightness = 1.0;
void fragment() {
	vec2 uv = UV;
	vec3 c = texture(screen_tex, uv).rgb;
	float sl = 0.5 + 0.5 * sin(uv.y * 520.0);
	c *= 1.0 - scanlines * (1.0 - sl) * 0.6;
	vec2 e = uv * (1.0 - uv);
	float vig = clamp(pow(e.x * e.y * 18.0, 0.25), 0.0, 1.0);
	c *= mix(0.55, 1.0, vig);
	c *= 0.97 + 0.03 * sin(TIME * 37.0);
	ALBEDO = c * brightness;
}
""")


## Moray eel body: a straight tube (cross-section in VERTEX.xy, UV.x = 0 neck .. 1 tail) bent along
## 25 world-space points sent every frame by Eel. Slimy, wet look.
static func eel_body() -> ShaderMaterial:
	return _mat("eel_body", """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 pts[25];
varying vec2 skin_uv;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	skin_uv = vec2(UV.x * 64.0, atan(VERTEX.x, VERTEX.y) * 2.2);
	float f = clamp(UV.x, 0.0, 1.0) * 24.0;
	int i = min(int(floor(f)), 23);
	float u = f - float(i);
	vec3 p = mix(pts[i], pts[i + 1], u);
	vec3 t0 = pts[min(i + 1, 24)] - pts[max(i - 1, 0)];
	vec3 t1 = pts[min(i + 2, 24)] - pts[i];
	vec3 T = normalize(mix(t0, t1, u) + vec3(0.0, 0.0, 1e-5));
	vec3 up0 = abs(T.y) > 0.97 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 B = normalize(cross(up0, T));
	vec3 U = cross(T, B);
	VERTEX = p + B * VERTEX.x + U * VERTEX.y;
	NORMAL = normalize(B * NORMAL.x + U * NORMAL.y);
}
void fragment() {
	// Moray mottling: dark blotches + a net of pale speckles over the vertex-colour base.
	float big = vnoise(skin_uv * 0.55);
	float spk = vnoise(skin_uv * 2.3 + 17.0);
	vec3 c = COLOR.rgb;
	c = mix(c, c * 0.35, smoothstep(0.55, 0.75, big));
	c = mix(c, vec3(0.62, 0.58, 0.3), smoothstep(0.72, 0.8, spk) * 0.85);
	ALBEDO = c;
	ROUGHNESS = 0.42;
	SPECULAR = 0.55;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = vec3(0.04, 0.05, 0.02) * rim;
}
""")


## Rusted steel for the shipwreck: vertex-colour paint broken up by rust blooms, vertical rust
## streaks running down from edges, grime, and pale barnacle speckles. World-space, no UVs needed.
static func rust() -> ShaderMaterial:
	return _mat("rust", """
shader_type spatial;
varying vec3 wp;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float tri_noise(vec3 p, vec3 n, float s) {
	vec3 w = abs(n);
	w /= (w.x + w.y + w.z);
	return vnoise(p.yz * s) * w.x + vnoise(p.xz * s) * w.y + vnoise(p.xy * s) * w.z;
}
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 base = COLOR.rgb;
	float bloom = tri_noise(wp, n, 0.7) * 0.6 + tri_noise(wp, n, 2.3) * 0.4;
	vec3 rust_c = mix(vec3(0.3, 0.17, 0.09), vec3(0.46, 0.27, 0.12), vnoise(wp.xz * 3.1 + wp.y));
	vec3 c = mix(base, rust_c, smoothstep(0.45, 0.75, bloom));
	// Streaks: stretched noise along Y on walls.
	float side = 1.0 - abs(n.y);
	float streak = vnoise(vec2((wp.x + wp.z) * 3.5, wp.y * 0.35));
	c = mix(c, rust_c * 0.8, smoothstep(0.62, 0.85, streak) * side * 0.8);
	// Grime + silt on upward faces.
	c *= mix(0.65, 1.0, vnoise(wp.xz * 0.9 + 7.0));
	c = mix(c, vec3(0.42, 0.4, 0.33), smoothstep(0.55, 0.95, n.y) * 0.55);
	float barn = smoothstep(0.9, 0.97, vnoise(wp.xz * 23.0 + vec2(wp.y * 17.0, wp.y * 9.0)));
	c = mix(c, vec3(0.55, 0.53, 0.47), barn * 0.35);
	ALBEDO = c;
	ROUGHNESS = 0.88;
	SPECULAR = 0.25;
}
""")


## Cave limestone: world-space strata bands, mineral stains (iron orange, manganese black), pale
## flowstone where water ran down the walls, a wet sheen, and crevice darkening from vertex colour.
static func cave_rock() -> ShaderMaterial:
	return _mat("cave_rock", """
shader_type spatial;
// Limestone cave walls. The mesh is only ~0.75 m resolution, so everything finer is done here:
//  - facets: the shading normal leans towards the flat triangle normal, so walls read as broken
//    rock with hard edges instead of smooth plaster;
//  - fractures: two scales of joint cracks (Worley cell borders), dark and recessed, the blocks
//    between them slightly domed;
//  - bedding: thin laminations every ~45 cm plus a tone change per bed (the geometry carries the
//    big 2.3 m beds and ledges);
//  - stains and deposits: iron streaks running down, black manganese patches, pale glossy
//    flowstone draping down walls (smooth, no cracks), silt on anything facing up;
//  - grit everywhere; crevices darkened by the mesher's ambient occlusion (COLOR.r).
// Far away (fogged anyway) it drops to a cheap path.
varying vec3 wp;
varying vec3 wn;
float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vn3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
float fbm2(vec3 p) { return vn3(p) * 0.65 + vn3(p * 2.07 + vec3(3.1)) * 0.35; }
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float ao = COLOR.r;
	vec3 n = normalize(wn);
	float dist = length(VERTEX);
	float detail = 1.0 - smoothstep(22.0, 34.0, dist);
	float fl = smoothstep(0.5, 0.85, n.y);                    // up-facing: silt
	float side = 1.0 - abs(n.y);
	float big = fbm2(wp * 0.11);
	// Bed index (matches the geometry's ~2.3 m beds) for per-bed tone.
	float warp = fbm2(wp * 0.05) * 1.7;
	float bed = floor(wp.y / 2.3 + warp);
	float bedh = fract(sin(bed * 12.9898) * 43758.5453);
	vec3 lime = mix(vec3(0.56, 0.53, 0.46), vec3(0.38, 0.37, 0.34), smoothstep(0.25, 0.75, big));
	lime = mix(lime, vec3(0.5, 0.44, 0.36), smoothstep(0.55, 0.8, fbm2(wp * 0.07 + vec3(50.0))) * 0.6);
	lime = mix(lime, vec3(0.55, 0.47, 0.37), step(0.62, bedh) * 0.45);    // a tan bed
	lime = mix(lime, vec3(0.36, 0.35, 0.33), step(bedh, 0.18) * 0.5);     // a dark shaly bed
	float h = 0.0;
	float crack = 0.0;
	float flow = 0.0;
	float grit = 0.0;
	if (detail > 0.01) {
		// Flowstone first: where it drapes, the rock under it doesn't show.
		flow = smoothstep(0.6, 0.78, fbm2(vec3((wp.x + wp.z) * 0.8, wp.y * 0.16, (wp.x - wp.z) * 0.8))) * side;
		// Pitted, knobbly rock grain at three scales.
		float g1 = fbm2(wp * 1.6);
		float g2 = vn3(wp * 4.3 + vec3(5.2));
		grit = vn3(wp * 11.0 + vec3(9.1));
		// A few long fractures: thin ridges of a slow 3D noise, only in some places.
		float rn = 1.0 - abs(vn3(wp * vec3(0.55, 0.9, 0.55)) * 2.0 - 1.0);
		float mask = smoothstep(0.45, 0.65, vn3(wp * 0.12 + vec3(17.0)));
		crack = smoothstep(0.93, 0.985, rn) * mask * (1.0 - fl) * (1.0 - flow) * detail;
		// Laminations: soft alternating light/dark layers ~45 cm thick (colour only).
		float lam = sin((wp.y + warp * 0.9) * 13.8) * 0.5 + 0.5;
		h = g1 * 0.05 + g2 * 0.016 + grit * 0.006 - crack * 0.03;
		h *= (1.0 - flow * 0.75) * (1.0 - fl * 0.6) * detail;
		lime *= 1.0 - lam * 0.1 * side * (1.0 - flow);
		// Knobs catch the light, hollows stay dark.
		lime *= 0.7 + g1 * 0.5 + grit * 0.08;
	}
	// Faceted shading: lean towards the flat face normal (hard edges between triangles).
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 N = normalize(NORMAL);
	vec3 fn = normalize(cross(dpdx, dpdy));
	if (dot(fn, N) < 0.0) { fn = -fn; }
	N = normalize(mix(N, fn, 0.38 * (1.0 - flow * 0.7) * (1.0 - fl * 0.6)));
	// Bump from the height field (screen-space derivatives).
	float dhx = dFdx(h);
	float dhy = dFdy(h);
	vec3 r1 = cross(dpdy, N);
	vec3 r2 = cross(N, dpdx);
	float det = dot(dpdx, r1);
	vec3 sgrad = sign(det) * (dhx * r1 + dhy * r2);
	N = normalize(abs(det) * N - sgrad * 1.6);
	NORMAL = N;
	// Stains.
	float streak = smoothstep(0.58, 0.82, fbm2(vec3(wp.x * 2.3, wp.y * 0.22, wp.z * 2.3))) * side;
	lime = mix(lime, vec3(0.47, 0.29, 0.15), streak * 0.5);
	float mang = smoothstep(0.66, 0.82, fbm2(wp * 0.8 + vec3(31.0)));
	lime = mix(lime, vec3(0.1, 0.09, 0.085), mang * 0.6);
	lime *= 1.0 - crack * 0.55;
	lime = mix(lime, vec3(0.74, 0.68, 0.56), flow * 0.75);
	vec3 silt = vec3(0.37, 0.34, 0.28) * (0.92 + grit * 0.16);
	lime = mix(lime, silt, fl * 0.85);
	ALBEDO = lime * (0.36 + 0.64 * ao);
	ROUGHNESS = clamp(mix(0.82, 0.28, flow) - grit * 0.1 + crack * 0.1, 0.2, 1.0);
	SPECULAR = 0.42;
	AO = ao;
}
""")


## The enamel face of the cave warning sign (UV 0..1 over a 1.3 x 1.0 m plate): white enamel,
## a red border, a skull and crossbones up top, chips in the enamel showing rusty steel, rust
## bleeding down from the four bolts, silt grime gathering towards the bottom. Text is Label3D.
static func warning_sign() -> ShaderMaterial:
	return _mat("warning_sign", """
shader_type spatial;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { return vn(p) * 0.5 + vn(p * 2.1) * 0.3 + vn(p * 4.3) * 0.2; }
float seg(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}
void fragment() {
	vec2 m = vec2(UV.x * 1.3, (1.0 - UV.y) * 1.0);     // metres, origin bottom-left
	vec3 col = vec3(0.9, 0.88, 0.82);
	// Red border band.
	float e = min(min(m.x, 1.3 - m.x), min(m.y, 1.0 - m.y));
	if (e > 0.02 && e < 0.075) { col = vec3(0.68, 0.08, 0.06); }
	if (e < 0.02) { col = vec3(0.85, 0.83, 0.78); }
	// Skull and crossbones, top centre.
	vec2 c = (m - vec2(0.65, 0.885)) / 0.8;
	float bones = min(seg(c, vec2(-0.09, -0.07), vec2(0.09, 0.07), 0.012), seg(c, vec2(-0.09, 0.07), vec2(0.09, -0.07), 0.012));
	bones = min(bones, min(length(c - vec2(-0.095, -0.075)) - 0.018, length(c - vec2(0.095, 0.075)) - 0.018));
	bones = min(bones, min(length(c - vec2(-0.095, 0.075)) - 0.018, length(c - vec2(0.095, -0.075)) - 0.018));
	float skull = min(length((c - vec2(0.0, 0.015)) * vec2(1.0, 1.1)) - 0.055, max(abs(c.x) - 0.033, abs(c.y + 0.045) - 0.025));
	float holes = min(length(c - vec2(-0.022, 0.01)) - 0.015, length(c - vec2(0.022, 0.01)) - 0.015);
	holes = min(holes, max(abs(c.x) - 0.006, abs(c.y + 0.015) - 0.01));
	if (bones < 0.0 || skull < 0.0) { col = vec3(0.08, 0.07, 0.07); }
	if (skull < 0.0 && holes < 0.0) { col = vec3(0.9, 0.88, 0.82); }
	// Enamel chips (rusty steel shows through), more towards the edges.
	float chip = fbm(m * 9.0);
	float edge = 1.0 - smoothstep(0.0, 0.25, e);
	float rust_amt = smoothstep(0.74 - edge * 0.12, 0.8 - edge * 0.12, chip) * (0.5 + edge * 0.5);
	// Rust bleeding down from the bolts.
	for (int i = 0; i < 4; i++) {
		vec2 bolt = vec2(i % 2 == 0 ? 0.13 : 1.17, i < 2 ? 0.88 : 0.12);
		vec2 d = m - bolt;
		float run = (1.0 - smoothstep(0.0, 0.012 + fbm(vec2(m.x * 30.0, 0.0)) * 0.012, abs(d.x))) * step(d.y, 0.0) * exp(d.y * 9.0);
		rust_amt = max(rust_amt, run * 0.7);
		if (length(d) < 0.018) { col = vec3(0.3, 0.3, 0.3); rust_amt = max(rust_amt, 0.5); }
	}
	col = mix(col, vec3(0.42, 0.22, 0.1) * (0.7 + chip * 0.5), rust_amt);
	// Silt grime settling towards the bottom, a green film of algae.
	float grime = smoothstep(0.55, 0.0, m.y) * (0.5 + fbm(m * 4.0) * 0.5);
	col = mix(col, vec3(0.38, 0.36, 0.3), grime * 0.55);
	col = mix(col, col * vec3(0.8, 0.95, 0.8), fbm(m * 2.0 + 7.0) * 0.4);
	ALBEDO = col;
	ROUGHNESS = mix(0.35, 0.85, max(rust_amt, grime));
	SPECULAR = 0.5;
}
""")


## Cave line (Rope.Mesher meshes): a thin braided nylon line. UV.x = metres along, UV.y = around.
## COLOR.rgb = colour, COLOR.a = how free it is to sway (0 at tie-offs). It drifts very gently in
## the cave's faint current. `glow` lets the guideline from your reel show faintly in the dark.
static func rope(glow: float) -> ShaderMaterial:
	var m := _mat("rope", """
shader_type spatial;
render_mode cull_disabled;
uniform float glow = 0.0;
varying float along;
varying float around;
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float s = COLOR.a;
	VERTEX += vec3(sin(TIME * 0.8 + w.x * 0.6 + w.z * 0.3), sin(TIME * 0.55 + w.y * 0.9) * 0.5, cos(TIME * 0.7 + w.z * 0.6 - w.x * 0.2)) * 0.035 * s;
	along = UV.x;
	around = UV.y;
}
void fragment() {
	// Braid: strands twisting round the line, and a dark tracer thread.
	float braid = sin(along * 70.0 + around * 6.2831 * 3.0) * 0.5 + 0.5;
	float fade = 1.0 - smoothstep(1.5, 5.0, length(VERTEX));     // braid only up close (no aliasing)
	vec3 c = COLOR.rgb * (1.0 - 0.18 * braid * fade);
	ALBEDO = c;
	ROUGHNESS = 0.75;
	EMISSION = COLOR.rgb * glow * (0.6 + 0.4 * braid);
}
""")
	m.set_shader_parameter("glow", glow)
	return m


## Anglerfish skin: COLOR.rgb is the base (brown/ochre, paler belly), COLOR.a how much of the
## skin pattern shows (0 for teeth, eyes and gullet). Wrinkled bands running round the body,
## dark mottling, a wet sheen. `fins` = thin and slightly see-through, double-sided.
static func angler_skin(fins: bool = false) -> ShaderMaterial:
	var m := _mat("angler_fin" if fins else "angler_skin", """
shader_type spatial;
render_mode %s;
varying vec3 lp;
float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vn3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
void vertex() { lp = VERTEX; }
void fragment() {
	float pat = COLOR.a;
	float n = vn3(lp * 3.0);
	// Wrinkles: bands round the body, wobbling.
	float bands = sin(lp.z * 26.0 + n * 5.0 + sin(lp.y * 6.0) * 1.5) * 0.5 + 0.5;
	float mott = smoothstep(0.45, 0.75, vn3(lp * 5.5 + vec3(7.0)));
	vec3 c = COLOR.rgb;
	c *= mix(1.0, 0.72 + 0.28 * bands, pat);
	c = mix(c, c * 0.65, mott * pat * 0.55);
	c *= mix(1.0, 0.9 + n * 0.2, pat);
	ALBEDO = c;
	ROUGHNESS = mix(0.55, 0.8, bands * pat);
	SPECULAR = 0.4;
	// Wrinkle relief.
	float h = (bands * 0.006 + n * 0.004) * pat;
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 N = normalize(NORMAL);
	vec3 r1 = cross(dpdy, N);
	vec3 r2 = cross(N, dpdx);
	float det = dot(dpdx, r1);
	NORMAL = normalize(abs(det) * N - sign(det) * (dFdx(h) * r1 + dFdy(h) * r2) * 1.2);
	%s
}
""" % ["cull_disabled" if fins else "cull_back", "BACKLIGHT = c * 0.6;" if fins else ""])
	return m


## Wet calcite formations (stalactites, stalagmites, columns): pale, banded with growth rings,
## glistening, a hint of translucency at thin tips. Per-instance tint in COLOR.
static func formation() -> ShaderMaterial:
	return _mat("formation", _formation_code(false))


static func formation_sheet() -> ShaderMaterial:
	return _mat("formation_sheet", _formation_code(true))


static func _formation_code(sheet: bool) -> String:
	return """
shader_type spatial;
render_mode %s;
varying vec3 wp;
float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vn3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 0.0)), hash3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0.0, 0.0, 1.0)), hash3(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash3(i + vec3(0.0, 1.0, 1.0)), hash3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// Wet calcite: soft growth bands, drip streaks running down, slightly translucent.
	float rings = sin(wp.y * 9.0 + vn3(wp * 2.0) * 4.0) * 0.5 + 0.5;
	float drip = vn3(vec3(wp.x * 14.0, wp.y * 1.2, wp.z * 14.0));
	vec3 c = COLOR.rgb * mix(0.9, 1.0, rings) * (0.9 + drip * 0.15);
	ALBEDO = c;
	ROUGHNESS = 0.28;
	SPECULAR = 0.65;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	BACKLIGHT = c * 0.35;
	EMISSION = c * rim * 0.02;
}
""" % ("cull_disabled" if sheet else "cull_back")


## Cave crystals: icy, faceted, a faint inner glow and hard sparkle under a lamp.
static func crystal() -> ShaderMaterial:
	return _mat("crystal", """
shader_type spatial;
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = COLOR.rgb * 0.55;
	ROUGHNESS = 0.05;
	METALLIC = 0.2;
	SPECULAR = 1.0;
	EMISSION = COLOR.rgb * (0.05 + rim * 0.25);
}
""")


## Bioluminescence (glowworm beads, bacterial mats): unshaded glow in the instance colour that
## breathes slowly; each instance on its own phase.
static func biolum() -> ShaderMaterial:
	return _mat("biolum", """
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;
varying float ph;
varying float dist;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	ph = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
	dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}
void fragment() {
	// Glowworms shine through the murk (that's what makes a grotto a landmark), fading out far off.
	float pulse = 0.6 + 0.4 * sin(TIME * (0.6 + ph * 0.8) + ph * 30.0);
	float fade = 1.0 - smoothstep(18.0, 45.0, dist);
	ALBEDO = COLOR.rgb * pulse * 1.3 * fade;
}
""")


## The underside (and top) of the water in an air bell: dark, mirror-like, rippling.
static func pocket_water() -> ShaderMaterial:
	return _mat("pocket_water", """
shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_opaque;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float r1 = sin(wp.x * 3.1 + TIME * 1.3) * sin(wp.z * 2.7 - TIME * 1.1);
	float r2 = sin(wp.x * 7.3 - TIME * 2.1 + wp.z * 4.1);
	NORMAL_MAP = normalize(vec3(r1 * 0.25 + r2 * 0.1, r2 * 0.25, 1.0)) * 0.5 + 0.5;
	float fres = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	ALBEDO = mix(vec3(0.02, 0.05, 0.06), vec3(0.28, 0.36, 0.38), fres);
	ALPHA = mix(0.6, 0.9, fres);
	ROUGHNESS = 0.02;
	SPECULAR = 1.0;
	METALLIC = 0.3;
}
""")


## Olm skin: pale, translucent pinkish-white, faint blue veins, a blush along the flanks and
## two sunken eye spots under the skin. Body bent on the GPU through pts[25] (head first).
static func olm_body() -> ShaderMaterial:
	return _mat("olm_body", """
shader_type spatial;
render_mode cull_back;
uniform vec3 pts[25];
varying vec2 skin;
varying float along;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	along = UV.x;
	skin = vec2(UV.x * 40.0, atan(VERTEX.x, VERTEX.y) * 2.0);
	float f = clamp(UV.x, 0.0, 1.0) * 24.0;
	int i = min(int(floor(f)), 23);
	float u = f - float(i);
	vec3 p = mix(pts[i], pts[i + 1], u);
	vec3 t0 = pts[max(i - 1, 0)] - pts[min(i + 1, 24)];
	vec3 t1 = pts[i] - pts[min(i + 2, 24)];
	vec3 T = normalize(mix(t0, t1, u) + vec3(0.0, 0.0, 1e-5));
	vec3 up0 = abs(T.y) > 0.97 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 B = normalize(cross(up0, T));
	vec3 U = cross(T, B);
	VERTEX = p + B * VERTEX.x + U * VERTEX.y;
	NORMAL = normalize(B * NORMAL.x + U * NORMAL.y);
}
void fragment() {
	vec3 base = vec3(0.9, 0.83, 0.79);
	float blush = smoothstep(0.3, 0.9, vnoise(skin * 0.35));
	vec3 c = mix(base, vec3(0.95, 0.62, 0.6), blush * 0.35);
	// Veins: thin dark lines from a warped noise.
	float v = abs(vnoise(skin * 0.9 + vnoise(skin * 0.3) * 3.0) - 0.5);
	c = mix(c, vec3(0.55, 0.55, 0.75), smoothstep(0.035, 0.0, v) * 0.45);
	// Eye spots: two faint dark smudges on the head, under the skin.
	float eye = smoothstep(0.012, 0.0, abs(along - 0.045)) * smoothstep(0.7, 1.0, abs(sin(skin.y * 0.5)));
	c = mix(c, vec3(0.35, 0.25, 0.3), eye * 0.6);
	ALBEDO = c;
	ROUGHNESS = 0.32;
	SPECULAR = 0.55;
	BACKLIGHT = vec3(0.6, 0.25, 0.22);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	EMISSION = vec3(0.12, 0.05, 0.05) * rim;
}
""")


static func olm_body_static() -> ShaderMaterial:
	return _mat("olm_static", """
shader_type spatial;
void fragment() {
	ALBEDO = vec3(0.9, 0.74, 0.7);
	ROUGHNESS = 0.35;
	SPECULAR = 0.5;
	BACKLIGHT = vec3(0.6, 0.25, 0.22);
}
""")


## GPU-animated fish school (see FishSchool). Each instance's custom data = (offset or home xyz, seed).
static func fish_school() -> ShaderMaterial:
	return _mat("fish_school", """
shader_type spatial;
global uniform vec3 fish_threat_a;
global uniform vec3 fish_threat_b;
uniform int mode = 0;
uniform vec3 home;
uniform vec2 path_r = vec2(12.0, 10.0);
uniform float path_speed = 0.1;
uniform float phase0 = 0.0;
uniform float fish_scale = 1.0;
uniform float res_radius = 1.0;
uniform float wiggle = 0.045;

vec3 flee(vec3 p, vec3 t) {
	vec3 d = p - t;
	float dist = max(length(d), 0.01);
	return d / dist * max(0.0, 5.0 - dist) * 1.3;
}

void vertex() {
	float seed = INSTANCE_CUSTOM.w;
	vec3 pos;
	vec3 fwd;
	if (mode == 0) {
		float dirs = sign(path_speed);
		float a = TIME * path_speed + phase0 - seed * 0.12 * dirs;
		vec3 c = home + vec3(cos(a) * path_r.x, sin(a * 2.0) * 1.5, sin(a) * path_r.y);
		fwd = normalize(vec3(-sin(a) * path_r.x, 3.0 * cos(2.0 * a), cos(a) * path_r.y) * dirs);
		float ph = seed * 6.2831;
		pos = c + INSTANCE_CUSTOM.xyz + vec3(sin(TIME * 1.3 + ph), 0.5 * sin(TIME * 0.9 + ph * 2.0), cos(TIME * 1.1 + ph)) * 0.35;
	} else {
		float r = mix(0.5, 1.6, fract(seed * 7.31)) * res_radius;
		float spd = mix(0.6, 1.4, fract(seed * 3.7)) / res_radius * (fract(seed * 11.3) < 0.5 ? 1.0 : -1.0);
		float ang = TIME * spd + seed * 6.2831;
		pos = INSTANCE_CUSTOM.xyz + vec3(cos(ang) * r, sin(TIME * 0.9 + seed * 6.2831) * 0.25, sin(ang) * r);
		fwd = normalize(vec3(-sin(ang), 0.0, cos(ang)) * sign(spd));
	}
	vec3 push = flee(pos, fish_threat_a) + flee(pos, fish_threat_b);
	pos += push;
	float pk = clamp(length(push) * 0.35, 0.0, 0.85);
	if (pk > 0.0) {
		fwd = normalize(mix(fwd, normalize(push), pk));
	}
	fwd.y = clamp(fwd.y, -0.6, 0.6);
	fwd = normalize(fwd);
	vec3 bz = -fwd;
	vec3 bx = normalize(cross(vec3(0.0, 1.0, 0.0), bz));
	vec3 by = cross(bz, bx);
	vec3 v = VERTEX;
	float spd2 = 9.0 + fract(seed * 5.1) * 9.0 + pk * 12.0;
	float t = clamp(v.z * 3.5 + 0.35, 0.0, 1.0);
	v.x += sin(TIME * spd2 + seed * 6.2831 - v.z * 14.0) * wiggle * t;
	v *= fish_scale;
	VERTEX = bx * v.x + by * v.y + bz * v.z + pos;
	NORMAL = normalize(bx * NORMAL.x + by * NORMAL.y + bz * NORMAL.z);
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
uniform float strength = 0.85;
varying float wy;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wy = wp.y;
}
void fragment() {
	// Bright rim + a band of light that sweeps over the object every couple of seconds.
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float pulse = 0.6 + 0.4 * sin(TIME * 2.2 + wy * 3.0);
	float sweep = smoothstep(0.12, 0.0, abs(fract(TIME * 0.45 + (wp.x + wp.z) * 0.6 + wy) - 0.5) - 0.38);
	float d = length(VERTEX);
	float near = 1.0 - smoothstep(16.0, 38.0, d);
	vec3 col = vec3(1.0, 0.92, 0.65) * (f * pulse + sweep * 0.55);
	ALBEDO = col * strength * step(wy, 0.0) * near;
}
""")


## A drifting mote of light off loose scrap: a soft warm dot that now and then flares into a
## tiny four-point glint. Camera-facing, additive, fades with distance.
static func mote() -> ShaderMaterial:
	return _mat("mote", """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;
varying float dist;
varying float seed;
void vertex() {
	seed = fract(sin(dot(MODEL_MATRIX[3].xyz, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	dist = length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float dot_l = exp(-dot(p, p) * 7.0);
	float flare = smoothstep(0.93, 1.0, sin(TIME * (1.3 + seed) + seed * 40.0));
	float rays = (exp(-abs(p.x) * 30.0) * exp(-abs(p.y) * 3.0) + exp(-abs(p.y) * 30.0) * exp(-abs(p.x) * 3.0)) * flare;
	float fade = 1.0 - smoothstep(14.0, 30.0, dist);
	ALBEDO = vec3(1.0, 0.86, 0.55) * (dot_l * 1.25 + rays * 1.4) * COLOR.a * fade;
}
""")


static func screen_retro() -> ShaderMaterial:
	return _mat("screen_retro", """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float v_res = 400.0;          // virtual vertical resolution
uniform float levels = 9.0;           // colour steps per channel
uniform float dither = 0.5;
uniform float outline = 0.4;
uniform float scanlines = 0.18;
uniform float sharpen = 0.6;
uniform float mask = 0.05;
uniform float chroma = 0.5;           // in low-res pixels
uniform float jitter = 0.25;
uniform float grain = 0.02;
uniform float curvature = 0.02;
uniform float vignette = 0.38;
uniform float glitch = 0.0;           // 0..1 extra tape damage (damage, low air)

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

float bayer4(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	int idx = i.x + i.y * 4;
	float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[idx] / 16.0 - 0.5;
}

// Point samples only (Godot's screen-texture mipmaps are Gaussian-blurred, which made the image soft).
vec3 grab(vec2 uv) {
	return texture(screen_tex, clamp(uv, vec2(0.001), vec2(0.999))).rgb;
}

// One low-res pixel = the average of 4 point samples inside it: crisp edges, less crawling.
vec3 cell_col(vec2 q, vec2 px) {
	vec2 o = 0.25 / px;
	return (grab(q + vec2(-o.x, -o.y)) + grab(q + vec2(o.x, -o.y)) + grab(q + vec2(-o.x, o.y)) + grab(q + vec2(o.x, o.y))) * 0.25;
}

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	vec2 screen = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 uv = SCREEN_UV;
	// Barrel curvature.
	vec2 cc = uv - 0.5;
	uv = 0.5 + cc * (1.0 + curvature * dot(cc, cc) * 4.0) / (1.0 + curvature);
	vec2 px = vec2(floor(v_res * screen.x / screen.y), v_res);
	float row = floor(uv.y * px.y);
	// VHS: every line wobbles a little; a tracking band drifts down the picture now and then.
	float t = TIME;
	// Slow, smooth wobble only (per-frame random line noise read as blur), plus a tracking band that
	// rolls through roughly every 20 s and is gone in a couple of seconds.
	float wob = sin(row * 0.05 + t * 1.7) * 0.0005 * jitter;
	float band_y = fract(t * 0.05) * 9.0 - 4.0;
	float band = smoothstep(0.03, 0.0, abs(uv.y - band_y)) * (0.35 + glitch);
	wob += (hash(vec2(row, t)) - 0.5) * 0.012 * band;
	wob += (hash(vec2(row * 0.5, floor(t * 12.0))) - 0.5) * 0.02 * glitch * step(0.82, hash(vec2(floor(t * 6.0), floor(row / 9.0))));
	uv.x += wob;
	// Low-res grid: hard-edged pixels.
	vec2 cell = floor(uv * px);
	vec2 q = (cell + 0.5) / px;
	vec2 d1 = vec2(1.0 / px.x, 0.0);
	vec3 c = grab(q);
	// Sharpen against the 4 neighbouring low-res pixels (crisp, like a hard CRT).
	vec3 nb = grab(q + d1) + grab(q - d1) + grab(q + vec2(0.0, 1.0 / px.y)) + grab(q - vec2(0.0, 1.0 / px.y));
	c = max(c + (c - nb * 0.25) * sharpen, vec3(0.0));
	// Colour fringe only towards the edges of the screen, a fraction of a pixel.
	float ca = chroma * length(cc) * 2.0;
	c.r = mix(c.r, grab(q + d1 * ca).r, 0.6);
	c.b = mix(c.b, grab(q - d1 * ca).b, 0.6);
	// Ink: darken strong luminance edges on the low-res grid.
	float lx = luma(grab(q + d1)) - luma(grab(q - d1));
	float ly = luma(grab(q + vec2(0.0, 1.0 / px.y))) - luma(grab(q - vec2(0.0, 1.0 / px.y)));
	float edge = smoothstep(0.08, 0.3, length(vec2(lx, ly)));
	c *= 1.0 - edge * outline;
	// Slight grade: a touch more contrast, a little less saturation.
	c = mix(vec3(luma(c)), c, 0.88);
	c = (c - 0.5) * 1.08 + 0.5;
	// Posterize with ordered dither (done in a gamma-ish space so the darks keep some steps).
	vec3 g = sqrt(max(c, vec3(0.0)));
	g = floor(g * levels + 0.5 + bayer4(cell) * dither) / levels;
	c = g * g;
	// CRT: scanline per low-res row, a faint aperture mask, tape grain, rolling bar.
	float sl = fract(uv.y * px.y);
	c *= 1.0 - scanlines * (1.0 - smoothstep(0.0, 0.45, sl) * smoothstep(1.0, 0.55, sl));
	float m3 = mod(FRAGCOORD.x, 3.0);
	vec3 rgbm = vec3(m3 < 1.0 ? 1.0 : 1.0 - mask, (m3 >= 1.0 && m3 < 2.0) ? 1.0 : 1.0 - mask, m3 >= 2.0 ? 1.0 : 1.0 - mask);
	c *= rgbm * (1.0 + mask * 0.5);
	c += (hash(cell + fract(t * 37.0)) - 0.5) * grain * (1.0 + band * 4.0 + glitch * 2.0);
	c *= 1.0 + 0.04 * smoothstep(0.08, 0.0, abs(fract(uv.y - t * 0.11) - 0.5));
	c += band * 0.05;
	// Vignette.
	c *= 1.0 - vignette * smoothstep(0.25, 0.75, length(cc) * 1.1);
	COLOR = vec4(max(c, vec3(0.0)), 1.0);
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
