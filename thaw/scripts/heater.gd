extends Node3D
class_name Heater
## Automated heating machine. Melts ice in a radius and stores the crystals in its tank.
## Walk past to empty the tank, or buy the Pipeline to send them straight to the Converter.
## Offline it keeps running until its tank is full (that caps offline production).

var world: World
var fx: Fx
var player: Node3D
var data: Dictionary          # entry in Game.heaters (pos, tank)
var index := 0
var t := 0.0
var glow: OmniLight3D
var fan: MeshInstance3D
var ring: MeshInstance3D
var tank_bar: MeshInstance3D
var tank_mat: StandardMaterial3D
var steam_on := false
var collect_cool := 0.0
var idle := false

func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.5
	mat.metallic = 0.3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0.3, 0.32, 0.38))
	MeshUtil.cyl(st, Vector3(0, 0, 0), 0.75, 0.7, 0.25, 10)
	st.set_color(Color(0.85, 0.25, 0.15))
	MeshUtil.cyl(st, Vector3(0, 0.25, 0), 0.55, 0.5, 1.1, 10)
	st.set_color(Color(0.95, 0.75, 0.2))
	MeshUtil.cyl(st, Vector3(0, 0.6, 0), 0.57, 0.57, 0.1, 10)
	st.set_color(Color(0.25, 0.25, 0.3))
	MeshUtil.cyl(st, Vector3(0, 1.35, 0), 0.6, 0.35, 0.3, 10)
	MeshUtil.cyl(st, Vector3(0.3, 1.35, 0.1), 0.1, 0.1, 0.8, 6)     # chimney
	st.set_color(Color(0.4, 0.42, 0.48))
	MeshUtil.box(st, Vector3(0, 0.9, 0.56), Vector3(0.5, 0.5, 0.06))  # grill
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)
	# glowing grill window
	var g := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.36)
	g.mesh = q
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(1.0, 0.5, 0.1)
	gm.emission_enabled = true
	gm.emission = Color(1.0, 0.45, 0.05)
	gm.emission_energy_multiplier = 2.0
	g.material_override = gm
	g.position = Vector3(0, 0.9, 0.6)
	add_child(g)
	glow = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.55, 0.2)
	glow.omni_range = 4.0
	glow.light_energy = 1.2
	glow.position = Vector3(0, 1.0, 0.9)
	add_child(glow)
	# heat radius ring on the ground
	ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.96
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 4
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(1.0, 0.5, 0.2, 0.35)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rm
	ring.top_level = true
	add_child(ring)
	# tank gauge
	tank_bar = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 1.0, 0.12)
	tank_bar.mesh = bm
	tank_mat = StandardMaterial3D.new()
	tank_mat.albedo_color = Color(0.4, 0.9, 1.0)
	tank_mat.emission_enabled = true
	tank_mat.emission = Color(0.2, 0.7, 1.0)
	tank_bar.material_override = tank_mat
	tank_bar.position = Vector3(-0.62, 0.3, 0)
	add_child(tank_bar)

func _process(delta: float) -> void:
	t += delta
	var full: bool = data.tank >= Game.heater_tank() - 0.01
	var r := Game.heater_radius()
	ring.global_position = global_position + Vector3(0, 0.05, 0)
	ring.scale = Vector3(r, 1, r)
	var frac: float = clamp(data.tank / Game.heater_tank(), 0.0, 1.0)
	tank_bar.scale.y = max(0.02, frac)
	tank_bar.position.y = 0.3 + frac * 0.5
	tank_mat.albedo_color = Color(0.4, 0.9, 1.0).lerp(Color(1.0, 0.4, 0.3), 1.0 if full else 0.0)
	glow.light_energy = (1.1 + 0.25 * sin(t * 7.0)) if not (full or idle) else 0.2
	# collection by the player
	collect_cool -= delta
	if player and collect_cool <= 0.0 and data.tank > 0.5 and player.visible:
		if player.global_position.distance_to(global_position) < 3.0 and not Game.backpack_full():
			collect_cool = 0.4
			var got := Game.add_crystals(data.tank)
			data.tank -= got
			if got > 0.0:
				fx.crystals_to(global_position + Vector3(0, 1.4, 0), player.global_position + Vector3(0, 1.0, 0), 5)
				Sfx.play("collect", -4.0)

var acc := 0.0
var steam: CPUParticles3D

func _physics_process(delta: float) -> void:
	acc += delta
	if acc < 0.1:
		return
	var produced := run(acc)
	acc = 0.0
	idle = produced <= 0.0
	if steam == null:
		steam = CPUParticles3D.new()
		steam.amount = 10
		steam.lifetime = 1.6
		steam.direction = Vector3(0, 1, 0)
		steam.spread = 15.0
		steam.initial_velocity_min = 0.8
		steam.initial_velocity_max = 1.4
		steam.gravity = Vector3(0.2, 0.4, 0)
		steam.scale_amount_min = 1.0
		steam.scale_amount_max = 2.5
		steam.mesh = fx.steam_pool[0].mesh
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.5))
		g.set_color(1, Color(1, 1, 1, 0.0))
		steam.color_ramp = g
		steam.position = Vector3(0.3, 2.2, 0.1)
		add_child(steam)
	steam.emitting = not idle and fx.particle_scale > 0.3
	if Game.has_special("pipeline") and data.tank > 0.0:
		var v: float = data.tank
		data.tank = 0.0
		Game.add_money(v * Game.value_mult())

## Melt for dt seconds. Returns crystals produced (also used for offline catch-up).
func run(dt: float) -> float:
	if data.tank >= Game.heater_tank() - 0.01 and not Game.has_special("pipeline"):
		return 0.0
	var f := world.field_at(global_position)
	if f == null:
		return 0.0
	var res := f.remove(global_position, Game.heater_radius(), Game.heater_rate() * Game.power_mult() * dt, 4, "melt")
	var c := 0.0
	for m in Data.LAYERS:
		c += res.vol[m] * Data.MATERIALS[m].value
	c *= Game.yield_mult() * float(f.get_meta("value", 1.0))
	var room: float = Game.heater_tank() - data.tank
	if Game.has_special("pipeline"):
		room = c
	c = min(c, room)
	data.tank += c
	return c
