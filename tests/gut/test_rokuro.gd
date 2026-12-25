extends GutTest

## GUTテスト。実行:
##   godot --headless --path . --import
##   godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/gut -gexit


func test_friction_decays_to_stop() -> void:
	var p := RokuroPhysics.new()
	p.mode = "friction"
	p.decay = 0.5
	p.angular_velocity = 4.0
	for i in range(120 * 20):
		p.step(1.0 / 120.0)
	assert_eq(p.angular_velocity, 0.0)


func test_none_keeps_spinning() -> void:
	var p := RokuroPhysics.new()
	p.mode = "none"
	p.angular_velocity = 2.0
	for i in range(1200):
		p.step(1.0 / 120.0)
	assert_eq(p.angular_velocity, 2.0)


func test_bpm_target_speed() -> void:
	var p := RokuroPhysics.new()
	p.bpm = 120.0
	p.beats_per_rotation = 4.0
	# 120bpm=2拍/秒、4拍で1回転 -> 0.5回転/秒 = π rad/s
	assert_almost_eq(p.bpm_target_speed(), PI, 0.0001)
	p.sync_to_bpm()
	assert_eq(p.mode, "target")
	assert_almost_eq(p.target_speed, PI, 0.0001)


func test_scratch_freezes_physics_and_release_throws() -> void:
	var p := RokuroPhysics.new()
	p.mode = "none"
	p.angular_velocity = 3.0
	p.scratch_begin()
	p.scratch_set_angle(1.0)
	p.step(1.0)
	assert_almost_eq(p.angle, 1.0, 0.0001, "スクラッチ中は物理で進まない")
	p.scratch_end(-5.0)
	assert_eq(p.angular_velocity, -5.0)
	p.step(0.1)
	assert_almost_eq(p.angle, fposmod(1.0 - 0.5, TAU), 0.0001)


func test_scratch_velocity_clamped() -> void:
	var p := RokuroPhysics.new()
	p.scratch_begin()
	p.scratch_end(100.0)
	assert_eq(p.angular_velocity, 16.0)


func _sample_events() -> Array:
	return [
		{"t": 0.0, "type": "init", "data": {}},
		{"t": 1.0, "type": "stroke", "data": {"n": 1}},
		{"t": 2.0, "type": "dialogue_show", "data": {"text": "a"}},
		{"t": 3.0, "type": "stroke", "data": {"n": 2}},
		{"t": 5.0, "type": "spin_impulse", "data": {"delta_velocity": 2.0}},
	]


func test_copy_range_rebases_time() -> void:
	var clip := TimelineOps.copy_range(_sample_events(), 1.0, 3.0)
	assert_eq(clip.size(), 2)
	assert_eq(float(clip[0]["t"]), 0.0)
	assert_eq(float(clip[1]["t"]), 1.0)


func test_cut_range_closes_gap_and_keeps_init() -> void:
	var out := TimelineOps.cut_range(_sample_events(), 1.0, 3.0)
	assert_eq(out.size(), 3)
	assert_eq(str(out[0]["type"]), "init")
	assert_eq(float(out[1]["t"]), 1.0, "3.0の線が2秒詰まる")
	assert_eq(float(out[2]["t"]), 3.0)


func test_delete_range_leaves_gap() -> void:
	var out := TimelineOps.delete_range(_sample_events(), 1.0, 3.0)
	assert_eq(out.size(), 3)
	assert_eq(float(out[1]["t"]), 3.0)


func test_paste_shifts_existing() -> void:
	var clip := TimelineOps.copy_range(_sample_events(), 1.0, 3.0)
	var out := TimelineOps.paste(_sample_events(), clip, 1.0)
	assert_eq(out.size(), 7)
	# 貼り付け分2件が1.0,2.0、既存は後ろへずれる
	assert_eq(float(out[1]["t"]), 1.0)
	assert_eq(float(out[2]["t"]), 2.0)
	assert_true(float(out[3]["t"]) > 2.0)


func test_shift_range() -> void:
	var out := TimelineOps.shift_range(_sample_events(), 1.0, 3.0, 0.5)
	assert_eq(float(out[1]["t"]), 1.5)
	assert_eq(float(out[2]["t"]), 2.5)
	assert_eq(float(out[3]["t"]), 3.0)


func test_symmetry_expansion() -> void:
	var points := [Vector2(100, 0), Vector2(100, 50)]
	var expanded := DiskCanvas.expand_symmetry(points, 4)
	assert_eq(expanded.size(), 4)
	assert_almost_eq((expanded[1][0] as Vector2).x, 0.0, 0.001)
	assert_almost_eq((expanded[1][0] as Vector2).y, 100.0, 0.001)
	assert_eq(DiskCanvas.expand_symmetry(points, 1).size(), 1)


func test_undo_redo() -> void:
	var canvas := DiskCanvas.new()
	add_child_autofree(canvas)
	canvas.add_stroke({"points": [Vector2.ZERO], "color": Color.BLACK,
		"size": 4.0, "pen_shape": "circle", "layer": 0, "symmetry": 1})
	assert_true(canvas.undo_stroke())
	assert_eq(canvas.strokes.size(), 0)
	assert_true(canvas.redo_stroke())
	assert_eq(canvas.strokes.size(), 1)
	assert_true(canvas.undo_stroke())
	assert_false(canvas.undo_stroke())


func test_timeline_events_json_safe_and_sorted() -> void:
	var timeline := RokuroTimeline.new()
	timeline.add("scratch_sample", 2.0, {"angle": 1.5})
	timeline.add("stroke", 1.0, {"points": [[0.0, 0.0]], "layer": 1, "symmetry": 6})
	assert_eq(float(timeline.events[0]["t"]), 1.0, "追記しても時刻順")
	var text := JSON.stringify(timeline.to_dict())
	var loaded := RokuroTimeline.new()
	assert_true(loaded.load_dict(JSON.parse_string(text)))
	assert_eq(loaded.events.size(), 2)


func test_pack_round_trip_with_loop_and_license() -> void:
	var manifest := {"title": "テスト", "author": "pekokana",
		"license": "remix-ok", "credit": "原作: pekokana", "remix_of": "",
		"settings": {"loop": {"enabled": true, "count": 0}}}
	var timeline := {"format": "rokuro-timeline", "format_version": 1, "events": [
		{"t": 0.0, "type": "init", "data": {}},
		{"t": 0.5, "type": "scratch_begin", "data": {"angle": 0.0}},
		{"t": 0.6, "type": "scratch_sample", "data": {"angle": 0.4}},
		{"t": 0.7, "type": "scratch_end", "data": {"angle": 0.2, "velocity": -3.0}},
	]}
	var path := "user://test_pack.rokuro"
	assert_eq(RokuroPack.save_pack(path, manifest, timeline,
		{"disk.png": PackedByteArray([1, 2, 3])}), OK)
	var loaded := RokuroPack.load_pack(path)
	assert_true(bool(loaded["ok"]))
	assert_eq(str(loaded["manifest"]["license"]), "remix-ok")
	assert_true(bool(loaded["manifest"]["settings"]["loop"]["enabled"]))
	assert_eq(loaded["timeline"]["events"].size(), 4)
