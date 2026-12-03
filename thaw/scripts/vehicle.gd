extends Node3D
class_name Snowplow
## Drivable snow-clearing vehicle. The front blade clears a band of snow as you drive;
## cleared snow fills the cargo hopper, which empties at the Converter.

var world: World
var fx: Fx
var input_dir := Vector2.ZERO
var cam_yaw := 0.0
var occupied := false
var speed := 0.0
var heading := 0.0
var y_smooth := 0.0
var cargo := 0.0
var blade: Node3D
var wheels: Array = []
var beacon: OmniLight3D
var beacon_mesh: MeshInstance3D
var crunch_t := 0.0
var fly_acc := 0.0
var full_t := 0.0
var hint_t := 0.0
var sell_cool := 0.0
var t := 0.0
var cargo_mesh: MeshInstance3D

func _ready() -> void:
	add_to_group("saveable")
	_build()

func _build() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.55
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var yellow := Color(0.98, 0.72, 0.1)
	var dark := Color(0.15, 0.16, 0.2)
	st.set_color(yellow)
	MeshUtil.box(st, Vector3(0, 0.75, -0.2), Vector3(1.9, 0.7, 3.2))       # chassis
	MeshUtil.box(st, Vector3(0, 1.55, -0.6), Vector3(1.7, 1.0, 1.4))       # cab
	st.set_color(Color(0.55, 0.8, 0.95, PropBuilder.GLASS))
	MeshUtil.box(st, Vector3(0, 1.65, 0.12), Vector3(1.5, 0.6, 0.05))      # windscreen
	MeshUtil.box(st, Vector3(0.86, 1.65, -0.6), Vector3(0.04, 0.55, 1.1))
	MeshUtil.box(st, Vector3(-0.86, 1.65, -0.6), Vector3(0.04, 0.55, 1.1))
	st.set_color(dark)
	MeshUtil.box(st, Vector3(0, 2.08, -0.6), Vector3(1.8, 0.08, 1.5))      # roof
	MeshUtil.box(st, Vector3(0, 1.15, -1.55), Vector3(1.8, 0.1, 0.5))      # hopper base
	st.set_color(Color(0.3, 0.32, 0.38))
	MeshUtil.box(st, Vector3(0.95, 1.4, -1.55), Vector3(0.06, 0.5, 0.5))
	MeshUtil.box(st, Vector3(-0.95, 1.4, -1.55), Vector3(0.06, 0.5, 0.5))
	MeshUtil.box(st, Vector3(0, 1.4, -1.8), Vector3(1.9, 0.5, 0.06))
	st.set_color(Color(0.95, 0.95, 0.85, PropBuilder.LIGHT))
	MeshUtil.box(st, Vector3(0.6, 0.95, 1.41), Vector3(0.3, 0.16, 0.04))   # headlights
	MeshUtil.box(st, Vector3(-0.6, 0.95, 1.41), Vector3(0.3, 0.16, 0.04))
	var body := MeshInstance3D.new()
	body.mesh = st.commit()
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://scripts/obj.gdshader")
	sm.set_shader_parameter("frost", 0.0)
	sm.set_shader_parameter("lit", 1.0)
	body.material_override = sm
	add_child(body)
	# blade
	blade = Node3D.new()
	blade.position = Vector3(0, 0, 1.75)
	add_child(blade)
	var bs := SurfaceTool.new()
	bs.begin(Mesh.PRIMITIVE_TRIANGLES)
	bs.set_color(Color(0.92, 0.3, 0.12))
	MeshUtil.box(bs, Vector3(0, 0.45, 0.1), Vector3(1.0, 0.8, 0.12), Basis(Vector3(1, 0, 0), -0.25))
	bs.set_color(Color(0.7, 0.72, 0.75))
	MeshUtil.box(bs, Vector3(0, 0.08, 0.22), Vector3(1.0, 0.1, 0.1))
	bs.set_color(dark)
	MeshUtil.box(bs, Vector3(0.35, 0.6, -0.3), Vector3(0.1, 0.1, 0.7))
	MeshUtil.box(bs, Vector3(-0.35, 0.6, -0.3), Vector3(0.1, 0.1, 0.7))
	var bm := MeshInstance3D.new()
	bm.mesh = bs.commit()
	bm.material_override = mat
	bm.name = "BladeMesh"
	blade.add_child(bm)
	# wheels
	for p in [Vector3(1.0, 0.42, 0.8), Vector3(-1.0, 0.42, 0.8), Vector3(1.0, 0.42, -1.2), Vector3(-1.0, 0.42, -1.2)]:
		var w := MeshInstance3D.new()
		var ws := SurfaceTool.new()
		ws.begin(Mesh.PRIMITIVE_TRIANGLES)
		ws.set_color(dark)
		MeshUtil.cyl(ws, Vector3(-0.18, 0, 0), 0.42, 0.42, 0.36, 10, Basis(Vector3(0, 0, 1), -PI * 0.5))
		ws.set_color(Color(0.6, 0.6, 0.6))
		MeshUtil.cyl(ws, Vector3(0.19, 0, 0), 0.18, 0.18, 0.02, 6, Basis(Vector3(0, 0, 1), -PI * 0.5))
		w.mesh = ws.commit()
		w.material_override = mat
		w.position = p
		add_child(w)
		wheels.append(w)
	# cargo pile (scales with cargo)
	cargo_mesh = MeshInstance3D.new()
	var cm := SphereMesh.new()
	cm.radius = 0.8
	cm.height = 0.8
	cargo_mesh.mesh = cm
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.92, 0.96, 1.0)
	cargo_mesh.material_override = cmat
	cargo_mesh.position = Vector3(0, 1.25, -1.55)
	add_child(cargo_mesh)
	# rotating beacon
	beacon_mesh = MeshInstance3D.new()
	var bcm := CylinderMesh.new()
	bcm.top_radius = 0.12
	bcm.bottom_radius = 0.14
	bcm.height = 0.18
	beacon_mesh.mesh = bcm
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(1.0, 0.6, 0.1)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.5, 0.05)
	beacon_mesh.material_override = bmat
	beacon_mesh.position = Vector3(0, 2.2, -0.6)
	add_child(beacon_mesh)
	beacon = OmniLight3D.new()
	beacon.light_color = Color(1.0, 0.6, 0.15)
	beacon.omni_range = 5.0
	beacon.light_energy = 0.0
	beacon.position = Vector3(0, 2.4, -0.6)
	beacon.shadow_enabled = false
	add_child(beacon)

func place(pos: Vector3, rot: float) -> void:
	position = pos
	heading = rot
	rotation.y = heading
	y_smooth = world.height_at(pos)
	position.y = y_smooth
	cargo = Game.plow.cargo
	_update_blade_width()

func _update_blade_width() -> void:
	var w := Game.plow_width()
	blade.get_node("BladeMesh").scale.x = w

func _physics_process(delta: float) -> void:
	t += delta
	_update_blade_width()
	cargo_mesh.scale = Vector3.ONE * (0.15 + 0.85 * clamp(cargo / Game.plow_capacity(), 0.0, 1.0))
	cargo_mesh.visible = cargo > 0.5
	beacon.light_energy = (1.2 + sin(t * 9.0)) if occupied else 0.0
	if not occupied:
		speed = move_toward(speed, 0.0, delta * 10.0)
		Sfx.set_loop("engine", false)
		Sfx.set_loop("blade", false)
		return
	var d := input_dir
	if d.length() > 1.0:
		d = d.normalized()
	var fwd := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var right := Vector3(-fwd.z, 0, fwd.x)
	var want := right * d.x - fwd * d.y
	var target_speed := 0.0
	if want.length() > 0.15:
		var target_yaw := atan2(want.x, want.z)
		var diff := wrapf(target_yaw - heading, -PI, PI)
		var reverse: bool = abs(diff) > PI * 0.75 and speed <= 0.5
		if reverse:
			target_speed = -Game.plow_speed() * 0.45 * want.length()
			heading = lerp_angle(heading, target_yaw + PI, clamp(delta * 1.5, 0.0, 1.0))
		else:
			heading += clamp(diff, -1.0, 1.0) * delta * 2.6 * clamp(abs(speed) / 2.0 + 0.4, 0.0, 1.0)
			target_speed = Game.plow_speed() * want.length() * clamp(1.0 - abs(diff) / PI, 0.25, 1.0)
	var plowing := _plow(delta)
	if plowing:
		target_speed *= 0.8
	speed = move_toward(speed, target_speed, delta * (6.0 if abs(target_speed) > abs(speed) else 9.0))
	var dir := Vector3(sin(heading), 0, cos(heading))
	var p := position + dir * speed * delta
	var before := p
	p = world.resolve(p, 1.3, position.y)
	if p.distance_to(before) > 0.01:
		speed *= 0.6
	position.x = p.x
	position.z = p.z
	var h := world.height_at(position)
	y_smooth = lerp(y_smooth, h, clamp(delta * 6.0, 0.0, 1.0))
	position.y = y_smooth
	# pitch with the slope under the vehicle
	var hf := world.height_at(position + dir * 1.4)
	var hb := world.height_at(position - dir * 1.4)
	rotation = Vector3(-atan2(hf - hb, 2.8) * 0.8, heading, 0)
	for w in wheels:
		w.rotation.x += speed * delta / 0.42
	Sfx.set_loop("engine", true, 0.45 + 0.35 * clamp(abs(speed) / Game.plow_speed(), 0.0, 1.0))
	Sfx.set_loop("blade", plowing, 0.8)
	Game.plow.pos = position
	Game.plow.rot = heading
	Game.player_pos = position
	for id in world.fields:
		world.fields[id].focus = position
	_unload(delta)

func _plow(delta: float) -> bool:
	if abs(speed) < 0.3:
		return false
	if cargo >= Game.plow_capacity() - 0.01:
		full_t -= delta
		if full_t <= 0.0:
			full_t = 4.0
			Game.notify.emit("Hopper full! Drive to the Converter", Color(1.0, 0.8, 0.4))
			Sfx.play("deny", -6.0)
		return false
	var dir := Vector3(sin(heading), 0, cos(heading))
	var side := Vector3(dir.z, 0, -dir.x)
	var w := Game.plow_width()
	var n := maxi(2, int(ceil(w / 0.9)))
	var total := 0.0
	var top := -1
	var blocked := -1
	var f: IceField = null
	var amount: float = Game.plow_rate() * delta * clamp(abs(speed) / 4.0, 0.3, 1.2) / n
	for k in n:
		var o := (float(k) / (n - 1) - 0.5) * (w - 0.6)
		var bp := position + dir * 2.1 + side * o
		f = world.field_at(bp)
		if f == null:
			continue
		var res := f.remove(bp, 0.6, amount, Game.plow_tier(), "scrape", Game.has_special("deep"))
		var c := 0.0
		for m in Data.LAYERS:
			if res.vol[m] > 0.0:
				c += res.vol[m] * Data.MATERIALS[m].value
				top = max(top, m)
		total += c * Game.yield_mult() * float(f.get_meta("value", 1.0))
		blocked = max(blocked, res.blocked)
	if total > 0.0:
		var room := Game.plow_capacity() - cargo
		cargo += min(room, total)
		Game.stats.collected += min(room, total)
		Game.plow.cargo = cargo
		crunch_t -= delta
		if crunch_t <= 0.0:
			crunch_t = 0.12
			var bp := position + dir * 2.3 + Vector3(0, 0.4, 0)
			fx.debris(bp + side * randf_range(-w * 0.4, w * 0.4) + Vector3(0, f.height_at(bp) if f else 0.0, 0), max(top, 0), 1.0)
			Sfx.play("crunch", -4.0, 0.8)
		return true
	elif blocked >= 0:
		hint_t -= delta
		if hint_t <= 0.0:
			hint_t = 4.0
			Game.notify.emit("Blade too weak for %s - upgrade Blade Power" % Data.MATERIALS[blocked].name, Color(1.0, 0.75, 0.5))
	return false

func _unload(delta: float) -> void:
	sell_cool -= delta
	if sell_cool > 0.0 or cargo <= 0.5:
		return
	var d := Vector2(position.x - world.converter_pos.x, position.z - world.converter_pos.z).length()
	if d < 5.5:
		sell_cool = 1.0
		var v := Game.sell(cargo)
		fx.crystals_to(position + Vector3(0, 1.6, 0), world.converter_pos + Vector3(0, 2.4, 0), 10)
		fx.text(world.converter_pos + Vector3(0, 3.4, 0), "+$" + Game.fmt(v), Color(0.5, 1.0, 0.55), 110)
		Sfx.play("sell")
		cargo = 0.0
		Game.plow.cargo = 0.0
		Game.check_objectives()

func save_state() -> void:
	Game.plow.pos = position
	Game.plow.rot = heading
	Game.plow.cargo = cargo

func on_reset() -> void:
	pass
