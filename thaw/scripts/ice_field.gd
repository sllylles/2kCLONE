extends Node3D
class_name IceField
## A region's frozen layer: a grid of 0.5 m cells, each holding four stacked material layers
## (thick ice at the bottom, then thin ice, packed snow, powder snow on top). Rendered as chunked
## smooth surfaces that are rebuilt only where something changed. All "physics" of the ice is logical:
## nothing here is a rigid body.

signal cell_thawed(ix: int, iz: int)
signal slab_broken(pos: Vector3, mat: int)

const CELL := 0.5
const CHUNK := 32
const QUANT := 0.02  # save resolution (m)

enum G { GRASS, ROAD, CONCRETE, SIDEWALK, DIRT, WATER, BLOCKED, SAND }

var region_id := ""
var nx := 0
var nz := 0
var lay := PackedFloat32Array()  # thickness (m) per material per cell: lay[m * nc + i]
var nc := 0
var crack := PackedFloat32Array()
var orig := PackedFloat32Array()   # starting thickness, to tint dug-out snow
var ground := PackedByteArray()
var thawed := PackedByteArray()
var total0 := 0.0
var total := 0.0
var cx := 0
var cz := 0
var chunk_ice: Array = []       # MeshInstance3D per chunk
var chunk_ground: Array = []
var dirty_ice := {}
var dirty_ground := {}
var view_dist := 60.0
var focus := Vector3.ZERO
var ice_mat: ShaderMaterial
var ground_mat: ShaderMaterial
var noise_seed := 1
var final_sweep := false
var sweep_t := 0.0
var changed_chunks := {}        # chunk keys changed since last object refresh
var flowers: Dictionary = {}    # chunk key -> MultiMeshInstance3D
var flower_cells: Dictionary = {} # cell index -> [chunk key, instance id]
var growing: Array = []         # [mmi, id, transform, t]

func setup(id: String, w: int, h: int, pos: Vector3) -> void:
	region_id = id
	nx = w
	nz = h
	position = pos
	nc = nx * nz
	lay.resize(Data.LAYERS * nc)
	crack.resize(nx * nz)
	ground.resize(nx * nz)
	thawed.resize(nx * nz)
	cx = int(ceil(float(nx) / CHUNK))
	cz = int(ceil(float(nz) / CHUNK))
	ice_mat = ShaderMaterial.new()
	ice_mat.shader = preload("res://scripts/ice.gdshader")
	ground_mat = ShaderMaterial.new()
	ground_mat.shader = preload("res://scripts/ground.gdshader")

func idx(ix: int, iz: int) -> int:
	return iz * nx + ix

func in_grid(ix: int, iz: int) -> bool:
	return ix >= 0 and iz >= 0 and ix < nx and iz < nz

func cell_total(i: int) -> float:
	return lay[0 * nc + i] + lay[1 * nc + i] + lay[2 * nc + i] + lay[3 * nc + i]

## Called after the world builder filled layers/ground: computes totals and builds meshes.
func finalize(saved: Dictionary) -> void:
	total0 = 0.0
	orig.resize(nx * nz)
	for i in nx * nz:
		orig[i] = cell_total(i)
		total0 += orig[i]
	if not saved.is_empty():
		restore(saved)
	total = 0.0
	for i in nx * nz:
		var t := cell_total(i)
		total += t
		if t < 0.005 and ground[i] != G.BLOCKED:
			thawed[i] = 1
	for kz in cz:
		for kx in cx:
			var mi := MeshInstance3D.new()
			mi.material_override = ice_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			chunk_ice.append(mi)
			var mg := MeshInstance3D.new()
			mg.material_override = ground_mat
			mg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mg)
			chunk_ground.append(mg)
			dirty_ice[kz * cx + kx] = true
			dirty_ground[kz * cx + kx] = true
	_build_flowers()

func progress() -> float:
	if total0 <= 0.0:
		return 1.0
	if final_sweep and total <= 0.0001:
		return 1.0
	return clamp(1.0 - total / total0, 0.0, 1.0)

# ---------------- queries ----------------
func world_to_cell(p: Vector3) -> Vector2:
	return Vector2((p.x - position.x) / CELL, (p.z - position.z) / CELL)

func contains(p: Vector3) -> bool:
	var c := world_to_cell(p)
	return c.x >= 0 and c.y >= 0 and c.x < nx and c.y < nz

## Smoothed surface height (bilinear over cell centres).
func height_at(p: Vector3) -> float:
	var c := world_to_cell(p) - Vector2(0.5, 0.5)
	var x0 := int(floor(c.x))
	var z0 := int(floor(c.y))
	var fx := c.x - x0
	var fz := c.y - z0
	var h00 := _th(x0, z0)
	var h10 := _th(x0 + 1, z0)
	var h01 := _th(x0, z0 + 1)
	var h11 := _th(x0 + 1, z0 + 1)
	return lerp(lerp(h00, h10, fx), lerp(h01, h11, fx), fz)

func _th(ix: int, iz: int) -> float:
	ix = clampi(ix, 0, nx - 1)
	iz = clampi(iz, 0, nz - 1)
	return cell_total(idx(ix, iz))

func top_material(i: int) -> int:
	for m in Data.LAYERS:  # powder (0) is on top, thick (3) at the bottom
		if lay[m * nc + i] > 0.0005:
			return m
	return -1

## Hardest material the tool would hit next in the area (for "too hard" hints).
func hardest_top(p: Vector3, r: float) -> int:
	var best := -1
	_for_cells(p, r, func(i, _w):
		var m := top_material(i)
		if m > best:
			best = m)
	return best

func ice_in_area(p: Vector3, r: float) -> float:
	var s := [0.0]
	_for_cells(p, r, func(i, _w): s[0] += cell_total(i))
	return s[0]

func _for_cells(p: Vector3, r: float, f: Callable) -> void:
	var c := world_to_cell(p)
	var rc := r / CELL
	var x0 := maxi(0, int(floor(c.x - rc)))
	var x1 := mini(nx - 1, int(ceil(c.x + rc)))
	var z0 := maxi(0, int(floor(c.y - rc)))
	var z1 := mini(nz - 1, int(ceil(c.y + rc)))
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var dx := ix + 0.5 - c.x
			var dz := iz + 0.5 - c.y
			var d := sqrt(dx * dx + dz * dz)
			if d <= rc + 0.35:
				f.call(idx(ix, iz), clamp(1.0 - d / (rc + 0.5), 0.15, 1.0))

# ---------------- removal ----------------
## Remove material around p. amount = m3 for this call. Returns
## { vol: [per material], crystals, blocked: hardest blocked material or -1, slabs: n }
func remove(p: Vector3, r: float, amount: float, tier: int, mode: String, two_layers := false, chain := false) -> Dictionary:
	var res := { "vol": [0.0, 0.0, 0.0, 0.0], "blocked": -1, "slabs": 0, "slab_pos": [] }
	if amount <= 0.0:
		return res
	var cells := []
	var wsum := [0.0]
	_for_cells(p, r, func(i, w):
		if ground[i] != G.BLOCKED and cell_total(i) > 0.0005:
			cells.append([i, w])
			wsum[0] += w)
	if cells.is_empty():
		return res
	var area: float = wsum[0] * CELL * CELL
	var depth: float = amount / max(area, 0.05)  # metres removed at weight 1
	for cw in cells:
		var i: int = cw[0]
		var d: float = depth * cw[1]
		if mode == "drill":
			# cut every layer, top-down, sharing the depth
			var left := d * 1.6
			for m in Data.LAYERS:
				if left <= 0.0:
					break
				if lay[m * nc + i] <= 0.0:
					continue
				if Data.MATERIALS[m].tier > tier:
					res.blocked = max(res.blocked, m)
					break
				var take: float = min(lay[m * nc + i], left / Data.MATERIALS[m].hard * 1.2)
				_take(i, m, take, res)
				left -= take * Data.MATERIALS[m].hard / 1.2
			continue
		var passes := 2 if two_layers else 1
		for _pass in passes:
			var m := top_material(i)
			if m < 0:
				break
			var mat: Dictionary = Data.MATERIALS[m]
			if mat.tier > tier:
				res.blocked = max(res.blocked, m)
				break
			if mode == "crack" and mat.tier >= 3:
				# Hard ice: hits build up cracks, then a slab breaks off
				crack[i] += d * 6.0 / mat.hard
				if crack[i] >= 1.0:
					_break_slab(i, m, res, chain)
			elif mode == "melt":
				_take(i, m, min(lay[m * nc + i], d / sqrt(mat.hard)), res)
			else:
				_take(i, m, min(lay[m * nc + i], d / mat.hard), res)
	return res

func _break_slab(i: int, m: int, res: Dictionary, chain: bool) -> void:
	crack[i] = 0.0
	_take(i, m, min(lay[m * nc + i], 0.22), res)
	res.slabs += 1
	var ix := i % nx
	var iz := i / nx
	var wp := position + Vector3((ix + 0.5) * CELL, cell_total(i) + 0.1, (iz + 0.5) * CELL)
	if res.slab_pos.size() < 4:
		res.slab_pos.append([wp, m])
	if chain:
		for o in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var jx: int = ix + o[0]
			var jz: int = iz + o[1]
			if in_grid(jx, jz):
				var j := idx(jx, jz)
				var mj := top_material(j)
				if mj >= 2:
					crack[j] += 0.45
					if crack[j] >= 1.0 and res.slabs < 12:
						_break_slab(j, mj, res, false)
					_mark(jx, jz)

func _take(i: int, m: int, amt: float, res: Dictionary) -> void:
	if amt <= 0.0:
		return
	lay[m * nc + i] -= amt
	if lay[m * nc + i] < 0.004:
		amt += lay[m * nc + i]
		lay[m * nc + i] = 0.0
	res.vol[m] += amt * CELL * CELL
	total -= amt
	var ix := i % nx
	var iz := i / nx
	_mark(ix, iz)
	if cell_total(i) < 0.004:
		for mm in Data.LAYERS:
			total -= lay[mm * nc + i]
			lay[mm * nc + i] = 0.0
		crack[i] = 0.0
		if thawed[i] == 0:
			thawed[i] = 1
			dirty_ground[(iz / CHUNK) * cx + ix / CHUNK] = true
			_grow_flower(i)
			cell_thawed.emit(ix, iz)

func _mark(ix: int, iz: int) -> void:
	# The surface vertex on a chunk edge belongs to both chunks
	var kx := ix / CHUNK
	var kz := iz / CHUNK
	var k := kz * cx + kx
	dirty_ice[k] = true
	changed_chunks[k] = true
	var lx := ix % CHUNK
	var lz := iz % CHUNK
	if lx == 0 and kx > 0: dirty_ice[k - 1] = true
	if lz == 0 and kz > 0: dirty_ice[k - cx] = true
	if lx == 0 and lz == 0 and kx > 0 and kz > 0: dirty_ice[k - cx - 1] = true
	if lx == CHUNK - 1 and kx < cx - 1: dirty_ice[k + 1] = true
	if lz == CHUNK - 1 and kz < cz - 1: dirty_ice[k + cx] = true

## Melt everything left (the region's final thaw wave).
func start_final_sweep() -> void:
	final_sweep = true
	sweep_t = 0.0

# ---------------- per-frame ----------------
func _process(delta: float) -> void:
	if final_sweep and total > 0.0001:
		sweep_t += delta
		var r := sweep_t * 14.0
		var centre := Vector3(nx * CELL * 0.5, 0, nz * CELL * 0.5)
		for i in nx * nz:
			if cell_total(i) <= 0.0:
				continue
			var ix := i % nx
			var iz := i / nx
			var d := Vector2((ix + 0.5) * CELL - centre.x, (iz + 0.5) * CELL - centre.z).length()
			if d < r:
				var res := { "vol": [0.0, 0.0, 0.0, 0.0], "blocked": -1, "slabs": 0, "slab_pos": [] }
				for m in Data.LAYERS:
					_take(i, m, lay[m * nc + i] + 0.01, res)
		if sweep_t > 20.0:
			total = 0.0
	# Grow flowers that just appeared
	for g in growing.duplicate():
		g[3] += delta * 1.6
		var s: float = min(1.0, g[3])
		var t: Transform3D = g[2]
		g[0].multimesh.set_instance_transform(g[1], t.scaled_local(Vector3.ONE * max(0.001, s)))
		if s >= 1.0:
			growing.erase(g)
	# Rebuild a few dirty chunks per frame, nearest first
	var budget := 3
	var t_start := Time.get_ticks_usec()
	if not dirty_ice.is_empty():
		var keys := dirty_ice.keys()
		keys.sort_custom(func(a, b): return _chunk_dist(a) < _chunk_dist(b))
		for k in keys:
			if budget <= 0:
				break
			if _chunk_dist(k) > view_dist + 16.0:
				continue  # stays dirty until the player comes closer
			_build_ice(k)
			dirty_ice.erase(k)
			budget -= 1
			if Time.get_ticks_usec() - t_start > 5000:
				budget = 0
	if not dirty_ground.is_empty() and budget > 0:
		for k in dirty_ground.keys():
			if _chunk_dist(k) > view_dist + 16.0:
				continue
			_build_ground(k)
			dirty_ground.erase(k)
			break
	# Chunk visibility (chunk-based loading)
	for k in chunk_ice.size():
		var vis := _chunk_dist(k) <= view_dist + 12.0
		chunk_ice[k].visible = vis
		chunk_ground[k].visible = vis
		if flowers.has(k):
			flowers[k].visible = vis and _chunk_dist(k) <= view_dist * 0.7

func _chunk_dist(k: int) -> float:
	var kx := k % cx
	var kz := k / cx
	var c := position + Vector3((kx + 0.5) * CHUNK * CELL, 0, (kz + 0.5) * CHUNK * CELL)
	return max(0.0, Vector2(c.x - focus.x, c.z - focus.z).length() - CHUNK * CELL * 0.7)

# ---------------- meshes ----------------
func _corner_h(ix: int, iz: int) -> float:
	var s := 0.0
	var n := 0
	for o in [[-1, -1], [0, -1], [-1, 0], [0, 0]]:
		var x: int = ix + o[0]
		var z: int = iz + o[1]
		if x >= 0 and z >= 0 and x < nx and z < nz:
			var i := idx(x, z)
			if ground[i] != G.BLOCKED:
				s += cell_total(i)
				n += 1
	return s / max(1, n)

func _hash(ix: int, iz: int) -> float:
	var h := (ix * 374761393 + iz * 668265263 + noise_seed * 982451653) & 0x7fffffff
	h = (h ^ (h >> 13)) * 1274126177 & 0x7fffffff
	return float(h % 1000) / 1000.0

func _build_ice(k: int) -> void:
	var kx := k % cx
	var kz := k / cx
	var x0 := kx * CHUNK
	var z0 := kz * CHUNK
	var w := mini(CHUNK, nx - x0)
	var h := mini(CHUNK, nz - z0)
	var vw := w + 1
	var hs := PackedFloat32Array()
	hs.resize(vw * (h + 1))
	var cols := PackedColorArray()
	cols.resize(vw * (h + 1))
	var cr := PackedFloat32Array()
	cr.resize(vw * (h + 1))
	var any := false
	# per-cell cache for the chunk plus a one-cell border: total, colour, crack, valid
	var pw := w + 2
	var ph := h + 2
	var ct := PackedFloat32Array()
	ct.resize(pw * ph)
	var cc := PackedColorArray()
	cc.resize(pw * ph)
	var ck := PackedFloat32Array()
	ck.resize(pw * ph)
	var cv := PackedByteArray()
	cv.resize(pw * ph)   # 0 = outside/blocked, 1 = ground (no ice), 2 = ice
	var mcols: Array = []
	for m in Data.LAYERS:
		mcols.append(Data.MATERIALS[m].color)
	for pz in ph:
		var z := z0 + pz - 1
		for px in pw:
			var x := x0 + px - 1
			var j := pz * pw + px
			if x < 0 or z < 0 or x >= nx or z >= nz:
				continue
			var i := z * nx + x
			if ground[i] == G.BLOCKED:
				continue
			var t := lay[i] + lay[nc + i] + lay[2 * nc + i] + lay[3 * nc + i]
			ct[j] = t
			cv[j] = 1
			if t > 0.0005:
				var m := 0
				while m < 3 and lay[m * nc + i] <= 0.0005:
					m += 1
				var mc: Color = mcols[m]
				# deeper columns read slightly bluer
				var col := Color(mc.r - t * 0.03, mc.g - t * 0.015, mc.b, mc.a)
				if m <= 1:
					# freshly dug snow is compacted and shadowed: tint trails blue
					var dug: float = clamp((orig[i] - t) / 0.3, 0.0, 1.0) * 0.6
					col = col.lerp(Color(0.5, 0.64, 0.84, col.a), dug)
				cc[j] = col
				ck[j] = crack[i]
				cv[j] = 2
	for vz in h + 1:
		for vx in vw:
			# the four cells around this corner are (vx, vz) .. (vx+1, vz+1) in cache space
			var j0 := vz * pw + vx
			var s := 0.0
			var ns := 0
			var col := Color(0, 0, 0, 0)
			var n := 0.0
			var c := 0.0
			for j in [j0, j0 + 1, j0 + pw, j0 + pw + 1]:
				if cv[j] > 0:
					s += ct[j]
					ns += 1
					if cv[j] == 2:
						col += cc[j]
						n += 1.0
						c = max(c, ck[j])
			var hh: float = s / max(1, ns)
			if n > 0:
				col /= n
				col.a = col.a * clamp(n / 2.0, 0.0, 1.0)
				any = true
			if hh > 0.06:
				hh += (_hash(x0 + vx, z0 + vz) - 0.5) * 0.08
			elif hh < 0.005:
				hh = -0.04
			hs[vz * vw + vx] = hh
			cols[vz * vw + vx] = col
			cr[vz * vw + vx] = c
	var mi: MeshInstance3D = chunk_ice[k]
	if not any:
		mi.mesh = null
		return
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var vcols := PackedColorArray()
	var uvs := PackedVector2Array()
	var ids := PackedInt32Array()
	verts.resize(vw * (h + 1))
	norms.resize(vw * (h + 1))
	uvs.resize(vw * (h + 1))
	for vz in h + 1:
		for vx in vw:
			var j := vz * vw + vx
			verts[j] = Vector3((x0 + vx) * CELL, hs[j], (z0 + vz) * CELL)
			var hl := hs[vz * vw + maxi(vx - 1, 0)]
			var hr := hs[vz * vw + mini(vx + 1, w)]
			var hd := hs[maxi(vz - 1, 0) * vw + vx]
			var hu := hs[mini(vz + 1, h) * vw + vx]
			norms[j] = Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			uvs[j] = Vector2(cr[j], hs[j])
	for vz in h:
		for vx in w:
			var a := vz * vw + vx
			var b := a + 1
			var c := a + vw
			var d := c + 1
			if cols[a].a <= 0.01 and cols[b].a <= 0.01 and cols[c].a <= 0.01 and cols[d].a <= 0.01:
				continue
			ids.append_array([a, b, c, b, d, c])
	if ids.is_empty():
		mi.mesh = null
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = ids
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh = am

const GROUND_COLORS := [
	Color(0.36, 0.62, 0.27), Color(0.24, 0.25, 0.28), Color(0.62, 0.62, 0.60), Color(0.72, 0.70, 0.66),
	Color(0.48, 0.38, 0.27), Color(0.20, 0.32, 0.40), Color(0.3, 0.3, 0.3), Color(0.86, 0.80, 0.62),
]

func _build_ground(k: int) -> void:
	var kx := k % cx
	var kz := k / cx
	var x0 := kx * CHUNK
	var z0 := kz * CHUNK
	var w := mini(CHUNK, nx - x0)
	var h := mini(CHUNK, nz - z0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for iz in range(z0, z0 + h):
		for ix in range(x0, x0 + w):
			var i := idx(ix, iz)
			var g := ground[i]
			if g == G.BLOCKED or g == G.WATER:
				continue
			var c: Color = GROUND_COLORS[g]
			var n := _hash(ix, iz)
			if g == G.GRASS:
				c = c.lerp(Color(0.48, 0.72, 0.30), n * 0.5)
			else:
				c = c.lightened((n - 0.5) * 0.08)
			if thawed[i] == 0:
				# still frozen underneath: frosty, desaturated
				c = c.lerp(Color(0.80, 0.86, 0.92), 0.65)
			st.set_color(c)
			var y := 0.0
			var p0 := Vector3(ix * CELL, y, iz * CELL)
			st.add_vertex(p0)
			st.add_vertex(p0 + Vector3(CELL, 0, 0))
			st.add_vertex(p0 + Vector3(0, 0, CELL))
			st.add_vertex(p0 + Vector3(CELL, 0, 0))
			st.add_vertex(p0 + Vector3(CELL, 0, CELL))
			st.add_vertex(p0 + Vector3(0, 0, CELL))
	chunk_ground[k].mesh = st.commit()

# ---------------- flowers ----------------
func _build_flowers() -> void:
	var fmesh := _flower_mesh()
	var per: Dictionary = {}
	for i in nx * nz:
		if ground[i] != G.GRASS:
			continue
		var ix := i % nx
		var iz := i / nx
		if _hash(ix * 7 + 3, iz * 13 + 1) > 0.22:
			continue
		var k := (iz / CHUNK) * cx + ix / CHUNK
		if not per.has(k):
			per[k] = []
		per[k].append(i)
	for k in per:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = fmesh
		mm.instance_count = per[k].size()
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fm := StandardMaterial3D.new()
		fm.vertex_color_use_as_albedo = true
		fm.vertex_color_is_srgb = true
		fm.roughness = 0.9
		mmi.material_override = fm
		add_child(mmi)
		flowers[k] = mmi
		var pal := [Color(1, 0.85, 0.2), Color(1, 0.45, 0.55), Color(0.85, 0.5, 1.0), Color(1, 1, 1), Color(0.4, 0.75, 1.0), Color(1, 0.55, 0.2)]
		for j in per[k].size():
			var i: int = per[k][j]
			var ix := i % nx
			var iz := i / nx
			var t := Transform3D(Basis(Vector3.UP, _hash(ix, iz) * TAU), Vector3((ix + _hash(ix + 5, iz)) * CELL, 0, (iz + _hash(ix, iz + 9)) * CELL))
			t = t.scaled_local(Vector3.ONE * (0.7 + _hash(ix + 1, iz + 2) * 0.6))
			mm.set_instance_color(j, pal[int(_hash(ix + 11, iz) * pal.size()) % pal.size()])
			flower_cells[i] = [k, j, t]
			mm.set_instance_transform(j, t if thawed[i] == 1 else t.scaled_local(Vector3.ONE * 0.001))

func _grow_flower(i: int) -> void:
	if flower_cells.has(i):
		var f: Array = flower_cells[i]
		growing.append([flowers[f[0]], f[1], f[2], 0.0])

func _flower_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# stem (green) + 4-petal blossom (instance colour) + grass tuft
	var green := Color(0.25, 0.6, 0.2)
	st.set_color(green)
	MeshUtil.box(st, Vector3(0, 0.12, 0), Vector3(0.03, 0.24, 0.03))
	for a in 3:
		var b := Basis(Vector3.UP, a * 2.1)
		MeshUtil.quad_tri(st, b * Vector3(-0.06, 0, 0), b * Vector3(0.06, 0, 0), b * Vector3(0.02, 0.18, 0.05))
	st.set_color(Color(1, 1, 1))
	for a in 4:
		var b := Basis(Vector3.UP, a * PI * 0.5)
		MeshUtil.box(st, Vector3(0, 0.26, 0) + b * Vector3(0.06, 0, 0), Vector3(0.08, 0.03, 0.06), b)
	st.set_color(Color(1, 0.85, 0.3))
	MeshUtil.box(st, Vector3(0, 0.27, 0), Vector3(0.05, 0.04, 0.05))
	return st.commit()

# ---------------- save ----------------
func save_dict() -> Dictionary:
	var d := { "w": nx, "h": nz, "final": final_sweep and total <= 0.0001 }
	for m in Data.LAYERS:
		var b := PackedByteArray()
		b.resize(nx * nz)
		for i in nx * nz:
			b[i] = clampi(int(ceil(lay[m * nc + i] / QUANT - 0.01)), 0, 255)
		d["l%d" % m] = Marshalls.raw_to_base64(b.compress(FileAccess.COMPRESSION_DEFLATE))
	return d

func restore(d: Dictionary) -> void:
	if int(d.get("w", 0)) != nx or int(d.get("h", 0)) != nz:
		return
	for m in Data.LAYERS:
		if not d.has("l%d" % m):
			continue
		var b := Marshalls.base64_to_raw(d["l%d" % m]).decompress(nx * nz, FileAccess.COMPRESSION_DEFLATE)
		if b.size() != nx * nz:
			continue
		for i in nx * nz:
			lay[m * nc + i] = min(lay[m * nc + i], b[i] * QUANT)
	if d.get("final", false):
		lay.fill(0.0)
		final_sweep = true
