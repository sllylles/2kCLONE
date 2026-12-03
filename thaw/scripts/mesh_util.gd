class_name MeshUtil
## Low-poly mesh building helpers (SurfaceTool, vertex colours, flat shading).

static func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Godot front faces are clockwise: a, b, c arrive clockwise as seen from the front
	var n := (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

static func quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	# a b c d counter-clockwise when seen from the front
	tri(st, a, c, b)
	tri(st, a, d, c)

static func quad_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	tri(st, a, c, b)
	tri(st, a, b, c)

static func box(st: SurfaceTool, c: Vector3, s: Vector3, b := Basis()) -> void:
	var h := s * 0.5
	var p := []
	for i in 8:
		var v := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
		p.append(c + b * v)
	quad(st, p[4], p[5], p[7], p[6])  # +z
	quad(st, p[1], p[0], p[2], p[3])  # -z
	quad(st, p[5], p[1], p[3], p[7])  # +x
	quad(st, p[0], p[4], p[6], p[2])  # -x
	quad(st, p[6], p[7], p[3], p[2])  # +y
	quad(st, p[0], p[1], p[5], p[4])  # -y

## Cylinder / cone / frustum along the basis Y axis, base centre at c.
static func cyl(st: SurfaceTool, c: Vector3, r_bot: float, r_top: float, h: float, segs := 8, b := Basis(), caps := true) -> void:
	var up := b * Vector3(0, h, 0)
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var d0 := b * Vector3(cos(a0), 0, sin(a0))
		var d1 := b * Vector3(cos(a1), 0, sin(a1))
		var p0 := c + d0 * r_bot
		var p1 := c + d1 * r_bot
		var q0 := c + up + d0 * r_top
		var q1 := c + up + d1 * r_top
		if r_top > 0.0001:
			quad(st, p0, q0, q1, p1)
		else:
			tri(st, p0, q0, p1)
		if caps:
			tri(st, c, p0, p1)
			if r_top > 0.0001:
				tri(st, c + up, q1, q0)

## Low-poly sphere (icosphere-ish via lat/long).
static func sphere(st: SurfaceTool, c: Vector3, r: Vector3, rings := 4, segs := 7) -> void:
	for j in rings:
		var t0 := PI * j / rings - PI * 0.5
		var t1 := PI * (j + 1) / rings - PI * 0.5
		for i in segs:
			var a0 := TAU * i / segs
			var a1 := TAU * (i + 1) / segs
			var v := func(t: float, a: float) -> Vector3: return c + Vector3(cos(t) * cos(a) * r.x, sin(t) * r.y, cos(t) * sin(a) * r.z)
			var p00: Vector3 = v.call(t0, a0)
			var p01: Vector3 = v.call(t0, a1)
			var p10: Vector3 = v.call(t1, a0)
			var p11: Vector3 = v.call(t1, a1)
			if j > 0:
				tri(st, p00, p10, p01)
			if j < rings - 1:
				tri(st, p01, p10, p11)

## Triangular prism roof: ridge along X, width along Z.
static func roof(st: SurfaceTool, c: Vector3, len_x: float, wid_z: float, h: float, overhang := 0.3) -> void:
	var hx := len_x * 0.5 + overhang
	var hz := wid_z * 0.5 + overhang
	var a := c + Vector3(-hx, 0, -hz)
	var b := c + Vector3(hx, 0, -hz)
	var cc := c + Vector3(hx, 0, hz)
	var d := c + Vector3(-hx, 0, hz)
	var r0 := c + Vector3(-hx, h, 0)
	var r1 := c + Vector3(hx, h, 0)
	quad(st, d, cc, r1, r0)
	quad(st, b, a, r0, r1)
	tri(st, a, d, r0)
	tri(st, cc, b, r1)
	quad(st, a, b, cc, d)
