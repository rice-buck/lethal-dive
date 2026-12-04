class_name Rope
extends RefCounted
## Cave line physics and meshing, shared by the guideline reel and the old lines in the caves.
## A line is a chain of points (Verlet): fixed ends, a rest length a little longer than the
## straight distance (slack), a little weight (nylon line is slightly negatively buoyant), and the
## rock pushing points back out so it drapes over ledges and floor bumps instead of cutting through.
## Meshing makes a thin twisted tube; COLOR.a carries how much each point may sway in the current
## (0 at tie-offs, 1 mid-span), which Shaders.rope() uses to drift it gently.

const SEG := 0.35          # target spacing between points (m)
const GRAVITY := 0.9       # m/s^2, slow sink


## Settle a line hung between a and b (both fixed). `slack` = extra length as a fraction.
## `free_end`: b is not tied (a broken line); it hangs and lies on the floor.
static func hang(a: Vector3, b: Vector3, slack: float, cave: Cave, free_end := false, iters := 90) -> PackedVector3Array:
	var l := a.distance_to(b)
	var n := clampi(int(ceil(l * (1.0 + slack) / SEG)), 2, 120)
	var pts := PackedVector3Array()
	var prev := PackedVector3Array()
	for i in n + 1:
		var q := a.lerp(b, float(i) / n)
		pts.append(q)
		prev.append(q)
	var rest := l * (1.0 + slack) / n
	var dt := 1.0 / 30.0
	for it in iters:
		_step(pts, prev, rest, dt, 0.96, true, not free_end)
		_relax(pts, rest, 6, true, not free_end, a, b)
		if cave != null and (it % 3 == 0 or it == iters - 1):
			_collide(pts, cave, 0.04)
	return pts


## One Verlet step: inertia (damped) + gravity. First/last points stay put when pinned.
static func _step(pts: PackedVector3Array, prev: PackedVector3Array, _rest: float, dt: float, damp: float, pin_a: bool, pin_b: bool) -> void:
	var g := Vector3.DOWN * GRAVITY * dt * dt
	for i in pts.size():
		if (i == 0 and pin_a) or (i == pts.size() - 1 and pin_b):
			prev[i] = pts[i]
			continue
		var v := (pts[i] - prev[i]) * damp
		prev[i] = pts[i]
		pts[i] += v + g


## Distance constraints.
static func _relax(pts: PackedVector3Array, rest: float, iters: int, pin_a: bool, pin_b: bool, a: Vector3, b: Vector3) -> void:
	var n := pts.size()
	for k in iters:
		if pin_a:
			pts[0] = a
		if pin_b:
			pts[n - 1] = b
		for i in n - 1:
			var d := pts[i + 1] - pts[i]
			var l := d.length()
			if l < 0.0001:
				continue
			var corr := d * ((l - rest) / l) * 0.5
			var fa := (i == 0 and pin_a)
			var fb := (i + 1 == n - 1 and pin_b)
			if fa and fb:
				continue
			if fa:
				pts[i + 1] -= corr * 2.0
			elif fb:
				pts[i] += corr * 2.0
			else:
				pts[i] += corr
				pts[i + 1] -= corr
	if pin_a:
		pts[0] = a
	if pin_b:
		pts[n - 1] = b


## Push points out of the rock.
static func _collide(pts: PackedVector3Array, cave: Cave, margin: float) -> void:
	for i in range(1, pts.size() - 1):
		var f := cave.field(pts[i])
		if f > -margin:
			pts[i] -= cave.gradient(pts[i]) * (f + margin)


## A live line: call update() each frame with the two end points. Keeps its shape between frames
## and re-samples when it gets longer or shorter.
class Live:
	var pts := PackedVector3Array()
	var prev := PackedVector3Array()
	var cave: Cave

	func update(a: Vector3, b: Vector3, slack: float, delta: float) -> void:
		var l := a.distance_to(b)
		var total := l * (1.0 + slack) + 0.1
		var n := clampi(int(ceil(total / SEG)), 2, 60)
		if pts.size() != n + 1:
			_resample(a, b, n)
		var rest := total / n
		Rope._step(pts, prev, rest, clampf(delta, 0.001, 0.05), 0.9, true, true)
		Rope._relax(pts, rest, 8, true, true, a, b)
		if cave != null:
			Rope._collide(pts, cave, 0.04)

	func _resample(a: Vector3, b: Vector3, n: int) -> void:
		var old := pts
		var np := PackedVector3Array()
		if old.size() < 2:
			for i in n + 1:
				np.append(a.lerp(b, float(i) / n))
		else:
			# Walk the old polyline by arc length.
			var lens := PackedFloat32Array([0.0])
			for i in range(1, old.size()):
				lens.append(lens[i - 1] + old[i - 1].distance_to(old[i]))
			var tot := maxf(lens[lens.size() - 1], 0.0001)
			var j := 0
			for i in n + 1:
				var s := tot * float(i) / n
				while j < old.size() - 2 and lens[j + 1] < s:
					j += 1
				var seg := maxf(lens[j + 1] - lens[j], 0.0001)
				np.append(old[j].lerp(old[j + 1], clampf((s - lens[j]) / seg, 0.0, 1.0)))
			np[0] = a
			np[n] = b
		pts = np
		prev = np.duplicate()


## Builds thin twisted tubes along point chains into one mesh.
class Mesher:
	var st := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	## `sway_ends`: the sway weight is 0 at both ends of this chain (tie-offs), 1 in the middle.
	func add(pts: PackedVector3Array, r: float, col: Color, sides := 5, sway := 1.0) -> void:
		var n := pts.size()
		if n < 2:
			return
		var acc := 0.0
		var ring_prev: Array = []
		var up := Vector3.UP
		for i in n:
			var t := pts[i + 1] - pts[i] if i < n - 1 else pts[i] - pts[i - 1]
			if t.length() < 0.0001:
				t = Vector3.FORWARD
			t = t.normalized()
			if absf(t.dot(up)) > 0.95:
				up = Vector3.RIGHT
			var u := t.cross(up).normalized()
			var v := t.cross(u).normalized()
			up = v
			if i > 0:
				acc += pts[i].distance_to(pts[i - 1])
			var w := sin(PI * float(i) / float(n - 1)) * sway
			var ring: Array = []
			for sd in sides + 1:
				var a := TAU * float(sd) / sides
				var nrm := u * cos(a) + v * sin(a)
				ring.append([pts[i] + nrm * r, nrm, Vector2(acc, float(sd) / sides), w])
			if i > 0:
				for sd in sides:
					var a0: Array = ring_prev[sd]
					var a1: Array = ring_prev[sd + 1]
					var b0: Array = ring[sd]
					var b1: Array = ring[sd + 1]
					for vv in [a0, a1, b0, a1, b1, b0]:
						st.set_color(Color(col.r, col.g, col.b, float(vv[3])))
						st.set_normal(vv[1])
						st.set_uv(vv[2])
						st.add_vertex(vv[0])
			ring_prev = ring
		count += 1

	func commit() -> ArrayMesh:
		if count == 0:
			return null
		return st.commit()
