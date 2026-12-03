extends Node
## Global game state: economy, upgrades, discoveries, objectives, settings and saving.

signal money_changed
signal backpack_changed
signal notify(text: String, color: Color)
signal discovery(id: String)
signal objective_changed
signal upgraded(id: String)
signal settings_changed

const SAVE_PATH := "user://save.json"
const SETTINGS_PATH := "user://settings.cfg"
const SAVE_VERSION := 1

var money := 0.0
var lifetime := 0.0
var backpack := 0.0
var tools_owned: Array = ["scraper"]
var tool_levels := {}      # id -> {"power": n, "radius": n}
var current_tool := "scraper"
var upgrades := {}         # id -> level (or 1 for specials)
var plow := { "owned": false, "pos": Vector3.ZERO, "rot": 0.0, "cargo": 0.0 }
var heaters: Array = []    # [{ "pos": Vector3, "tank": float }]
var found := {}            # discovery id -> order found
var objective := 0
var stats := { "collected": 0.0, "sold": 0, "removed": 0.0 }
var regions := {}          # region id -> saved state dictionary (ice arrays etc.)
var unlocked := ["suburb"]
var player_pos := Vector3.ZERO
var last_time := 0
var settings := { "quality": 1, "music": 0.6, "sfx": 0.9, "auto": true, "joy_size": 1.0, "zoom": 1.0, "welcomed": false }

var loaded := false

func _ready() -> void:
	load_settings()
	load_game()

# ---------------- derived stats ----------------
func lvl(id: String) -> int:
	return int(upgrades.get(id, 0))

func has_special(id: String) -> bool:
	return int(upgrades.get(id, 0)) > 0

func bonus_count(b: String) -> int:
	var n := 0
	for id in found:
		if Data.DISCOVERIES.has(id) and Data.DISCOVERIES[id].get("bonus", "") == b:
			n += 1
	return n

func capacity() -> float:
	return 40.0 * pow(1.4, lvl("backpack"))

func move_speed() -> float:
	return 4.2 * (1.0 + 0.08 * lvl("speed") + 0.10 * bonus_count("speed10"))

func value_mult() -> float:
	return (1.0 + 0.15 * lvl("value")) * (1.0 + 0.10 * bonus_count("value10") + 0.25 * bonus_count("value25"))

func yield_mult() -> float:
	return 1.0 + 0.10 * lvl("yield") + 0.10 * bonus_count("yield10")

func power_mult() -> float:
	return (1.0 + 0.20 * lvl("power")) * (1.0 + 0.20 * bonus_count("power20"))

func luck() -> float:
	return 0.004 * (1.0 + 0.35 * lvl("luck") + 0.5 * bonus_count("luck"))

func tool_level(id: String, stat: String) -> int:
	if not tool_levels.has(id):
		tool_levels[id] = { "power": 1, "radius": 1 }
	return int(tool_levels[id][stat])

func tool_stats(id: String) -> Dictionary:
	var t: Dictionary = Data.TOOLS[Data.tool_index(id)]
	var pl := tool_level(id, "power")
	var rl := tool_level(id, "radius")
	return {
		"tier": t.tier, "mode": t.mode,
		"rate": t.rate * pow(1.32, pl - 1) * power_mult(),
		"radius": t.radius * (1.0 + 0.13 * (rl - 1)),
		"reach": t.reach + 0.1 * (rl - 1),
	}

func tool_upgrade_cost(id: String, stat: String) -> float:
	var t: Dictionary = Data.TOOLS[Data.tool_index(id)]
	var base: float = max(30.0, t.cost * 0.6)
	return round(base * pow(1.6 if stat == "power" else 1.55, tool_level(id, stat) - 1))

func upgrade_cost(u: Dictionary) -> float:
	if u.get("kind", "level") == "special":
		return u.cost
	return round(u.base * pow(u.growth, lvl(u.id)))

func heater_cost() -> float:
	return round(Data.HEATER_BASE_COST * pow(Data.HEATER_COST_GROWTH, heaters.size()))

# Plow
func plow_width() -> float: return 2.4 + 0.4 * lvl("plow_width")
func plow_speed() -> float: return 7.5 * (1.0 + 0.12 * lvl("plow_engine"))
func plow_rate() -> float: return 4.0 * pow(1.35, lvl("plow_power")) * power_mult()
func plow_tier() -> int: return 2 + (1 if lvl("plow_power") >= 3 else 0) + (1 if lvl("plow_power") >= 6 else 0)
func plow_capacity() -> float: return 600.0 * pow(1.5, lvl("plow_cargo"))

# Heaters
func heater_radius() -> float: return 2.4 + 0.6 * lvl("heat_radius")
func heater_rate() -> float: return 0.25 * pow(1.3, lvl("heat_rate"))
func heater_tank() -> float: return 400.0 * pow(1.6, lvl("heat_tank"))

# ---------------- economy ----------------
func add_money(v: float) -> void:
	money += v
	if v > 0:
		lifetime += v
	money_changed.emit()

func spend(v: float) -> bool:
	if money + 0.001 < v:
		Sfx.play("deny")
		notify.emit("Not enough money", Color(1, 0.5, 0.45))
		return false
	money -= v
	money_changed.emit()
	Sfx.play("buy")
	return true

## Add crystals to the backpack. Returns how many fit.
func add_crystals(v: float) -> float:
	var room: float = max(0.0, capacity() - backpack)
	var take: float = min(room, v)
	backpack += take
	stats.collected += take
	if v > take and has_special("uplink"):
		# Uplink: when full, beam the whole pack home at 80%
		var amount := backpack + (v - take)
		backpack = 0.0
		add_money(amount * value_mult() * 0.8)
		stats.sold += 1
		take = v
	backpack_changed.emit()
	check_objectives()
	return take

func backpack_full() -> bool:
	return backpack >= capacity() - 0.01 and not has_special("uplink")

func sell(amount: float) -> float:
	var v := amount * value_mult()
	add_money(v)
	stats.sold += 1
	check_objectives()
	return v

func buy_tool(id: String) -> bool:
	if id in tools_owned:
		return false
	var t: Dictionary = Data.TOOLS[Data.tool_index(id)]
	if not spend(t.cost):
		return false
	tools_owned.append(id)
	current_tool = id
	tool_levels[id] = { "power": 1, "radius": 1 }
	upgraded.emit(id)
	check_objectives()
	save_game()
	return true

func upgrade_tool(id: String, stat: String) -> bool:
	if tool_level(id, stat) >= Data.TOOL_MAX_LEVEL:
		return false
	if not spend(tool_upgrade_cost(id, stat)):
		return false
	tool_levels[id][stat] = tool_level(id, stat) + 1
	upgraded.emit(id)
	return true

func buy_upgrade(u: Dictionary) -> bool:
	if u.get("kind", "level") == "special":
		if has_special(u.id):
			return false
	elif lvl(u.id) >= u.max:
		return false
	if not spend(upgrade_cost(u)):
		return false
	upgrades[u.id] = lvl(u.id) + 1
	upgraded.emit(u.id)
	check_objectives()
	backpack_changed.emit()
	return true

func fmt(v: float) -> String:
	var a: float = abs(v)
	var units := ["", "K", "M", "B", "T", "Qa", "Qi"]
	var i := 0
	while a >= 1000.0 and i < units.size() - 1:
		a /= 1000.0
		i += 1
	var s: String
	if i == 0:
		s = str(int(floor(a)))
	elif a < 10:
		s = "%.2f" % a
	elif a < 100:
		s = "%.1f" % a
	else:
		s = str(int(a))
	return ("-" if v < 0 else "") + s + units[i]

# ---------------- discoveries ----------------
func discover(id: String) -> void:
	if found.has(id):
		return
	found[id] = found.size() + 1
	var d: Dictionary = Data.DISCOVERIES[id]
	add_money(d.reward)
	discovery.emit(id)
	check_objectives()

# ---------------- objectives ----------------
var region_progress := {}  # id -> 0..1, set by the world

func objective_done(o: Dictionary) -> bool:
	match o.kind:
		"collected": return stats.collected >= o.target
		"sold": return stats.sold >= o.target
		"tool": return o.target in tools_owned
		"discoveries": return found.size() >= o.target
		"upgrade": return lvl(o.target) > 0
		"region": return region_progress.get("suburb", 0.0) >= o.target - 0.0001
		"region2": return region_progress.get("industrial", 0.0) >= o.target - 0.0001
		"heaters": return heaters.size() >= o.target
		"plow": return plow.owned
	return false

func check_objectives() -> void:
	var changed := false
	while objective < Data.OBJECTIVES.size() and objective_done(Data.OBJECTIVES[objective]):
		var o: Dictionary = Data.OBJECTIVES[objective]
		add_money(o.reward)
		notify.emit("Objective complete! +$" + fmt(o.reward), Color(0.55, 1.0, 0.6))
		Sfx.play("objective")
		objective += 1
		changed = true
	if changed:
		objective_changed.emit()

# ---------------- save / load ----------------
func v3(v: Vector3) -> Array: return [v.x, v.y, v.z]
func to_v3(a) -> Vector3: return Vector3(a[0], a[1], a[2]) if a is Array and a.size() == 3 else Vector3.ZERO

func save_game() -> void:
	get_tree().call_group("saveable", "save_state")
	var hs := []
	for h in heaters:
		hs.append({ "pos": v3(h.pos), "tank": h.tank })
	var d := {
		"version": SAVE_VERSION, "money": money, "lifetime": lifetime, "backpack": backpack,
		"tools_owned": tools_owned, "tool_levels": tool_levels, "current_tool": current_tool,
		"upgrades": upgrades, "plow": { "owned": plow.owned, "pos": v3(plow.pos), "rot": plow.rot, "cargo": plow.cargo },
		"heaters": hs, "found": found, "objective": objective, "stats": stats, "regions": regions,
		"unlocked": unlocked, "player_pos": v3(player_pos), "time": int(Time.get_unix_time_from_system()),
	}
	var f := FileAccess.open(SAVE_PATH + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(d))
	f.close()
	DirAccess.rename_absolute(SAVE_PATH + ".tmp", SAVE_PATH)

func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		loaded = false
		return
	var txt := FileAccess.get_file_as_string(SAVE_PATH)
	var d = JSON.parse_string(txt)
	if not (d is Dictionary):
		return
	money = d.get("money", 0.0)
	lifetime = d.get("lifetime", 0.0)
	backpack = d.get("backpack", 0.0)
	tools_owned = d.get("tools_owned", ["scraper"])
	tool_levels = d.get("tool_levels", {})
	current_tool = d.get("current_tool", "scraper")
	upgrades = d.get("upgrades", {})
	var p: Dictionary = d.get("plow", {})
	plow = { "owned": p.get("owned", false), "pos": to_v3(p.get("pos")), "rot": p.get("rot", 0.0), "cargo": p.get("cargo", 0.0) }
	heaters = []
	for h in d.get("heaters", []):
		heaters.append({ "pos": to_v3(h.pos), "tank": h.get("tank", 0.0) })
	found = d.get("found", {})
	objective = int(d.get("objective", 0))
	stats = d.get("stats", stats)
	regions = d.get("regions", {})
	unlocked = d.get("unlocked", ["suburb"])
	player_pos = to_v3(d.get("player_pos"))
	last_time = int(d.get("time", 0))
	loaded = true

func reset_game() -> void:
	DirAccess.remove_absolute(SAVE_PATH)
	get_tree().call_group("saveable", "on_reset")
	money = 0.0; lifetime = 0.0; backpack = 0.0; tools_owned = ["scraper"]; tool_levels = {}
	current_tool = "scraper"; upgrades = {}; plow = { "owned": false, "pos": Vector3.ZERO, "rot": 0.0, "cargo": 0.0 }
	heaters = []; found = {}; objective = 0; stats = { "collected": 0.0, "sold": 0, "removed": 0.0 }
	regions = {}; unlocked = ["suburb"]; player_pos = Vector3.ZERO; loaded = false
	get_tree().reload_current_scene()

func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS_PATH) == OK:
		for k in settings:
			settings[k] = c.get_value("s", k, settings[k])

func save_settings() -> void:
	var c := ConfigFile.new()
	for k in settings:
		c.set_value("s", k, settings[k])
	c.save(SETTINGS_PATH)
	settings_changed.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if is_inside_tree() and get_tree().current_scene != null:
			save_game()
