class_name PropBuilder
## Builds the low-poly meshes for every prop. Vertex colour = surface colour; alpha marks special parts
## (see obj.gdshader): 1 normal, 0.75 icicle, 0.5 light, 0.25 snow cap, 0.6 glass.

const ICICLE := 0.75
const LIGHT := 0.5
const SNOW := 0.25
const GLASS := 0.6

static func col(c: Color, a := 1.0) -> Color:
	return Color(c.r, c.g, c.b, a)

static func _icicles(st: SurfaceTool, from: Vector3, to: Vector3, n: int, seed: int) -> void:
	st.set_color(col(Color(0.8, 0.92, 1.0), ICICLE))
	for i in n:
		var t := (i + 0.5) / n
		var l := 0.25 + fmod(float(seed * 31 + i * 17), 7.0) / 7.0 * 0.45
		MeshUtil.cyl(st, from.lerp(to, t), 0.07, 0.0, -l, 4, Basis(), false)

# ---------------- buildings ----------------
## House facing +x (front door on +x), footprint w (x) by d (z), origin at ground centre.
static func house(w: float, d: float, h: float, wall: Color, roofc: Color, trim: Color, seed: int, garage := true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col(wall))
	MeshUtil.box(st, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	st.set_color(col(trim))
	MeshUtil.box(st, Vector3(0, 0.15, 0), Vector3(w + 0.1, 0.3, d + 0.1))
	_roof_z(st, Vector3(0, h, 0), w, d, 2.2, 0.45, col(roofc))
	st.set_color(col(Color(0.55, 0.3, 0.25)))
	MeshUtil.box(st, Vector3(-w * 0.2, h + 1.4, d * 0.25), Vector3(0.7, 2.4, 0.7))
	var fx := w * 0.5 + 0.03
	st.set_color(col(trim.darkened(0.35)))
	MeshUtil.box(st, Vector3(fx, 1.05, 0.4), Vector3(0.08, 2.1, 1.0))
	for z in [-d * 0.28, d * 0.3]:
		if garage and z < 0:
			continue
		st.set_color(col(trim))
		MeshUtil.box(st, Vector3(fx, 1.7, z + 0.4), Vector3(0.07, 1.25, 1.35))
		st.set_color(col(Color(1.0, 0.85, 0.5), LIGHT))
		MeshUtil.box(st, Vector3(fx + 0.02, 1.7, z + 0.4), Vector3(0.06, 1.0, 1.1))
	if h > 4.5:
		for z in [-d * 0.28, d * 0.3]:
			st.set_color(col(trim))
			MeshUtil.box(st, Vector3(fx, h - 1.3, z), Vector3(0.07, 1.0, 1.1))
			st.set_color(col(Color(1.0, 0.82, 0.48), LIGHT))
			MeshUtil.box(st, Vector3(fx + 0.02, h - 1.3, z), Vector3(0.06, 0.8, 0.9))
	for sz in [-1.0, 1.0]:
		for x in [-w * 0.22, w * 0.22]:
			st.set_color(col(Color(1.0, 0.85, 0.5), LIGHT))
			MeshUtil.box(st, Vector3(x, 1.8, sz * (d * 0.5 + 0.03)), Vector3(1.0, 0.9, 0.06))
	st.set_color(col(Color(1.0, 0.85, 0.5), LIGHT))
	MeshUtil.box(st, Vector3(-fx, 1.8, 0), Vector3(0.06, 0.9, 1.2))
	if garage:
		st.set_color(col(Color(0.93, 0.93, 0.9)))
		MeshUtil.box(st, Vector3(fx, 1.1, -d * 0.5 + 1.7), Vector3(0.08, 2.2, 2.7))
		st.set_color(col(trim))
		for i in 4:
			MeshUtil.box(st, Vector3(fx + 0.05, 0.4 + i * 0.5, -d * 0.5 + 1.7), Vector3(0.03, 0.04, 2.6))
	st.set_color(col(Color(1.0, 0.9, 0.6), LIGHT))
	MeshUtil.box(st, Vector3(fx + 0.1, 2.3, 1.2), Vector3(0.15, 0.2, 0.15))
	_roof_z(st, Vector3(0, h + 0.1, 0), w, d, 2.25, 0.5, col(Color(0.97, 0.98, 1.0), SNOW))
	_icicles(st, Vector3(w * 0.5 + 0.45, h, -d * 0.5 - 0.4), Vector3(w * 0.5 + 0.45, h, d * 0.5 + 0.4), int(d * 1.4), seed)
	_icicles(st, Vector3(-w * 0.5 - 0.45, h, -d * 0.5 - 0.4), Vector3(-w * 0.5 - 0.45, h, d * 0.5 + 0.4), int(d * 1.4), seed + 3)
	return st.commit()

static func _roof_z(st: SurfaceTool, c: Vector3, w: float, d: float, h: float, o: float, c_: Color) -> void:
	# Gable roof with the ridge running along z (slopes face +x and -x)
	st.set_color(c_)
	var hx := w * 0.5 + o
	var hz := d * 0.5 + o
	var a := c + Vector3(-hx, 0, -hz)
	var b := c + Vector3(-hx, 0, hz)
	var cc := c + Vector3(hx, 0, hz)
	var dd := c + Vector3(hx, 0, -hz)
	var r0 := c + Vector3(0, h, -hz)
	var r1 := c + Vector3(0, h, hz)
	MeshUtil.quad(st, dd, r0, r1, cc)
	MeshUtil.quad(st, b, r1, r0, a)
	MeshUtil.tri(st, a, r0, dd)
	MeshUtil.tri(st, cc, r1, b)
	MeshUtil.quad(st, a, dd, cc, b)

static func shop(w: float, d: float, h: float, wall: Color, awning: Color, seed: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col(wall))
	MeshUtil.box(st, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	st.set_color(col(wall.darkened(0.25)))
	MeshUtil.box(st, Vector3(0, h + 0.3, 0), Vector3(w + 0.3, 0.6, d + 0.3))
	var fx := w * 0.5 + 0.03
	st.set_color(col(Color(1.0, 0.9, 0.6), LIGHT))
	MeshUtil.box(st, Vector3(fx, 1.5, -d * 0.2), Vector3(0.06, 1.8, d * 0.45))
	st.set_color(col(Color(0.3, 0.3, 0.32)))
	MeshUtil.box(st, Vector3(fx, 1.1, d * 0.28), Vector3(0.08, 2.2, 1.2))
	# striped awning
	for i in 6:
		st.set_color(col(awning if i % 2 == 0 else Color(0.95, 0.95, 0.92)))
		var z0 := -d * 0.5 + d * i / 6.0
		MeshUtil.box(st, Vector3(fx + 0.6, 2.8, z0 + d / 12.0), Vector3(1.2, 0.12, d / 6.0), Basis(Vector3(0, 0, 1), -0.35))
	# sign
	st.set_color(col(Color(1.0, 0.35, 0.3), LIGHT))
	MeshUtil.box(st, Vector3(fx + 0.05, h - 0.4, 0), Vector3(0.1, 0.7, d * 0.6))
	st.set_color(col(Color(0.97, 0.98, 1.0), SNOW))
	MeshUtil.box(st, Vector3(0, h + 0.68, 0), Vector3(w + 0.5, 0.2, d + 0.5))
	_icicles(st, Vector3(fx + 0.2, h, -d * 0.5), Vector3(fx + 0.2, h, d * 0.5), int(d * 1.5), seed)
	return st.commit()

static func warehouse(w: float, d: float, h: float, wall: Color, seed: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col(wall))
	MeshUtil.box(st, Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	# corrugation ribs
	st.set_color(col(wall.darkened(0.15)))
	for i in int(w / 1.5):
		var x := -w * 0.5 + 0.75 + i * 1.5
		MeshUtil.box(st, Vector3(x, h * 0.5, d * 0.5 + 0.03), Vector3(0.15, h, 0.06))
		MeshUtil.box(st, Vector3(x, h * 0.5, -d * 0.5 - 0.03), Vector3(0.15, h, 0.06))
	# roller doors on the long side facing -z and +z
	for z in [-1.0, 1.0]:
		st.set_color(col(Color(0.75, 0.6, 0.25)))
		MeshUtil.box(st, Vector3(0, 2.0, z * (d * 0.5 + 0.06)), Vector3(4.0, 4.0, 0.1))
		st.set_color(col(Color(1.0, 0.95, 0.7), LIGHT))
		MeshUtil.box(st, Vector3(0, 4.5, z * (d * 0.5 + 0.12)), Vector3(0.6, 0.25, 0.15))
	# windows strip
	for i in int(w / 3.0):
		st.set_color(col(Color(0.9, 0.95, 1.0), LIGHT))
		MeshUtil.box(st, Vector3(-w * 0.5 + 1.5 + i * 3.0, h - 1.0, d * 0.5 + 0.05), Vector3(1.8, 0.7, 0.06))
	st.set_color(col(wall.darkened(0.3)))
	MeshUtil.box(st, Vector3(0, h + 0.2, 0), Vector3(w + 0.2, 0.4, d + 0.2))
	st.set_color(col(Color(0.97, 0.98, 1.0), SNOW))
	MeshUtil.box(st, Vector3(0, h + 0.5, 0), Vector3(w + 0.4, 0.3, d + 0.4))
	_icicles(st, Vector3(-w * 0.5, h, d * 0.5 + 0.2), Vector3(w * 0.5, h, d * 0.5 + 0.2), int(w), seed)
	_icicles(st, Vector3(-w * 0.5, h, -d * 0.5 - 0.2), Vector3(w * 0.5, h, -d * 0.5 - 0.2), int(w), seed + 5)
	return st.commit()

static func factory(seed: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall := Color(0.62, 0.38, 0.30)
	st.set_color(col(wall))
	MeshUtil.box(st, Vector3(0, 4.0, 0), Vector3(16, 8, 12))
	# saw-tooth roof
	for i in 4:
		st.set_color(col(Color(0.4, 0.42, 0.45)))
		var x := -6.0 + i * 4.0
		MeshUtil.box(st, Vector3(x, 8.8, 0), Vector3(3.8, 1.6, 12.2), Basis(Vector3(0, 0, 1), 0.35))
	st.set_color(col(Color(0.5, 0.5, 0.52)))
	MeshUtil.cyl(st, Vector3(5, 0, 3), 0.9, 0.7, 16, 10)
	st.set_color(col(Color(0.85, 0.2, 0.2)))
	MeshUtil.cyl(st, Vector3(5, 14, 3), 0.75, 0.75, 1.2, 10)
	for i in 5:
		st.set_color(col(Color(1.0, 0.85, 0.55), LIGHT))
		MeshUtil.box(st, Vector3(-6 + i * 3, 3.0, 6.05), Vector3(2.0, 1.6, 0.06))
		MeshUtil.box(st, Vector3(-6 + i * 3, 3.0, -6.05), Vector3(2.0, 1.6, 0.06))
	st.set_color(col(Color(0.97, 0.98, 1.0), SNOW))
	MeshUtil.box(st, Vector3(0, 8.15, 0), Vector3(16.3, 0.3, 12.3))
	_icicles(st, Vector3(-8, 8, 6.1), Vector3(8, 8, 6.1), 14, seed)
	return st.commit()

# ---------------- nature / street ----------------
static func tree(h: float, kind: int, seed: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col(Color(0.42, 0.28, 0.17)))
	MeshUtil.cyl(st, Vector3.ZERO, 0.22, 0.14, h * 0.45, 6)
	if kind == 0:
		# pine: stacked cones
		for i in 3:
			var y := h * (0.25 + i * 0.22)
			var r := h * (0.32 - i * 0.08)
			st.set_color(col(Color(0.16, 0.42 + i * 0.04, 0.22)))
			MeshUtil.cyl(st, Vector3(0, y, 0), r, 0.0, h * 0.38, 7)
			st.set_color(col(Color(0.97, 0.98, 1.0), SNOW))
			MeshUtil.cyl(st, Vector3(0, y + h * 0.20, 0), r * 0.5, 0.0, h * 0.19, 7)
	else:
		# round leafy tree
		var g := Color(0.30, 0.6, 0.22) if kind == 1 else Color(0.85, 0.5, 0.2)
		st.set_color(col(g))
		MeshUtil.sphere(st, Vector3(0, h * 0.62, 0), Vector3(h * 0.3, h * 0.26, h * 0.3), 4, 7)
		st.set_color(col(g.darkened(0.1)))
		MeshUtil.sphere(st, Vector3(h * 0.15, h * 0.75, h * 0.08), Vector3(h * 0.2, h * 0.18, h * 0.2), 3, 6)
		st.set_color(col(Color(0.97, 0.98, 1.0), SNOW))
		MeshUtil.sphere(st, Vector3(0, h * 0.78, 0), Vector3(h * 0.24, h * 0.12, h * 0.24), 3, 7)
		_icicles(st, Vector3(-h * 0.25, h * 0.48, 0), Vector3(h * 0.25, h * 0.48, 0), 4, seed)
	return st.commit()

static func streetlight() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col(Color(0.25, 0.27, 0.3)))
	MeshUtil.cyl(st, Vector3.ZERO, 0.12, 0.08, 5.0, 6)
	MeshUtil.box(st, Vector3(0.6, 5.0, 0), Vector3(1.3, 0.1, 0.1))
	MeshUtil.box(st, Vector3(1.2, 4.9, 0), Vector3(0.6, 0.2, 0.35))
	st.set_color(col(Color(1.0, 0.88, 0.55), LIGHT))
	MeshUtil.box(st, Vector3(1.2, 4.78, 0), Vector3(0.5, 0.06, 0.28))
	_icicles(st, Vector3(0.2, 4.95, 0), Vector3(1.4, 4.95, 0), 4, 7)
	return st.commit()

static func fence(len: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(col(Color(0.95, 0.94, 0.9)))
	var n := int(len / 0.5)
	for i in n:
		MeshUtil.box(st, Vector3(-len * 0.5 + 0.25 + i * 0.5, 0.6, 0), Vector3(0.12, 1.2, 0.06))
	MeshUtil.box(st, Vector3(0, 0.9, 0), Vector3(len, 0.1, 0.05))
	MeshUtil.box(st, Vector3(0, 0.35, 0), Vector3(len, 0.1, 0.05))
	return st.commit()

# ---------------- discoveries ----------------
static func car(body: Color, kind := 0) -> ArrayMesh:
	# kind 0 sedan, 1 pickup, 2 ice cream van
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := 4.4 if kind != 2 else 5.0
	st.set_color(col(body))
	MeshUtil.box(st, Vector3(0, 0.62, 0), Vector3(L, 0.6, 1.8))
	if kind == 0:
		MeshUtil.box(st, Vector3(-0.2, 1.15, 0), Vector3(2.3, 0.55, 1.6))
		st.set_color(col(Color(0.3, 0.45, 0.6), GLASS))
		MeshUtil.box(st, Vector3(-0.2, 1.15, 0), Vector3(2.0, 0.45, 1.64))
		MeshUtil.box(st, Vector3(0.95, 1.13, 0), Vector3(0.05, 0.42, 1.45), Basis(Vector3(0, 0, 1), 0.6))
	elif kind == 1:
		MeshUtil.box(st, Vector3(0.6, 1.2, 0), Vector3(1.6, 0.7, 1.7))
		st.set_color(col(Color(0.3, 0.45, 0.6), GLASS))
		MeshUtil.box(st, Vector3(0.6, 1.25, 0), Vector3(1.3, 0.45, 1.74))
		st.set_color(col(body.darkened(0.3)))
		MeshUtil.box(st, Vector3(-1.3, 1.0, 0.85), Vector3(1.8, 0.35, 0.08))
		MeshUtil.box(st, Vector3(-1.3, 1.0, -0.85), Vector3(1.8, 0.35, 0.08))
	else:
		MeshUtil.box(st, Vector3(-0.3, 1.5, 0), Vector3(3.6, 1.2, 1.8))
		st.set_color(col(Color(1.0, 0.55, 0.7)))
		MeshUtil.box(st, Vector3(-0.3, 1.5, 0.91), Vector3(2.6, 0.5, 0.04))
		MeshUtil.box(st, Vector3(-0.3, 1.5, -0.91), Vector3(2.6, 0.5, 0.04))
		st.set_color(col(Color(1.0, 0.85, 0.5)))
		MeshUtil.cyl(st, Vector3(-0.8, 2.1, 0), 0.25, 0.0, 0.7, 6, Basis(Vector3(1, 0, 0), PI))
		MeshUtil.sphere(st, Vector3(-0.8, 2.3, 0), Vector3(0.3, 0.3, 0.3), 3, 6)
		st.set_color(col(Color(0.3, 0.45, 0.6), GLASS))
		MeshUtil.box(st, Vector3(1.75, 1.3, 0), Vector3(0.5, 0.6, 1.7))
	st.set_color(col(Color(1, 0.95, 0.7), LIGHT))
	MeshUtil.box(st, Vector3(L * 0.5 + 0.02, 0.72, 0.6), Vector3(0.04, 0.18, 0.3))
	MeshUtil.box(st, Vector3(L * 0.5 + 0.02, 0.72, -0.6), Vector3(0.04, 0.18, 0.3))
	st.set_color(col(Color(0.9, 0.1, 0.1), LIGHT))
	MeshUtil.box(st, Vector3(-L * 0.5 - 0.02, 0.72, 0.65), Vector3(0.04, 0.15, 0.25))
	MeshUtil.box(st, Vector3(-L * 0.5 - 0.02, 0.72, -0.65), Vector3(0.04, 0.15, 0.25))
	st.set_color(col(Color(0.12, 0.12, 0.13)))
	for x in [L * 0.32, -L * 0.32]:
		for z in [0.85, -0.85]:
			MeshUtil.cyl(st, Vector3(x, 0.34, z - 0.12 * sign(z)), 0.34, 0.34, 0.24 * sign(z), 8, Basis(Vector3(1, 0, 0), PI * 0.5))
	return st.commit()

static func discovery_mesh(id: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match id:
		"sedan": return car(Color(0.2, 0.45, 0.85), 0)
		"pickup": return car(Color(0.75, 0.25, 0.18), 1)
		"icecream": return car(Color(0.97, 0.95, 0.92), 2)
		"mailbox":
			st.set_color(col(Color(0.4, 0.3, 0.2))); MeshUtil.box(st, Vector3(0, 0.5, 0), Vector3(0.1, 1.0, 0.1))
			st.set_color(col(Color(0.85, 0.15, 0.15))); MeshUtil.box(st, Vector3(0, 1.1, 0), Vector3(0.5, 0.3, 0.3))
			st.set_color(col(Color(1, 0.85, 0.1))); MeshUtil.box(st, Vector3(0.1, 1.3, 0.17), Vector3(0.05, 0.25, 0.04))
		"gnome":
			st.set_color(col(Color(0.2, 0.45, 0.85))); MeshUtil.cyl(st, Vector3.ZERO, 0.22, 0.15, 0.4, 7)
			st.set_color(col(Color(1, 0.8, 0.65))); MeshUtil.sphere(st, Vector3(0, 0.5, 0), Vector3(0.13, 0.13, 0.13), 3, 6)
			st.set_color(col(Color(1, 1, 1))); MeshUtil.cyl(st, Vector3(0, 0.33, 0.06), 0.12, 0.02, 0.2, 6, Basis(Vector3(1, 0, 0), PI))
			st.set_color(col(Color(0.9, 0.15, 0.15))); MeshUtil.cyl(st, Vector3(0, 0.58, 0), 0.14, 0.0, 0.35, 7)
		"bicycle":
			st.set_color(col(Color(0.85, 0.15, 0.2)))
			for x in [-0.5, 0.5]:
				MeshUtil.cyl(st, Vector3(x, 0.35, -0.03), 0.35, 0.35, 0.06, 10, Basis(Vector3(1, 0, 0), PI * 0.5), false)
			MeshUtil.box(st, Vector3(0, 0.55, 0), Vector3(0.9, 0.06, 0.06), Basis(Vector3(0, 0, 1), 0.25))
			MeshUtil.box(st, Vector3(-0.15, 0.7, 0), Vector3(0.3, 0.06, 0.15))
			MeshUtil.box(st, Vector3(0.45, 0.8, 0), Vector3(0.06, 0.3, 0.5))
		"hydrant":
			st.set_color(col(Color(0.95, 0.2, 0.15))); MeshUtil.cyl(st, Vector3.ZERO, 0.18, 0.16, 0.7, 8)
			MeshUtil.sphere(st, Vector3(0, 0.72, 0), Vector3(0.17, 0.14, 0.17), 3, 8)
			MeshUtil.box(st, Vector3(0, 0.45, 0), Vector3(0.5, 0.12, 0.12))
		"doghouse":
			st.set_color(col(Color(0.75, 0.45, 0.25))); MeshUtil.box(st, Vector3(0, 0.5, 0), Vector3(1.2, 1.0, 1.0))
			_roof_z(st, Vector3(0, 1.0, 0), 1.0, 1.2, 0.6, 0.12, col(Color(0.7, 0.2, 0.2)))
			st.set_color(col(Color(0.12, 0.1, 0.1))); MeshUtil.box(st, Vector3(0.61, 0.4, 0), Vector3(0.04, 0.6, 0.45))
		"grill":
			st.set_color(col(Color(0.15, 0.15, 0.16))); MeshUtil.sphere(st, Vector3(0, 0.85, 0), Vector3(0.35, 0.25, 0.35), 3, 8)
			for a in 3:
				MeshUtil.box(st, Vector3(cos(a * 2.1) * 0.2, 0.35, sin(a * 2.1) * 0.2), Vector3(0.05, 0.7, 0.05))
		"slide":
			st.set_color(col(Color(0.95, 0.75, 0.15)))
			MeshUtil.box(st, Vector3(-1.0, 1.0, 0), Vector3(0.9, 0.08, 0.9))
			for x in [-1.4, -0.6]:
				for z in [-0.4, 0.4]:
					MeshUtil.box(st, Vector3(x, 0.5, z), Vector3(0.08, 1.0, 0.08))
			st.set_color(col(Color(0.2, 0.6, 0.95)))
			MeshUtil.box(st, Vector3(0.3, 0.55, 0), Vector3(2.0, 0.06, 0.7), Basis(Vector3(0, 0, 1), -0.42))
			st.set_color(col(Color(0.9, 0.3, 0.2)))
			MeshUtil.box(st, Vector3(-1.75, 0.5, 0), Vector3(0.6, 0.06, 0.5), Basis(Vector3(0, 0, 1), 1.0))
		"swings":
			st.set_color(col(Color(0.2, 0.55, 0.3)))
			for x in [-1.3, 1.3]:
				MeshUtil.box(st, Vector3(x, 1.1, 0.5), Vector3(0.08, 2.3, 0.08), Basis(Vector3(1, 0, 0), 0.3))
				MeshUtil.box(st, Vector3(x, 1.1, -0.5), Vector3(0.08, 2.3, 0.08), Basis(Vector3(1, 0, 0), -0.3))
			MeshUtil.box(st, Vector3(0, 2.2, 0), Vector3(2.7, 0.08, 0.08))
			st.set_color(col(Color(0.8, 0.85, 0.9)))
			for x in [-0.5, 0.5]:
				MeshUtil.box(st, Vector3(x, 1.4, 0), Vector3(0.03, 1.6, 0.03))
				st.set_color(col(Color(0.9, 0.2, 0.2))); MeshUtil.box(st, Vector3(x, 0.6, 0), Vector3(0.45, 0.05, 0.2)); st.set_color(col(Color(0.8, 0.85, 0.9)))
		"fountain":
			st.set_color(col(Color(0.72, 0.72, 0.7))); MeshUtil.cyl(st, Vector3.ZERO, 1.6, 1.6, 0.5, 12)
			st.set_color(col(Color(0.3, 0.55, 0.75))); MeshUtil.cyl(st, Vector3(0, 0.4, 0), 1.4, 1.4, 0.12, 12)
			st.set_color(col(Color(0.72, 0.72, 0.7))); MeshUtil.cyl(st, Vector3(0, 0.5, 0), 0.25, 0.18, 1.0, 8)
			MeshUtil.cyl(st, Vector3(0, 1.45, 0), 0.7, 0.4, 0.2, 10)
			MeshUtil.sphere(st, Vector3(0, 1.75, 0), Vector3(0.2, 0.2, 0.2), 3, 6)
		"hottub":
			st.set_color(col(Color(0.55, 0.38, 0.25))); MeshUtil.box(st, Vector3(0, 0.45, 0), Vector3(2.0, 0.9, 2.0))
			st.set_color(col(Color(0.3, 0.75, 0.85))); MeshUtil.box(st, Vector3(0, 0.88, 0), Vector3(1.7, 0.05, 1.7))
		"statue":
			st.set_color(col(Color(0.55, 0.55, 0.52))); MeshUtil.box(st, Vector3(0, 0.6, 0), Vector3(1.4, 1.2, 1.4))
			st.set_color(col(Color(0.45, 0.62, 0.55)))
			MeshUtil.box(st, Vector3(0, 1.8, 0), Vector3(0.6, 1.2, 0.4))
			MeshUtil.box(st, Vector3(-0.15, 1.0, 0), Vector3(0.22, 0.6, 0.25))
			MeshUtil.box(st, Vector3(0.15, 1.0, 0), Vector3(0.22, 0.6, 0.25))
			MeshUtil.sphere(st, Vector3(0, 2.6, 0), Vector3(0.22, 0.25, 0.22), 3, 7)
			MeshUtil.box(st, Vector3(0.45, 2.55, 0), Vector3(0.18, 0.75, 0.18), Basis(Vector3(0, 0, 1), -0.4))
			MeshUtil.box(st, Vector3(-0.38, 1.85, 0), Vector3(0.16, 0.7, 0.16))
		"ring", "necklace", "watch", "coinjar", "trophy", "shard", "fossil", "radio", "chest":
			_small_treasure(st, id)
		"snowmobile":
			st.set_color(col(Color(0.95, 0.75, 0.1))); MeshUtil.box(st, Vector3(0.2, 0.55, 0), Vector3(1.8, 0.45, 0.8))
			st.set_color(col(Color(0.15, 0.15, 0.15))); MeshUtil.box(st, Vector3(-0.3, 0.85, 0), Vector3(0.9, 0.2, 0.55))
			MeshUtil.box(st, Vector3(-0.2, 0.2, 0), Vector3(1.6, 0.25, 0.6))
			st.set_color(col(Color(0.6, 0.6, 0.62)))
			for z in [0.45, -0.45]:
				MeshUtil.box(st, Vector3(1.1, 0.1, z), Vector3(1.0, 0.06, 0.12))
			st.set_color(col(Color(0.3, 0.45, 0.6), GLASS)); MeshUtil.box(st, Vector3(0.75, 0.95, 0), Vector3(0.05, 0.35, 0.6), Basis(Vector3(0, 0, 1), 0.5))
		"forklift":
			st.set_color(col(Color(0.95, 0.65, 0.1))); MeshUtil.box(st, Vector3(0, 0.75, 0), Vector3(2.0, 1.0, 1.2))
			st.set_color(col(Color(0.2, 0.2, 0.2))); MeshUtil.box(st, Vector3(-0.2, 1.8, 0), Vector3(1.2, 0.08, 1.1))
			for z in [0.5, -0.5]:
				MeshUtil.box(st, Vector3(-0.7, 1.3, z), Vector3(0.08, 1.0, 0.08)); MeshUtil.box(st, Vector3(0.4, 1.3, z), Vector3(0.08, 1.0, 0.08))
				MeshUtil.box(st, Vector3(1.4, 1.3, z * 0.6), Vector3(0.1, 2.6, 0.1)); MeshUtil.box(st, Vector3(1.9, 0.12, z * 0.6), Vector3(1.0, 0.06, 0.14))
				MeshUtil.cyl(st, Vector3(0.6, 0.3, z * 1.2), 0.3, 0.3, 0.2 * sign(z), 8, Basis(Vector3(1, 0, 0), PI * 0.5))
				MeshUtil.cyl(st, Vector3(-0.6, 0.3, z * 1.2), 0.3, 0.3, 0.2 * sign(z), 8, Basis(Vector3(1, 0, 0), PI * 0.5))
		"container":
			var cc := [Color(0.15, 0.4, 0.7), Color(0.8, 0.3, 0.15), Color(0.2, 0.55, 0.3)]
			st.set_color(col(cc[0])); MeshUtil.box(st, Vector3(0, 1.3, 0), Vector3(6.0, 2.6, 2.4))
			st.set_color(col(cc[0].darkened(0.2)))
			for i in 12:
				MeshUtil.box(st, Vector3(-2.75 + i * 0.5, 1.3, 1.22), Vector3(0.12, 2.5, 0.05))
				MeshUtil.box(st, Vector3(-2.75 + i * 0.5, 1.3, -1.22), Vector3(0.12, 2.5, 0.05))
		"crane":
			st.set_color(col(Color(0.95, 0.75, 0.1)))
			MeshUtil.box(st, Vector3(0, 7.0, 0), Vector3(1.0, 14.0, 1.0))
			MeshUtil.box(st, Vector3(4.0, 14.2, 0), Vector3(12.0, 0.6, 0.8))
			st.set_color(col(Color(0.5, 0.5, 0.52))); MeshUtil.box(st, Vector3(-1.5, 13.6, 0), Vector3(2.0, 1.4, 1.4))
			st.set_color(col(Color(0.2, 0.2, 0.22))); MeshUtil.box(st, Vector3(8.0, 10.0, 0), Vector3(0.05, 8.0, 0.05))
			st.set_color(col(Color(0.6, 0.6, 0.62))); MeshUtil.box(st, Vector3(0, 0.5, 0), Vector3(3.0, 1.0, 3.0))
		"excavator":
			st.set_color(col(Color(0.2, 0.2, 0.22))); MeshUtil.box(st, Vector3(0, 0.45, 0), Vector3(3.6, 0.9, 2.6))
			st.set_color(col(Color(0.95, 0.7, 0.1))); MeshUtil.box(st, Vector3(-0.3, 1.5, 0), Vector3(2.6, 1.2, 2.2))
			MeshUtil.box(st, Vector3(1.5, 2.6, 0.5), Vector3(2.8, 0.4, 0.4), Basis(Vector3(0, 0, 1), 0.6))
			MeshUtil.box(st, Vector3(3.2, 2.2, 0.5), Vector3(0.4, 2.2, 0.4), Basis(Vector3(0, 0, 1), -0.3))
			st.set_color(col(Color(0.3, 0.45, 0.6), GLASS)); MeshUtil.box(st, Vector3(0.4, 2.3, -0.6), Vector3(0.9, 0.9, 0.9))
		"generator":
			st.set_color(col(Color(0.2, 0.5, 0.3))); MeshUtil.box(st, Vector3(0, 0.9, 0), Vector3(3.0, 1.8, 1.6))
			st.set_color(col(Color(0.3, 0.3, 0.32))); MeshUtil.cyl(st, Vector3(1.0, 1.8, 0.3), 0.15, 0.15, 0.9, 6)
			st.set_color(col(Color(0.3, 1.0, 0.4), LIGHT)); MeshUtil.box(st, Vector3(-1.51, 1.2, 0.3), Vector3(0.04, 0.2, 0.3))
		"safe":
			st.set_color(col(Color(0.3, 0.32, 0.35))); MeshUtil.box(st, Vector3(0, 0.6, 0), Vector3(1.0, 1.2, 1.0))
			st.set_color(col(Color(0.85, 0.75, 0.3))); MeshUtil.cyl(st, Vector3(0.51, 0.65, 0), 0.15, 0.15, 0.05, 8, Basis(Vector3(0, 0, 1), -PI * 0.5))
		"robot":
			st.set_color(col(Color(0.95, 0.45, 0.1))); MeshUtil.cyl(st, Vector3.ZERO, 0.6, 0.5, 0.6, 8)
			MeshUtil.box(st, Vector3(0, 1.4, 0), Vector3(0.4, 1.6, 0.4), Basis(Vector3(0, 0, 1), 0.3))
			MeshUtil.box(st, Vector3(0.9, 2.2, 0), Vector3(1.6, 0.3, 0.3), Basis(Vector3(0, 0, 1), -0.4))
			st.set_color(col(Color(0.3, 0.8, 1.0), LIGHT)); MeshUtil.box(st, Vector3(1.7, 1.9, 0), Vector3(0.2, 0.2, 0.2))
		"truck":
			st.set_color(col(Color(0.15, 0.3, 0.7))); MeshUtil.box(st, Vector3(4.0, 1.6, 0), Vector3(2.2, 2.4, 2.4))
			st.set_color(col(Color(0.3, 0.45, 0.6), GLASS)); MeshUtil.box(st, Vector3(5.12, 2.1, 0), Vector3(0.05, 0.9, 2.1))
			st.set_color(col(Color(0.85, 0.85, 0.88))); MeshUtil.box(st, Vector3(-1.5, 2.0, 0), Vector3(8.5, 2.8, 2.5))
			st.set_color(col(Color(0.12, 0.12, 0.13)))
			for x in [4.3, 2.0, -3.5, -4.8]:
				for z in [1.1, -1.1]:
					MeshUtil.cyl(st, Vector3(x, 0.5, z - 0.15 * sign(z)), 0.5, 0.5, 0.3 * sign(z), 8, Basis(Vector3(1, 0, 0), PI * 0.5))
		"barrels":
			for i in 4:
				st.set_color(col([Color(0.2, 0.4, 0.75), Color(0.85, 0.3, 0.15)][i % 2]))
				MeshUtil.cyl(st, Vector3((i % 2) * 0.7 - 0.35, 0, (i / 2) * 0.7 - 0.35), 0.3, 0.3, 0.9, 8)
		"core":
			st.set_color(col(Color(0.35, 0.35, 0.4))); MeshUtil.cyl(st, Vector3.ZERO, 1.2, 1.0, 0.6, 8)
			st.set_color(col(Color(1.0, 0.5, 0.15), LIGHT)); MeshUtil.sphere(st, Vector3(0, 1.4, 0), Vector3(0.7, 0.8, 0.7), 4, 8)
			st.set_color(col(Color(0.35, 0.35, 0.4)))
			for a in 4:
				MeshUtil.box(st, Vector3(cos(a * PI * 0.5) * 0.8, 1.2, sin(a * PI * 0.5) * 0.8), Vector3(0.15, 1.8, 0.15))
		_:
			st.set_color(col(Color(0.8, 0.6, 0.3))); MeshUtil.box(st, Vector3(0, 0.3, 0), Vector3(0.6, 0.6, 0.6))
	return st.commit()

static func _small_treasure(st: SurfaceTool, id: String) -> void:
	# Small items sit on a little pedestal of frozen dirt so they read from above.
	match id:
		"ring":
			st.set_color(col(Color(1.0, 0.8, 0.2), LIGHT))
			for i in 10:
				var a0 := TAU * i / 10.0
				MeshUtil.box(st, Vector3(cos(a0) * 0.22, 0.25, sin(a0) * 0.22), Vector3(0.1, 0.08, 0.1), Basis(Vector3.UP, -a0))
			st.set_color(col(Color(0.7, 0.95, 1.0), LIGHT)); MeshUtil.sphere(st, Vector3(0.22, 0.33, 0), Vector3(0.09, 0.09, 0.09), 2, 5)
		"necklace":
			st.set_color(col(Color(0.9, 0.95, 1.0), LIGHT))
			for i in 14:
				var a0 := TAU * i / 14.0
				MeshUtil.sphere(st, Vector3(cos(a0) * 0.35, 0.2, sin(a0) * 0.28), Vector3(0.05, 0.05, 0.05), 2, 4)
			st.set_color(col(Color(0.5, 0.85, 1.0), LIGHT)); MeshUtil.sphere(st, Vector3(0, 0.22, 0.35), Vector3(0.11, 0.11, 0.11), 2, 6)
		"watch":
			st.set_color(col(Color(0.95, 0.8, 0.3), LIGHT)); MeshUtil.cyl(st, Vector3(0, 0.15, 0), 0.25, 0.25, 0.08, 12)
			st.set_color(col(Color(0.95, 0.95, 0.9))); MeshUtil.cyl(st, Vector3(0, 0.235, 0), 0.2, 0.2, 0.01, 12)
		"coinjar":
			st.set_color(col(Color(0.75, 0.9, 0.95), GLASS)); MeshUtil.cyl(st, Vector3(0, 0, 0), 0.3, 0.3, 0.7, 10)
			st.set_color(col(Color(1.0, 0.8, 0.25), LIGHT)); MeshUtil.cyl(st, Vector3(0, 0.02, 0), 0.27, 0.27, 0.45, 10)
		"trophy":
			st.set_color(col(Color(1.0, 0.8, 0.2), LIGHT))
			MeshUtil.box(st, Vector3(0, 0.1, 0), Vector3(0.4, 0.2, 0.4)); MeshUtil.cyl(st, Vector3(0, 0.2, 0), 0.06, 0.06, 0.3, 6)
			MeshUtil.cyl(st, Vector3(0, 0.5, 0), 0.08, 0.28, 0.4, 8)
		"shard":
			st.set_color(col(Color(0.4, 0.9, 1.0), LIGHT))
			MeshUtil.cyl(st, Vector3(0, 0, 0), 0.25, 0.0, 1.2, 5)
			MeshUtil.cyl(st, Vector3(0.25, 0, 0.1), 0.15, 0.0, 0.7, 5, Basis(Vector3(0, 0, 1), -0.3))
		"fossil":
			st.set_color(col(Color(0.65, 0.58, 0.5))); MeshUtil.box(st, Vector3(0, 0.15, 0), Vector3(1.0, 0.3, 0.8))
			st.set_color(col(Color(0.45, 0.38, 0.3)))
			for i in 7:
				MeshUtil.box(st, Vector3(-0.3 + i * 0.1, 0.32, 0), Vector3(0.06, 0.06, 0.5 - abs(i - 3) * 0.06))
		"radio":
			st.set_color(col(Color(0.55, 0.32, 0.18))); MeshUtil.box(st, Vector3(0, 0.3, 0), Vector3(0.8, 0.6, 0.35))
			st.set_color(col(Color(0.85, 0.8, 0.6))); MeshUtil.box(st, Vector3(-0.15, 0.3, 0.18), Vector3(0.4, 0.4, 0.02))
			st.set_color(col(Color(1.0, 0.7, 0.3), LIGHT)); MeshUtil.cyl(st, Vector3(0.25, 0.3, 0.18), 0.07, 0.07, 0.03, 8, Basis(Vector3(1, 0, 0), PI * 0.5))
		"chest":
			st.set_color(col(Color(0.5, 0.3, 0.15))); MeshUtil.box(st, Vector3(0, 0.3, 0), Vector3(1.0, 0.6, 0.65))
			st.set_color(col(Color(0.55, 0.33, 0.17))); MeshUtil.box(st, Vector3(0, 0.68, 0), Vector3(1.02, 0.2, 0.67))
			st.set_color(col(Color(1.0, 0.8, 0.2), LIGHT)); MeshUtil.box(st, Vector3(0, 0.5, 0.34), Vector3(0.15, 0.2, 0.03))
			MeshUtil.box(st, Vector3(0.35, 0.4, 0), Vector3(0.08, 0.8, 0.7)); MeshUtil.box(st, Vector3(-0.35, 0.4, 0), Vector3(0.08, 0.8, 0.7))
