extends Control

## 入口。エディタ（作る）とプレイヤー（見る）を分ける。
## 分離書き出し（editor_only / player_only / timeline_only）では
## メニューを出さず直行する。
## メニューが見えるのは全部入り（開発・確認用）だけ。


func _ready() -> void:
	var boot := RokuroBuild.boot_scene()
	if boot != "":
		# _ready 中のシーン切替は次フレームへ回す。
		get_tree().change_scene_to_file.call_deferred(boot)
		return
	var box := VBoxContainer.new()
	box.position = Vector2(440, 220)
	box.size = Vector2(400, 280)
	add_child(box)

	var title := Label.new()
	title.text = "ロクロアート"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	box.add_child(title)

	var sub := Label.new()
	sub.text = "回る盤面に描いて、音楽とセリフで物語にする"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)

	var editor_button := Button.new()
	editor_button.text = "エディタ（作る）"
	editor_button.custom_minimum_size = Vector2(400, 64)
	editor_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/editor.tscn"))
	box.add_child(editor_button)

	var timeline_button := Button.new()
	timeline_button.text = "タイムライン編集（帯で編集）"
	timeline_button.custom_minimum_size = Vector2(400, 64)
	timeline_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/timeline_editor.tscn"))
	box.add_child(timeline_button)

	var player_button := Button.new()
	player_button.text = "プレイヤー（パックを見る）"
	player_button.custom_minimum_size = Vector2(400, 64)
	player_button.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/player.tscn"))
	box.add_child(player_button)
