extends GutTest
## Blender-built props (tools/blender/build_props.py) and the player model's gear.

const PROPS := ["ball", "hoop", "fan_hi", "fan_lo", "chair", "stadium_seat", "scorer_table"]


func test_props_load_with_meshes() -> void:
	for p in PROPS:
		var path := "res://assets/props/%s.glb" % p
		assert_true(ResourceLoader.exists(path), path)
		assert_not_null(MeshKit.prop_mesh(path), p + " has a mesh")


func test_ball_is_regulation_size() -> void:
	var aabb := MeshKit.prop_mesh("res://assets/props/ball.glb").get_aabb()
	assert_almost_eq(aabb.size.x, CourtSpec.BALL_RADIUS * 2.0 * CourtSpec.FT, 0.01)


func test_crowd_lods_are_cheap() -> void:
	for p in ["fan_hi", "fan_lo"]:
		var m := MeshKit.prop_mesh("res://assets/props/%s.glb" % p)
		var tris := 0
		for s in m.get_surface_count():
			tris += m.surface_get_array_index_len(s) / 3
		assert_lt(tris, 320 if p == "fan_hi" else 100, p)


func test_avatar_has_gear_and_skin_detail() -> void:
	var a := PlayerAvatar.new()
	add_child(a)
	assert_gt(a.accessories.size(), 5)
	a.apply({"id": "x", "height_in": 80, "accessories": ["sleeve_r", "headband"], "beard": 0.8},
		DataDB.teams[0], true)
	assert_true(a.accessories["Acc_Sleeve_R"].visible)
	assert_true(a.accessories["Acc_Headband"].visible)
	assert_false(a.accessories["Acc_Knee_L"].visible)
	assert_not_null(a.skin_mat.get_shader_parameter("detail"))
	a.free()
