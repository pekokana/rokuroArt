extends GutTest

## 2026-12-26 タイムラインFB1〜4のテスト。
## FB1 項目選択・インスペクタ編集 / FB2 既存編集の検証 /
## FB3 保存先（user://既定・res://拒否） / FB4 横スクロール・ズーム。


func _events() -> Array:
	return [
		{"t": 0.0, "type": "init", "data": {"shape": "circle"}},
		{"t": 1.0, "type": "dialogue_show", "data": {"text": "やあ"}},
		{"t": 3.5, "type": "dialogue_hide", "data": {}},
		{"t": 5.0, "type": "spin_impulse", "data": {"delta_velocity": 2.0}},
		{"t": 6.0, "type": "scratch_begin", "data": {"angle": 0.0}},
		{"t": 6.5, "type": "scratch_sample", "data": {"angle": 1.0}},
		{"t": 7.0, "type": "scratch_end",
			"data": {"angle": 0.5, "velocity": 3.0}},
	]


# ---- FB1: 帯の終了イベント添字と項目編集 ----
func test_bands_carry_end_event_index() -> void:
	var registry := PluginRegistry.create_default()
	var bands := TimelineBands.build(_events(), registry, 10.0)
	var dialogue: Dictionary = {}
	var scratch: Dictionary = {}
	for band in bands:
		if str(band["type"]) == "dialogue_show":
			dialogue = band
		if str(band["type"]) == "scratch_begin":
			scratch = band
	assert_eq(int(dialogue["event_index"]), 1)
	assert_eq(int(dialogue["end_event_index"]), 2, "hideの添字")
	assert_eq(int(scratch["end_event_index"]), 6, "scratch_endの添字")


func test_edit_band_dialogue_text_and_times() -> void:
	var result := TimelineOps.edit_band(_events(), 1, 2, 2.0, 5.0,
		{"text": "書き換えた"})
	assert_true(bool(result["ok"]))
	var out: Array = result["events"]
	assert_eq(float(out[1]["t"]), 2.0)
	assert_eq(str(out[1]["data"]["text"]), "書き換えた")
	assert_eq(float(out[2]["t"]), 5.0, "終了イベントも動く")


func test_edit_band_rejects_end_before_start() -> void:
	var result := TimelineOps.edit_band(_events(), 1, 2, 4.0, 3.0, {})
	assert_false(bool(result["ok"]))


func test_edit_band_init_start_fixed() -> void:
	var result := TimelineOps.edit_band(_events(), 0, 0, 9.0, 9.0,
		{"shape": "star"})
	assert_true(bool(result["ok"]))
	assert_eq(float(result["events"][0]["t"]), 0.0)
	assert_eq(str(result["events"][0]["data"]["shape"]), "star")


func test_edit_scratch_scales_samples() -> void:
	# 6〜7秒のスクラッチを 10〜12秒へ。sample 6.5 は中点 11.0 へ。
	var result := TimelineOps.edit_band(_events(), 4, 6, 10.0, 12.0, {})
	assert_true(bool(result["ok"]))
	var times: Array = []
	for e in result["events"]:
		if str(e["type"]) == "scratch_sample":
			times.append(float(e["t"]))
	assert_eq(times, [11.0])


func test_delete_band_removes_pair_and_samples() -> void:
	var result := TimelineOps.delete_band(_events(), 4, 6)
	assert_true(bool(result["ok"]))
	assert_eq(result["events"].size(), 4, "begin/sample/endが消える")
	var dialogue := TimelineOps.delete_band(_events(), 1, 2)
	assert_eq(dialogue["events"].size(), 5, "show/hideが消える")
	assert_false(bool(TimelineOps.delete_band(_events(), 0, 0)["ok"]),
		"initは消せない")


# ---- FB2: 既存編集操作の検証 ----
func test_paste_with_range_length_does_not_interleave() -> void:
	# 旧バグ: 範囲長を渡さないと貼り付け分と既存が入り交じった。
	var events := [
		{"t": 0.0, "type": "init", "data": {}},
		{"t": 1.0, "type": "stroke", "data": {"n": 1}},
		{"t": 2.0, "type": "stroke", "data": {"n": 2}},
		{"t": 3.0, "type": "stroke", "data": {"n": 3}},
	]
	var clip := TimelineOps.copy_range(events, 1.0, 3.0)
	var out := TimelineOps.paste(events, clip, 1.0, 2.0)
	var ns: Array = []
	for e in out:
		ns.append(int(e["data"].get("n", 0)))
	assert_eq(ns, [0, 1, 2, 1, 2, 3], "貼り付け分が先、既存は後ろへ")
	assert_eq(float(out[3]["t"]), 3.0)
	assert_eq(float(out[5]["t"]), 5.0)


func test_range_ops_round_trip() -> void:
	var events := _events()
	# コピー→削除→貼り付けで件数が戻る
	var clip := TimelineOps.copy_range(events, 1.0, 4.0)
	assert_eq(clip.size(), 2)
	var deleted := TimelineOps.delete_range(events, 1.0, 4.0)
	assert_eq(deleted.size(), events.size() - 2)
	var pasted := TimelineOps.paste(deleted, clip, 1.0, 3.0)
	assert_eq(pasted.size(), events.size())
	# ずらしは範囲外を動かさない
	var shifted := TimelineOps.shift_range(events, 5.0, 6.0, 1.0)
	assert_eq(float(shifted[3]["t"]), 6.0)
	# 切り取りは後ろを詰める
	var cut := TimelineOps.cut_range(events, 1.0, 4.0)
	assert_eq(cut.size(), events.size() - 2)
	assert_eq(float(cut[1]["t"]), 2.0, "5.0の勢いが3秒詰まる")


func test_insert_event_overdub_keeps_order() -> void:
	var out := TimelineOps.insert_event(_events(),
		{"t": 2.0, "type": "stroke", "data": {}})
	assert_eq(float(out[2]["t"]), 2.0)
	for i in range(out.size() - 1):
		assert_true(float(out[i]["t"]) <= float(out[i + 1]["t"]))


# ---- FB3: 保存先 ----
func test_pack_save_refuses_res() -> void:
	assert_false(RokuroPack.is_writable_path("res://pack.rokuro"))
	assert_true(RokuroPack.is_writable_path("user://packs/a.rokuro"))
	assert_eq(RokuroPack.save_pack("res://pack.rokuro", {},
		{"format": "rokuro-timeline", "events": []}, {}),
		ERR_FILE_CANT_WRITE)


func test_default_pack_path_is_user_packs() -> void:
	var path := RokuroPack.default_pack_path("テスト/作品:1")
	assert_true(path.begins_with("user://packs/"))
	assert_true(path.ends_with(".rokuro"))
	assert_false(path.contains("テスト/作品"), "パス区切りは除去")
	var timeline := {"format": "rokuro-timeline", "format_version": 1,
		"events": [{"t": 0.0, "type": "init", "data": {}}]}
	assert_eq(RokuroPack.save_pack(path, {"title": "t"}, timeline, {}), OK)
	assert_true(bool(RokuroPack.load_pack(path)["ok"]))
	DirAccess.remove_absolute(path)


func test_sanitize_filename() -> void:
	assert_eq(RokuroPack.sanitize_filename(""), "rokuro-pack")
	assert_eq(RokuroPack.sanitize_filename("a/b\\c"), "a_b_c")
	assert_eq(RokuroPack.sanitize_filename("作品.rokuro"), "作品")


# ---- FB4: 横スクロール・ズーム ----
func _make_view(duration: float) -> TimelineView:
	var view := TimelineView.new()
	add_child_autofree(view)
	view.size = Vector2(1000, 210)
	view.set_data(PluginRegistry.create_default(), [], duration)
	return view


func test_view_fit_then_zoom_scrolls() -> void:
	var view := _make_view(120.0)
	assert_true(view.fit_all)
	assert_eq(view.view_start, 0.0)
	view.zoom_in()
	view.zoom_in()
	assert_false(view.fit_all)
	assert_true(view._max_view_start() > 0.0, "全体が入らないので横に流れる")
	view.scroll_by(10.0)
	assert_eq(view.view_start, 10.0)
	view.scroll_by(10000.0)
	assert_eq(view.view_start, view._max_view_start(), "右端で止まる")
	view.show_all()
	assert_true(view.fit_all)
	assert_eq(view.view_start, 0.0)


func test_view_time_x_round_trip_when_scrolled() -> void:
	var view := _make_view(120.0)
	view.zoom_in()
	view.zoom_in()
	view.scroll_by(30.0)
	for t in [30.0, 45.5, 60.0]:
		assert_almost_eq(view._x_to_time(view._time_to_x(t)), t, 0.001)


func test_view_playhead_follow_only_when_playing() -> void:
	var view := _make_view(120.0)
	view.zoom_in()
	view.zoom_in()
	view.set_playhead(90.0, false)
	assert_eq(view.view_start, 0.0, "一時停止中は勝手にスクロールしない")
	view.set_playhead(90.0, true)
	assert_true(view.view_start > 0.0, "再生中は再生ヘッドを追う")
	assert_true(90.0 >= view.view_start
		and 90.0 <= view.view_start + view._visible_duration())


func test_view_band_at_prefers_later_band() -> void:
	var registry := PluginRegistry.create_default()
	var events := [
		{"t": 1.0, "type": "stroke", "data": {"n": 1}},
		{"t": 1.1, "type": "stroke", "data": {"n": 2}},
	]
	var view := TimelineView.new()
	add_child_autofree(view)
	view.size = Vector2(1000, 210)
	view.set_data(registry, TimelineBands.build(events, registry, 10.0), 10.0)
	var pos := Vector2(view._time_to_x(1.15),
		TimelineView.RULER_HEIGHT + TimelineView.TRACK_HEIGHT / 2.0)
	var band := view._band_at(pos)
	assert_eq(int(band["event_index"]), 1, "重なったら後ろの帯")


func test_inspector_ui_apply_and_undo() -> void:
	# 実画面をヘッドレスで開き、帯選択→セリフ書き換え→適用→Undoまで通す。
	var scene: Node = load("res://scenes/timeline_editor.tscn").instantiate()
	add_child_autofree(scene)
	await wait_frames(2)
	var bands := TimelineBands.build(scene.timeline.events,
		scene.registry, scene.duration)
	var dialogue: Dictionary = {}
	for band in bands:
		if str(band["type"]) == "dialogue_show":
			dialogue = band
			break
	assert_false(dialogue.is_empty())
	scene._select_band(dialogue)
	assert_true(scene.inspector.visible)
	(scene._insp_fields["text"] as LineEdit).text = "インスペクタで変更"
	(scene._insp_fields["start"] as SpinBox).value = 1.5
	scene._apply_inspector()
	var found := ""
	for e in scene.timeline.events:
		if str(e["type"]) == "dialogue_show":
			found = str(e["data"]["text"])
			assert_almost_eq(float(e["t"]), 1.5, 0.001)
			break
	assert_eq(found, "インスペクタで変更")
	scene._undo()
	for e in scene.timeline.events:
		if str(e["type"]) == "dialogue_show":
			assert_ne(str(e["data"]["text"]), "インスペクタで変更")
			break
	scene._redo()
	for e in scene.timeline.events:
		if str(e["type"]) == "dialogue_show":
			assert_eq(str(e["data"]["text"]), "インスペクタで変更")
			break
