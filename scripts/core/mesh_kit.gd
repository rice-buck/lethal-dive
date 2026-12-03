class_name MeshKit
extends RefCounted
## Procedural mesh builder. Accumulates many primitives (with vertex colors) into ONE ArrayMesh,
## so a detailed prop is a single draw call. Every triangle is auto-wound so its front face points
## along the normal you pass (Godot front faces: cross(b - a, c - a) points AWAY from the normal).
##
## Usage:
##   var k := MeshKit.new()
##   k.box(Vector3(1, 1, 1), Transform3D(Basis(), Vector3.ZERO), Color.RED)
##   var mesh := k.commit()

var _st := SurfaceTool.new()
var tri_count := 0


func _init() -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)


func commit() -> ArrayMesh:
	if tri_count == 0:
		# Keep the surface valid even when nothing was added.
		box(Vector3(0.001, 0.001, 0.001), Transform3D.IDENTITY, Color(0, 0, 0, 0))
	return _st.commit()


# ------------------------------------------------------------------ low level

func _v(p: Vector3, n: Vector3, c: Color, uv: Vector2) -> void:
	_st.set_normal(n)
	_st.set_color(c)
	_st.set_uv(uv)
	_st.add_vertex(p)


func tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ca: Color, cb: Color, cc: Color,
		uva: Vector2 = Vector2.ZERO, uvb: Vector2 = Vector2.ZERO, uvc: Vector2 = Vector2.ZERO) -> void:
	var fn := (b - a).cross(c - a)
	if fn.dot(na + nb + nc) > 0.0:
		_v(a, na, ca, uva)
		_v(c, nc, cc, uvc)
		_v(b, nb, cb, uvb)
	else:
		_v(a, na, ca, uva)
		_v(b, nb, cb, uvb)
		_v(c, nc, cc, uvc)
	tri_count += 1


## Flat-shaded triangle; `hint` says which side is the outside.
func flat_tri(a: Vector3, b: Vector3, c: Vector3, hint: Vector3, color: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	if n.dot(hint) < 0.0:
		n = -n
	tri(a, b, c, n, n, n, color, color, color)


## Quad with corners in perimeter order (either direction).
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, color: Color) -> void:
	tri(a, b, c, n, n, n, color, color, color)
	tri(a, c, d, n, n, n, color, color, color)


static func nmat(xf: Transform3D) -> Basis:
	return xf.basis.inverse().transposed()


## Basis whose Y axis points along `dir` (for orienting cylinders / branches).
static func basis_y(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


# ------------------------------------------------------------------ primitives

func box(size: Vector3, xf: Transform3D, color: Color) -> void:
	var h := size * 0.5
	var nm := nmat(xf)
	for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var n: Vector3 = d
		var u := Vector3(n.y, n.z, n.x)
		var w := n.cross(u)
		var c := n * h
		var uu := u * h
		var ww := w * h
		var wn := (nm * n).normalized()
		quad(xf * (c - uu - ww), xf * (c + uu - ww), xf * (c + uu + ww), xf * (c - uu + ww), wn, color)


## Surface of revolution around local Y. `profile` = Array of Vector2(radius, y), bottom to top.
## Outward normals are on the right-hand side of travel (so an ascending outer wall faces out).
## `colors` (optional) = one Color per profile point.
func lathe(profile: Array, segs: int, xf: Transform3D, color: Color, colors: Array = [],
		cap_bottom: bool = false, cap_top: bool = false, angle_offset: float = 0.0, flat: bool = false) -> void:
	var nm := nmat(xf)
	var n := profile.size()
	if n < 2:
		return
	var n2: Array = []
	for i in n:
		var prev: Vector2 = profile[maxi(i - 1, 0)]
		var next: Vector2 = profile[mini(i + 1, n - 1)]
		var t := next - prev
		n2.append(Vector2(t.y, -t.x).normalized())
	var cols: Array = []
	for i in n:
		cols.append(colors[i] if i < colors.size() else color)
	for i in n - 1:
		var p0: Vector2 = profile[i]
		var p1: Vector2 = profile[i + 1]
		var m0: Vector2 = n2[i]
		var m1: Vector2 = n2[i + 1]
		var c0: Color = cols[i]
		var c1: Color = cols[i + 1]
		for j in segs:
			var a0 := TAU * float(j) / float(segs) + angle_offset
			var a1 := TAU * float(j + 1) / float(segs) + angle_offset
			var v00 := xf * Vector3(p0.x * cos(a0), p0.y, p0.x * sin(a0))
			var v01 := xf * Vector3(p0.x * cos(a1), p0.y, p0.x * sin(a1))
			var v10 := xf * Vector3(p1.x * cos(a0), p1.y, p1.x * sin(a0))
			var v11 := xf * Vector3(p1.x * cos(a1), p1.y, p1.x * sin(a1))
			var n00 := (nm * Vector3(m0.x * cos(a0), m0.y, m0.x * sin(a0))).normalized()
			var n01 := (nm * Vector3(m0.x * cos(a1), m0.y, m0.x * sin(a1))).normalized()
			var n10 := (nm * Vector3(m1.x * cos(a0), m1.y, m1.x * sin(a0))).normalized()
			var n11 := (nm * Vector3(m1.x * cos(a1), m1.y, m1.x * sin(a1))).normalized()
			if flat:
				var hint := n00 + n01 + n10 + n11
				flat_tri(v00, v01, v10, hint, c0)
				flat_tri(v01, v11, v10, hint, c1)
			else:
				tri(v00, v01, v10, n00, n01, n10, c0, c0, c1)
				tri(v01, v11, v10, n01, n11, n10, c0, c1, c1)
	if cap_bottom:
		_cap(profile[0], segs, xf, nm, cols[0], -1.0, angle_offset)
	if cap_top:
		_cap(profile[n - 1], segs, xf, nm, cols[n - 1], 1.0, angle_offset)


func _cap(p: Vector2, segs: int, xf: Transform3D, nm: Basis, color: Color, up: float, angle_offset: float) -> void:
	if p.x <= 0.0001:
		return
	var center := xf * Vector3(0, p.y, 0)
	var nn := (nm * Vector3(0, up, 0)).normalized()
	for j in segs:
		var a0 := TAU * float(j) / float(segs) + angle_offset
		var a1 := TAU * float(j + 1) / float(segs) + angle_offset
		var v0 := xf * Vector3(p.x * cos(a0), p.y, p.x * sin(a0))
		var v1 := xf * Vector3(p.x * cos(a1), p.y, p.x * sin(a1))
		tri(center, v0, v1, nn, nn, nn, color, color, color)


func cylinder(r_bottom: float, r_top: float, height: float, xf: Transform3D, color: Color,
		segs: int = 12, caps: bool = true, top_color: Color = Color(-1, 0, 0)) -> void:
	var tc := color if top_color.r < 0.0 else top_color
	lathe([Vector2(r_bottom, -height * 0.5), Vector2(r_top, height * 0.5)], segs, xf, color, [color, tc], caps, caps)


## Cylinder from point a to point b.
func rod(a: Vector3, b: Vector3, r_a: float, r_b: float, color: Color, segs: int = 8, caps: bool = true, color_b: Color = Color(-1, 0, 0)) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.0001:
		return
	var xf := Transform3D(basis_y(d), (a + b) * 0.5)
	cylinder(r_a, r_b, length, xf, color, segs, caps, color_b)


func sphere(radius: float, xf: Transform3D, color: Color, rings: int = 8, segs: int = 12, colors: Array = []) -> void:
	var prof: Array = []
	for k in rings + 1:
		var th := -PI * 0.5 + PI * float(k) / float(rings)
		prof.append(Vector2(cos(th) * radius, sin(th) * radius))
	lathe(prof, segs, xf, color, colors)


func torus(major: float, minor: float, xf: Transform3D, color: Color, segs: int = 16, sides: int = 8) -> void:
	# Counter-clockwise profile in (r, y) → outward normals.
	var prof: Array = []
	for k in sides + 1:
		var th := -PI * 0.5 + TAU * float(k) / float(sides)
		prof.append(Vector2(major + cos(th) * minor, sin(th) * minor))
	lathe(prof, segs, xf, color)


## Torus where each of `segs` wedges can have its own color (life rings, hazard bands).
func striped_torus(major: float, minor: float, xf: Transform3D, colors: Array, segs: int = 16, sides: int = 8) -> void:
	var nm := nmat(xf)
	for j in segs:
		var a0 := TAU * float(j) / float(segs)
		var a1 := TAU * float(j + 1) / float(segs)
		var c: Color = colors[j % colors.size()]
		for k in sides:
			var t0 := TAU * float(k) / float(sides)
			var t1 := TAU * float(k + 1) / float(sides)
			var pts: Array = []
			var nrm: Array = []
			for pair in [[a0, t0], [a1, t0], [a1, t1], [a0, t1]]:
				var a: float = pair[0]
				var t: float = pair[1]
				var ring := Vector3(cos(a), 0, sin(a))
				pts.append(xf * (ring * (major + cos(t) * minor) + Vector3(0, sin(t) * minor, 0)))
				nrm.append((nm * (ring * cos(t) + Vector3(0, sin(t), 0))).normalized())
			tri(pts[0], pts[1], pts[2], nrm[0], nrm[1], nrm[2], c, c, c)
			tri(pts[0], pts[2], pts[3], nrm[0], nrm[2], nrm[3], c, c, c)


## Flat convex polygon (points in local XY) extruded along local Z by `thickness`.
func slab(points: Array, thickness: float, xf: Transform3D, color: Color, edge_color: Color = Color(-1, 0, 0)) -> void:
	var nm := nmat(xf)
	var ec := color if edge_color.r < 0.0 else edge_color
	var hz := thickness * 0.5
	var cen := Vector2.ZERO
	for p in points:
		cen += p
	cen /= float(points.size())
	var nf := (nm * Vector3(0, 0, 1)).normalized()
	var nb := -nf
	var cf := xf * Vector3(cen.x, cen.y, hz)
	var cb := xf * Vector3(cen.x, cen.y, -hz)
	var m := points.size()
	for i in m:
		var p0: Vector2 = points[i]
		var p1: Vector2 = points[(i + 1) % m]
		var f0 := xf * Vector3(p0.x, p0.y, hz)
		var f1 := xf * Vector3(p1.x, p1.y, hz)
		var b0 := xf * Vector3(p0.x, p0.y, -hz)
		var b1 := xf * Vector3(p1.x, p1.y, -hz)
		tri(cf, f0, f1, nf, nf, nf, color, color, color)
		tri(cb, b0, b1, nb, nb, nb, color, color, color)
		var mid := (p0 + p1) * 0.5 - cen
		var en := (nm * Vector3(mid.x, mid.y, 0)).normalized()
		quad(f0, f1, b1, b0, en, ec)


## Low-poly faceted rock: a displaced sphere with flat shading.
func rock(radius: float, xf: Transform3D, color: Color, rng_seed: int, rings: int = 5, segs: int = 8, roughness: float = 0.28) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = rng_seed
	noise.frequency = 1.3
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var grid: Array = []
	for k in rings + 1:
		var row: Array = []
		var th := -PI * 0.5 + PI * float(k) / float(rings)
		for j in segs:
			var a := TAU * float(j) / float(segs)
			var dir := Vector3(cos(th) * cos(a), sin(th), cos(th) * sin(a))
			var disp := 1.0 + noise.get_noise_3d(dir.x, dir.y, dir.z) * roughness * 2.0
			row.append(dir * radius * disp)
		grid.append(row)
	for k in rings:
		for j in segs:
			var j1 := (j + 1) % segs
			var a: Vector3 = grid[k][j]
			var b: Vector3 = grid[k][j1]
			var c: Vector3 = grid[k + 1][j]
			var d: Vector3 = grid[k + 1][j1]
			var shade := color.darkened(rng.randf() * 0.18)
			flat_tri(xf * a, xf * b, xf * c, xf.basis * (a + b + c), shade)
			flat_tri(xf * b, xf * d, xf * c, xf.basis * (b + c + d), shade.lightened(rng.randf() * 0.06))


## A crossed pair of vertical quads with UVs (light shafts, distant billboards).
static func cross_quads(width: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ang in [0.0, PI * 0.5]:
		var a: float = ang
		var right := Vector3(cos(a), 0, sin(a)) * width * 0.5
		var n := Vector3(-sin(a), 0, cos(a))
		var tl := -right
		var tr := right
		var bl := -right + Vector3(0, -height, 0)
		var br := right + Vector3(0, -height, 0)
		var verts := [[tl, Vector2(0, 0)], [tr, Vector2(1, 0)], [br, Vector2(1, 1)], [tl, Vector2(0, 0)], [br, Vector2(1, 1)], [bl, Vector2(0, 1)]]
		for v in verts:
			st.set_normal(n)
			st.set_uv(v[1])
			st.add_vertex(v[0])
	return st.commit()
