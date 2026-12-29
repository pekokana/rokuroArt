extends Node2D

## エディタ: 描く・回す・記録する・パックに書き出す。
## 記録は user:// に保存する（旧コードの res://recording.json は
## エクスポート版で書けなかった）。

const MODE_LABELS := {"friction": "摩擦で減衰", "linear": "一定量ずつ減衰",
	"none": "減衰なし", "target": "目標速度で回す"}

var canvas: DiskCanvas
var background_rect: TextureRect
var dialogue_label: Label
var status_label: Label
var gif_result_label: Label
var png_result_label: Label
var audio: AudioStreamPlayer

var timeline := RokuroTimeline.new()
var assets: Dictionary = {}  # 名前 -> PackedByteArray
var recording: bool = false
var record_start_msec: int = 0
var record_button: Button
var title_edit: LineEdit
var author_edit: LineEdit
var dialogue_edit: LineEdit
var panel: PanelContainer
var disk_image_asset: String = ""  # 盤面にはめ込み中の画像アセット名
var license_edit: LineEdit
var credit_edit: LineEdit
var remix_of: String = ""
var loop_enabled: bool = false
var loop_count: int = 0
var registry := PluginRegistry.create_default()
var plugin_checks: Dictionary = {}  # plugin id -> CheckBox
var shape_select: OptionButton
var pen_select: OptionButton
var story_buttons: Array[Button] = []
const PLUGIN_SETTINGS_PATH := "user://rokuro_settings.cfg"
var capture := RecordCapture.new()
var record_bar: HBoxContainer
var record_indicator: Label
var discard_button: Button
var burger_button: Button
var gif_segment_button: Button
var png_segment_button: Button
var _capturing_frame: bool = false
var preview_playing: bool = false
var preview_time: float = 0.0
var preview_button: Button
var _preview_next_event: int = 0
const PALETTES := {
	"標準": ["#000000", "#c0392b", "#2471a3", "#229954", "#f39c12"],
	"和風": ["#1a2a4a", "#c73e3a", "#e8b4b8", "#7fb3b0", "#fdf6e3"],
	"色覚配慮": ["#0072b2", "#e69f00", "#009e73", "#cc79a7", "#000000"],
	"夜": ["#f5f5f5", "#bb86fc", "#03dac6", "#cf6679", "#3700b3"],
}


func _ready() -> void:
	background_rect = TextureRect.new()
	background_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	background_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(background_rect)

	canvas = DiskCanvas.new()
	add_child(canvas)
	_center_canvas()
	get_viewport().size_changed.connect(_center_canvas)
	get_viewport().size_changed.connect(_layout_panel)
	canvas.stroke_finished.connect(_on_stroke_finished)
	canvas.spin_impulse_applied.connect(_on_spin_impulse)
	canvas.scratch_began.connect(func(angle: float) -> void:
		_record("scratch_begin", {"angle": angle}))
	canvas.scratch_sampled.connect(func(angle: float) -> void:
		_record("scratch_sample", {"angle": snappedf(angle, 0.0001)}))
	canvas.scratch_ended.connect(func(angle: float, velocity: float) -> void:
		_record("scratch_end", {"angle": angle, "velocity": velocity}))
	canvas.stroke_undone.connect(func() -> void: _record("undo_stroke"))
	canvas.stroke_redone.connect(func(stroke: Dictionary) -> void:
		_record("redo_stroke", _stroke_data(stroke)))

	audio = AudioStreamPlayer.new()
	add_child(audio)

	dialogue_label = Label.new()
	dialogue_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	dialogue_label.offset_left = 16
	dialogue_label.offset_right = -16
	dialogue_label.offset_top = -168
	dialogue_label.offset_bottom = -80
	dialogue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialogue_label.add_theme_font_size_override("font_size", 28)
	add_child(dialogue_label)

	_build_panel()
	if RokuroSession.has_work and timeline.events.is_empty():
		assets = RokuroSession.assets.duplicate()
		if timeline.load_dict(RokuroSession.timeline):
			remix_of = str(RokuroSession.manifest.get("remix_of", ""))
			_rebuild_preview(timeline.duration())
			canvas.auto_step = true
	_set_status("☰で設定パネル。左ドラッグで描画、右ドラッグで掴んで回す、ホイールで勢い、←→キーでも回転")


## 盤面を画面中央へ。狭い画面（スマホ縦）では盤面も縮める。
func _center_canvas() -> void:
	var vp := get_viewport_rect().size
	canvas.position = Vector2(vp.x / 2.0, vp.y / 2.0 - 20.0)
	var fit := minf(vp.x, vp.y - 140.0) / 2.0 - 12.0
	canvas.radius = clampf(fit, 110.0, 250.0)
	canvas.queue_redraw()


func _elapsed() -> float:
	# プレビュー再生中はその時刻に追記する（オーバーダビング）
	if preview_playing:
		return preview_time
	return float(Time.get_ticks_msec() - record_start_msec) / 1000.0


func _stroke_data(stroke: Dictionary) -> Dictionary:
	return {
		"points": RokuroTimeline.points_to_json(stroke["points"]),
		"color": RokuroTimeline.color_to_json(stroke["color"]),
		"size": stroke["size"],
		"pen_shape": stroke["pen_shape"],
		"layer": int(stroke.get("layer", 0)),
		"symmetry": int(stroke.get("symmetry", 1)),
	}


func _record(type: String, data: Dictionary = {}) -> void:
	if recording:
		timeline.add(type, _elapsed(), data)


func _process(delta: float) -> void:
	if recording and capture.should_capture(Time.get_ticks_msec()) \
			and not _capturing_frame:
		capture.mark_captured()
		_capture_record_frame()
	_update_record_indicator()
	if preview_playing:
		_advance_preview(delta)
	if Input.is_action_just_pressed("ui_right"):
		canvas.apply_impulse(1.5)
	elif Input.is_action_just_pressed("ui_left"):
		canvas.apply_impulse(-1.5)


func _on_stroke_finished(stroke: Dictionary) -> void:
	_record("stroke", _stroke_data(stroke))


func _on_spin_impulse(delta_velocity: float) -> void:
	_record("spin_impulse", {"delta_velocity": delta_velocity})


func _physics_data() -> Dictionary:
	return canvas.physics.to_dict()


func _on_physics_changed() -> void:
	_record("set_physics", _physics_data())


## 記録中の画面を1枚撮る。UIは隠さない（隠すと10fpsで画面が
## ちらつき、■記録終了ボタンも押せなくなる。2026-12-27 FB）。
## 代わりに盤面まわりだけを切り取るので、記録バーやヒントは写らない。
## 設定パネルを開いたままだと盤面に重なる分だけ写るため、
## きれいに撮りたいときはパネルを閉じてから記録する。
func _capture_record_frame() -> void:
	_capturing_frame = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var rect := RecordCapture.crop_rect(canvas.position, canvas.radius,
		Vector2(img.get_width(), img.get_height()))
	if rect.size.x > 0 and rect.size.y > 0:
		img = img.get_region(rect)
	if img.get_width() > 720:
		img.resize(720, int(float(img.get_height()) * 720.0 / img.get_width()),
			Image.INTERPOLATE_BILINEAR)
	capture.add_frame(img)
	_capturing_frame = false


func _update_record_indicator() -> void:
	if record_indicator == null:
		return
	var text := ""
	if recording:
		text = "● 記録中 %.1f秒 / %dフレーム" % [
			capture.elapsed_sec(Time.get_ticks_msec()), capture.frame_count()]
	elif capture.has_segment():
		text = "記録済み %.1f秒 / %dフレーム（GIF・PNGに出せます）" % [
			capture.segment_duration_sec(), capture.frame_count()]
	else:
		text = "未記録（●記録開始→描く・回す→■記録終了）"
	# 毎フレーム同じ文字列を入れ直すと再描画が走るため、変わったときだけ
	if record_indicator.text != text:
		record_indicator.text = text


func _refresh_segment_buttons() -> void:
	var ready := capture.has_segment()
	if gif_segment_button:
		gif_segment_button.disabled = not ready
	if png_segment_button:
		png_segment_button.disabled = not ready
	if discard_button:
		discard_button.disabled = not ready
	_update_record_indicator()


func _discard_segment() -> void:
	capture.discard()
	_refresh_segment_buttons()
	_set_status("記録した分を破棄しました。●記録開始で撮り直せます")


func _toggle_recording() -> void:
	if recording:
		recording = false
		capture.stop(Time.get_ticks_msec())
		record_button.text = "● 記録開始"
		_refresh_segment_buttons()
		DirAccess.make_dir_recursive_absolute(RokuroPack.RECORDINGS_DIR)
		var path := RokuroPack.RECORDINGS_DIR + \
			"/timeline_%d.json" % int(Time.get_unix_time_from_system())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(timeline.to_dict(), "  "))
			f.close()
		_set_status("記録終了: %.1f秒 / %dフレーム。GIF出力・PNGタイムラプスタブから書き出せます（記録JSON: %s）" % [
			capture.segment_duration_sec(), capture.frame_count(), path])
	else:
		timeline.clear()
		recording = true
		record_start_msec = Time.get_ticks_msec()
		capture.start(record_start_msec, 10.0)
		_refresh_segment_buttons()
		_record("init", {"shape": canvas.shape, "physics": _physics_data(),
			"disk_color": RokuroTimeline.color_to_json(canvas.disk_color),
			"edge_color": RokuroTimeline.color_to_json(canvas.edge_color),
			"disk_image": disk_image_asset})
		record_button.text = "■ 記録終了"
		_set_status("●記録中…盤面に描く・回す動きを撮っています。終わったら■記録終了")


func _export_pack(path: String) -> void:
	if not path.ends_with(".rokuro"):
		path += ".rokuro"
	var manifest := {
		"title": title_edit.text if title_edit.text != "" else "無題のロクロアート",
		"author": author_edit.text,
		"license": license_edit.text if license_edit.text != "" else "all-rights-reserved",
		"credit": credit_edit.text,
		"remix_of": remix_of,
		"created": Time.get_datetime_string_from_system(),
		"app_version": "2.0.0",
		"duration": timeline.duration(),
		"required_plugins": PluginRegistry.create_default() \
			.required_for_events(timeline.events),
		"settings": {"shape": canvas.shape, "radius": canvas.radius,
			"physics": _physics_data(),
			"disk_color": RokuroTimeline.color_to_json(canvas.disk_color),
			"edge_color": RokuroTimeline.color_to_json(canvas.edge_color),
			"disk_image": disk_image_asset,
			"loop": {"enabled": loop_enabled, "count": loop_count},
			"plugins": registry.settings_dict()},
	}
	var err := RokuroPack.save_pack(path, manifest, timeline.to_dict(), assets)
	if err == OK:
		_set_status("パック保存完了: %s（%s）" % [path,
			ProjectSettings.globalize_path(path)])
	else:
		_set_status("パック保存失敗: error %d（%s）" % [err, path])


func _pick_file(filters: PackedStringArray, callback: Callable, save: bool = false) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if save else FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = filters
	# 既定は user://packs（FB3）。res:// へは保存しない。
	DirAccess.make_dir_recursive_absolute(RokuroPack.DEFAULT_DIR)
	dialog.current_dir = ProjectSettings.globalize_path(RokuroPack.DEFAULT_DIR)
	if save:
		dialog.current_file = RokuroPack.sanitize_filename(
			title_edit.text if title_edit != null and title_edit.text != ""
			else "rokuro-pack") + ".rokuro"
	dialog.file_selected.connect(func(path: String) -> void:
		callback.call(path)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))


func _load_asset(path: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(path)
	var name := path.get_file()
	assets[name] = bytes
	return name


func _set_background(path: String) -> void:
	var name := _load_asset(path)
	var tex := AssetLoader.texture_from_bytes(assets[name], name)
	if tex:
		background_rect.texture = tex
		_record("background", {"asset": name})
		_set_status("背景を設定: " + name)
	else:
		_set_status("背景画像を読み込めませんでした（png/jpg/webp対応）")


func _set_disk_image(path: String) -> void:
	var name := _load_asset(path)
	var tex := AssetLoader.texture_from_bytes(assets[name], name)
	if tex:
		disk_image_asset = name
		canvas.set_disk_image(tex)
		_record("disk_image", {"asset": name})
		_set_status("盤面に画像をはめ込み: " + name)
	else:
		_set_status("盤面画像を読み込めませんでした（png/jpg/webp対応）")


func _clear_disk_image() -> void:
	disk_image_asset = ""
	canvas.set_disk_image(null)
	_record("disk_image", {"asset": ""})
	_set_status("盤面の画像を外しました")


func _set_music(path: String) -> void:
	var name := _load_asset(path)
	var stream := AssetLoader.audio_from_bytes(assets[name], name)
	if stream:
		audio.stream = stream
		audio.play()
		_record("music_start", {"asset": name})
		_set_status("音楽を再生・記録: " + name)
	else:
		_set_status("音声を読み込めませんでした（mp3/ogg対応）")


func _set_status(text: String) -> void:
	status_label.text = text
	status_label.visible = true


## 設定パネルを画面サイズへ合わせる。
## 固定 280x640 だとスマホ縦（論理幅 約433）では狭く、
## スマホ横（論理高 約460）では下へはみ出す。
func _layout_panel() -> void:
	if panel == null:
		return
	var vp := get_viewport_rect().size
	panel.position = Vector2(10, 58)
	panel.size = Vector2(
		clampf(vp.x * 0.86, 260.0, 340.0),
		clampf(vp.y - 68.0, 300.0, 640.0))


func _set_panel_visible(on: bool) -> void:
	panel.visible = on
	# FB1: パネル表示中は下部の操作ヒントを隠す（重なって見づらいため）。
	if status_label:
		status_label.visible = not on


func _load_plugin_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PLUGIN_SETTINGS_PATH) == OK:
		var saved := {}
		for id in registry.ids():
			saved[id] = bool(cfg.get_value("plugins", id, true))
		registry.apply_settings(saved)


func _save_plugin_settings() -> void:
	var cfg := ConfigFile.new()
	for id in registry.ids():
		cfg.set_value("plugins", id, registry.is_enabled(id))
	cfg.save(PLUGIN_SETTINGS_PATH)


func _refresh_plugin_checks() -> void:
	for id in plugin_checks.keys():
		(plugin_checks[id] as CheckBox).set_pressed_no_signal(
			registry.is_enabled(id))


## プラグイン有効/無効をエディタUIへ反映する。
func _apply_plugin_settings() -> void:
	if shape_select:
		shape_select.disabled = not registry.is_enabled("shape.disk_shapes")
	if pen_select:
		_rebuild_pen_items()
	for b in story_buttons:
		b.disabled = false
	# 物語ボタンは data に plugin id を持たせてある
	for b in story_buttons:
		var pid := str(b.get_meta("plugin_id", ""))
		if pid != "":
			b.disabled = not registry.is_enabled(pid)
	canvas.sparkle = registry.is_enabled("effect.sparkle")


func _rebuild_pen_items() -> void:
	var current := canvas.pen_shape
	pen_select.clear()
	var items := [["circle", "丸形"], ["square", "四角形"]]
	if registry.is_enabled("tool.stamp_pen"):
		items += [["star", "星形"], ["heart", "ハート形"], ["note", "音符形"]]
	var selected := 0
	for i in items.size():
		pen_select.add_item(items[i][1])
		pen_select.set_item_metadata(i, items[i][0])
		if items[i][0] == current:
			selected = i
	pen_select.selected = selected
	canvas.pen_shape = str(items[selected][0])


func _build_panel() -> void:
	_load_plugin_settings()
	# バーガーボタンで開閉するオーバーレイパネル。固定サイドバーにしない。
	# 狭い画面（スマホ）では最初から隠して盤面を大きく取る。
	var burger := Button.new()
	burger_button = burger
	burger.text = "☰"
	burger.position = Vector2(10, 10)
	burger.custom_minimum_size = Vector2(48, 48)
	burger.size = Vector2(48, 48)
	burger.add_theme_font_size_override("font_size", 20)
	burger.mouse_filter = Control.MOUSE_FILTER_STOP
	# 説明ラベル等より必ず前面に置き、開閉クリックを吸われないようにする。
	burger.z_index = 100
	burger.pressed.connect(func() -> void: _set_panel_visible(not panel.visible))
	add_child(burger)

	# 常時見える記録バー: ●記録開始→描く・回す→■記録終了→GIF/PNG。
	record_bar = HBoxContainer.new()
	# ☰ボタン（左上48px）と重ならないよう、バーは x=66 から右端まで。
	# 以前は右寄せ固定幅550pxで、狭い画面では左へはみ出して
	# 説明文字が☰に重なり、開閉クリックを塞いでいた。
	record_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	record_bar.offset_left = 66
	record_bar.offset_right = -10
	record_bar.offset_top = 10
	record_bar.offset_bottom = 50
	record_bar.alignment = BoxContainer.ALIGNMENT_END
	record_bar.z_index = 60
	add_child(record_bar)
	record_button = Button.new()
	record_button.text = "● 記録開始"
	record_button.custom_minimum_size = Vector2(130, 44)
	record_button.pressed.connect(_toggle_recording)
	record_bar.add_child(record_button)
	discard_button = Button.new()
	discard_button.text = "破棄して撮り直す"
	discard_button.custom_minimum_size = Vector2(150, 44)
	discard_button.disabled = true
	discard_button.pressed.connect(_discard_segment)
	record_bar.add_child(discard_button)
	record_indicator = Label.new()
	record_indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	record_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	record_indicator.autowrap_mode = TextServer.AUTOWRAP_OFF
	record_indicator.clip_text = true
	record_indicator.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	record_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	record_indicator.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	record_bar.add_child(record_indicator)

	panel = PanelContainer.new()
	_layout_panel()
	# スマホ縦（論理幅 約433）では最初から隠して盤面を大きく取る。
	panel.visible = get_viewport_rect().size.x >= 700.0
	# パネル内の文字は少し大きめに（スマホでも読める下限）。
	var panel_theme := Theme.new()
	for cls in ["Button", "Label", "LineEdit", "OptionButton",
			"SpinBox", "CheckBox", "TabBar"]:
		panel_theme.set_font_size("font_size", cls, 17)
	panel.theme = panel_theme
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.09, 0.09, 0.13, 1.0)
	panel_style.border_color = Color(0.9, 0.5, 0.13, 1.0)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.z_index = 50
	panel.clip_contents = true
	add_child(panel)
	# FB3/FB4: 範囲編集はタイムライン画面へ集約し、編集タブは廃止。
	# 残りの項目を用途別タブへ分け、プラグイン設定タブを新設した。
	var tabs := TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(tabs)
	var tab_disk := _make_tab(tabs, "盤面")
	var tab_pen := _make_tab(tabs, "ペン")
	var tab_spin := _make_tab(tabs, "回転")
	var tab_story := _make_tab(tabs, "物語")
	var tab_play := _make_tab(tabs, "演奏")
	var tab_plugins := _make_tab(tabs, "プラグイン")
	var tab_share := _make_tab(tabs, "配布")
	var tab_gif := _make_tab(tabs, "GIF出力")
	var tab_png := _make_tab(tabs, "PNGタイムラプス")

	var box := tab_share
	_add_heading(box, "ロクロアート エディタ")
	title_edit = _add_line_edit(box, "題名")
	author_edit = _add_line_edit(box, "作者名")
	_add_heading(box, "記録と配布")
	var rec_note := Label.new()
	rec_note.text = "記録は画面右上の「●記録開始」→描く・回す→「■記録終了」。その間の動きがGIF・連番PNGになります。"
	rec_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(rec_note)
	_add_button(box, "パックを保存（user://packs）", func() -> void:
		_export_pack(RokuroPack.default_pack_path(
			title_edit.text if title_edit.text != "" else "rokuro-pack")))
	_add_button(box, "パックを書き出す（場所を選ぶ）", func() -> void:
		_pick_file(PackedStringArray(["*.rokuro ; ロクロパック"]),
			_export_pack, true))
	if RokuroBuild.is_all_in_one():
		_add_button(box, "プレイヤーへ", func() -> void:
			get_tree().change_scene_to_file("res://scenes/player.tscn"))
		_add_button(box, "メニューへ戻る", func() -> void:
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	_add_button(box, "使い方（説明書）", _show_help)
	_add_heading(box, "配布情報")
	license_edit = _add_line_edit(box, "ライセンス（例: remix-ok / cc-by）")
	credit_edit = _add_line_edit(box, "クレジット")

	box = tab_gif
	_add_heading(box, "GIF出力")
	var gif_note := Label.new()
	gif_note.text = "手順: ①画面右上「●記録開始」→盤面に描く・回す→「■記録終了」 ②幅を選ぶ ③「記録した分をGIF書き出し」を押して保存先とファイル名を決めると、その記録区間がGIFになります。キャンセルすると保存されません。"
	gif_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(gif_note)
	var gif_width_select := OptionButton.new()
	for label in ["GIF幅320", "GIF幅480", "GIF幅720"]:
		gif_width_select.add_item(label)
	gif_width_select.selected = 1
	box.add_child(gif_width_select)
	gif_segment_button = _add_button(box, "記録した分をGIF書き出し（保存先とファイル名を選ぶ）", func() -> void:
		_pick_export_file("*.gif ; GIF画像", "rokuro.gif", func(path: String) -> void:
			_export_recorded_gif([320, 480, 720][gif_width_select.selected], path)))
	gif_segment_button.disabled = true
	_add_button(box, "（副）タイムライン全体をGIF書き出し（保存先とファイル名を選ぶ）", func() -> void:
		_pick_export_file("*.gif ; GIF画像", "rokuro.gif", func(path: String) -> void:
			_export_gif_editor([320, 480, 720][gif_width_select.selected], path)))
	_add_button(box, "（副）タイムライン全体をGIF書き出し（user://packsへ即保存）", func() -> void:
		DirAccess.make_dir_recursive_absolute(RokuroPack.DEFAULT_DIR)
		_export_gif_editor([320, 480, 720][gif_width_select.selected],
			RokuroPack.DEFAULT_DIR + "/rokuro_%d.gif" % int(Time.get_unix_time_from_system())))

	gif_result_label = Label.new()
	gif_result_label.text = "まだ書き出していません。"
	gif_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(gif_result_label)

	box = tab_png
	_add_heading(box, "PNGタイムラプス出力")
	var png_note := Label.new()
	png_note.text = "手順: ①画面右上「●記録開始」→描く・回す→「■記録終了」 ②接頭辞を決める ③「記録した分を連番PNG書き出し」で保存先フォルダを選ぶと、その記録区間が 接頭辞_0000.png … になります。fpsは下の（副）全体書き出し用です。"
	png_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(png_note)
	var png_fps_spin := _add_spin(box, "フレーム間隔 (fps)", 15.0, 30.0)
	png_fps_spin.min_value = 1.0
	png_fps_spin.step = 1.0
	var png_prefix_edit := _add_line_edit(box, "ファイル名の接頭辞（例: frame）")
	png_prefix_edit.text = "frame"
	png_segment_button = _add_button(box, "記録した分を連番PNG書き出し（保存先フォルダを選ぶ）", func() -> void:
		_pick_export_dir(func(dir: String) -> void:
			_export_recorded_png(dir, png_prefix_edit.text)))
	png_segment_button.disabled = true
	_add_button(box, "（副）タイムライン全体を連番PNG書き出し（保存先フォルダを選ぶ）", func() -> void:
		_pick_export_dir(func(dir: String) -> void:
			_export_png_timelapse(png_fps_spin.value, dir, png_prefix_edit.text)))
	_add_button(box, "（副）タイムライン全体を連番PNG書き出し（user://へ即保存）", func() -> void:
		_export_png_timelapse(png_fps_spin.value,
			"user://frames_%d" % int(Time.get_unix_time_from_system()),
			png_prefix_edit.text))
	png_result_label = Label.new()
	png_result_label.text = "まだ書き出していません。"
	png_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(png_result_label)

	box = tab_disk
	_add_heading(box, "盤面")
	shape_select = OptionButton.new()
	for s in DiskShape.SHAPES:
		shape_select.add_item(DiskShape.LABELS[s])
	shape_select.item_selected.connect(func(i: int) -> void:
		canvas.set_shape(DiskShape.SHAPES[i])
		_record("set_shape", {"shape": canvas.shape}))
	box.add_child(shape_select)
	var disk_color_picker := ColorPickerButton.new()
	disk_color_picker.color = canvas.disk_color
	disk_color_picker.text = "盤面の色"
	disk_color_picker.custom_minimum_size = Vector2(0, 34)
	disk_color_picker.color_changed.connect(func(c: Color) -> void:
		canvas.set_disk_color(c)
		_record("set_disk_color", {"color": RokuroTimeline.color_to_json(c)}))
	box.add_child(disk_color_picker)
	var edge_color_picker := ColorPickerButton.new()
	edge_color_picker.color = canvas.edge_color
	edge_color_picker.text = "縁の色"
	edge_color_picker.custom_minimum_size = Vector2(0, 34)
	edge_color_picker.color_changed.connect(func(c: Color) -> void:
		canvas.set_edge_color(c)
		_record("set_edge_color", {"color": RokuroTimeline.color_to_json(c)}))
	box.add_child(edge_color_picker)
	var disk_image_row := HBoxContainer.new()
	box.add_child(disk_image_row)
	_add_button(disk_image_row, "画像をはめ込む", func() -> void:
		_pick_file(PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; 画像"]),
			_set_disk_image))
	_add_button(disk_image_row, "画像を外す", _clear_disk_image)

	box = tab_spin
	_add_heading(box, "回転")
	var mode_select := OptionButton.new()
	for m in RokuroPhysics.MODES:
		mode_select.add_item(MODE_LABELS[m])
	mode_select.item_selected.connect(func(i: int) -> void:
		canvas.physics.mode = RokuroPhysics.MODES[i]
		_on_physics_changed())
	box.add_child(mode_select)
	_add_slider(box, "減衰の強さ", 0.0, 2.0, canvas.physics.decay, func(v: float) -> void:
		canvas.physics.decay = v
		_on_physics_changed())
	_add_slider(box, "目標速度 (rad/s)", -6.0, 6.0, canvas.physics.target_speed,
		func(v: float) -> void:
			canvas.physics.target_speed = v
			_on_physics_changed())
	var spin_row := HBoxContainer.new()
	box.add_child(spin_row)
	_add_button(spin_row, "◀ 勢い", func() -> void: canvas.apply_impulse(-2.0))
	_add_button(spin_row, "止める", func() -> void:
		canvas.physics.stop()
		_record("set_physics", _physics_data()))
	_add_button(spin_row, "勢い ▶", func() -> void: canvas.apply_impulse(2.0))
	_add_heading(box, "BPM同期")
	_add_slider(box, "BPM", 40.0, 240.0, canvas.physics.bpm, func(v: float) -> void:
		canvas.physics.bpm = v)
	_add_slider(box, "何拍で1回転", 1.0, 16.0, canvas.physics.beats_per_rotation,
		func(v: float) -> void: canvas.physics.beats_per_rotation = v)
	_add_button(box, "BPMに回転を同期", func() -> void:
		canvas.physics.sync_to_bpm()
		_on_physics_changed()
		_set_status("BPM %.0f / %.0f拍で1回転に同期" % [
			canvas.physics.bpm, canvas.physics.beats_per_rotation]))

	box = tab_pen
	_add_heading(box, "ペン")
	pen_select = OptionButton.new()
	pen_select.item_selected.connect(func(i: int) -> void:
		canvas.pen_shape = str(pen_select.get_item_metadata(i)))
	box.add_child(pen_select)
	_add_slider(box, "ペンの太さ", 1.0, 24.0, canvas.pen_size, func(v: float) -> void:
		canvas.pen_size = v)
	var color_picker := ColorPickerButton.new()
	color_picker.color = canvas.pen_color
	color_picker.text = "ペンの色"
	color_picker.custom_minimum_size = Vector2(0, 34)
	color_picker.color_changed.connect(func(c: Color) -> void: canvas.pen_color = c)
	box.add_child(color_picker)
	var palette_select := OptionButton.new()
	for name in PALETTES.keys():
		palette_select.add_item("パレット: " + name)
	palette_select.item_selected.connect(func(i: int) -> void:
		var colors: Array = PALETTES[PALETTES.keys()[i]]
		canvas.pen_color = Color.html(colors[1])
		canvas.set_disk_color(Color.html(colors[4]) if i == 1 else canvas.disk_color)
		_set_status("パレット適用: " + PALETTES.keys()[i]))
	box.add_child(palette_select)
	_add_heading(box, "対称・レイヤー")
	var symmetry_select := OptionButton.new()
	for label in ["対称なし", "2分割", "3分割", "4分割", "6分割", "8分割"]:
		symmetry_select.add_item(label)
	symmetry_select.item_selected.connect(func(i: int) -> void:
		canvas.symmetry = [1, 2, 3, 4, 6, 8][i])
	box.add_child(symmetry_select)
	var layer_select := OptionButton.new()
	for i in range(4):
		layer_select.add_item("レイヤー %d" % (i + 1))
	layer_select.item_selected.connect(func(i: int) -> void:
		canvas.current_layer = i)
	box.add_child(layer_select)
	var layer_visible_check := CheckBox.new()
	layer_visible_check.text = "選択レイヤーを表示"
	layer_visible_check.button_pressed = true
	layer_visible_check.toggled.connect(func(on: bool) -> void:
		canvas.layer_visible[canvas.current_layer] = on
		canvas.queue_redraw())
	box.add_child(layer_visible_check)
	var undo_row := HBoxContainer.new()
	box.add_child(undo_row)
	_add_button(undo_row, "Undo", func() -> void: canvas.undo_stroke())
	_add_button(undo_row, "Redo", func() -> void: canvas.redo_stroke())
	_add_button(box, "線を全部消す", func() -> void:
		canvas.clear_strokes()
		_record("clear"))

	box = tab_story
	_add_heading(box, "物語")
	dialogue_edit = _add_line_edit(box, "セリフ")
	var dialogue_row := HBoxContainer.new()
	box.add_child(dialogue_row)
	var b1 := _add_button(dialogue_row, "セリフ表示", func() -> void:
		dialogue_label.text = dialogue_edit.text
		_record("dialogue_show", {"text": dialogue_edit.text}))
	b1.set_meta("plugin_id", "track.dialogue")
	story_buttons.append(b1)
	var b2 := _add_button(dialogue_row, "消す", func() -> void:
		dialogue_label.text = ""
		_record("dialogue_hide"))
	b2.set_meta("plugin_id", "track.dialogue")
	story_buttons.append(b2)
	var b3 := _add_button(box, "背景画像を選ぶ", func() -> void:
		_pick_file(PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; 画像"]),
			_set_background))
	b3.set_meta("plugin_id", "track.background_music")
	story_buttons.append(b3)
	var b4 := _add_button(box, "音楽を選んで再生", func() -> void:
		_pick_file(PackedStringArray(["*.mp3, *.ogg ; 音声"]), _set_music))
	b4.set_meta("plugin_id", "track.background_music")
	story_buttons.append(b4)
	var b5 := _add_button(box, "音楽を止める", func() -> void:
		audio.stop()
		_record("music_stop"))
	b5.set_meta("plugin_id", "track.background_music")
	story_buttons.append(b5)

	box = tab_play
	_add_heading(box, "演奏")
	preview_button = _add_button(box, "プレビュー再生（再生しながら修正可）",
		_toggle_preview)
	var loop_check := CheckBox.new()
	loop_check.text = "ループ演奏（パック設定）"
	loop_check.toggled.connect(func(on: bool) -> void: loop_enabled = on)
	box.add_child(loop_check)
	_add_slider(box, "ループ回数（0=無限）", 0.0, 20.0, 0.0, func(v: float) -> void:
		loop_count = int(v))
	_add_heading(box, "タイムライン")
	# 範囲のコピー/切り取り/貼り付け/削除/ずらしはタイムライン画面で。
	_add_button(box, "タイムライン画面へ（範囲編集はこちら）", func() -> void:
		RokuroSession.store(
			{"title": title_edit.text, "author": author_edit.text,
				"license": license_edit.text, "credit": credit_edit.text,
				"remix_of": remix_of,
				"settings": {"shape": canvas.shape,
					"physics": _physics_data(),
					"disk_color": RokuroTimeline.color_to_json(canvas.disk_color),
					"edge_color": RokuroTimeline.color_to_json(canvas.edge_color),
					"disk_image": disk_image_asset,
					"loop": {"enabled": loop_enabled, "count": loop_count},
					"plugins": registry.settings_dict()}},
			timeline.to_dict(), assets)
		get_tree().change_scene_to_file("res://scenes/timeline_editor.tscn"))
	_add_button(box, "タイムラインを開く（.rokuro / .json）", func() -> void:
		_pick_file(PackedStringArray([
			"*.rokuro ; ロクロパック", "*.json ; タイムラインJSON"]),
			_open_timeline_file))
	_add_button(box, "パックを開いて続きを描く（リミックス）", func() -> void:
		_pick_file(PackedStringArray(["*.rokuro ; ロクロパック"]), _import_pack))

	box = tab_plugins
	_add_heading(box, "プラグイン")
	var note := Label.new()
	note.text = "使う部品をここで有効/無効にできます。設定は保存され、パックにも入ります。基盤は常時有効です。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	for def in registry.list():
		var pid := str(def["id"])
		var check := CheckBox.new()
		check.text = "%s（%s）" % [str(def["name"]), pid]
		check.button_pressed = registry.is_enabled(pid)
		check.disabled = registry.is_core(pid)
		if registry.is_core(pid):
			check.text += " ※基盤"
		check.toggled.connect(func(on: bool) -> void:
			registry.set_enabled(pid, on)
			_save_plugin_settings()
			_apply_plugin_settings()
			_set_status("プラグイン %s を%s" % [pid, "有効化" if on else "無効化"]))
		box.add_child(check)
		plugin_checks[pid] = check
		var desc := Label.new()
		desc.text = str(def.get("description", ""))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(desc)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_label.offset_left = 16
	status_label.offset_right = -16
	# ヒントは横書き2行分確保する（1行分だと折り返しが縦に切れて読めない）。
	status_label.offset_top = -72
	status_label.offset_bottom = -8
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.clip_text = true
	# 説明ラベルは表示専用。クリックを吸ってボタンや盤面を塞がない。
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var status_bg := StyleBoxFlat.new()
	status_bg.bg_color = Color(0.09, 0.09, 0.13, 0.85)
	status_bg.set_corner_radius_all(8)
	status_bg.set_content_margin_all(8)
	status_label.add_theme_stylebox_override("normal", status_bg)
	add_child(status_label)
	_apply_touch_sizes(panel)
	_apply_plugin_settings()
	_set_panel_visible(panel.visible)

## パネル内の操作部品を指で押せる高さへそろえる。
## ボタン類44px以上、スライダー36px以上（論理ピクセル）。
func _apply_touch_sizes(node: Node) -> void:
	for child in node.get_children():
		if child is BaseButton or child is LineEdit or child is SpinBox:
			var control := child as Control
			control.custom_minimum_size.y = maxf(
				control.custom_minimum_size.y, 44.0)
		elif child is HSlider:
			var slider := child as Control
			slider.custom_minimum_size.y = maxf(
				slider.custom_minimum_size.y, 36.0)
		_apply_touch_sizes(child)


func _add_heading(box: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 18)
	box.add_child(label)


func _add_line_edit(box: VBoxContainer, placeholder: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	box.add_child(edit)
	return edit


func _add_slider(box: VBoxContainer, label_text: String, min_v: float, max_v: float,
		value: float, callback: Callable) -> void:
	var label := Label.new()
	label.text = label_text
	box.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = 0.01
	slider.value = value
	slider.value_changed.connect(callback)
	box.add_child(slider)


func _add_button(parent: Container, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	# 指で押せる統一サイズ
	button.custom_minimum_size = Vector2(0, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _add_spin(box: VBoxContainer, label_text: String, value: float,
		max_v: float) -> SpinBox:
	var label := Label.new()
	label.text = label_text
	box.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = 0.0
	spin.max_value = max_v
	spin.step = 0.1
	spin.value = value
	box.add_child(spin)
	return spin


func _pick_export_file(filter: String, filename: String, callback: Callable) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.filters = PackedStringArray([filter])
	DirAccess.make_dir_recursive_absolute(RokuroPack.DEFAULT_DIR)
	dialog.current_dir = ProjectSettings.globalize_path(RokuroPack.DEFAULT_DIR)
	dialog.current_file = filename
	dialog.file_selected.connect(func(path: String) -> void:
		callback.call(path)
		dialog.queue_free())
	dialog.canceled.connect(func() -> void:
		_set_status("書き出しをキャンセルしました。保存されていません。")
		dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))


func _pick_export_dir(callback: Callable) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	DirAccess.make_dir_recursive_absolute(RokuroPack.DEFAULT_DIR)
	dialog.current_dir = ProjectSettings.globalize_path(RokuroPack.DEFAULT_DIR)
	dialog.dir_selected.connect(func(dir: String) -> void:
		callback.call(dir)
		dialog.queue_free())
	dialog.canceled.connect(func() -> void:
		_set_status("書き出しをキャンセルしました。保存されていません。")
		dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))


## 書き出し用に各時刻の画面を撮る。UIは隠さず盤面だけ切り取る
## （隠すと画面がちらつくため。記録撮影と同じ方式）。
func _capture_frames(fps: float) -> Array:
	var frames: Array = []
	var duration := timeline.duration()
	if duration <= 0.0:
		return frames
	var was_playing := preview_playing
	preview_playing = false
	var count := int(duration * fps) + 1
	for i in range(count):
		_rebuild_preview(float(i) / fps)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var rect := RecordCapture.crop_rect(canvas.position, canvas.radius,
			Vector2(img.get_width(), img.get_height()))
		if rect.size.x > 0 and rect.size.y > 0:
			img = img.get_region(rect)
		frames.append(img)
	_rebuild_preview(0.0)
	canvas.auto_step = true
	preview_playing = was_playing
	return frames


## 記録開始〜終了で撮ったフレームをそのままGIFへ。
func _export_recorded_gif(target_width: int, path: String) -> void:
	if not capture.has_segment():
		_set_status("GIF出力: 先に●記録開始→■記録終了で記録してください")
		return
	var frames: Array = []
	for src in capture.frames:
		var img: Image = src.duplicate()
		if img.get_width() != target_width:
			img.resize(target_width,
				int(float(img.get_height()) * target_width / img.get_width()),
				Image.INTERPOLATE_BILINEAR)
		frames.append(img)
	var bytes := GifEncoder.encode(frames, capture.delay_cs(), true)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_buffer(bytes)
		f.close()
		var msg := "記録した分のGIF書き出し完了: %dフレーム、%.1fKB -> %s" % [
			frames.size(), bytes.size() / 1024.0, path]
		_set_status(msg)
		if gif_result_label:
			gif_result_label.text = msg
	else:
		_set_status("GIF書き出し失敗: " + path)


## 記録開始〜終了で撮ったフレームを連番PNGへ。
func _export_recorded_png(dir: String, prefix: String = "frame") -> void:
	if not capture.has_segment():
		_set_status("PNGタイムラプス: 先に●記録開始→■記録終了で記録してください")
		return
	var safe_prefix := RokuroPack.sanitize_filename(prefix) if prefix.strip_edges() != "" else "frame"
	DirAccess.make_dir_recursive_absolute(dir)
	var total_bytes := 0
	for i in range(capture.frames.size()):
		var path := "%s/%s_%04d.png" % [dir, safe_prefix, i]
		capture.frames[i].save_png(path)
		total_bytes += FileAccess.get_file_as_bytes(path).size()
	var msg := "記録した分の連番PNG書き出し完了: %d枚、%.1fKB -> %s/%s_0000.png 〜" % [
		capture.frames.size(), total_bytes / 1024.0, dir, safe_prefix]
	_set_status(msg)
	if png_result_label:
		png_result_label.text = msg


func _export_gif_editor(target_width: int, path: String) -> void:
	if timeline.duration() <= 0.0:
		_set_status("GIF出力: 先に記録するかタイムラインを読み込んでください")
		return
	var fps := 10.0
	_set_status("GIF書き出し中… 完了表示が出るまで待ってください。保存先: " + path)
	if gif_result_label:
		gif_result_label.text = "書き出し中… 保存先: " + path
	var captured := await _capture_frames(fps)
	var frames: Array = []
	for img in captured:
		var target_h := int(float(img.get_height()) * target_width / img.get_width())
		img.resize(target_width, target_h, Image.INTERPOLATE_BILINEAR)
		frames.append(img)
	var bytes := GifEncoder.encode(frames, int(100.0 / fps), true)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_buffer(bytes)
		f.close()
		var msg := "GIF書き出し完了: %dフレーム、%.1fKB -> %s" % [frames.size(), bytes.size() / 1024.0, path]
		_set_status(msg)
		if gif_result_label:
			gif_result_label.text = msg
	else:
		_set_status("GIF書き出し失敗: " + path)
		if gif_result_label:
			gif_result_label.text = "GIF書き出し失敗: " + path


func _export_png_timelapse(fps: float, dir: String, prefix: String = "frame") -> void:
	if timeline.duration() <= 0.0:
		_set_status("PNGタイムラプス: 先に記録するかタイムラインを読み込んでください")
		return
	var safe_prefix := RokuroPack.sanitize_filename(prefix) if prefix.strip_edges() != "" else "frame"
	DirAccess.make_dir_recursive_absolute(dir)
	_set_status("連番PNG書き出し中… 完了表示が出るまで待ってください。保存先: " + dir)
	if png_result_label:
		png_result_label.text = "書き出し中… 保存先: " + dir
	var frames := await _capture_frames(maxf(fps, 1.0))
	var total_bytes := 0
	for i in range(frames.size()):
		var path := "%s/%s_%04d.png" % [dir, safe_prefix, i]
		frames[i].save_png(path)
		total_bytes += FileAccess.get_file_as_bytes(path).size()
	var msg := "連番PNG書き出し完了: %d枚、%.1fKB -> %s/%s_0000.png 〜" % [frames.size(), total_bytes / 1024.0, dir, safe_prefix]
	_set_status(msg)
	if png_result_label:
		png_result_label.text = msg


## プレビュー再生。再生しながら描く・回すと、その時刻にイベントが追記される
## （オーバーダビング）。ループ設定がONなら終わったら先頭へ戻る（ループ録音）。
func _toggle_preview() -> void:
	preview_playing = not preview_playing
	preview_button.text = "プレビュー停止" if preview_playing else "プレビュー再生（再生しながら修正可）"
	if preview_playing:
		_rebuild_preview(0.0)
		if not recording:
			recording = true
			record_button.text = "■ 記録終了"
		_set_status("プレビュー中。描く・スクラッチするとその時刻に追記されます")
	else:
		canvas.auto_step = true


func _rebuild_preview(t: float) -> void:
	canvas.clear_strokes()
	canvas.physics.reset()
	canvas.auto_step = false
	dialogue_label.text = ""
	preview_time = 0.0
	_preview_next_event = 0
	_advance_preview_to(t)


func _advance_preview(delta: float) -> void:
	var duration := timeline.duration()
	var target := preview_time + delta
	if target >= duration and duration > 0.0:
		if loop_enabled:
			_rebuild_preview(0.0)
			return
		target = duration
		preview_playing = false
		preview_button.text = "プレビュー再生（再生しながら修正可）"
		canvas.auto_step = true
	_advance_preview_to(target)


func _advance_preview_to(target: float) -> void:
	while _preview_next_event < timeline.events.size() \
			and float(timeline.events[_preview_next_event]["t"]) <= target:
		var e: Dictionary = timeline.events[_preview_next_event]
		canvas.physics.step(maxf(float(e["t"]) - preview_time, 0.0))
		preview_time = float(e["t"])
		_apply_preview_event(e)
		_preview_next_event += 1
	canvas.physics.step(maxf(target - preview_time, 0.0))
	preview_time = target
	canvas.rotation = canvas.physics.angle


func _apply_preview_event(e: Dictionary) -> void:
	var data: Dictionary = e.get("data", {})
	match str(e["type"]):
		"init":
			canvas.set_shape(str(data.get("shape", "circle")))
			canvas.physics.apply_dict(data.get("physics", {}))
		"stroke", "redo_stroke":
			canvas.add_stroke({
				"points": RokuroTimeline.points_from_json(data.get("points", [])),
				"color": RokuroTimeline.color_from_json(str(data.get("color", "#000000ff"))),
				"size": float(data.get("size", 4.0)),
				"pen_shape": str(data.get("pen_shape", "circle")),
				"layer": int(data.get("layer", 0)),
				"symmetry": int(data.get("symmetry", 1)),
			})
		"undo_stroke":
			if not canvas.strokes.is_empty():
				canvas.strokes.pop_back()
				canvas.queue_redraw()
		"spin_impulse":
			canvas.physics.impulse(float(data.get("delta_velocity", 0.0)))
		"set_physics":
			canvas.physics.apply_dict(data)
		"set_shape":
			canvas.set_shape(str(data.get("shape", "circle")))
		"set_disk_color":
			canvas.set_disk_color(RokuroTimeline.color_from_json(str(data.get("color", "#ffffffff"))))
		"set_edge_color":
			canvas.set_edge_color(RokuroTimeline.color_from_json(str(data.get("color", "#000000ff"))))
		"disk_image":
			var name := str(data.get("asset", ""))
			disk_image_asset = name
			canvas.set_disk_image(AssetLoader.texture_from_bytes(assets[name], name)
				if assets.has(name) else null)
		"clear":
			canvas.clear_strokes()
		"dialogue_show":
			dialogue_label.text = str(data.get("text", ""))
		"dialogue_hide":
			dialogue_label.text = ""
		"scratch_begin":
			canvas.physics.scratch_begin()
			canvas.physics.scratch_set_angle(float(data.get("angle", 0.0)))
		"scratch_sample":
			canvas.physics.scratch_set_angle(float(data.get("angle", canvas.physics.angle)))
		"scratch_end":
			canvas.physics.scratch_set_angle(float(data.get("angle", canvas.physics.angle)))
			canvas.physics.scratch_end(float(data.get("velocity", 0.0)))


## パックを開いて編集を引き継ぐ（リミックス）。元の題名を remix_of に残す。
func _import_pack(path: String) -> void:
	var pack := RokuroPack.load_pack(path)
	if not pack["ok"]:
		_set_status(str(pack["error"]))
		return
	var manifest: Dictionary = pack["manifest"]
	assets = pack["assets"]
	if not timeline.load_dict(pack["timeline"]):
		_set_status("タイムライン形式が不正です")
		return
	remix_of = str(manifest.get("title", "")) + " / " + str(manifest.get("author", ""))
	title_edit.text = str(manifest.get("title", "")) + "（リミックス）"
	license_edit.text = str(manifest.get("license", ""))
	credit_edit.text = str(manifest.get("credit", ""))
	var settings: Dictionary = manifest.get("settings", {})
	var loop_settings: Dictionary = settings.get("loop", {})
	loop_enabled = bool(loop_settings.get("enabled", false))
	loop_count = int(loop_settings.get("count", 0))
	registry.apply_settings(settings.get("plugins", {}))
	_save_plugin_settings()
	_refresh_plugin_checks()
	_apply_plugin_settings()
	_rebuild_preview(timeline.duration())
	canvas.auto_step = true
	_set_status("リミックス用に読み込み: %dイベント。プレビューで修正・追記できます"
		% timeline.events.size())


## タブ1枚分（スクロール付き縦並び）を作る。
func _make_tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


## タイムラインを開く。.rokuro はパックとして、.json は記録JSONとして読む。
func _open_timeline_file(path: String) -> void:
	if path.ends_with(".rokuro"):
		_import_pack(path)
		return
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY or not timeline.load_dict(parsed):
		_set_status("タイムラインJSONを読み込めませんでした: " + path)
		return
	assets = {}
	remix_of = ""
	_rebuild_preview(timeline.duration())
	canvas.auto_step = true
	_set_status("タイムラインを読み込み: %dイベント、%.1f秒" % [
		timeline.events.size(), timeline.duration()])


## アプリ内ヘルプ。全文は docs/manual.md（Web公開用）にもある。
func _show_help() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "ロクロアートの使い方"
	dialog.ok_button_text = "閉じる"
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# スマホ縦でも画面からはみ出さない幅・高さにする。
	var vp := get_viewport_rect().size
	label.custom_minimum_size = Vector2(
		minf(560.0, vp.x - 48.0), minf(420.0, vp.y - 160.0))
	label.text = """描く: 左ドラッグ（指1本）
回す: 右ドラッグで掴んで回す／盤面の縁を擦るとスクラッチ／ホイール・←→キーで勢い
設定: ☰でパネル開閉。盤面・ペン・回転・物語・演奏・プラグイン・配布・GIF出力・PNGタイムラプスのタブに分かれています
記録: 画面右上「●記録開始」→描く・回す→「■記録終了」。その間の動きを撮り、GIF出力/PNGタイムラプスタブの「記録した分を書き出し」で保存します（破棄して撮り直すも可）。タイムライン全体の書き出しは各タブの（副）です
編集: 演奏タブ「タイムライン画面へ」。帯クリックで選択して右の欄で時刻・内容を編集、ドラッグで範囲編集、ホイール/スクロールバーで横移動、Ctrl+ホイールでズーム、Ctrl+ZでUndo
開く: 演奏タブ「タイムラインを開く」で .rokuro / 記録JSON を読み込み（既定フォルダ user://packs）
プラグイン: プラグインタブで部品の有効/無効を設定（保存されパックにも入ります）
保存: 配布タブ「パックを保存（user://packs）」が既定の保存先。「書き出す（場所を選ぶ）」で任意の場所へ .rokuro を保存できます。記録JSONは user://recordings、設定は user://rokuro_settings.cfg。res://（アプリ本体）へは保存しません
詳しい説明書: docs/manual.md"""
	dialog.add_child(label)
	add_child(dialog)
	dialog.popup_centered()
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
