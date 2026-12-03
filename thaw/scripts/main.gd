extends Node3D
## Game scene: wires the world, player, snowplow, heaters, camera, effects, wildlife and HUD together.

var world: World
var player: Player
var fx: Fx
var hud: Hud
var cam: Camera3D
var plow: Snowplow
var heaters: Array = []
var cam_target := Vector3.ZERO
var joy := Vector2.ZERO
var input_paused := false
var save_t := 0.0
var slow_t := 0.0
var hint_timer := 0.0
var arrow: MeshInstance3D
var birds: Array = []
var bird_mesh: ArrayMesh
var rabbits: Array = []
var t := 0.0
var last_region := ""

func _ready() -> void:
	Engine.max_fps = 60
	get_tree().quit_on_go_back = false
	world = World.new()
	add_child(world)
	world.build()
	fx = Fx.new()
	add_child(fx)
	player = Player.new()
	player.world = world
	player.fx = fx
	add_child(player)
	fx.target = player
	var start := Vector3(36.5, 0, 8.0)
	if Game.loaded and Game.player_pos != Vector3.ZERO:
		start = Game.player_pos
	if world.region_at(start) == "industrial" and not "industrial" in Game.unlocked:
		start = Vector3(36.5, 0, 8.0)
	player.position = world.resolve(start, 0.35, 0.0)
	player.y_smooth = world.height_at(player.position)
	player.position.y = player.y_smooth
	player.facing = 0.0
	player.blocked_hint.connect(_on_blocked)
	cam = Camera3D.new()
	cam.fov = 46.0
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.near = 0.2
	cam.far = 400.0
	add_child(cam)
	cam_target = player.position
	_update_camera(1.0)
	if Game.plow.owned:
		_spawn_plow(Game.plow.pos if Game.plow.pos != Vector3.ZERO else world.plow_home, Game.plow.rot)
	for h in Game.heaters:
		_spawn_heater(h)
	hud = Hud.new()
	hud.main = self
	add_child(hud)
	hud.joystick.connect(func(v): joy = v)
	hud.work_held.connect(func(on): player.manual_work = on)
	hud.drive_pressed.connect(_toggle_drive)
	hud.buy_plow.connect(_buy_plow)
	hud.place_heater.connect(_place_heater)
	hud.quality_changed.connect(apply_quality)
	world.prop_revealed.connect(_on_revealed)
	world.house_restored.connect(_on_house_restored)
	world.region_completed.connect(_on_region_completed)
	Game.discovery.connect(func(_id): pass)
	_build_arrow()
	_build_bird_mesh()
	apply_quality(int(Game.settings.quality))
	_offline_progress()
	if not Game.settings.welcomed:
		Game.settings.welcomed = true
		Game.save_settings()
		hud.show_popup("THAW: The Frozen World",
			"One winter night the whole world froze solid.\n\nTouch anywhere and drag to walk. Your tool works by itself on the ice in front of you.\n\nFill your backpack with crystals, sell them at the blue CONVERTER, then spend your money in the SHOP.\n\nThaw every last bit of the suburb to bring it back to life.",
			Color(0.4, 0.85, 1.0), true)
	world.set_warmth(world.global_progress())
	Game.region_progress["suburb"] = world.fields.suburb.progress()
	Game.region_progress["industrial"] = world.fields.industrial.progress()
	Game.check_objectives()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# Android back: close the open panel, otherwise save and leave
		if hud and hud.is_modal_open():
			hud.close_modal()
		else:
			Game.save_game()
			get_tree().quit()

func active_pos() -> Vector3:
	return plow.position if plow and plow.occupied else player.position

# ---------------- spawning ----------------
func _spawn_plow(pos: Vector3, rot: float) -> void:
	plow = Snowplow.new()
	plow.world = world
	plow.fx = fx
	add_child(plow)
	plow.place(pos, rot)

func _buy_plow() -> void:
	if Game.plow.owned:
		return
	if not Game.spend(Data.PLOW_COST):
		return
	Game.plow.owned = true
	Game.plow.pos = world.plow_home
	Game.plow.rot = 0.0
	_spawn_plow(world.plow_home, 0.0)
	fx.sparkle(world.plow_home + Vector3(0, 1.5, 0), true)
	hud.toast("Snowplow delivered to the yellow pad at the base!", Color(1.0, 0.85, 0.4))
	Game.check_objectives()
	Game.save_game()

func _spawn_heater(h: Dictionary) -> Heater:
	var n := Heater.new()
	n.world = world
	n.fx = fx
	n.player = player
	n.data = h
	add_child(n)
	n.global_position = Vector3(h.pos.x, 0, h.pos.z)
	heaters.append(n)
	return n

func _place_heater() -> void:
	if plow and plow.occupied:
		hud.toast("Step out of the plow first", Color(1, 0.7, 0.5))
		return
	var p := player.position
	if world.field_at(p) == null:
		return
	for h in heaters:
		if Vector2(h.global_position.x - p.x, h.global_position.z - p.z).length() < 3.0:
			hud.toast("Too close to another heater", Color(1, 0.7, 0.5))
			Sfx.play("deny")
			return
	if Game.heaters.size() >= Data.HEATER_MAX:
		return
	if not Game.spend(Game.heater_cost()):
		return
	var d := { "pos": Vector3(p.x, 0, p.z), "tank": 0.0 }
	Game.heaters.append(d)
	var n := _spawn_heater(d)
	fx.sparkle(n.global_position + Vector3(0, 1.2, 0))
	hud.toast("Heater placed! Come back to collect its crystals.", Color(1.0, 0.7, 0.45))
	Game.check_objectives()
	hud.close_modal()
	Game.save_game()

# ---------------- driving ----------------
func _toggle_drive() -> void:
	if plow == null:
		return
	if plow.occupied:
		plow.occupied = false
		var side := Vector3(cos(plow.heading), 0, -sin(plow.heading))
		player.exit_vehicle(plow.position + side * 2.0)
		Sfx.play("clunk")
		Sfx.set_loop("engine", false)
		Sfx.set_loop("blade", false)
	elif player.position.distance_to(plow.position) < 4.0:
		player.enter_vehicle()
		plow.occupied = true
		Sfx.play("clunk")

func set_paused_input(on: bool) -> void:
	input_paused = on
	if on:
		joy = Vector2.ZERO
		player.manual_work = false

# ---------------- events ----------------
func _on_blocked(m: int) -> void:
	var need: Dictionary = {}
	for tl in Data.TOOLS:
		if tl.tier >= Data.MATERIALS[m].tier:
			need = tl
			break
	var have := false
	for id in Game.tools_owned:
		if Data.TOOLS[Data.tool_index(id)].tier >= Data.MATERIALS[m].tier:
			have = true
	if have:
		hud.set_hint("%s is too hard for this tool. Switch tools below." % Data.MATERIALS[m].name)
	else:
		hud.set_hint("%s is too hard! You need the %s." % [Data.MATERIALS[m].name, need.name])
	hint_timer = 3.0

func _on_revealed(p: Prop) -> void:
	var id := p.disc_id
	var d: Dictionary = Data.DISCOVERIES[id]
	Game.discover(id)
	var top := p.global_position + Vector3(0, p.height + 0.6, 0)
	fx.sparkle(top, d.rare)
	fx.text(top + Vector3(0, 0.6, 0), d.name + "  +$" + Game.fmt(d.reward), Color(1.0, 0.85, 0.35) if d.rare else Color(0.7, 0.95, 1.0), 80)
	Sfx.play("rare" if d.rare else "discovery")
	var body := "%s\n\nReward: $%s" % [d.desc, Game.fmt(d.reward)]
	if d.has("bonus"):
		body += "\nPermanent bonus: " + Data.BONUS_TEXT[d.bonus]
	body += "\n\nDiscoveries: %d / %d" % [Game.found.size(), Data.DISCOVERIES.size()]
	hud.show_popup(("RARE FIND!\n" if d.rare else "DISCOVERY!\n") + d.name, body, Color(1.0, 0.8, 0.3) if d.rare else Color(0.45, 0.9, 1.0), d.rare)
	if p.small:
		# little treasures fly into your backpack
		var tw := p.create_tween()
		tw.tween_property(p, "position:y", p.position.y + 1.5, 0.4).set_ease(Tween.EASE_OUT)
		tw.tween_property(p, "global_position", player.global_position + Vector3(0, 1.2, 0), 0.35)
		tw.parallel().tween_property(p, "scale", Vector3.ONE * 0.1, 0.35)
		tw.tween_callback(func(): p.visible = false)
	Game.save_game()

func _on_house_restored(p: Prop) -> void:
	var v: float = 60.0 * float(p.field.get_meta("value", 1.0)) * Game.value_mult()
	Game.add_money(v)
	fx.text(p.global_position + Vector3(0, 7.0, 0), "RESTORED! +$" + Game.fmt(v), Color(0.6, 1.0, 0.6), 110)
	fx.sparkle(p.global_position + Vector3(0, 4.0, 0), true)
	Sfx.play("restore")

func _on_region_completed(id: String) -> void:
	Sfx.play("region")
	Game.region_progress[id] = 1.0
	Game.check_objectives()
	if id == "suburb":
		if not "industrial" in Game.unlocked:
			Game.unlocked.append("industrial")
		world.melt_gate()
		hud.show_popup("FROZEN SUBURB THAWED!",
			"The whole neighbourhood is alive again: green lawns, flowers, birds and warm lights.\n\nThe great ice wall to the north is melting.\nNEW REGION: Industrial District.\nIts ice is far thicker, and every crystal is worth 8x more.",
			Color(0.55, 1.0, 0.55), true)
	else:
		hud.show_popup("INDUSTRIAL DISTRICT THAWED!",
			"The machines hum again. You have thawed everything in this build of THAW.\n\nThank you for playing! Keep collecting upgrades and discoveries.",
			Color(1.0, 0.8, 0.3), true)
	Game.save_game()

# ---------------- offline ----------------
func _offline_progress() -> void:
	if not Game.loaded or Game.last_time <= 0 or heaters.is_empty():
		return
	var now := int(Time.get_unix_time_from_system())
	var away: float = clamp(now - Game.last_time, 0, 4 * 3600)
	if away < 60.0:
		return
	var made := 0.0
	var money0 := Game.money
	for h in heaters:
		var left := away
		var guard := 0
		while left > 0.0 and guard < 2000:
			guard += 1
			var step: float = min(left, 10.0)
			var c: float = h.run(step)
			left -= step
			if Game.has_special("pipeline"):
				Game.add_money(h.data.tank * Game.value_mult())
				h.data.tank = 0.0
			made += c
			if c <= 0.0 and not Game.has_special("pipeline"):
				break
	if made > 0.5:
		var mins := int(away / 60.0)
		var body := "You were away for %dh %02dm.\nYour heaters melted ice worth %s crystals." % [mins / 60, mins % 60, Game.fmt(made)]
		if Game.money > money0:
			body += "\nThe Pipeline sent $%s to your account." % Game.fmt(Game.money - money0)
		else:
			body += "\nWalk past them to collect. Tanks only hold so much, so check in regularly!"
		hud.show_popup("WELCOME BACK", body, Color(1.0, 0.65, 0.35))

# ---------------- per frame ----------------
func _process(delta: float) -> void:
	t += delta
	var v := joy if not input_paused else Vector2.ZERO
	var driving := plow != null and plow.occupied
	player.input_dir = Vector2.ZERO if driving else v
	player.cam_yaw = 0.0
	if plow:
		plow.input_dir = v if driving else Vector2.ZERO
		plow.cam_yaw = 0.0
	_update_camera(delta)
	# HUD
	var pos := active_pos()
	var rid := world.region_at(pos)
	var f: IceField = world.fields[rid]
	hud.set_region(World.REGIONS[rid].name, f.progress())
	hud.set_global(world.global_progress())
	hud.update_minimap_rows(world.fields)
	if plow:
		var near := player.position.distance_to(plow.position) < 4.0
		hud.show_drive(driving or near, "EXIT" if driving else "DRIVE")
	hint_timer -= delta
	if hint_timer <= 0.0:
		if driving:
			hud.set_hint("Cargo %s / %s" % [Game.fmt(plow.cargo), Game.fmt(Game.plow_capacity())])
		elif Game.backpack_full():
			hud.set_hint("Backpack full! Follow the arrow to the Converter.")
		else:
			hud.set_hint("")
	# backpack-full arrow
	var show_arrow := (Game.backpack_full() and not driving) or (driving and plow.cargo >= Game.plow_capacity() - 0.01)
	arrow.visible = show_arrow
	if show_arrow:
		var to := world.converter_pos - pos
		arrow.global_position = pos + Vector3(0, 2.6 + sin(t * 4.0) * 0.12, 0) + Vector3(to.x, 0, to.z).normalized() * 1.2
		arrow.rotation = Vector3(0, atan2(to.x, to.z), 0)
	# heater hum when one is close
	var near_h := 999.0
	for h in heaters:
		near_h = min(near_h, h.global_position.distance_to(pos))
	Sfx.set_loop("heater", near_h < 12.0, clamp(1.0 - near_h / 12.0, 0.0, 1.0) * 0.6)
	# slow updates
	slow_t += delta
	if slow_t > 0.5:
		slow_t = 0.0
		var gp := world.global_progress()
		world.set_warmth(gp)
		Sfx.bird_rate = clamp((Game.region_progress.get("suburb", 0.0) - 0.15) * 2.0, 0.0, 1.5)
		Sfx.set_loop("wind", true, clamp(0.5 - gp * 0.6, 0.08, 0.5))
		_update_wildlife()
		_glints()
		if rid != last_region:
			if last_region != "":
				hud.toast("Entering " + World.REGIONS[rid].name, Color(0.6, 0.9, 1.0))
			last_region = rid
		Game.check_objectives()
	_animate_wildlife(delta)
	save_t += delta
	if save_t > 20.0:
		save_t = 0.0
		Game.save_game()

var debug_cam = null

func _update_camera(delta: float) -> void:
	if debug_cam != null:
		cam.global_transform = debug_cam
		return
	var target := active_pos()
	cam_target = cam_target.lerp(target, clamp(delta * 6.0, 0.0, 1.0))
	var z: float = Game.settings.zoom * (1.25 if plow and plow.occupied else 1.0)
	var off := Vector3(0, 12.5, -4.5) * z
	cam.global_position = cam_target + off
	cam.look_at(cam_target + Vector3(0, 0.0, 3.8), Vector3.UP)

func apply_quality(q: int) -> void:
	world.set_quality(q)
	fx.particle_scale = [0.35, 0.8, 1.0][q]
	var vp := get_viewport()
	vp.scaling_3d_scale = [0.7, 0.85, 1.0][q]
	vp.msaa_3d = Viewport.MSAA_DISABLED if q == 0 else Viewport.MSAA_2X
	cam.far = [140.0, 220.0, 400.0][q]

## Treasure Sense: buried discoveries twinkle when you are close.
func _glints() -> void:
	var pos := active_pos()
	var r := 6.0 + 1.0 * Game.lvl("luck")
	for p in world.props:
		if p.kind != "discovery" or p.is_revealed:
			continue
		var d := Vector2(p.position.x - pos.x, p.position.z - pos.z).length()
		if d < r and randf() < 0.5:
			var gp: Vector3 = p.position
			fx.glint(Vector3(gp.x, world.height_at(gp) + 0.1, gp.z))

# ---------------- arrow & wildlife ----------------
func _build_arrow() -> void:
	arrow = MeshInstance3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0.3, 0.9, 1.0))
	MeshUtil.box(st, Vector3(0, 0, -0.15), Vector3(0.22, 0.12, 0.5))
	MeshUtil.cyl(st, Vector3(0, 0, 0.1), 0.32, 0.0, 0.45, 4, Basis(Vector3(1, 0, 0), PI * 0.5))
	arrow.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.emission_enabled = true
	m.emission = Color(0.2, 0.7, 1.0)
	m.no_depth_test = true
	arrow.material_override = m
	arrow.visible = false
	add_child(arrow)

func _build_bird_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color(0.25, 0.22, 0.3))
	MeshUtil.box(st, Vector3(0, 0, 0), Vector3(0.12, 0.1, 0.35))
	st.set_color(Color(0.9, 0.5, 0.2))
	MeshUtil.box(st, Vector3(0, 0, 0.2), Vector3(0.05, 0.04, 0.08))
	bird_mesh = st.commit()

func _make_wing(parent: Node3D, side: float) -> Node3D:
	var pivot := Node3D.new()
	parent.add_child(pivot)
	var w := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.4, 0.02, 0.18)
	w.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.27, 0.35)
	w.material_override = m
	w.position = Vector3(0.2 * side, 0, 0)
	pivot.add_child(w)
	return pivot

func _update_wildlife() -> void:
	var p: float = Game.region_progress.get("suburb", 0.0)
	var want_birds := int(clamp((p - 0.15) * 20.0, 0.0, 10.0))
	while birds.size() < want_birds:
		var b := Node3D.new()
		var body := MeshInstance3D.new()
		body.mesh = bird_mesh
		var bmat := StandardMaterial3D.new()
		bmat.vertex_color_use_as_albedo = true
		bmat.vertex_color_is_srgb = true
		body.material_override = bmat
		b.add_child(body)
		var wl := _make_wing(b, -1.0)
		var wr := _make_wing(b, 1.0)
		add_child(b)
		var c := Vector3(randf_range(8, 64), randf_range(7, 12), randf_range(15, 100))
		birds.append({ "n": b, "c": c, "r": randf_range(5, 12), "a": randf() * TAU, "s": randf_range(0.5, 0.9) * (1 if randf() < 0.5 else -1), "wl": wl, "wr": wr })
	var want_rabbits := int(clamp((p - 0.3) * 10.0, 0.0, 5.0))
	while rabbits.size() < want_rabbits:
		var r := MeshInstance3D.new()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_color(Color(0.72, 0.6, 0.48))
		MeshUtil.sphere(st, Vector3(0, 0.15, 0), Vector3(0.14, 0.13, 0.2), 3, 6)
		MeshUtil.sphere(st, Vector3(0, 0.28, 0.16), Vector3(0.09, 0.09, 0.09), 3, 6)
		MeshUtil.box(st, Vector3(0.04, 0.42, 0.14), Vector3(0.03, 0.16, 0.05))
		MeshUtil.box(st, Vector3(-0.04, 0.42, 0.14), Vector3(0.03, 0.16, 0.05))
		st.set_color(Color(0.98, 0.97, 0.95))
		MeshUtil.sphere(st, Vector3(0, 0.18, -0.2), Vector3(0.06, 0.06, 0.06), 3, 5)
		r.mesh = st.commit()
		var rm := StandardMaterial3D.new()
		rm.vertex_color_use_as_albedo = true
		rm.vertex_color_is_srgb = true
		r.material_override = rm
		add_child(r)
		var home := _thawed_spot()
		r.position = home
		rabbits.append({ "n": r, "target": home, "hop": 0.0, "wait": randf_range(0.5, 3.0) })

func _thawed_spot() -> Vector3:
	var f: IceField = world.fields.suburb
	for k in 40:
		var i := randi() % f.nc
		if f.thawed[i] == 1 and f.ground[i] == IceField.G.GRASS:
			return f.position + Vector3((i % f.nx + 0.5) * IceField.CELL, 0, (i / f.nx + 0.5) * IceField.CELL)
	return Vector3(36, 0, 6)

func _animate_wildlife(delta: float) -> void:
	for b in birds:
		b.a += delta * b.s * 0.6
		var n: Node3D = b.n
		var prev := n.position
		n.position = b.c + Vector3(cos(b.a) * b.r, sin(b.a * 2.0) * 0.6, sin(b.a) * b.r)
		var d := n.position - prev
		if d.length() > 0.0001:
			n.rotation.y = atan2(d.x, d.z)
		var flap := sin(t * 14.0 + b.r) * 0.7
		b.wl.rotation.z = flap
		b.wr.rotation.z = -flap
	for r in rabbits:
		var n: MeshInstance3D = r.n
		if r.wait > 0.0:
			r.wait -= delta
			if r.wait <= 0.0:
				var tgt: Vector3 = n.position + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
				var f := world.field_at(tgt)
				if f and f.height_at(tgt) < 0.05 and n.position.distance_to(player.position) > 2.0:
					r.target = tgt
				else:
					r.target = _thawed_spot() if randf() < 0.1 else n.position
			continue
		var to: Vector3 = r.target - n.position
		to.y = 0
		if to.length() < 0.1:
			r.wait = randf_range(1.0, 4.0)
			n.position.y = 0.0
			continue
		r.hop += delta * 7.0
		n.position += to.normalized() * min(to.length(), delta * 2.2)
		n.position.y = abs(sin(r.hop)) * 0.25 + max(0.0, world.height_at(n.position))
		n.rotation.y = atan2(to.x, to.z)
