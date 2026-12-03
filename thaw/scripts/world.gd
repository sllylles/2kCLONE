extends Node3D
class_name World
## Builds the regions (ground, ice, buildings, props, discoveries), keeps restoration up to date and
## answers movement/collision queries for the player and vehicles.

signal region_completed(id: String)
signal prop_revealed(prop: Prop)
signal house_restored(prop: Prop)

const REGIONS := {
	"suburb": { "name": "Frozen Suburb", "origin": Vector3(0, 0, 0), "w": 144, "h": 220, "value": 1.0 },
	"industrial": { "name": "Industrial District", "origin": Vector3(0, 0, 110), "w": 144, "h": 160, "value": 8.0 },
}
const ORDER := ["suburb", "industrial"]

var fields := {}            # id -> IceField
var props: Array = []
var chunk_props := {}       # field id -> { chunk key -> [props] }
var obj_shader: Shader
var water_mat: ShaderMaterial
var pond_cells := PackedInt32Array()
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var gate: Node3D
var gate_melt := -1.0
var refresh_t := 0.0
var pond_thaw := 0.0
var completed := {}
var noise := FastNoiseLite.new()
var birds: Node3D
var warmth := 0.0
var house_count := 0
var houses_restored := 0
var converter_pos := Vector3(31, 0, 5)
var shop_pos := Vector3(42, 0, 5)
var plow_home := Vector3(53, 0, 5.5)

func _ready() -> void:
	add_to_group("saveable")

func build() -> void:
	obj_shader = preload("res://scripts/obj.gdshader")
	noise.seed = 7
	noise.frequency = 0.08
	_environment()
	for id in ORDER:
		var r: Dictionary = REGIONS[id]
		var f := IceField.new()
		f.name = "Ice_" + id
		add_child(f)
		f.setup(id, r.w, r.h, r.origin)
		f.noise_seed = 3 if id == "suburb" else 11
		f.set_meta("value", r.value)
		fields[id] = f
		chunk_props[id] = {}
	_layout_suburb(fields.suburb)
	_layout_industrial(fields.industrial)
	_base()
	_decor()
	for id in ORDER:
		var f: IceField = fields[id]
		# nothing can be dug inside buildings
		for i in f.nc:
			if f.ground[i] == IceField.G.BLOCKED:
				for m in Data.LAYERS:
					f.lay[m * f.nc + i] = 0.0
		# baselines before restoring the save, so restoration is measured from the original ice
		for p in props:
			if p.field == f:
				p.set_baseline(p.measure(p.cells), p.measure(p.foot))
		f.finalize(Game.regions.get(id, {}))
		f.cell_thawed.connect(_on_cell_thawed.bind(f))
	_gate()
	for p in props:
		p.refresh()
		p.frost = p.frost_target
		p.mat.set_shader_parameter("frost", p.frost)
		if p.kind == "discovery" and Game.found.has(p.disc_id):
			p.is_revealed = true
			if p.small:
				p.visible = false
		elif p.kind == "discovery" and p.is_revealed and not Game.found.has(p.disc_id):
			p.is_revealed = false  # revealed while saving: let it fire again
		if p.kind == "house" and p.is_restored:
			houses_restored += 1
	for id in ORDER:
		Game.region_progress[id] = fields[id].progress()
		if fields[id].progress() >= 0.9999:
			completed[id] = true
	if completed.has("suburb") and not "industrial" in Game.unlocked:
		Game.unlocked.append("industrial")
	if "industrial" in Game.unlocked:
		gate.queue_free()
		gate = null
	for p in props:
		p.revealed.connect(_on_revealed)
		p.restored.connect(_on_restored)

# ---------------- environment ----------------
func _environment() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.45, 0.62, 0.85)
	sky_mat.sky_horizon_color = Color(0.82, 0.88, 0.95)
	sky_mat.ground_horizon_color = Color(0.82, 0.88, 0.95)
	sky_mat.ground_bottom_color = Color(0.6, 0.65, 0.72)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.52, 0.66)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.85, 0.9, 0.97)
	env.fog_density = 0.0025
	env.fog_sky_affect = 0.3
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -145, 0)
	sun.light_energy = 0.95
	sun.light_color = Color(0.92, 0.95, 1.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)

## 0 = frozen world, 1 = everything thawed: sky, sun and fog warm up.
func set_warmth(w: float) -> void:
	warmth = w
	sky_mat.sky_top_color = Color(0.45, 0.62, 0.85).lerp(Color(0.25, 0.52, 0.92), w)
	sky_mat.sky_horizon_color = Color(0.82, 0.88, 0.95).lerp(Color(0.75, 0.85, 0.95), w)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sun.light_color = Color(0.92, 0.95, 1.0).lerp(Color(1.0, 0.93, 0.8), w)
	sun.light_energy = 0.95 + 0.25 * w
	env.fog_density = lerp(0.0025, 0.001, w)
	env.ambient_light_color = Color(0.45, 0.52, 0.66).lerp(Color(0.55, 0.55, 0.52), w)
	env.fog_light_color = Color(0.85, 0.9, 0.97).lerp(Color(0.85, 0.92, 1.0), w)
	for id in fields:
		fields[id].ice_mat.set_shader_parameter("warmth", w)

func set_quality(q: int) -> void:
	sun.shadow_enabled = q >= 1
	sun.directional_shadow_max_distance = 35.0 if q == 1 else 55.0
	for id in fields:
		fields[id].view_dist = [38.0, 55.0, 80.0][q]

# ---------------- layout helpers ----------------
func _cells_rect(f: IceField, x0: float, z0: float, x1: float, z1: float, fn: Callable) -> void:
	var a := f.world_to_cell(Vector3(x0, 0, z0))
	var b := f.world_to_cell(Vector3(x1, 0, z1))
	for iz in range(maxi(0, int(floor(a.y))), mini(f.nz, int(ceil(b.y)))):
		for ix in range(maxi(0, int(floor(a.x))), mini(f.nx, int(ceil(b.x)))):
			fn.call(f.idx(ix, iz), ix, iz)

func _set_ground(f: IceField, x0: float, z0: float, x1: float, z1: float, g: int) -> void:
	_cells_rect(f, x0, z0, x1, z1, func(i, _x, _z): f.ground[i] = g)

func _cell_pos(f: IceField, i: int) -> Vector3:
	return f.position + Vector3((i % f.nx + 0.5) * IceField.CELL, 0, (i / f.nx + 0.5) * IceField.CELL)

func _set_ice(f: IceField, i: int, powder: float, packed: float, thin: float, thick: float) -> void:
	f.lay[0 * f.nc + i] = max(0.0, powder)
	f.lay[1 * f.nc + i] = max(0.0, packed)
	f.lay[2 * f.nc + i] = max(0.0, thin)
	f.lay[3 * f.nc + i] = max(0.0, thick)

func _add_prop(f: IceField, kind: String, mesh: ArrayMesh, pos: Vector3, rot := 0.0, radius := 6.0, foot := Vector2(0.5, 0.5)) -> Prop:
	var p := Prop.new()
	p.kind = kind
	add_child(p)
	p.position = pos
	p.rotation.y = rot
	p.setup(mesh, obj_shader)
	p.gather(f, radius, foot)
	props.append(p)
	# index by chunk so restoration is only recomputed where ice changed
	var keys := {}
	for i in p.cells:
		keys[(i / f.nx / IceField.CHUNK) * f.cx + (i % f.nx) / IceField.CHUNK] = true
	for i in p.foot:
		keys[(i / f.nx / IceField.CHUNK) * f.cx + (i % f.nx) / IceField.CHUNK] = true
	for k in keys:
		if not chunk_props[f.region_id].has(k):
			chunk_props[f.region_id][k] = []
		chunk_props[f.region_id][k].append(p)
	return p

func _rect_col(p: Prop, hx: float, hz: float, h: float) -> void:
	p.col = { "type": "rect", "x": p.position.x, "z": p.position.z, "hx": hx, "hz": hz }
	p.height = h

func _circle_col(p: Prop, r: float, h: float) -> void:
	p.col = { "type": "circle", "x": p.position.x, "z": p.position.z, "r": r }
	p.height = h

const DISC_SIZE := {
	"sedan": [Vector2(2.3, 1.0), 1.6], "pickup": [Vector2(2.3, 1.0), 1.7], "icecream": [Vector2(2.6, 1.0), 2.6],
	"mailbox": [Vector2(0.4, 0.4), 1.3], "gnome": [Vector2(0.4, 0.4), 0.9], "bicycle": [Vector2(0.9, 0.4), 1.0],
	"hydrant": [Vector2(0.4, 0.4), 0.9], "doghouse": [Vector2(0.8, 0.7), 1.6], "grill": [Vector2(0.5, 0.5), 1.1],
	"slide": [Vector2(2.0, 0.6), 1.6], "swings": [Vector2(1.5, 0.8), 2.3], "fountain": [Vector2(1.6, 1.6), 1.9],
	"hottub": [Vector2(1.0, 1.0), 0.95], "statue": [Vector2(0.8, 0.8), 2.9], "snowmobile": [Vector2(1.2, 0.5), 1.1],
	"forklift": [Vector2(1.6, 1.0), 2.8], "container": [Vector2(3.1, 1.3), 2.7], "crane": [Vector2(1.6, 1.6), 3.0],
	"excavator": [Vector2(2.0, 1.4), 3.0], "generator": [Vector2(1.6, 0.9), 1.9], "safe": [Vector2(0.6, 0.6), 1.3],
	"robot": [Vector2(0.7, 0.7), 2.5], "truck": [Vector2(5.5, 1.3), 3.4], "barrels": [Vector2(0.8, 0.8), 1.0],
	"core": [Vector2(1.3, 1.3), 2.4],
}

func _discovery(f: IceField, id: String, pos: Vector3, rot := 0.0) -> Prop:
	var small := not DISC_SIZE.has(id)
	var size: Vector2 = Vector2(0.45, 0.45) if small else DISC_SIZE[id][0]
	var h: float = 0.7 if small else DISC_SIZE[id][1]
	var foot := size if abs(sin(rot)) < 0.5 else Vector2(size.y, size.x)
	var p := _add_prop(f, "discovery", PropBuilder.discovery_mesh(id), pos, rot, max(foot.x, foot.y) + 1.0, foot)
	p.disc_id = id
	p.small = small
	p.height = h
	if not small:
		_rect_col(p, foot.x, foot.y, h)
	# bury it: the ice over the footprint must cover the object completely
	for i in p.foot:
		var t := f.cell_total(i)
		var need := h + 0.25
		if t < need:
			var extra := need - t
			if id in ["necklace", "fossil", "shard", "core", "safe", "chest"]:
				f.lay[3 * f.nc + i] += extra  # rare items sit in thick ice
			elif id in ["ring", "watch", "trophy", "coinjar", "radio"]:
				f.lay[2 * f.nc + i] += extra
			else:
				f.lay[1 * f.nc + i] += extra * 0.6
				f.lay[0 * f.nc + i] += extra * 0.4
	# smooth mound around large objects so the drift looks natural
	if not small:
		var c := f.world_to_cell(pos)
		var rr := int((max(foot.x, foot.y) + 2.0) / IceField.CELL)
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				var ix := int(c.x) + dx
				var iz := int(c.y) + dz
				if not f.in_grid(ix, iz):
					continue
				var i := f.idx(ix, iz)
				if f.ground[i] == IceField.G.BLOCKED or i in p.foot:
					continue
				var wp := _cell_pos(f, i)
				var lx: float = max(0.0, abs(wp.x - pos.x) - foot.x)
				var lz: float = max(0.0, abs(wp.z - pos.z) - foot.y)
				var d := sqrt(lx * lx + lz * lz)
				var want: float = (h + 0.25) * clamp(1.0 - d / 2.2, 0.0, 1.0)
				var t := f.cell_total(i)
				if want > t:
					f.lay[0 * f.nc + i] += (want - t) * 0.6
					f.lay[1 * f.nc + i] += (want - t) * 0.4
	return p

func _house(f: IceField, x: float, z: float, facing_east: bool, seed: int) -> Prop:
	var pal: Array = [
		[Color(0.55, 0.75, 0.9), Color(0.35, 0.25, 0.25), Color(0.95, 0.95, 0.92)],
		[Color(0.95, 0.85, 0.55), Color(0.45, 0.2, 0.18), Color(0.98, 0.97, 0.93)],
		[Color(0.85, 0.5, 0.45), Color(0.25, 0.28, 0.3), Color(0.96, 0.95, 0.9)],
		[Color(0.6, 0.8, 0.6), Color(0.3, 0.22, 0.2), Color(0.97, 0.96, 0.92)],
		[Color(0.95, 0.95, 0.9), Color(0.2, 0.35, 0.55), Color(0.3, 0.45, 0.65)],
		[Color(0.75, 0.65, 0.9), Color(0.32, 0.25, 0.35), Color(0.96, 0.95, 0.92)],
		[Color(0.98, 0.7, 0.45), Color(0.4, 0.25, 0.2), Color(0.97, 0.96, 0.92)],
	][seed % 7]
	var h := 5.6 if seed % 3 != 1 else 3.4
	var mesh := PropBuilder.house(10.0, 9.0, h, pal[0], pal[1], pal[2], seed)
	var p := _add_prop(f, "house", mesh, Vector3(x, 0, z), 0.0 if facing_east else PI, 9.5)
	_rect_col(p, 5.3, 4.8, h + 2.0)
	_set_ground(f, x - 5.2, z - 4.7, x + 5.2, z + 4.7, IceField.G.BLOCKED)
	house_count += 1
	return p

func _tree(f: IceField, x: float, z: float, h: float, kind: int, seed: int) -> void:
	var p := _add_prop(f, "tree", PropBuilder.tree(h, kind, seed), Vector3(x, 0, z), seed * 0.7, 3.5)
	_circle_col(p, 0.35, h)

func _light(f: IceField, x: float, z: float, rot: float) -> void:
	var p := _add_prop(f, "light", PropBuilder.streetlight(), Vector3(x, 0, z), rot, 5.0)
	_circle_col(p, 0.25, 5.0)

# ---------------- region 1: Frozen Suburb ----------------
func _layout_suburb(f: IceField) -> void:
	_set_ground(f, 0, 0, 72, 110, IceField.G.GRASS)
	_set_ground(f, 32, 0, 40, 110, IceField.G.ROAD)
	_set_ground(f, 30, 10, 32, 110, IceField.G.SIDEWALK)
	_set_ground(f, 40, 10, 42, 110, IceField.G.SIDEWALK)
	_set_ground(f, 0, 54, 72, 62, IceField.G.ROAD)
	_set_ground(f, 0, 52, 30, 54, IceField.G.SIDEWALK)
	_set_ground(f, 42, 52, 72, 54, IceField.G.SIDEWALK)
	_set_ground(f, 0, 62, 30, 64, IceField.G.SIDEWALK)
	_set_ground(f, 42, 62, 72, 64, IceField.G.SIDEWALK)
	_set_ground(f, 18, 0, 56, 10, IceField.G.CONCRETE)   # base plaza
	var lots := [23.0, 41.0, 73.0, 91.0]
	# driveways
	for z in lots:
		_set_ground(f, 18, z - 4.3, 30, z - 1.3, IceField.G.CONCRETE)
		if z != 91.0:
			_set_ground(f, 42, z + 1.3, 54, z + 4.3, IceField.G.CONCRETE)
		_set_ground(f, 18, z + 0.0, 30, z + 1.0, IceField.G.SIDEWALK)   # front path
	# park (east, north): pond + sand
	for i in f.nc:
		var wp := _cell_pos(f, i)
		var dx := (wp.x - 58.0) / 7.0
		var dz := (wp.z - 94.0) / 4.0
		if dx * dx + dz * dz < 1.0:
			f.ground[i] = IceField.G.WATER
			pond_cells.append(i)
	_set_ground(f, 47, 82, 58, 89, IceField.G.SAND)
	# ice everywhere
	for i in f.nc:
		var wp := _cell_pos(f, i)
		var g := f.ground[i]
		var n1 := noise.get_noise_2d(wp.x, wp.z)
		var n2 := noise.get_noise_2d(wp.x * 1.7 + 40.0, wp.z * 1.7)
		var powder := 0.32 + 0.12 * n1
		var packed := 0.22 + 0.08 * n2
		var thin := 0.0
		var thick := 0.0
		match g:
			IceField.G.ROAD, IceField.G.SIDEWALK, IceField.G.CONCRETE:
				packed = 0.28 + 0.05 * n2
				thin = 0.13 + 0.04 * n1
			IceField.G.WATER:
				thin = 0.25
				thick = 0.45 + 0.1 * n2
				packed = 0.1
			IceField.G.SAND:
				thin = 0.08
		if wp.z < 22.0 and g != IceField.G.WATER:
			# near the start: lighter, so the scraper has plenty to work on
			var t: float = clamp((wp.z - 10.0) / 12.0, 0.0, 1.0)
			packed *= t
			thin *= t
			powder = 0.25 + 0.06 * n1 + 0.1 * t
		if wp.z < 10.0 and wp.x > 18.0 and wp.x < 56.0:
			powder = 0.0; packed = 0.0; thin = 0.0
		# a crust of ice under the north half: needs the hammer
		if wp.z > 66.0 and g == IceField.G.GRASS:
			thin += 0.08 + 0.05 * n2
		_set_ice(f, i, powder, packed, thin, thick)
	# houses (west side faces east toward the street, east side faces west)
	var seed := 0
	for z in lots:
		_house(f, 13.0, z, true, seed); seed += 1
		if z != 91.0:
			_house(f, 59.0, z, false, seed); seed += 1
	# drifts piled against house walls
	for i in f.nc:
		if f.ground[i] == IceField.G.BLOCKED:
			continue
		var wp := _cell_pos(f, i)
		for z in lots:
			for hx in [13.0, 59.0]:
				if hx == 59.0 and z == 91.0:
					continue
				var lx: float = max(0.0, abs(wp.x - hx) - 5.2)
				var lz: float = max(0.0, abs(wp.z - z) - 4.7)
				var d := sqrt(lx * lx + lz * lz)
				if d < 3.5:
					f.lay[0 * f.nc + i] += (3.5 - d) * 0.12
					f.lay[1 * f.nc + i] += (3.5 - d) * 0.05
	# corner store
	var sp := _add_prop(f, "shop", PropBuilder.shop(9.0, 12.0, 4.2, Color(0.95, 0.9, 0.8), Color(0.2, 0.6, 0.35), 4), Vector3(13.0, 0, 103.0), 0.0, 9.0)
	_rect_col(sp, 4.7, 6.2, 5.0)
	_set_ground(f, 8.4, 96.9, 17.6, 109.1, IceField.G.BLOCKED)
	house_count += 1
	# trees, fences, street lights
	var tree_spots := [[3, 14], [24, 30], [4, 36], [26, 48], [3, 70], [25, 80], [5, 86], [24, 98], [69, 14], [47, 32],
		[68, 34], [47, 50], [69, 70], [46, 78], [44, 86], [70, 86], [70, 100], [46, 104], [60, 104], [66, 80], [2, 104], [62, 48]]
	for k in tree_spots.size():
		var t: Array = tree_spots[k]
		_tree(f, t[0], t[1], 4.5 + (k % 3) * 0.9, k % 3, k)
	for z in [16.0, 30.0, 44.0, 70.0, 84.0, 98.0]:
		_light(f, 31.0, z, 0.0)
		_light(f, 41.0, z + 7.0, PI)
	for z in lots:
		var fp := _add_prop(f, "static", PropBuilder.fence(9.0), Vector3(0.6, 0, z), PI * 0.5, 4.0)
		fp.col = {}
	# buried discoveries
	_discovery(f, "mailbox", Vector3(28.0, 0, 14.0))
	_discovery(f, "gnome", Vector3(22.5, 0, 45.5))
	_discovery(f, "bicycle", Vector3(47.0, 0, 26.0), 0.3)
	_discovery(f, "hydrant", Vector3(43.5, 0, 16.5))
	_discovery(f, "doghouse", Vector3(4.5, 0, 77.5))
	_discovery(f, "grill", Vector3(68.0, 0, 44.5))
	_discovery(f, "sedan", Vector3(34.0, 0, 28.5), PI * 0.5)
	_discovery(f, "pickup", Vector3(24.0, 0, 38.2))
	_discovery(f, "icecream", Vector3(15.0, 0, 58.0))
	_discovery(f, "slide", Vector3(51.5, 0, 85.5))
	_discovery(f, "swings", Vector3(56.0, 0, 86.0))
	_discovery(f, "fountain", Vector3(65.0, 0, 85.5))
	_discovery(f, "hottub", Vector3(68.0, 0, 76.0))
	_discovery(f, "statue", Vector3(36.0, 0, 104.0))
	_discovery(f, "ring", Vector3(5.5, 0, 28.0))
	_discovery(f, "watch", Vector3(67.0, 0, 18.0))
	_discovery(f, "coinjar", Vector3(22.0, 0, 95.5))
	_discovery(f, "necklace", Vector3(60.0, 0, 94.5))
	_discovery(f, "radio", Vector3(25.5, 0, 104.0))
	_discovery(f, "chest", Vector3(48.0, 0, 68.5))
	_discovery(f, "fossil", Vector3(53.0, 0, 96.5))
	_discovery(f, "shard", Vector3(3.5, 0, 106.5))
	_discovery(f, "trophy", Vector3(5.0, 0, 46.0))
	_discovery(f, "snowmobile", Vector3(48.5, 0, 46.0))
	# pond water (frozen until the pond is cleared)
	var wm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(15, 9)
	pm.subdivide_width = 16
	pm.subdivide_depth = 10
	wm.mesh = pm
	water_mat = ShaderMaterial.new()
	water_mat.shader = preload("res://scripts/water.gdshader")
	wm.material_override = water_mat
	wm.position = Vector3(58, -0.08, 94)
	add_child(wm)

# ---------------- region 2: Industrial District ----------------
func _layout_industrial(f: IceField) -> void:
	_set_ground(f, 0, 110, 72, 190, IceField.G.CONCRETE)
	_set_ground(f, 32, 110, 40, 190, IceField.G.ROAD)
	_set_ground(f, 0, 146, 72, 154, IceField.G.ROAD)
	_set_ground(f, 60, 170, 72, 190, IceField.G.DIRT)
	for i in f.nc:
		var wp := _cell_pos(f, i)
		var n1 := noise.get_noise_2d(wp.x * 0.8, wp.z * 0.8)
		var n2 := noise.get_noise_2d(wp.x * 1.4 + 90.0, wp.z * 1.4)
		var deep: float = clamp((wp.z - 112.0) / 40.0, 0.0, 1.0)
		_set_ice(f, i, 0.25 + 0.1 * n1, 0.3 + 0.08 * n2, 0.3 + 0.12 * n1 * deep, 0.12 + 0.35 * deep + 0.1 * n2)
	var wh := [[12.0, 126.0], [60.0, 126.0], [12.0, 170.0]]
	for k in wh.size():
		var w: Array = wh[k]
		var p := _add_prop(f, "house", PropBuilder.warehouse(18.0, 10.0, 7.0, [Color(0.55, 0.62, 0.7), Color(0.75, 0.55, 0.35), Color(0.45, 0.6, 0.5)][k], k), Vector3(w[0], 0, w[1]), 0.0, 13.0)
		_rect_col(p, 9.2, 5.2, 8.0)
		_set_ground(f, w[0] - 9.1, w[1] - 5.1, w[0] + 9.1, w[1] + 5.1, IceField.G.BLOCKED)
		house_count += 1
	var fp := _add_prop(f, "house", PropBuilder.factory(9), Vector3(58.0, 0, 172.0), 0.0, 14.0)
	_rect_col(fp, 8.2, 6.2, 10.0)
	_set_ground(f, 49.8, 165.8, 66.2, 178.2, IceField.G.BLOCKED)
	house_count += 1
	for k in 8:
		_light(f, 31.0, 116.0 + k * 10.0, 0.0)
	for t in [[3, 140], [69, 140], [3, 160], [26, 186]]:
		_tree(f, t[0], t[1], 5.5, 0, int(t[1]))
	_discovery(f, "forklift", Vector3(24.0, 0, 120.0))
	_discovery(f, "container", Vector3(50.0, 0, 140.0))
	_discovery(f, "crane", Vector3(46.0, 0, 160.0))
	_discovery(f, "excavator", Vector3(20.0, 0, 140.0), 0.4)
	_discovery(f, "generator", Vector3(64.0, 0, 116.0))
	_discovery(f, "safe", Vector3(44.0, 0, 186.0))
	_discovery(f, "robot", Vector3(28.0, 0, 164.0))
	_discovery(f, "truck", Vector3(16.0, 0, 157.0))
	_discovery(f, "barrels", Vector3(6.0, 0, 150.0))
	_discovery(f, "core", Vector3(66.0, 0, 184.0))

# ---------------- base: converter, shop, plow pad ----------------
var converter: Node3D
var converter_core: MeshInstance3D

func _base() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Converter: hopper, tank, pipes, glowing core window
	st.set_color(Color(0.35, 0.38, 0.45))
	MeshUtil.box(st, Vector3(0, 1.0, 0), Vector3(3.0, 2.0, 2.4))
	st.set_color(Color(0.95, 0.55, 0.15))
	MeshUtil.box(st, Vector3(0, 2.05, 0), Vector3(3.1, 0.15, 2.5))
	st.set_color(Color(0.55, 0.6, 0.68))
	MeshUtil.cyl(st, Vector3(0, 2.1, 0), 0.5, 1.3, 1.2, 8)  # funnel
	MeshUtil.cyl(st, Vector3(1.3, 0, -0.6), 0.25, 0.25, 3.6, 8)
	MeshUtil.cyl(st, Vector3(-1.3, 0, -0.6), 0.25, 0.25, 3.0, 8)
	st.set_color(Color(0.25, 0.27, 0.3))
	MeshUtil.box(st, Vector3(0, 0.05, 1.8), Vector3(3.4, 0.1, 1.4))
	converter = Node3D.new()
	add_child(converter)
	converter.position = converter_pos
	var cm := MeshInstance3D.new()
	cm.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.5
	mat.metallic = 0.3
	cm.material_override = mat
	converter.add_child(cm)
	converter_core = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.45
	sm.height = 0.9
	converter_core.mesh = sm
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.4, 0.9, 1.0)
	cmat.emission_enabled = true
	cmat.emission = Color(0.3, 0.85, 1.0)
	cmat.emission_energy_multiplier = 1.5
	converter_core.material_override = cmat
	converter_core.position = Vector3(0, 1.2, 1.25)
	converter.add_child(converter_core)
	_label3d(converter, "CONVERTER", Vector3(0, 4.1, 0), Color(0.6, 0.95, 1.0))
	# Shop kiosk
	var ss := SurfaceTool.new()
	ss.begin(Mesh.PRIMITIVE_TRIANGLES)
	ss.set_color(Color(0.95, 0.35, 0.25))
	MeshUtil.box(ss, Vector3(0, 1.3, 0), Vector3(3.6, 2.6, 2.6))
	ss.set_color(Color(0.98, 0.95, 0.9))
	MeshUtil.box(ss, Vector3(0, 1.0, 1.31), Vector3(2.6, 0.9, 0.05))
	for i in 5:
		ss.set_color(Color(0.95, 0.35, 0.25) if i % 2 == 0 else Color(0.98, 0.95, 0.9))
		MeshUtil.box(ss, Vector3(-1.6 + i * 0.8, 2.75, 1.7), Vector3(0.8, 0.1, 1.0), Basis(Vector3(1, 0, 0), 0.3))
	var shop := MeshInstance3D.new()
	shop.mesh = ss.commit()
	shop.material_override = mat
	shop.position = shop_pos
	add_child(shop)
	_label3d(shop, "THAW SUPPLY", Vector3(0, 3.6, 0), Color(1.0, 0.85, 0.5))
	# Plow pad
	var pad := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(5, 0.04, 7)
	pad.mesh = bm
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.95, 0.75, 0.2)
	pad.material_override = pm
	pad.position = plow_home + Vector3(0, 0.02, 0)
	add_child(pad)

func _label3d(parent: Node3D, text: String, pos: Vector3, c: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 72
	l.pixel_size = 0.008
	l.modulate = c
	l.outline_size = 14
	l.outline_modulate = Color(0.05, 0.08, 0.15)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = pos
	parent.add_child(l)
	return l

func _decor() -> void:
	# Snow banks and frozen hills ringing the playable area, so the world reads as endless winter.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0.93, 0.95, 0.98))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 70:
		var side := k % 3
		var p: Vector3
		if side == 0:
			p = Vector3(-8 - rng.randf() * 30, 0, rng.randf() * 190)
		elif side == 1:
			p = Vector3(80 + rng.randf() * 30, 0, rng.randf() * 190)
		else:
			p = Vector3(rng.randf() * 72, 0, -8 - rng.randf() * 25)
		var r := 6.0 + rng.randf() * 10.0
		MeshUtil.sphere(st, p, Vector3(r, r * (0.4 + rng.randf() * 0.5), r), 3, 7)
	st.set_color(Color(0.8, 0.86, 0.94))
	for k in 12:
		var a := k / 12.0 * TAU
		var p := Vector3(36 + cos(a) * 170, -2, 95 + sin(a) * 200)
		MeshUtil.cyl(st, p, 45.0, 0.0, 55.0 + (k % 3) * 18.0, 6)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# Big flat frozen ground under everything outside the grid
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(700, 800)
	g.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.9, 0.93, 0.97)
	gm.roughness = 0.9
	g.material_override = gm
	g.position = Vector3(36, -0.05, 95)
	add_child(g)

func _gate() -> void:
	gate = Node3D.new()
	add_child(gate)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for k in 26:
		st.set_color(Color(0.55, 0.78, 0.95, 0.85).lerp(Color(0.85, 0.94, 1.0, 0.85), rng.randf()))
		var x := -2.0 + k * 3.0
		MeshUtil.cyl(st, Vector3(x, 0, 110 + rng.randf_range(-0.6, 0.6)), 2.2, 0.3, 7.0 + rng.randf() * 7.0, 5)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.1
	m.metallic_specular = 0.8
	m.emission_enabled = true
	m.emission = Color(0.1, 0.25, 0.4)
	mi.material_override = m
	gate.add_child(mi)
	_label3d(gate, "THAW THE SUBURB TO BREAK THE ICE WALL", Vector3(36, 9.5, 108.5), Color(0.7, 0.9, 1.0))

func melt_gate() -> void:
	gate_melt = 0.0

# ---------------- runtime ----------------
func _process(delta: float) -> void:
	refresh_t += delta
	if refresh_t >= 0.2:
		refresh_t = 0.0
		_refresh_props()
	if gate != null and gate_melt >= 0.0:
		gate_melt += delta
		gate.scale.y = max(0.01, 1.0 - gate_melt / 3.0)
		gate.position.y = -gate_melt * 0.5
		if gate_melt >= 3.0:
			gate.queue_free()
			gate = null
	if water_mat:
		var thawed := 0
		for i in pond_cells:
			if fields.suburb.thawed[i] == 1:
				thawed += 1
		var t: float = float(thawed) / max(1, pond_cells.size())
		pond_thaw = move_toward(pond_thaw, smoothstep(0.3, 0.9, t), delta * 0.3)
		water_mat.set_shader_parameter("thaw", pond_thaw)

func _refresh_props() -> void:
	for id in fields:
		var f: IceField = fields[id]
		if f.changed_chunks.is_empty():
			continue
		var seen := {}
		for k in f.changed_chunks:
			for p in chunk_props[id].get(k, []):
				if not seen.has(p):
					seen[p] = true
					p.refresh()
		f.changed_chunks.clear()
		var pr := f.progress()
		Game.region_progress[id] = pr
		if pr >= 0.99 and not f.final_sweep:
			f.start_final_sweep()
		if pr >= 0.9999 and not completed.has(id):
			completed[id] = true
			region_completed.emit(id)

func _on_cell_thawed(_ix: int, _iz: int, _f: IceField) -> void:
	pass

func _on_revealed(p: Prop) -> void:
	if Game.found.has(p.disc_id):
		return
	p.pulse = 1.6 if Data.DISCOVERIES[p.disc_id].rare else 1.0
	prop_revealed.emit(p)

func _on_restored(p: Prop) -> void:
	if p.kind == "house" or p.kind == "shop":
		houses_restored += 1
		house_restored.emit(p)

func global_progress() -> float:
	var s := 0.0
	var t := 0.0
	for id in ORDER:
		s += fields[id].total0 - fields[id].total
		t += fields[id].total0
	return clamp(s / max(t, 1.0), 0.0, 1.0)

func field_at(p: Vector3) -> IceField:
	for id in ORDER:
		if fields[id].contains(p):
			return fields[id]
	return null

func height_at(p: Vector3) -> float:
	var f := field_at(p)
	return f.height_at(p) if f else 0.0

func region_at(p: Vector3) -> String:
	var f := field_at(p)
	return f.region_id if f else "suburb"

## Push a circle of radius r at p out of every solid prop and the world bounds.
func resolve(p: Vector3, r: float, y: float) -> Vector3:
	var max_z := 189.5 if gate == null else 108.0
	p.x = clamp(p.x, r, 72.0 - r)
	p.z = clamp(p.z, r, max_z - r)
	for k in 2:
		for pr in props:
			var c: Dictionary = pr.col
			if c.is_empty() or abs(c.x - p.x) > 14.0 or abs(c.z - p.z) > 14.0:
				continue
			if not pr.blocks(y):
				continue
			if c.type == "circle":
				var d := Vector2(p.x - c.x, p.z - c.z)
				var l := d.length()
				var m: float = c.r + r
				if l < m and l > 0.0001:
					d = d / l * m
					p.x = c.x + d.x
					p.z = c.z + d.y
			else:
				var dx: float = p.x - c.x
				var dz: float = p.z - c.z
				var ox: float = c.hx + r - abs(dx)
				var oz: float = c.hz + r - abs(dz)
				if ox > 0.0 and oz > 0.0:
					if ox < oz:
						p.x += ox * sign(dx if dx != 0.0 else 1.0)
					else:
						p.z += oz * sign(dz if dz != 0.0 else 1.0)
		# converter / shop are solid
		for b in [[converter_pos + Vector3(0, 0, -0.1), Vector2(1.6, 1.3)], [shop_pos, Vector2(1.9, 1.4)]]:
			var c: Vector3 = b[0]
			var hs: Vector2 = b[1]
			var dx: float = p.x - c.x
			var dz: float = p.z - c.z
			var ox: float = hs.x + r - abs(dx)
			var oz: float = hs.y + r - abs(dz)
			if ox > 0.0 and oz > 0.0:
				if ox < oz:
					p.x += ox * sign(dx if dx != 0.0 else 1.0)
				else:
					p.z += oz * sign(dz if dz != 0.0 else 1.0)
	return p

func save_state() -> void:
	for id in fields:
		Game.regions[id] = fields[id].save_dict()

func on_reset() -> void:
	pass
