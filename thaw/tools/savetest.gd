extends Node
## Save/load round trip: dig, save, rebuild the world from the save, compare.
func _ready() -> void:
	await get_tree().process_frame
	var main = load("res://main.tscn").instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	var f: IceField = main.world.fields.suburb
	for k in 200:
		f.remove(Vector3(20 + k * 0.1, 0, 30), 1.0, 0.5, 4, "drill")
	f.remove(Vector3(28, 0, 14), 2.5, 20.0, 4, "drill")
	main.world._refresh_props()
	Game.money = 1234
	Game.heaters.append({ "pos": Vector3(40, 0, 40), "tank": 55.0 })
	var before := f.total
	var prog := f.progress()
	Game.save_game()
	var found := Game.found.duplicate()
	main.queue_free()
	await get_tree().process_frame
	Game.money = 0
	Game.load_game()
	var m2 = load("res://main.tscn").instantiate()
	get_tree().root.add_child(m2)
	await get_tree().process_frame
	var f2: IceField = m2.world.fields.suburb
	print("total before %.3f after %.3f  progress %.5f -> %.5f  money %s  heaters %d tank %.1f found %s -> %s" % [before, f2.total, prog, f2.progress(), Game.money, Game.heaters.size(), Game.heaters[0].tank, found.keys(), Game.found.keys()])
	var p := FileAccess.get_file_as_string("user://save.json").length()
	print("save size bytes ", p)
	get_tree().quit()
