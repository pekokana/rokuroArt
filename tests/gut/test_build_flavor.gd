extends GutTest

## 分離書き出し（editor_only / player_only）の判定。
## テスト実行時はカスタムフィーチャが無いので全部入りになる。
## プリセット側の custom_features と定数が対であることも固定する。


func test_all_in_one_without_custom_features() -> void:
	assert_false(RokuroBuild.is_editor_only())
	assert_false(RokuroBuild.is_player_only())
	assert_false(RokuroBuild.is_timeline_only())
	assert_true(RokuroBuild.is_all_in_one())
	assert_eq(RokuroBuild.boot_scene(), "")


func test_feature_names_match_export_presets() -> void:
	assert_eq(RokuroBuild.FEATURE_EDITOR_ONLY, "editor_only")
	assert_eq(RokuroBuild.FEATURE_PLAYER_ONLY, "player_only")
	assert_eq(RokuroBuild.FEATURE_TIMELINE_ONLY, "timeline_only")
	var presets := FileAccess.get_file_as_string(
		"res://export_presets.cfg")
	assert_true(presets.contains("editor_only"),
		"export_presets.cfg に editor_only プリセットがある")
	assert_true(presets.contains("player_only"),
		"export_presets.cfg に player_only プリセットがある")
	assert_true(presets.contains("timeline_only"),
		"export_presets.cfg に timeline_only プリセットがある")
	assert_true(presets.contains("Web Timeline"),
		"export_presets.cfg に Web Timeline プリセットがある")
	assert_true(presets.contains("thread_support=false"),
		"Web はスレッドなし（COOP/COEP 不要）で書き出す")
