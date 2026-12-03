extends Node3D
class_name Fx
## Pooled visual effects: snow/ice debris, steam, tumbling slabs, crystals flying to the player,
## floating text, reveal sparkles.

var debris_pool: Array = []
var steam_pool: Array = []
var sparkle_pool: Array = []
var slabs: Array = []       # [mi, vel, angvel, life]
var flyers: Array = []      # [mi, from, ctrl, target_node, t, dur]
var texts: Array = []       # [label, vel, life]
var crystal_mesh: Mesh
var crystal_mat: StandardMaterial3D
var slab_mats := []
var slab_mesh: BoxMesh
var particle_scale := 1.0
var target: Node3D          # crystals fly to this node (player)

func _ready() -> void:
	var pm := PrismMesh.new()
	pm.size = Vector3(0.12, 0.2, 0.12)
	crystal_mesh = pm
	crystal_mat = StandardMaterial3D.new()
	crystal_mat.albedo_color = Color(0.55, 0.9, 1.0)
	crystal_mat.emission_enabled = true
	crystal_mat.emission = Color(0.3, 0.8, 1.0)
	crystal_mat.emission_energy_multiplier = 1.2
	slab_mesh = BoxMesh.new()
	slab_mesh.size = Vector3(0.32, 0.1, 0.26)
	for m in Data.MATERIALS:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = m.color
		if m.color.a < 1.0:
			sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			sm.metallic_specular = 0.9
			sm.roughness = 0.1
		slab_mats.append(sm)
	for i in 10:
		debris_pool.append(_make_debris())
	for i in 4:
		steam_pool.append(_make_steam())
	for i in 4:
		sparkle_pool.append(_make_sparkle())

func _make_debris() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 14
	p.lifetime = 0.7
	p.explosiveness = 0.9
	p.direction = Vector3(0, 1, 0)
	p.spread = 55.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.5
	p.gravity = Vector3(0, -9.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var m := BoxMesh.new()
	m.size = Vector3(0.07, 0.07, 0.07)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.material = mat
	p.mesh = m
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0.2))
	p.scale_amount_curve = curve
	add_child(p)
	return p

func _make_steam() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 16
	p.lifetime = 1.2
	p.direction = Vector3(0, 1, 0)
	p.spread = 25.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.4
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.2
	var q := QuadMesh.new()
	q.size = Vector2(0.35, 0.35)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_texture = _soft_dot()
	q.material = mat
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.55))
	g.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = g
	add_child(p)
	return p

func _make_sparkle() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.amount = 40
	p.lifetime = 1.4
	p.explosiveness = 0.8
	p.direction = Vector3(0, 1, 0)
	p.spread = 70.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -2.0, 0)
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_texture = _soft_dot()
	q.material = mat
	p.mesh = q
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.6, 1))
	g.set_color(1, Color(0.6, 0.9, 1.0, 0))
	p.color_ramp = g
	add_child(p)
	return p

var _dot: Texture2D
func _soft_dot() -> Texture2D:
	if _dot:
		return _dot
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d := Vector2(x - 15.5, y - 15.5).length() / 15.5
			img.set_pixel(x, y, Color(1, 1, 1, clamp(1.0 - d, 0.0, 1.0) ** 1.5))
	_dot = ImageTexture.create_from_image(img)
	return _dot

func debris(pos: Vector3, mat: int, amount := 1.0) -> void:
	for p in debris_pool:
		if not p.emitting:
			p.global_position = pos
			p.amount = maxi(4, int(14 * amount * particle_scale))
			p.color = Data.MATERIALS[clampi(mat, 0, 3)].color
			p.color.a = 1.0
			p.restart()
			p.emitting = true
			return

## Steam emitter that follows a position while "on" (heat gun, heaters).
func steam(id: int, pos: Vector3, on: bool) -> void:
	if id >= steam_pool.size():
		return
	var p: CPUParticles3D = steam_pool[id]
	if on:
		p.global_position = pos
	if p.emitting != on:
		p.emitting = on and particle_scale > 0.3

func sparkle(pos: Vector3, big := false) -> void:
	for p in sparkle_pool:
		if not p.emitting:
			p.global_position = pos
			p.amount = int((70 if big else 35) * max(particle_scale, 0.4))
			p.initial_velocity_min = 2.0
			p.initial_velocity_max = 5.0
			p.restart()
			p.emitting = true
			return

## Small twinkle over buried treasure.
func glint(pos: Vector3) -> void:
	for p in sparkle_pool:
		if not p.emitting:
			p.global_position = pos
			p.amount = 6
			p.initial_velocity_min = 0.4
			p.initial_velocity_max = 1.2
			p.restart()
			p.emitting = true
			p.set_meta("glint", true)
			return

func slab(pos: Vector3, mat: int) -> void:
	if slabs.size() > 24:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = slab_mesh
	mi.material_override = slab_mats[clampi(mat, 0, 3)]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = pos
	mi.rotation = Vector3(randf() * TAU, randf() * TAU, 0)
	slabs.append([mi, Vector3(randf_range(-1.5, 1.5), randf_range(2.5, 4.5), randf_range(-1.5, 1.5)),
		Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8)), 0.0])

func crystals(from: Vector3, n: int) -> void:
	if target == null:
		return
	n = mini(n, int(6 * particle_scale) + 1)
	for i in n:
		if flyers.size() > 40:
			return
		var mi := MeshInstance3D.new()
		mi.mesh = crystal_mesh
		mi.material_override = crystal_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var f := from + Vector3(randf_range(-0.3, 0.3), 0.1, randf_range(-0.3, 0.3))
		mi.global_position = f
		var ctrl := f + Vector3(randf_range(-1, 1), randf_range(1.2, 2.2), randf_range(-1, 1))
		flyers.append([mi, f, ctrl, target, -i * 0.05, randf_range(0.35, 0.5)])

## Crystals flying from a to a fixed point (selling into the converter).
func crystals_to(from: Vector3, to: Vector3, n: int) -> void:
	for i in mini(n, 10):
		var mi := MeshInstance3D.new()
		mi.mesh = crystal_mesh
		mi.material_override = crystal_mat
		add_child(mi)
		mi.global_position = from
		var ctrl := (from + to) * 0.5 + Vector3(randf_range(-1, 1), 2.5, randf_range(-1, 1))
		flyers.append([mi, from, ctrl, to, -i * 0.06, 0.55])

func text(pos: Vector3, s: String, c: Color, size := 64) -> void:
	if texts.size() > 14:
		var old: Array = texts.pop_front()
		old[0].queue_free()
	var l := Label3D.new()
	l.text = s
	l.font_size = size
	l.pixel_size = 0.006
	l.modulate = c
	l.outline_size = 12
	l.outline_modulate = Color(0.05, 0.08, 0.15, 1)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 5
	add_child(l)
	l.global_position = pos
	texts.append([l, Vector3(randf_range(-0.2, 0.2), 1.4, 0), 0.0])

func _process(delta: float) -> void:
	for s in slabs.duplicate():
		s[3] += delta
		s[1].y -= 12.0 * delta
		s[0].position += s[1] * delta
		s[0].rotation += s[2] * delta
		var k: float = 1.0 - clamp((s[3] - 0.6) / 0.4, 0.0, 1.0)
		s[0].scale = Vector3.ONE * max(k, 0.01)
		if s[3] > 1.0:
			s[0].queue_free()
			slabs.erase(s)
	for f in flyers.duplicate():
		f[4] += delta
		var t: float = f[4] / f[5]
		if t < 0.0:
			f[0].visible = false
			continue
		f[0].visible = true
		var to: Vector3 = (f[3].global_position + Vector3(0, 1.0, 0)) if f[3] is Node3D else f[3]
		if f[3] is Node3D and not is_instance_valid(f[3]):
			to = f[1]
		var a: Vector3 = f[1].lerp(f[2], t)
		var b: Vector3 = f[2].lerp(to, t)
		f[0].global_position = a.lerp(b, t)
		f[0].rotation.y += delta * 10.0
		f[0].scale = Vector3.ONE * (1.0 - t * 0.6)
		if t >= 1.0:
			f[0].queue_free()
			flyers.erase(f)
	for x in texts.duplicate():
		x[2] += delta
		x[0].position += x[1] * delta
		x[1].y *= 0.97
		x[0].modulate.a = clamp(1.6 - x[2], 0.0, 1.0)
		x[0].outline_modulate.a = x[0].modulate.a
		if x[2] > 1.6:
			x[0].queue_free()
			texts.erase(x)
