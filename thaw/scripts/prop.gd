extends Node3D
class_name Prop
## A building, tree, light or buried discovery. Its look follows how much ice has been cleared around it:
## frost fades, icicles and roof snow vanish, windows and lamps light up. Discoveries reveal themselves
## when the ice over their footprint is (almost) gone.

signal revealed(prop: Prop)
signal restored(prop: Prop)

var kind := "static"        # house, shop, tree, light, discovery, static
var disc_id := ""
var small := false          # small treasure: flies to the player when revealed
var field: IceField
var cells := PackedInt32Array()   # influence area
var foot := PackedInt32Array()    # footprint (discoveries)
var ice0 := 0.0
var foot0 := 0.0
var frost := 1.0
var frost_target := 1.0
var lit := 0.0
var is_revealed := false
var is_restored := false
var mat: ShaderMaterial
var mi: MeshInstance3D
var height := 1.0
var col := {}               # collider: { "type": "rect"/"circle", "x", "z", "hx", "hz", "r" }
var frac := 0.0
var pulse := 0.0
var hint: Node3D

func setup(mesh: ArrayMesh, shader: Shader) -> void:
	mi = MeshInstance3D.new()
	mi.mesh = mesh
	mat = ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("frost", 1.0)
	mi.material_override = mat
	add_child(mi)

func gather(f: IceField, radius: float, foot_half: Vector2) -> void:
	field = f
	var c := f.world_to_cell(global_position)
	var rc := int(ceil(radius / IceField.CELL))
	var ci := PackedInt32Array()
	var fi := PackedInt32Array()
	for dz in range(-rc, rc + 1):
		for dx in range(-rc, rc + 1):
			var ix := int(floor(c.x)) + dx
			var iz := int(floor(c.y)) + dz
			if not f.in_grid(ix, iz):
				continue
			var wx := (ix + 0.5) * IceField.CELL + f.position.x - global_position.x
			var wz := (iz + 0.5) * IceField.CELL + f.position.z - global_position.z
			var i := f.idx(ix, iz)
			if wx * wx + wz * wz <= radius * radius:
				ci.append(i)
			if abs(wx) <= foot_half.x and abs(wz) <= foot_half.y:
				fi.append(i)
	cells = ci
	foot = fi

func measure(i_arr: PackedInt32Array) -> float:
	var s := 0.0
	for i in i_arr:
		s += field.cell_total(i)
	return s

func set_baseline(a: float, b: float) -> void:
	ice0 = a
	foot0 = b

func refresh() -> void:
	if field == null:
		return
	if kind == "discovery":
		var cur := measure(foot)
		var f: float = 1.0 - cur / max(foot0, 0.001) if foot0 > 0.001 else 1.0
		frac = f
		if not is_revealed and f >= 0.85:
			is_revealed = true
			frost_target = 0.0
			revealed.emit(self)
		return
	var cur2 := measure(cells)
	frac = 1.0 - cur2 / max(ice0, 0.001) if ice0 > 0.001 else 1.0
	frost_target = 1.0 - smoothstep(0.25, 0.85, frac)
	if not is_restored and frac >= 0.85:
		is_restored = true
		restored.emit(self)

func _process(delta: float) -> void:
	if abs(frost - frost_target) > 0.001:
		frost = move_toward(frost, frost_target, delta * (1.2 if kind == "discovery" else 0.35))
		mat.set_shader_parameter("frost", frost)
	var want_lit := 1.0 if frost < 0.3 else 0.0
	if abs(lit - want_lit) > 0.001:
		lit = move_toward(lit, want_lit, delta * 0.8)
		mat.set_shader_parameter("lit", lit)
	if pulse > 0.0:
		pulse = max(0.0, pulse - delta * 0.7)
		mat.set_shader_parameter("glow", pulse)

## Is this prop solid at height y (for walking / driving collision)?
func blocks(y: float) -> bool:
	if col.is_empty():
		return false
	if kind == "discovery":
		if small:
			return false
		# buried objects only block once they stick out above the surface you are standing on
		return height > y + 0.45
	return true
