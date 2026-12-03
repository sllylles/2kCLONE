extends Node
## Screenshot / smoke test driver: godot --path . res://tools/shot.tscn -- out=/dir scenario=name
var main: Node
var out := "/tmp"
var scenario := "start"
var frame := 0
var shots := []

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
		if a.begins_with("scenario="): scenario = a.substr(9)
	Game.settings.welcomed = true
	Game.settings.music = 0.0
	if scenario.begins_with("thawed"):
		Game.money = 50000
	main = load("res://main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)

func _process(_d: float) -> void:
	frame += 1
	if frame == 5 and scenario.begins_with("thawed"):
		# melt a big area around the start and part of the street to see restoration
		var f: IceField = main.world.fields.suburb
		for z in range(10, 60, 2):
			for x in range(0, 72, 2):
				f.remove(Vector3(x, 0, z), 1.6, 50.0, 4, "drill")
		main.player.position = Vector3(36, 0, 30)
	if frame == 5 and scenario == "overview":
		main.debug_cam = Transform3D(Basis.looking_at(Vector3(0, -1, 0.9), Vector3.UP), Vector3(36, 95, -40))
	if frame == 5 and scenario == "street":
		main.debug_cam = Transform3D(Basis.looking_at(Vector3(0.0, -0.45, 1), Vector3.UP), Vector3(36, 9, 4))
	if scenario == "plow":
		if frame == 5:
			Game.money = 10000
			main._buy_plow()
			main.player.position = main.world.plow_home + Vector3(2, 0, 0)
		if frame == 20:
			main._toggle_drive()
			print("driving ", main.plow.occupied)
		if frame > 20 and frame < 140:
			main.joy = Vector2(0.15, -1.0)
		if frame == 140:
			main.joy = Vector2.ZERO
			print("plow pos ", main.plow.position, " cargo ", main.plow.cargo)
	if scenario == "heater":
		if frame == 5:
			Game.money = 100000
			Game.tools_owned.append("hammer")
			main.player.position = Vector3(36, 0, 22)
		if frame == 10:
			main._place_heater()
			main.player.position = Vector3(38, 0, 18)
			print("heaters ", Game.heaters.size())
		if frame == 150:
			print("tank ", Game.heaters[0].tank)
	if scenario == "industrial":
		if frame == 3:
			Game.unlocked.append("industrial")
			main.world.melt_gate()
		if frame == 10:
			main.player.position = Vector3(36, 0, 118)
	if frame == 5 and scenario == "nofog":
		main.world.env.fog_enabled = false
	if frame == 5 and scenario == "lin":
		main.world.env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	if frame == 5 and scenario == "noamb":
		main.world.env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		main.world.env.ambient_light_color = Color(0.3, 0.35, 0.45)
		main.world.env.fog_enabled = false
	if frame == 5 and scenario == "dig":
		main.player.input_dir = Vector2(0, -1)
	if frame == 5 and scenario == "shop":
		Game.money = 5000
		main.hud.open_shop()
	if frame == 5 and scenario == "journal":
		Game.found["mailbox"] = 1
		Game.found["ring"] = 2
		main.hud.open_journal()
	if scenario == "dig":
		if frame == 5:
			Game.tools_owned.append("shovel")
			Game.current_tool = "shovel"
			main.player._select_tool_mesh()
		var ph := (frame / 25) % 4
		main.joy = [Vector2(0, -1), Vector2(-1, 0), Vector2(0, 1), Vector2(-1, 0)][ph] if frame < 150 else Vector2.ZERO
	if frame == 150 and scenario.begins_with("thawed"):
		main.hud.popup_queue.clear()
		main.hud.close_modal()
	if frame == 6 and scenario == "thawed2":
		main.debug_cam = Transform3D(Basis.looking_at(Vector3(0.3, -0.5, 1), Vector3.UP), Vector3(30, 10, 14))
	if scenario == "complete" and frame >= 5 and frame < 120:
		var f: IceField = main.world.fields.suburb
		var z0 := (frame - 5) * 1.0
		for z in range(int(z0), int(z0) + 1):
			for x in range(0, 72, 1):
				f.remove(Vector3(x + 0.5, 0, z + 0.5), 1.0, 80.0, 4, "drill")
		main.player.position = Vector3(36, 0, min(100.0, z0))
	if scenario == "complete" and frame == 121:
		print("suburb progress ", main.world.fields.suburb.progress(), " sweep ", main.world.fields.suburb.final_sweep, " found ", Game.found.size(), " unlocked ", Game.unlocked, " houses ", main.world.houses_restored, "/", main.world.house_count)
	if scenario == "complete" and frame == 400:
		print("after: progress ", main.world.fields.suburb.progress(), " gate ", main.world.gate, " unlocked ", Game.unlocked, " money ", Game.money)
		main.hud.popup_queue.clear()
		main.hud.close_modal()
		main.player.position = Vector3(36, 0, 60)
		main.debug_cam = Transform3D(Basis.looking_at(Vector3(0.0, -0.55, 1), Vector3.UP), Vector3(36, 16, 50))
	if scenario == "complete" and frame < 420:
		return
	if frame == 160 or (scenario == "complete" and frame == 430):
		var img := get_viewport().get_texture().get_image()
		img.save_png(out + "/shot_" + scenario + ".png")
		print("saved ", out + "/shot_" + scenario + ".png", " fps=", Engine.get_frames_per_second(), " money=", Game.money, " pack=", Game.backpack)
		get_tree().quit()
