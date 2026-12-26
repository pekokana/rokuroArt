extends GutTest

## 記録開始〜終了セグメント（RecordCapture）のテスト。

func _img() -> Image:
	return Image.create(8, 8, false, Image.FORMAT_RGBA8)


func test_capture_schedule_at_fps() -> void:
	var cap := RecordCapture.new()
	cap.start(1000, 10.0)
	assert_true(cap.should_capture(1000), "開始直後に1枚目")
	cap.mark_captured()
	assert_false(cap.should_capture(1050), "0.05秒ではまだ")
	assert_true(cap.should_capture(1100), "0.1秒で2枚目")


func test_stop_makes_segment_and_discard_clears() -> void:
	var cap := RecordCapture.new()
	cap.start(0, 10.0)
	cap.add_frame(_img())
	cap.add_frame(_img())
	assert_false(cap.has_segment(), "記録中はまだ書き出せない")
	cap.stop(200)
	assert_true(cap.has_segment())
	assert_eq(cap.frame_count(), 2)
	assert_almost_eq(cap.segment_duration_sec(), 0.2, 0.001)
	assert_eq(cap.delay_cs(), 10)
	cap.discard()
	assert_false(cap.has_segment())
	assert_eq(cap.frame_count(), 0)


func test_restart_clears_previous_segment() -> void:
	var cap := RecordCapture.new()
	cap.start(0, 10.0)
	cap.add_frame(_img())
	cap.stop(100)
	cap.start(1000, 5.0)
	assert_eq(cap.frame_count(), 0, "撮り直しで前回分は消える")
	assert_eq(cap.delay_cs(), 20)


func test_crop_rect_around_disk() -> void:
	# 盤面中心(576,304)半径242、余白16 -> 一辺516の正方形
	var r := RecordCapture.crop_rect(Vector2(576, 304), 242.0, Vector2(1152, 648))
	assert_eq(r, Rect2i(318, 46, 516, 516))
	# 画像端ではみ出さない
	var r2 := RecordCapture.crop_rect(Vector2(100, 100), 242.0, Vector2(800, 600))
	assert_eq(r2.position, Vector2i(0, 0))
	assert_true(r2.end.x <= 800 and r2.end.y <= 600)
