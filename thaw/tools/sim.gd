extends Node
## Balance bot: plays the suburb with a greedy strategy and prints when milestones happen.
var main
var f: IceField
var pos := Vector3(36, 0, 8)
var time := 0.0
var log_marks := {}
var buy_log := []

func mark(k: String) -> void:
	if not log_marks.has(k):
		log_marks[k] = time
		print("%7.1f min  %-28s money=%s prog=%.1f%%" % [time / 60.0, k, Game.fmt(Game.money), f.progress() * 100.0])

func _ready() -> void:
	DirAccess.remove_absolute("user://save.json")
	await get_tree().process_frame
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	f = main.world.fields.suburb
	Game.money = 0
	var target := -1
	var scan_t := 0.0
	var refresh_t := 0.0
	var limit := 6.0 * 3600.0
	while time < limit:
		var dt := 0.25
		var s := Game.tool_stats(Game.current_tool)
		if Game.backpack_full():
			var d := Vector2(pos.x - 31, pos.z - 5).length()
			time += 2.0 * d / Game.move_speed() + 1.0
			Game.sell(Game.backpack)
			Game.backpack = 0.0
			shop()
			continue
		if target < 0 or f.cell_total(target) <= 0.0005 or tier_of(target) > s.tier:
			target = find_target(s.tier)
			if target < 0:
				if f.progress() >= 0.99:
					break
				# nothing breakable: sell and save up
				time += 30.0
				Game.sell(Game.backpack); Game.backpack = 0.0
				shop()
				continue
		var tp := cell_pos(target)
		var d := Vector2(tp.x - pos.x, tp.z - pos.z)
		if d.length() > s.reach:
			var step: float = min(d.length() - s.reach * 0.8, Game.move_speed() * dt)
			pos += Vector3(d.x, 0, d.y).normalized() * step
			time += dt
			continue
		var res := f.remove(tp, s.radius, s.rate * dt, s.tier, s.mode, Game.has_special("deep"), Game.has_special("chain"))
		var c := 0.0
		for m in 4:
			c += res.vol[m] * Data.MATERIALS[m].value
		Game.add_crystals(c * Game.yield_mult())
		# heaters (pipeline) and aura approximated: heaters melt where they stand
		for h in main.heaters:
			h.run(dt)
			if h.data.tank > 0 and Game.has_special("pipeline"):
				Game.add_money(h.data.tank * Game.value_mult()); h.data.tank = 0
		time += dt
		refresh_t += dt
		if refresh_t > 5.0:
			refresh_t = 0.0
			main.world._refresh_props()
			for h in main.heaters:
				if h.data.tank > 0:
					Game.add_money(h.data.tank * Game.value_mult()); h.data.tank = 0
		var p := f.progress()
		for th in [0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.99]:
			if p >= th:
				mark("suburb %d%%" % int(th * 100))
		mark_disc()
	print("END time %.1f min, progress %.2f%%, money %s lifetime %s found %d" % [time / 60.0, f.progress() * 100.0, Game.fmt(Game.money), Game.fmt(Game.lifetime), Game.found.size()])
	print("buys: ", buy_log)
	get_tree().quit()

func mark_disc() -> void:
	var n := Game.found.size()
	for th in [1, 5, 10, 20, 24]:
		if n >= th:
			mark("found %d" % th)

func tier_of(i: int) -> int:
	var m := f.top_material(i)
	return Data.MATERIALS[m].tier if m >= 0 else 0

func cell_pos(i: int) -> Vector3:
	return f.position + Vector3((i % f.nx + 0.5) * 0.5, 0, (i / f.nx + 0.5) * 0.5)

func find_target(tier: int) -> int:
	var c := f.world_to_cell(pos)
	var cx := int(c.x)
	var cz := int(c.y)
	for r in range(0, 260, 2):
		var best := -1
		var bd := 1e9
		for dz in range(-r, r + 1, 2):
			for dx in range(-r, r + 1, 2):
				if max(abs(dx), abs(dz)) < r - 1:
					continue
				var x := cx + dx
				var z := cz + dz
				if not f.in_grid(x, z):
					continue
				var i := f.idx(x, z)
				if f.ground[i] == IceField.G.BLOCKED or f.cell_total(i) <= 0.0005:
					continue
				if tier_of(i) > tier:
					continue
				var dd := dx * dx + dz * dz
				if dd < bd:
					bd = dd
					best = i
		if best >= 0:
			return best
	return -1

func shop() -> void:
	var bought := true
	var guard := 0
	while bought and guard < 50:
		guard += 1
		bought = false
		var opts := []
		var next_tool := ""
		for t in Data.TOOLS:
			if not t.id in Game.tools_owned:
				next_tool = t.id
				opts.append([float(t.cost) * 0.8, "tool", t.id])
				break
		for u in Data.UPGRADES:
			if u.kind == "level" and Game.lvl(u.id) < u.max and u.id != "luck":
				opts.append([Game.upgrade_cost(u) * (0.7 if u.id == "backpack" else 1.0), "up", u])
			elif u.kind == "special" and not Game.has_special(u.id):
				opts.append([float(u.cost) * 1.5, "up", u])
		var ct := Game.current_tool
		opts.append([Game.tool_upgrade_cost(ct, "power"), "tp", ct])
		opts.append([Game.tool_upgrade_cost(ct, "radius") * 1.3, "tr", ct])
		if Game.heaters.size() < Data.HEATER_MAX and Game.tools_owned.size() >= 3:
			opts.append([Game.heater_cost() * 1.2, "heater", null])
		for u in Data.HEATER_UPGRADES:
			if Game.heaters.size() > 0:
				if u.get("kind", "level") == "special":
					if not Game.has_special(u.id): opts.append([float(u.cost) * 1.3, "up", u])
				elif Game.lvl(u.id) < u.max:
					opts.append([Game.upgrade_cost(u) * 1.4, "up", u])
		opts.sort_custom(func(a, b): return a[0] < b[0])
		var o: Array = opts[0]
		var ok := false
		match o[1]:
			"tool":
				if Game.money >= Data.TOOLS[Data.tool_index(o[2])].cost:
					ok = Game.buy_tool(o[2])
			"up":
				if Game.money >= Game.upgrade_cost(o[2]):
					ok = Game.buy_upgrade(o[2])
			"tp":
				if Game.money >= Game.tool_upgrade_cost(o[2], "power"):
					ok = Game.upgrade_tool(o[2], "power")
			"tr":
				if Game.money >= Game.tool_upgrade_cost(o[2], "radius"):
					ok = Game.upgrade_tool(o[2], "radius")
			"heater":
				if Game.money >= Game.heater_cost():
					Game.spend(Game.heater_cost())
					var d := { "pos": pos + Vector3(randf_range(-6, 6), 0, randf_range(3, 10)), "tank": 0.0 }
					Game.heaters.append(d)
					main._spawn_heater(d)
					ok = true
		if ok:
			bought = true
			var name: String = o[2] if o[2] is String else (o[2].id if o[2] is Dictionary else str(o[1]))
			if o[1] == "tool" or (o[2] is Dictionary and o[2].get("kind", "") == "special") or o[1] == "heater":
				print("%7.1f min  BUY %-20s money left %s" % [time / 60.0, name, Game.fmt(Game.money)])
