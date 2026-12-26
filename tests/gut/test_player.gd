extends GutTest

## プレイヤーFB: パック読み込み（.json / 保存済み一覧）と再生設定の上書き。


func test_overrides_disabled_keeps_pack_settings() -> void:
	var physics := RokuroPhysics.new()
	physics.mode = "linear"
	physics.decay = 0.9
	var overrides := PlayerOverrides.new()
	overrides.apply_to(physics)
	assert_eq(physics.mode, "linear")
	assert_almost_eq(physics.decay, 0.9, 0.001)
	assert_almost_eq(overrides.transform_impulse(2.0), 2.0, 0.001)


func test_overrides_enabled_replaces_rotation() -> void:
	var physics := RokuroPhysics.new()
	var overrides := PlayerOverrides.new()
	overrides.enabled = true
	overrides.mode = "target"
	overrides.decay = 0.1
	overrides.target_speed = 3.0
	overrides.direction = -1
	overrides.impulse_scale = 2.0
	overrides.apply_to(physics)
	assert_eq(physics.mode, "target")
	assert_almost_eq(physics.target_speed, -3.0, 0.001)
	assert_almost_eq(overrides.transform_impulse(1.5), -3.0, 0.001)
	overrides.reset()
	assert_false(overrides.enabled)
	assert_eq(overrides.direction, 1)


func test_load_timeline_json() -> void:
	var path := "user://test_timeline.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"events": [{"t": 0.0, "type": "init", "data": {}}]}))
	f.close()
	var pack := RokuroPack.load_any(path)
	assert_true(pack["ok"])
	assert_eq(str(pack["manifest"]["title"]), "test_timeline")
	assert_eq(pack["timeline"]["events"].size(), 1)
	DirAccess.remove_absolute(path)


func test_load_json_rejects_non_timeline() -> void:
	var path := "user://test_bad.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"hello": 1}))
	f.close()
	assert_false(RokuroPack.load_any(path)["ok"])
	DirAccess.remove_absolute(path)


func test_list_packs_finds_saved() -> void:
	DirAccess.make_dir_recursive_absolute("user://test_packs/sub")
	var f := FileAccess.open("user://test_packs/sub/a.rokuro", FileAccess.WRITE)
	f.store_string("x")
	f.close()
	var packs := RokuroPack.list_packs("user://test_packs")
	assert_eq(packs.size(), 1)
	assert_true(str(packs[0]).ends_with("a.rokuro"))
	DirAccess.remove_absolute("user://test_packs/sub/a.rokuro")
