extends GutTest

## プラグイン機構とタイムライン帯のテスト。


func test_builtin_plugins_registered() -> void:
	var registry := PluginRegistry.create_default()
	assert_eq(registry.list("track").size(), 5)
	assert_true(registry.has("tool.stamp_pen"))
	assert_true(registry.has("effect.sparkle"))
	assert_true(registry.has("shape.disk_shapes"))
	assert_eq(registry.ids("track"),
		["track.stroke", "track.rotation", "track.dialogue",
			"track.background_music", "track.disk_settings"])


func test_register_validation() -> void:
	var registry := PluginRegistry.new()
	assert_ne(registry.register({}), "", "idなしは弾く")
	assert_ne(registry.register({"id": "x", "name": "X", "kind": "bogus"}), "")
	assert_ne(registry.register({"id": "t", "name": "T", "kind": "track"}), "",
		"event_typesなしtrackは弾く")
	assert_eq(registry.register({"id": "track.x", "name": "X", "kind": "track",
		"event_types": ["x_event"]}), "")
	assert_ne(registry.register({"id": "track.x", "name": "X2", "kind": "track",
		"event_types": ["y"]}), "", "id重複は弾く")
	assert_true(registry.unregister("track.x"))
	assert_false(registry.has("track.x"))


func test_track_for_event_mapping() -> void:
	var registry := PluginRegistry.create_default()
	assert_eq(str(registry.track_for_event("stroke")["id"]), "track.stroke")
	assert_eq(str(registry.track_for_event("scratch_sample")["id"]),
		"track.rotation")
	assert_eq(str(registry.track_for_event("dialogue_show")["id"]),
		"track.dialogue")
	assert_eq(str(registry.track_for_event("music_start")["id"]),
		"track.background_music")
	assert_eq(str(registry.track_for_event("disk_image")["id"]),
		"track.disk_settings")
	assert_true(registry.track_for_event("no_such_event").is_empty())


func _events() -> Array:
	return [
		{"t": 0.0, "type": "init", "data": {}},
		{"t": 0.5, "type": "stroke", "data": {"pen_shape": "heart"}},
		{"t": 1.0, "type": "dialogue_show", "data": {"text": "やあ"}},
		{"t": 3.0, "type": "dialogue_hide", "data": {}},
		{"t": 4.0, "type": "future_hologram", "data": {"x": 1}},
	]


func test_required_and_missing_plugins() -> void:
	var registry := PluginRegistry.create_default()
	var required := registry.required_for_events(_events())
	assert_true("track.stroke" in required)
	assert_true("track.dialogue" in required)
	assert_true("track.disk_settings" in required)
	assert_true("tool.stamp_pen" in required, "ハートペンはスタンプ道具が必要")
	assert_eq(registry.missing(required), [])
	assert_eq(registry.missing(["track.stroke", "effect.unknown_fx"]),
		["effect.unknown_fx"])


func test_unknown_event_types_skipped_not_crash() -> void:
	var registry := PluginRegistry.create_default()
	assert_eq(registry.unknown_event_types(_events()), ["future_hologram"])
	# 帯生成でも未知型は落ちずに読み飛ばされる
	var bands := TimelineBands.build(_events(), registry, 5.0)
	for band in bands:
		assert_ne(str(band["type"]), "future_hologram")


func test_bands_pair_scratch_and_dialogue() -> void:
	var registry := PluginRegistry.create_default()
	var events := [
		{"t": 0.0, "type": "init", "data": {}},
		{"t": 1.0, "type": "dialogue_show", "data": {"text": "セリフ"}},
		{"t": 3.0, "type": "dialogue_hide", "data": {}},
		{"t": 5.0, "type": "scratch_begin", "data": {"angle": 0.0}},
		{"t": 5.5, "type": "scratch_sample", "data": {"angle": 1.0}},
		{"t": 6.0, "type": "scratch_sample", "data": {"angle": -1.0}},
		{"t": 6.5, "type": "scratch_end", "data": {"angle": 0.0, "velocity": 2.0}},
		{"t": 7.0, "type": "stroke", "data": {"pen_shape": "circle"}},
	]
	var bands := TimelineBands.build(events, registry, 8.0)
	# init / セリフ1帯 / スクラッチ1帯（sampleは帯にしない）/ 線1帯
	assert_eq(bands.size(), 4)
	var dialogue_band: Dictionary = bands[1]
	assert_eq(str(dialogue_band["track_id"]), "track.dialogue")
	assert_eq(float(dialogue_band["start"]), 1.0)
	assert_eq(float(dialogue_band["end"]), 3.0)
	assert_eq(str(dialogue_band["label"]), "セリフ")
	var scratch_band: Dictionary = bands[2]
	assert_eq(str(scratch_band["track_id"]), "track.rotation")
	assert_eq(float(scratch_band["start"]), 5.0)
	assert_eq(float(scratch_band["end"]), 6.5)


func test_pack_manifest_required_plugins_round_trip() -> void:
	var registry := PluginRegistry.create_default()
	var manifest := {"title": "プラグイン作品", "author": "pekokana",
		"required_plugins": registry.required_for_events(_events())}
	var timeline := {"format": "rokuro-timeline", "format_version": 1,
		"events": _events()}
	var path := "user://test_plugin_pack.rokuro"
	assert_eq(RokuroPack.save_pack(path, manifest, timeline, {}), OK)
	var loaded := RokuroPack.load_pack(path)
	assert_true(bool(loaded["ok"]))
	var required: Array = loaded["manifest"]["required_plugins"]
	assert_true("tool.stamp_pen" in required)
	# 不足プラグインのある環境を模す: 空の登録簿では全部不足になる
	var empty := PluginRegistry.new()
	assert_eq(empty.missing(required).size(), required.size())


func test_plugin_enabled_settings_round_trip() -> void:
	var registry := PluginRegistry.create_default()
	assert_true(registry.is_enabled("effect.sparkle"))
	registry.set_enabled("effect.sparkle", false)
	registry.set_enabled("tool.stamp_pen", false)
	assert_false(registry.is_enabled("effect.sparkle"))
	# 基盤は無効にできない
	registry.set_enabled("track.stroke", false)
	assert_true(registry.is_enabled("track.stroke"))
	assert_true(registry.is_core("track.stroke"))
	var saved := registry.settings_dict()
	var other := PluginRegistry.create_default()
	other.apply_settings(saved)
	assert_false(other.is_enabled("effect.sparkle"))
	assert_false(other.is_enabled("tool.stamp_pen"))
	assert_true(other.is_enabled("track.dialogue"))
	# 未知IDは無視される
	other.apply_settings({"no.such": false})
	assert_true(other.is_enabled("track.dialogue"))
