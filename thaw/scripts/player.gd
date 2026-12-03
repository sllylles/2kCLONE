extends Node3D
class_name Player
## The thawer: walks on top of the snow, uses the current tool on the ice in front of them,
## collects crystals into the backpack and sells at the Converter.

signal blocked_hint(material: int)
signal sold(amount: float)

var world: World
var fx: Fx
var input_dir := Vector2.ZERO    # joystick, screen space (-1..1)
var manual_work := false          # action button held
var facing := 0.0                 # yaw (radians)
var vel := Vector3.ZERO
var driving := false
var working := false
var work_t := 0.0
var swing := 0.0
var swing_hit := false
var walk_phase := 0.0
var crunch_t := 0.0
var fly_t := 0.0
var hint_t := 0.0
var full_t := 0.0
var sell_cool := 0.0
var y_smooth := 0.0
var cam_yaw := 0.0                # camera yaw so joystick is screen-relative
var pending_fly := 0.0
var aura_t := 0.0
var gem_acc := 0.0

# model parts
var body: Node3D
var leg_l: Node3D
var leg_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var tool_holder: Node3D
var tool_meshes := {}
var aura_ring: MeshInstance3D
var target_ring: MeshInstance3D
var mat: StandardMaterial3D

func _ready() -> void:
	add_to_group("saveable")
	mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.75
	_build_model()
	_select_tool_mesh()
	Game.upgraded.connect(func(_id): _select_tool_mesh())

# ---------------- model ----------------
func _mesh(fn: Callable) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	fn.call(st)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi

func _build_model() -> void:
	body = Node3D.new()
	add_child(body)
	var parka := Color(0.98, 0.5, 0.15)
	var dark := Color(0.18, 0.2, 0.28)
	var fur := Color(0.95, 0.93, 0.88)
	var skin := Color(0.93, 0.74, 0.6)
	body.add_child(_mesh(func(st):
		st.set_color(parka)
		MeshUtil.cyl(st, Vector3(0, 0.78, 0), 0.30, 0.26, 0.62, 10)   # torso
		st.set_color(Color(0.85, 0.4, 0.1))
		MeshUtil.cyl(st, Vector3(0, 0.76, 0), 0.31, 0.31, 0.08, 10)   # belt line
		st.set_color(Color(0.95, 0.85, 0.2))
		MeshUtil.box(st, Vector3(0, 1.0, 0.27), Vector3(0.05, 0.4, 0.03))  # zip stripe
		st.set_color(fur)
		MeshUtil.cyl(st, Vector3(0, 1.36, 0), 0.24, 0.2, 0.12, 10)   # collar
		st.set_color(skin)
		MeshUtil.sphere(st, Vector3(0, 1.55, 0.02), Vector3(0.17, 0.19, 0.17), 4, 8)   # head
		st.set_color(parka)
		MeshUtil.sphere(st, Vector3(0, 1.6, -0.03), Vector3(0.22, 0.22, 0.22), 4, 8)   # hood
		st.set_color(fur)
		MeshUtil.cyl(st, Vector3(0, 1.47, 0.12), 0.2, 0.2, 0.08, 10, Basis(Vector3(1, 0, 0), 1.35)) # fur rim
		st.set_color(Color(0.15, 0.6, 0.85))
		MeshUtil.box(st, Vector3(0, 1.6, 0.17), Vector3(0.28, 0.08, 0.06))   # goggles
		st.set_color(Color(0.2, 0.45, 0.8))
		MeshUtil.box(st, Vector3(0, 0.98, -0.34), Vector3(0.42, 0.5, 0.2))   # backpack
		st.set_color(Color(0.55, 0.9, 1.0))
		MeshUtil.box(st, Vector3(0, 1.1, -0.45), Vector3(0.3, 0.16, 0.03))    # crystal window
		st.set_color(Color(0.15, 0.3, 0.6))
		MeshUtil.cyl(st, Vector3(0, 1.24, -0.34), 0.1, 0.1, 0.44, 8, Basis(Vector3(0, 0, 1), PI * 0.5)) # roll
	))
	leg_l = _limb(Vector3(-0.13, 0.5, 0), dark, Color(0.3, 0.2, 0.15), 0.48, 0.1)
	leg_r = _limb(Vector3(0.13, 0.5, 0), dark, Color(0.3, 0.2, 0.15), 0.48, 0.1)
	arm_l = _limb(Vector3(-0.36, 1.25, 0), parka, Color(0.2, 0.25, 0.35), 0.5, 0.085)
	arm_r = _limb(Vector3(0.36, 1.25, 0), parka, Color(0.2, 0.25, 0.35), 0.5, 0.085)
	tool_holder = Node3D.new()
	tool_holder.position = Vector3(0, -0.5, 0.05)
	arm_r.add_child(tool_holder)
	for t in Data.TOOLS:
		var m := _tool_mesh(t.id)
		m.visible = false
		tool_holder.add_child(m)
		tool_meshes[t.id] = m
	# blob shadow / tool target marker
	target_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 24
	tm.ring_segments = 4
	target_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.6, 0.95, 1.0, 0.45)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.no_depth_test = false
	target_ring.material_override = rm
	target_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	target_ring.top_level = true
	add_child(target_ring)
	aura_ring = MeshInstance3D.new()
	var am := TorusMesh.new()
	am.inner_radius = 1.5
	am.outer_radius = 1.6
	aura_ring.mesh = am
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(1.0, 0.55, 0.2, 0.35)
	amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aura_ring.material_override = amat
	aura_ring.position.y = 0.05
	aura_ring.visible = false
	add_child(aura_ring)

func _limb(at: Vector3, c: Color, end_c: Color, length: float, r: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	body.add_child(pivot)
	pivot.add_child(_mesh(func(st):
		st.set_color(c)
		MeshUtil.cyl(st, Vector3(0, -length, 0), r, r * 1.05, length, 8)
		st.set_color(end_c)
		MeshUtil.sphere(st, Vector3(0, -length, 0.02), Vector3(r * 1.25, r * 1.1, r * 1.5), 3, 6)
	))
	return pivot

func _tool_mesh(id: String) -> MeshInstance3D:
	return _mesh(func(st):
		var handle := Color(0.45, 0.3, 0.18)
		match id:
			"scraper":
				st.set_color(Color(0.2, 0.5, 0.95))
				MeshUtil.box(st, Vector3(0, 0, 0.18), Vector3(0.05, 0.05, 0.32))
				st.set_color(Color(0.95, 0.85, 0.2))
				MeshUtil.box(st, Vector3(0, -0.02, 0.38), Vector3(0.22, 0.03, 0.1))
			"shovel":
				st.set_color(handle)
				MeshUtil.box(st, Vector3(0, 0, 0.35), Vector3(0.04, 0.04, 0.8))
				st.set_color(Color(0.2, 0.2, 0.22))
				MeshUtil.box(st, Vector3(0, 0, -0.07), Vector3(0.18, 0.04, 0.06))
				st.set_color(Color(0.95, 0.2, 0.2))
				MeshUtil.box(st, Vector3(0, -0.04, 0.85), Vector3(0.36, 0.03, 0.32))
			"hammer":
				st.set_color(handle)
				MeshUtil.box(st, Vector3(0, 0, 0.3), Vector3(0.05, 0.05, 0.65))
				st.set_color(Color(0.55, 0.58, 0.62))
				MeshUtil.box(st, Vector3(0, 0, 0.66), Vector3(0.34, 0.13, 0.13))
			"pick":
				st.set_color(Color(0.25, 0.25, 0.3))
				MeshUtil.box(st, Vector3(0, 0, 0.3), Vector3(0.05, 0.05, 0.62))
				st.set_color(Color(0.85, 0.88, 0.9))
				MeshUtil.box(st, Vector3(0, 0, 0.62), Vector3(0.5, 0.06, 0.07))
				st.set_color(Color(0.95, 0.4, 0.15))
				MeshUtil.box(st, Vector3(0, 0, 0.62), Vector3(0.1, 0.09, 0.09))
			"heatgun":
				st.set_color(Color(0.95, 0.4, 0.1))
				MeshUtil.box(st, Vector3(0, 0, 0.12), Vector3(0.12, 0.14, 0.3))
				st.set_color(Color(0.2, 0.2, 0.25))
				MeshUtil.cyl(st, Vector3(0, 0, 0.27), 0.05, 0.04, 0.25, 8, Basis(Vector3(1, 0, 0), PI * 0.5))
				st.set_color(Color(0.95, 0.85, 0.3))
				MeshUtil.box(st, Vector3(0, -0.12, 0.05), Vector3(0.06, 0.16, 0.08))
			"drill":
				st.set_color(Color(0.95, 0.75, 0.1))
				MeshUtil.box(st, Vector3(0, 0, 0.1), Vector3(0.14, 0.16, 0.28))
				st.set_color(Color(0.15, 0.15, 0.18))
				MeshUtil.box(st, Vector3(0, -0.14, 0.02), Vector3(0.08, 0.16, 0.1))
				st.set_color(Color(0.7, 0.72, 0.78))
				MeshUtil.cyl(st, Vector3(0, 0, 0.24), 0.035, 0.005, 0.4, 6, Basis(Vector3(1, 0, 0), PI * 0.5))
	)

func _select_tool_mesh() -> void:
	for id in tool_meshes:
		tool_meshes[id].visible = id == Game.current_tool

func set_tool(id: String) -> void:
	if id in Game.tools_owned:
		Game.current_tool = id
		_select_tool_mesh()
		Sfx.play("click")

# ---------------- update ----------------
func _physics_process(delta: float) -> void:
	if driving:
		return
	_move(delta)
	_work(delta)
	_aura(delta)
	_sell_check(delta)
	_animate(delta)

func _move(delta: float) -> void:
	var d := input_dir
	if d.length() > 1.0:
		d = d.normalized()
	# screen -> world, relative to the camera yaw
	var fwd := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var right := Vector3(-fwd.z, 0, fwd.x)
	var want := (right * d.x - fwd * d.y) * Game.move_speed()
	var slow := 1.0
	if working and Data.TOOLS[Data.tool_index(Game.current_tool)].mode != "scrape":
		slow = 0.75
	vel = vel.lerp(want * slow, clamp(delta * 12.0, 0.0, 1.0))
	var p := position + vel * delta
	p = world.resolve(p, 0.35, position.y)
	position.x = p.x
	position.z = p.z
	if vel.length() > 0.3:
		var target_yaw := atan2(vel.x, vel.z)
		facing = lerp_angle(facing, target_yaw, clamp(delta * 12.0, 0.0, 1.0))
	var h := world.height_at(position)
	y_smooth = lerp(y_smooth, h, clamp(delta * 10.0, 0.0, 1.0))
	position.y = y_smooth
	rotation.y = facing
	Game.player_pos = position
	for id in world.fields:
		world.fields[id].focus = position

func tool_point() -> Vector3:
	var s := Game.tool_stats(Game.current_tool)
	var dir := Vector3(sin(facing), 0, cos(facing))
	return position + dir * (s.reach * 0.9 + 0.3)

func _work(delta: float) -> void:
	var s := Game.tool_stats(Game.current_tool)
	var tp := tool_point()
	var f := world.field_at(tp)
	var has_ice := f != null and f.ice_in_area(tp, s.radius) > 0.01
	var want_work: bool = has_ice and (manual_work or Game.settings.auto)
	target_ring.visible = has_ice
	if has_ice:
		var r: float = s.radius
		target_ring.global_position = Vector3(tp.x, f.height_at(tp) + 0.04, tp.z)
		target_ring.scale = Vector3(r, 1, r)
	if want_work and Game.backpack_full():
		want_work = false
		full_t -= delta
		if full_t <= 0.0:
			full_t = 4.0
			Game.notify.emit("Backpack full! Sell at the Converter", Color(1.0, 0.8, 0.4))
			Sfx.play("deny", -6.0)
	working = want_work
	var mode: String = s.mode
	Sfx.set_loop("melt", working and mode == "melt", 0.8)
	Sfx.set_loop("drill", working and mode == "drill", 0.7)
	fx.steam(0, tp + Vector3(0, f.height_at(tp) if f else 0.0, 0), working and mode == "melt")
	if not working:
		swing = move_toward(swing, 0.0, delta * 3.0)
		return
	var two := Game.has_special("deep")
	var chain := Game.has_special("chain")
	if mode == "crack":
		# discrete swings: the hit lands at the bottom of the swing
		var period := 0.5
		work_t += delta
		swing = fmod(work_t, period) / period
		if swing > 0.6 and not swing_hit:
			swing_hit = true
			_apply(f, tp, s, s.rate * period, two, chain)
		elif swing < 0.6:
			swing_hit = false
	else:
		work_t += delta
		swing = fmod(work_t * (2.2 if mode == "scrape" else 1.0), 1.0)
		_apply(f, tp, s, s.rate * delta, two, chain)

func _apply(f: IceField, tp: Vector3, s: Dictionary, amount: float, two: bool, chain: bool) -> void:
	var res := f.remove(tp, s.radius, amount, s.tier, s.mode, two, chain)
	var crystals := 0.0
	var vol := 0.0
	var top := -1
	for m in Data.LAYERS:
		var v: float = res.vol[m]
		if v > 0.0:
			vol += v
			crystals += v * Data.MATERIALS[m].value
			top = max(top, m)
	crystals *= Game.yield_mult() * float(f.get_meta("value", 1.0))
	if vol > 0.0:
		Game.stats.removed += vol
		var got := Game.add_crystals(crystals)
		pending_fly += got
		_feedback(f, tp, s.mode, top, res)
		_gem_roll(vol, f, tp)
	elif res.blocked >= 0:
		hint_t -= 0.2
		if hint_t <= 0.0:
			hint_t = 3.0
			blocked_hint.emit(res.blocked)
			Sfx.play("deny", -8.0)

func _feedback(f: IceField, tp: Vector3, mode: String, top: int, res: Dictionary) -> void:
	var surf := Vector3(tp.x, f.height_at(tp) + 0.1, tp.z)
	crunch_t -= get_physics_process_delta_time()
	if mode == "crack":
		fx.debris(surf, max(top, 0), 1.0)
		if res.slabs > 0:
			Sfx.play("shatter" if res.slabs > 2 else "crack", 0.0, 1.0 + randf() * 0.1)
			for sp in res.slab_pos:
				fx.slab(sp[0], sp[1])
		else:
			Sfx.play("crunch" if top <= 1 else "crack", -4.0 if top > 1 else 0.0)
	elif crunch_t <= 0.0:
		crunch_t = 0.22 if mode == "scrape" else 0.35
		if mode == "scrape":
			Sfx.play("crunch", -2.0)
		fx.debris(surf, max(top, 0), 0.6 if mode == "scrape" else 0.4)
	fly_t -= get_physics_process_delta_time()
	if fly_t <= 0.0 and pending_fly > 0.0:
		fly_t = 0.3
		fx.crystals(surf, clampi(int(pending_fly / 2.0) + 1, 1, 5))
		Sfx.play("collect", -10.0, 1.0, 0.25)
		pending_fly = 0.0

## Treasure sense: little gems sometimes pop out of the ice.
func _gem_roll(vol: float, f: IceField, tp: Vector3) -> void:
	gem_acc += vol
	if gem_acc < 0.25:
		return
	gem_acc = 0.0
	if randf() < Game.luck() * 25.0:
		var v: float = (15.0 + Game.lifetime * 0.004) * float(f.get_meta("value", 1.0)) * Game.value_mult()
		v = min(v, 5000.0 * float(f.get_meta("value", 1.0)))
		Game.add_money(v)
		var p := Vector3(tp.x, f.height_at(tp) + 0.6, tp.z)
		fx.sparkle(p)
		fx.text(p + Vector3(0, 0.5, 0), "GEM! +$" + Game.fmt(v), Color(1.0, 0.85, 0.3), 72)
		Sfx.play("gem")

func _aura(delta: float) -> void:
	var on := Game.has_special("aura")
	aura_ring.visible = on
	if not on:
		return
	aura_ring.rotation.y += delta
	aura_t += delta
	if aura_t < 0.1:
		return
	var f := world.field_at(position)
	if f == null or Game.backpack_full():
		aura_t = 0.0
		return
	var res := f.remove(position, 1.6, 0.18 * Game.power_mult() * aura_t, 4, "melt")
	aura_t = 0.0
	var c := 0.0
	for m in Data.LAYERS:
		c += res.vol[m] * Data.MATERIALS[m].value
	if c > 0.0:
		pending_fly += Game.add_crystals(c * Game.yield_mult() * float(f.get_meta("value", 1.0)))

func _sell_check(delta: float) -> void:
	sell_cool -= delta
	if sell_cool > 0.0 or Game.backpack <= 0.01:
		return
	var d := Vector2(position.x - world.converter_pos.x, position.z - world.converter_pos.z).length()
	if d < 3.6:
		sell_cool = 0.6
		var amount := Game.backpack
		Game.backpack = 0.0
		Game.backpack_changed.emit()
		var v := Game.sell(amount)
		fx.crystals_to(position + Vector3(0, 1.2, 0), world.converter_pos + Vector3(0, 2.4, 0), int(clamp(amount / 5.0, 3, 10)))
		fx.text(world.converter_pos + Vector3(0, 3.2, 0), "+$" + Game.fmt(v), Color(0.5, 1.0, 0.55), 96)
		Sfx.play("sell")
		sold.emit(v)

func _animate(delta: float) -> void:
	var sp := Vector2(vel.x, vel.z).length()
	walk_phase += delta * sp * 2.6
	var k: float = clamp(sp / 3.0, 0.0, 1.0)
	leg_l.rotation.x = sin(walk_phase) * 0.6 * k
	leg_r.rotation.x = -sin(walk_phase) * 0.6 * k
	body.position.y = abs(sin(walk_phase)) * 0.05 * k
	arm_l.rotation.x = -sin(walk_phase) * 0.5 * k
	var mode: String = Data.TOOLS[Data.tool_index(Game.current_tool)].mode
	var target_r := sin(walk_phase) * 0.4 * k - 0.3
	if working:
		match mode:
			"scrape":
				target_r = -0.9 + sin(swing * TAU) * 0.35
			"crack":
				# wind up overhead, then slam down
				target_r = -2.6 + smoothstep(0.35, 0.62, swing) * 2.0 if swing < 0.62 else -0.6 - (swing - 0.62) * 0.8
			"melt":
				target_r = -1.35 + sin(work_t * 30.0) * 0.015
			"drill":
				target_r = -1.2 + sin(work_t * 50.0) * 0.04
		arm_l.rotation.x = target_r * 0.7
	arm_r.rotation.x = lerp_angle(arm_r.rotation.x, target_r, clamp(delta * 18.0, 0.0, 1.0))
	if mode == "drill" and working:
		tool_meshes["drill"].rotation.z += delta * 40.0

func enter_vehicle() -> void:
	driving = true
	visible = false
	working = false
	target_ring.visible = false
	Sfx.set_loop("melt", false)
	Sfx.set_loop("drill", false)
	fx.steam(0, position, false)

func exit_vehicle(at: Vector3) -> void:
	driving = false
	visible = true
	position = world.resolve(at, 0.35, 0.0)
	y_smooth = world.height_at(position)
	position.y = y_smooth

func save_state() -> void:
	Game.player_pos = position

func on_reset() -> void:
	pass
