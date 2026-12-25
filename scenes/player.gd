extends Node2D

## プレイヤー: .rokuro パックを開いてタイムラインを再生する。
## シーク時は先頭から固定ステップで再計算するので、どこへ飛んでも同じ絵になる。

const STEP := 1.0 / 120.0

var canvas: DiskCanvas
var background_rect: TextureRect
var dialogue_label: Label
var status_label: Label
var title_label: Label
var audio: AudioStreamPlayer
var seek_slider: HSlider
var play_button: Button

var timeline := RokuroTimeline.new()
var manifest: Dictionary = {}
var assets: Dictionary = {}
var duration: float = 0.0
var time: float = 0.0
var playing: bool = false
var speed: float = 1.0
var _next_event: int = 0
var _music_asset: String = ""
var _music_started_at: float = -1.0
var loop_enabled: bool = false
var loop_count: int = 0  # 0=無限
var _loops_done: int = 0
var loop_button: Button
var _scratch_from: float = -1.0  # スクラッチ補間: 開始時刻
var _scratch_angle_from: float = 0.0
var _scratch_angle_to: float = 0.0
var _scratch_to: float = -1.0


func _ready() -> void:
	background_rect = TextureRect.new()
	background_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	background_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(background_rect)

	canvas = DiskCanvas.new()
	canvas.input_enabled = false
	canvas.auto_step = false
	add_child(canvas)
	_center_canvas()
	get_viewport().size_changed.connect(_center_canvas)

	audio = AudioStreamPlayer.new()
	add_child(audio)

	title_label = Label.new()
	title_label.position = Vector2(16, 12)
	title_label.add_theme_font_size_override("font_size", 24)
	add_child(title_label)

	dialogue_label = Label.new()
	dialogue_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	dialogue_label.offset_left = 16
	dialogue_label.offset_right = -16
	dialogue_label.offset_top = -164
	dialogue_label.offset_bottom = -104
	dialogue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialogue_label.add_theme_font_size_override("font_size", 28)
	add_child(dialogue_label)

	_build_controls()
	_set_status("「パックを開く」で .rokuro ファイルを選んでください")


func _center_canvas() -> void:
	var vp := get_viewport_rect().size
	canvas.position = Vector2(vp.x / 2.0, vp.y / 2.0 - 40.0)
	var fit := minf(vp.x, vp.y - 220.0) / 2.0 - 12.0
	canvas.radius = clampf(fit, 110.0, 250.0)
	canvas.queue_redraw()


func _apply_disk_settings(data: Dictionary) -> void:
	if data.has("disk_color"):
		canvas.set_disk_color(RokuroTimeline.color_from_json(str(data["disk_color"])))
	if data.has("edge_color"):
		canvas.set_edge_color(RokuroTimeline.color_from_json(str(data["edge_color"])))
	if data.has("disk_image"):
		_apply_disk_image(str(data["disk_image"]))


func _apply_disk_image(name: String) -> void:
	if name == "" or not assets.has(name):
		canvas.set_disk_image(null)
	else:
		canvas.set_disk_image(AssetLoader.texture_from_bytes(assets[name], name))


func _process(delta: float) -> void:
	if not playing:
		return
	var target := minf(time + delta * speed, duration)
	_advance_to(target)
	if time >= duration:
		if loop_enabled and duration > 0.0 and (loop_count == 0 or _loops_done + 1 < loop_count):
			_loops_done += 1
			# ループ境界で状態を先頭へ決定論的にリセットして続ける
			_rebuild(0.0)
			_sync_audio()
		else:
			playing = false
			play_button.text = "再生"
	seek_slider.set_value_no_signal(time)


## 現在時刻から target まで、イベントを発火しながら物理を進める。
func _advance_to(target: float) -> void:
	while time < target:
		var step_end := minf(time + STEP, target)
		while _next_event < timeline.events.size() \
				and float(timeline.events[_next_event]["t"]) <= step_end:
			var e: Dictionary = timeline.events[_next_event]
			canvas.physics.step(maxf(float(e["t"]) - time, 0.0))
			time = float(e["t"])
			_apply_event(e)
			_next_event += 1
		canvas.physics.step(step_end - time)
		time = step_end
		if _scratch_to > _scratch_from and time >= _scratch_from and time <= _scratch_to:
			# スクラッチ中は角度サンプル間を線形補間（最短回転方向）
			var ratio := (time - _scratch_from) / (_scratch_to - _scratch_from)
			var da := wrapf(_scratch_angle_to - _scratch_angle_from, -PI, PI)
			canvas.physics.scratch_set_angle(_scratch_angle_from + da * ratio)
	canvas.rotation = canvas.physics.angle


## 先頭から t まで再計算する（シーク用）。
func _rebuild(t: float) -> void:
	canvas.clear_strokes()
	canvas.physics.reset()
	var settings: Dictionary = manifest.get("settings", {})
	canvas.set_shape(str(settings.get("shape", "circle")))
	_apply_disk_settings(settings)
	canvas.physics.apply_dict(settings.get("physics", {}))
	canvas.physics.angular_velocity = 0.0
	dialogue_label.text = ""
	background_rect.texture = null
	_music_asset = ""
	_music_started_at = -1.0
	_scratch_from = -1.0
	_scratch_to = -1.0
	canvas.physics.scratching = false
	time = 0.0
	_next_event = 0
	_advance_to(t)
	_sync_audio()


func _apply_event(e: Dictionary) -> void:
	var data: Dictionary = e.get("data", {})
	match str(e["type"]):
		"init":
			canvas.set_shape(str(data.get("shape", "circle")))
			_apply_disk_settings(data)
			canvas.physics.apply_dict(data.get("physics", {}))
		"set_disk_color":
			canvas.set_disk_color(RokuroTimeline.color_from_json(
				str(data.get("color", "#ffffffff"))))
		"set_edge_color":
			canvas.set_edge_color(RokuroTimeline.color_from_json(
				str(data.get("color", "#000000ff"))))
		"disk_image":
			_apply_disk_image(str(data.get("asset", "")))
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
		"scratch_begin":
			canvas.physics.scratch_begin()
			canvas.physics.scratch_set_angle(float(data.get("angle", 0.0)))
			_scratch_from = float(e["t"])
			_scratch_angle_from = canvas.physics.angle
			_scratch_to = -1.0
		"scratch_sample":
			_scratch_from = _scratch_to if _scratch_to > 0.0 else float(e["t"])
			_scratch_angle_from = canvas.physics.angle
			_scratch_to = float(e["t"])
			_scratch_angle_to = float(data.get("angle", canvas.physics.angle))
			canvas.physics.scratch_set_angle(_scratch_angle_to)
		"scratch_end":
			canvas.physics.scratch_set_angle(float(data.get("angle", canvas.physics.angle)))
			canvas.physics.scratch_end(float(data.get("velocity", 0.0)))
			_scratch_from = -1.0
			_scratch_to = -1.0
		"spin_impulse":
			canvas.physics.impulse(float(data.get("delta_velocity", 0.0)))
		"set_physics":
			canvas.physics.apply_dict(data)
		"set_shape":
			canvas.set_shape(str(data.get("shape", "circle")))
		"clear":
			canvas.clear_strokes()
		"dialogue_show":
			dialogue_label.text = str(data.get("text", ""))
		"dialogue_hide":
			dialogue_label.text = ""
		"background":
			var name := str(data.get("asset", ""))
			if assets.has(name):
				background_rect.texture = AssetLoader.texture_from_bytes(assets[name], name)
		"music_start":
			_music_asset = str(data.get("asset", ""))
			_music_started_at = float(e["t"])
			if playing:
				_sync_audio()
		"music_stop":
			_music_asset = ""
			_music_started_at = -1.0
			audio.stop()
		_:
			# 未知のイベント型（不足プラグイン等）は読み飛ばす。落とさない。
			pass


func _sync_audio() -> void:
	if _music_asset == "" or not assets.has(_music_asset):
		audio.stop()
		return
	var stream := AssetLoader.audio_from_bytes(assets[_music_asset], _music_asset)
	if stream == null:
		return
	audio.stream = stream
	if playing:
		audio.play(maxf(time - _music_started_at, 0.0))


func _open_pack(path: String) -> void:
	var pack := RokuroPack.load_pack(path)
	if not pack["ok"]:
		_set_status(str(pack["error"]))
		return
	manifest = pack["manifest"]
	assets = pack["assets"]
	if not timeline.load_dict(pack["timeline"]):
		_set_status("タイムライン形式が不正です")
		return
	duration = maxf(float(manifest.get("duration", 0.0)), timeline.duration())
	var loop_settings: Dictionary = manifest.get("settings", {}).get("loop", {})
	loop_enabled = bool(loop_settings.get("enabled", false))
	loop_count = int(loop_settings.get("count", 0))
	_loops_done = 0
	if loop_button:
		loop_button.text = "ループ: ON" if loop_enabled else "ループ: OFF"
	seek_slider.max_value = maxf(duration, 0.01)
	title_label.text = "%s（%s）" % [str(manifest.get("title", "無題")),
		str(manifest.get("author", ""))]
	playing = false
	play_button.text = "再生"
	_rebuild(0.0)
	var registry := PluginRegistry.create_default()
	var missing := registry.missing(manifest.get("required_plugins", []))
	var unknown := registry.unknown_event_types(timeline.events)
	var note := ""
	if not missing.is_empty():
		note += " 不足プラグイン: " + ", ".join(missing) + "（該当部分は読み飛ばします）"
	if not unknown.is_empty():
		note += " 未知のイベント: " + ", ".join(unknown)
	_set_status("読み込み完了: %.1f秒、%dイベント。%s" % [
		duration, timeline.events.size(), note])


func _toggle_play() -> void:
	if duration <= 0.0:
		return
	if not playing and time >= duration:
		_rebuild(0.0)
	if not playing:
		_loops_done = 0
	playing = not playing
	play_button.text = "一時停止" if playing else "再生"
	if playing:
		_sync_audio()
	else:
		audio.stop()


func _set_status(text: String) -> void:
	status_label.text = text


func _build_controls() -> void:
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 16
	bar.offset_right = -16
	bar.offset_top = -52
	bar.offset_bottom = -12
	add_child(bar)

	var open_button := Button.new()
	open_button.text = "パックを開く"
	open_button.pressed.connect(func() -> void:
		var dialog := FileDialog.new()
		dialog.access = FileDialog.ACCESS_FILESYSTEM
		dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		dialog.filters = PackedStringArray(["*.rokuro ; ロクロパック"])
		dialog.file_selected.connect(func(path: String) -> void:
			_open_pack(path)
			dialog.queue_free())
		dialog.canceled.connect(dialog.queue_free)
		add_child(dialog)
		dialog.popup_centered(Vector2i(900, 600)))
	bar.add_child(open_button)

	play_button = Button.new()
	play_button.text = "再生"
	play_button.pressed.connect(_toggle_play)
	bar.add_child(play_button)

	seek_slider = HSlider.new()
	seek_slider.custom_minimum_size = Vector2(200, 34)
	seek_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seek_slider.step = 0.01
	seek_slider.value_changed.connect(func(v: float) -> void:
		_rebuild(v))
	bar.add_child(seek_slider)

	var speed_select := OptionButton.new()
	for label in ["0.5倍", "1倍", "2倍"]:
		speed_select.add_item(label)
	speed_select.selected = 1
	speed_select.item_selected.connect(func(i: int) -> void:
		speed = [0.5, 1.0, 2.0][i])
	bar.add_child(speed_select)

	loop_button = Button.new()
	loop_button.text = "ループ: OFF"
	loop_button.pressed.connect(func() -> void:
		loop_enabled = not loop_enabled
		loop_button.text = "ループ: ON" if loop_enabled else "ループ: OFF")
	bar.add_child(loop_button)

	var export_button := Button.new()
	export_button.text = "連番PNG書き出し"
	export_button.pressed.connect(_export_frames)
	bar.add_child(export_button)

	var gif_size_select := OptionButton.new()
	for label in ["GIF幅320", "GIF幅480", "GIF幅720"]:
		gif_size_select.add_item(label)
	gif_size_select.selected = 1
	bar.add_child(gif_size_select)
	var gif_button := Button.new()
	gif_button.text = "GIF書き出し"
	gif_button.pressed.connect(func() -> void:
		_export_gif([320, 480, 720][gif_size_select.selected]))
	bar.add_child(gif_button)

	# 分離書き出し（player_only）にはエディタ／メニューが無いので出さない。
	if RokuroBuild.is_all_in_one():
		var editor_button := Button.new()
		editor_button.text = "エディタへ"
		editor_button.pressed.connect(func() -> void:
			get_tree().change_scene_to_file("res://scenes/editor.tscn"))
		bar.add_child(editor_button)

		var menu_button := Button.new()
		menu_button.text = "メニューへ"
		menu_button.pressed.connect(func() -> void:
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
		bar.add_child(menu_button)

	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_label.offset_left = 16
	status_label.offset_right = -16
	status_label.offset_top = -84
	status_label.offset_bottom = -56
	add_child(status_label)


## タイムラプス用に固定ステップで進めながら画面を連番PNGに書き出す。
## 縦動画用に中央を9:16で切り抜く。GIF/動画化は tools/frames_to_gif.py または
## ffmpeg（docs/extensions-roadmap.md 参照）。
func _export_frames() -> void:
	if duration <= 0.0:
		return
	var dir := "user://frames_%d" % int(Time.get_unix_time_from_system())
	DirAccess.make_dir_recursive_absolute(dir)
	var was_playing := playing
	playing = false
	var fps := 15.0
	var frames := int(duration * fps) + 1
	for i in range(frames):
		_rebuild(float(i) / fps)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		# 中央9:16クロップ（縦動画用）。元が縦長ならそのまま。
		var target_w := int(img.get_height() * 9.0 / 16.0)
		if target_w < img.get_width():
			var x0 := (img.get_width() - target_w) / 2
			img = img.get_region(Rect2i(x0, 0, target_w, img.get_height()))
		img.save_png("%s/frame_%04d.png" % [dir, i])
	_rebuild(0.0)
	playing = was_playing
	_set_status("連番PNG書き出し完了: %d枚 -> %s" % [frames, dir])


## アニメーションGIFを直接書き出す（note等への掲載用）。
## 連番PNG書き出しは従来どおり残す。10fps、指定幅へ縮小、無限ループ。
func _export_gif(target_width: int) -> void:
	if duration <= 0.0:
		return
	var was_playing := playing
	playing = false
	var fps := 10.0
	var frame_count := int(duration * fps) + 1
	var frames: Array = []
	for i in range(frame_count):
		_rebuild(float(i) / fps)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var target_h := int(float(img.get_height()) * target_width / img.get_width())
		img.resize(target_width, target_h, Image.INTERPOLATE_BILINEAR)
		frames.append(img)
	var bytes := GifEncoder.encode(frames, int(100.0 / fps), true)
	var path := "user://rokuro_%d.gif" % int(Time.get_unix_time_from_system())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_buffer(bytes)
		f.close()
	_rebuild(0.0)
	playing = was_playing
	_set_status("GIF書き出し完了: %dフレーム、%.1fKB -> %s" % [
		frame_count, bytes.size() / 1024.0, path])
