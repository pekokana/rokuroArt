extends GutTest

## FB: 説明ラベルが☰/開くボタンに重なってクリックを塞がないこと、
## ラベルが縦書き状に潰れない配置であること。


func test_editor_hint_labels_click_through_and_burger_clear() -> void:
	var scene: Node = load("res://scenes/editor.tscn").instantiate()
	add_child_autofree(scene)
	await wait_frames(2)
	assert_eq(scene.status_label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(scene.dialogue_label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(scene.record_indicator.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	# 記録バーは☰（左上48px）の右から始まり、重ならない
	assert_gt(scene.record_bar.offset_left, 58.0)
	assert_eq(scene.burger_button.mouse_filter, Control.MOUSE_FILTER_STOP)
	assert_gt(scene.burger_button.z_index, scene.record_bar.z_index)
	# ヒントは横書き2行分の高さ
	assert_gte(scene.status_label.offset_bottom - scene.status_label.offset_top, 56.0)


func test_player_title_and_status_not_vertical() -> void:
	var scene: Node = load("res://scenes/player.tscn").instantiate()
	add_child_autofree(scene)
	await wait_frames(2)
	assert_eq(scene.title_label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(scene.status_label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(scene.dialogue_label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	# タイトルは横いっぱいの帯（左右アンカーが離れている）
	assert_eq(scene.title_label.anchor_right, 1.0)
	assert_gte(scene.title_label.offset_bottom - scene.title_label.offset_top, 32.0)
	assert_gte(scene.status_label.offset_bottom - scene.status_label.offset_top, 40.0)
