extends SceneTree
func _init() -> void:
	await process_frame
	var t0 := Time.get_ticks_usec()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	print("startup ms ", (Time.get_ticks_usec() - t0) / 1000.0)
	var f: IceField = main.world.fields.suburb
	t0 = Time.get_ticks_usec()
	for k in 10:
		f._build_ice(k)
	print("build_ice avg ms ", (Time.get_ticks_usec() - t0) / 10000.0)
	t0 = Time.get_ticks_usec()
	for k in 10:
		f._build_ground(k)
	print("build_ground avg ms ", (Time.get_ticks_usec() - t0) / 10000.0)
	t0 = Time.get_ticks_usec()
	for k in 100:
		f.remove(Vector3(36, 0, 20 + k * 0.05), 0.9, 0.01, 2, "scrape")
	print("remove scrape avg ms ", (Time.get_ticks_usec() - t0) / 100000.0)
	t0 = Time.get_ticks_usec()
	for k in 100:
		f.remove(Vector3(20, 0, 30 + k * 0.05), 2.4 + 0.6 * 10, 0.01, 4, "melt")
	print("remove heater r8 avg ms ", (Time.get_ticks_usec() - t0) / 100000.0)
	t0 = Time.get_ticks_usec()
	for p in main.world.props:
		p.refresh()
	print("refresh all props ms ", (Time.get_ticks_usec() - t0) / 1000.0, " n=", main.world.props.size())
	t0 = Time.get_ticks_usec()
	for k in 20:
		main.hud.update_minimap_rows(main.world.fields)
	print("minimap 6 rows avg ms ", (Time.get_ticks_usec() - t0) / 20000.0)
	t0 = Time.get_ticks_usec()
	for k in 20:
		main.world.global_progress()
		f.progress()
	print("progress ms ", (Time.get_ticks_usec() - t0) / 20000.0)
	quit()
