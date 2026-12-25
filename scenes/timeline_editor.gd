extends Node2D

## タイムライン専用画面。上に盤面プレビュー、下にトラック帯。
## トラックは PluginRegistry の track 登録から並ぶ（プラグインで増やせる）。
## 再生しながら描く・スクラッチすると再生ヘッド位置に追記される
## （オーバーダビング）。範囲選択してコピー/切り取り/貼り付け/削除/ずらし。

const STEP := 1.0 / 120.0

var registry := PluginRegistry.create_default()
var canvas: DiskCanvas
var background_rect: TextureRect
var dialogue_label: Label
var status_label: Label
var time_label: Label
var play_button: Button
var loop_button: Button
var view: TimelineView
var audio: AudioStreamPlayer

var timeline := RokuroTimeline.new()
var manifest: Dictionary = {}
var assets: Dictionary = {}
var duration: float = 0.0
var time: float = 0.0
var playing: bool = false
var loop_enabled: bool = false
var clipboard: Array = []
var selection_start: float = -1.0
var selection_end: float = -1.0
var _next_event: int = 0


func _ready() -> void:
	background_rect = TextureRect.new()
	background_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	background_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(background_rect)

	canvas = DiskCanvas.new()
	canvas.auto_step = false
	add_child(canvas)
	canvas.stroke_finished.connect(func(stroke: Dictionary) -> void:
		_append_event("stroke", _stroke_data(stroke)))
	canvas.spin_impulse_applied.connect(func(dv: float) -> void:
		_append_event("spin_impulse", {"delta_velocity": dv}))
	canvas.scratch_began.connect(func(angle: float) -> void:
		_append_event("scratch_begin", {"angle": angle}))
	canvas.scratch_sampled.connect(func(angle: float) -> void:
		_append_event("scratch_sample", {"angle": snappedf(angle, 0.0001)}))
	canvas.scratch_ended.connect(func(angle: float, velocity: float) -> void:
		_append_event("scratch_end", {"angle": angle, "velocity": velocity}))

	audio = AudioStreamPlayer.new()
	add_child(audio)

	dialogue_label = Label.new()
	dialogue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dialogue_label.add_theme_font_size_override("font_size", 26)
	add_child(dialogue_label)

	_build_ui()
	get_viewport().size_changed.connect(_layout)
	_layout()

	if RokuroSession.has_work:
		manifest = RokuroSession.manifest.duplicate(true)
		assets = RokuroSession.assets.duplicate()
		timeline.load_dict(RokuroSession.timeline)
		_set_status("エディタから引き継ぎました: %dイベント" % timeline.events.size())
	else:
		_load_demo()
	_refresh()


func _load_demo() -> void:
	# 作品が無いときの見本。帯の並びと操作を試せる。
	manifest = {"title": "見本", "author": "", "settings": {"loop": {"enabled": true, "count": 0}}}
	timeline.clear()
	timeline.add("init", 0.0, {"shape": "circle", "physics": {}})
	timeline.add("stroke", 0.5, {"points": [[0.0, -120.0], [80.0, -60.0], [60.0, 60.0]],
		"color": "#c0392bff", "size": 5.0, "pen_shape": "circle", "layer": 0, "symmetry": 4})
	timeline.add("dialogue_show", 1.0, {"text": "ミラ「回すと、絵が動き出すよ」"})
	timeline.add("spin_impulse", 1.2, {"delta_velocity": 2.5})
	timeline.add("dialogue_hide", 3.5, {})
	timeline.add("scratch_begin", 5.0, {"angle": 0.0})
	timeline.add("scratch_sample", 5.5, {"angle": 1.2})
	timeline.add("scratch_sample", 6.0, {"angle": -0.8})
	timeline.add("scratch_end", 6.5, {"angle": 0.4, "velocity": 3.0})
	timeline.add("dialogue_show", 7.5, {"text": "ミラ「動き出した！」"})
	timeline.add("dialogue_hide", 10.0, {})
	_set_status("見本を表示中。「タイムラインを開く」かエディタから来ると作品を編集できます")


func _build_ui() -> void:
	var title := Label.new()
	title.text = "タイムライン編集"
	title.position = Vector2(16, 10)
	title.add_theme_font_size_override("font_size", 22)
	add_child(title)

	var transport := HBoxContainer.new()
	transport.name = "Transport"
	add_child(transport)
	play_button = _button(transport, "再生", _toggle_play)
	_button(transport, "頭へ", func() -> void: _rebuild(0.0))
	loop_button = _button(transport, "ループ: OFF", func() -> void:
		loop_enabled = not loop_enabled
		loop_button.text = "ループ: ON" if loop_enabled else "ループ: OFF")
	time_label = Label.new()
	transport.add_child(time_label)
	_button(transport, "タイムラインを開く", func() -> void:
		_pick_file(PackedStringArray([
			"*.rokuro ; ロクロパック", "*.json ; タイムラインJSON"]),
			_open_timeline_file))
	_button(transport, "パック書き出し", func() -> void:
		_pick_file(PackedStringArray(["*.rokuro ; ロクロパック"]), _export_pack, true))
	_button(transport, "エディタへ", func() -> void:
		_store_session()
		get_tree().change_scene_to_file("res://scenes/editor.tscn"))
	# editor_only ではメニューが無い（起動直行）ので出さない。
	if RokuroBuild.is_all_in_one():
		_button(transport, "メニューへ", func() -> void:
			_store_session()
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))

	view = TimelineView.new()
	view.name = "TimelineView"
	add_child(view)
	view.seek_requested.connect(func(t: float) -> void:
		_rebuild(t)
		_set_status("再生位置 %.1f秒" % t))
	view.range_selected.connect(func(a: float, b: float) -> void:
		selection_start = a
		selection_end = b
		_set_status("範囲選択: %.1f〜%.1f秒" % [a, b]))
	view.band_clicked.connect(func(band: Dictionary) -> void:
		_rebuild(float(band["start"]))
		_set_status("「%s」 %.1f秒（%s）" % [str(band["label"]),
			float(band["start"]), str(band["type"])]))

	var edits := HBoxContainer.new()
	edits.name = "EditBar"
	add_child(edits)
	_button(edits, "コピー", func() -> void: _edit_op("copy"))
	_button(edits, "切り取り", func() -> void: _edit_op("cut"))
	_button(edits, "貼り付け", func() -> void: _edit_op("paste"))
	_button(edits, "範囲削除", func() -> void: _edit_op("delete"))
	_button(edits, "範囲を+1秒", func() -> void: _edit_op("shift+"))
	_button(edits, "範囲を-1秒", func() -> void: _edit_op("shift-"))

	status_label = Label.new()
	status_label.name = "Status"
	add_child(status_label)


func _button(parent: Container, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 34)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _layout() -> void:
	var vp := get_viewport_rect().size
	var view_height := 190.0
	canvas.position = Vector2(vp.x / 2.0, (vp.y - view_height - 130.0) / 2.0 + 30.0)
	var fit := minf(vp.x, vp.y - view_height - 170.0) / 2.0 - 10.0
	canvas.radius = clampf(fit, 90.0, 230.0)
	canvas.queue_redraw()
	dialogue_label.position = Vector2(16, vp.y - view_height - 150.0)
	dialogue_label.size = Vector2(vp.x - 32, 40)
	var transport := get_node("Transport") as HBoxContainer
	transport.position = Vector2(16, vp.y - view_height - 104.0)
	transport.size = Vector2(vp.x - 32, 38)
	view.position = Vector2(8, vp.y - view_height - 60.0)
	view.size = Vector2(vp.x - 16, view_height)
	var edits := get_node("EditBar") as HBoxContainer
	edits.position = Vector2(16, vp.y - 84.0)
	edits.size = Vector2(vp.x - 32, 38)
	status_label.position = Vector2(16, vp.y - 40.0)
	status_label.size = Vector2(vp.x - 32, 32)


func _refresh() -> void:
	duration = maxf(timeline.duration(), 1.0)
	var loop_settings: Dictionary = manifest.get("settings", {}).get("loop", {})
	loop_enabled = bool(loop_settings.get("enabled", loop_enabled))
	loop_button.text = "ループ: ON" if loop_enabled else "ループ: OFF"
	view.set_data(registry, TimelineBands.build(timeline.events, registry, duration),
		duration)
	_rebuild(minf(time, duration))


func _set_status(text: String) -> void:
	if status_label:
		status_label.text = text


func _stroke_data(stroke: Dictionary) -> Dictionary:
	return {
		"points": RokuroTimeline.points_to_json(stroke["points"]),
		"color": RokuroTimeline.color_to_json(stroke["color"]),
		"size": stroke["size"],
		"pen_shape": stroke["pen_shape"],
		"layer": int(stroke.get("layer", 0)),
		"symmetry": int(stroke.get("symmetry", 1)),
	}


## オーバーダビング: 再生ヘッド位置にイベントを追記する。
func _append_event(type: String, data: Dictionary) -> void:
	timeline.add(type, time, data)
	duration = maxf(timeline.duration(), duration)
	view.set_data(registry, TimelineBands.build(timeline.events, registry, duration),
		duration)
	_set_status("追記: %s @ %.1f秒（全%dイベント）" % [type, time, timeline.events.size()])


func _edit_op(op: String) -> void:
	if op != "paste" and selection_start < 0.0:
		_set_status("先にタイムラインをドラッグして範囲を選んでください")
		return
	match op:
		"copy":
			clipboard = TimelineOps.copy_range(timeline.events,
				selection_start, selection_end)
			_set_status("コピー: %dイベント" % clipboard.size())
		"cut":
			clipboard = TimelineOps.copy_range(timeline.events,
				selection_start, selection_end)
			timeline.events = TimelineOps.cut_range(timeline.events,
				selection_start, selection_end)
			_set_status("切り取り完了。残り%dイベント" % timeline.events.size())
		"paste":
			if clipboard.is_empty():
				_set_status("貼り付けるものがありません（先にコピー）")
				return
			timeline.events = TimelineOps.paste(timeline.events, clipboard, time)
			_set_status("貼り付け完了。全%dイベント" % timeline.events.size())
		"delete":
			timeline.events = TimelineOps.delete_range(timeline.events,
				selection_start, selection_end)
			_set_status("削除完了。残り%dイベント" % timeline.events.size())
		"shift+":
			timeline.events = TimelineOps.shift_range(timeline.events,
				selection_start, selection_end, 1.0)
			_set_status("範囲を+1秒ずらしました")
		"shift-":
			timeline.events = TimelineOps.shift_range(timeline.events,
				selection_start, selection_end, -1.0)
			_set_status("範囲を-1秒ずらしました")
	_refresh()


func _process(delta: float) -> void:
	if playing:
		var target := time + delta
		if target >= duration:
			if loop_enabled:
				_rebuild(0.0)
			else:
				_advance_to(duration)
				playing = false
				play_button.text = "再生"
		else:
			_advance_to(target)
	view.set_playhead(time)
	time_label.text = "%.1f / %.1f秒" % [time, duration]


func _toggle_play() -> void:
	if not playing and time >= duration:
		_rebuild(0.0)
	playing = not playing
	play_button.text = "一時停止" if playing else "再生"
	if not playing:
		audio.stop()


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
	canvas.rotation = canvas.physics.angle


func _rebuild(t: float) -> void:
	canvas.clear_strokes()
	canvas.physics.reset()
	var settings: Dictionary = manifest.get("settings", {})
	canvas.set_shape(str(settings.get("shape", "circle")))
	if settings.has("disk_color"):
		canvas.set_disk_color(RokuroTimeline.color_from_json(str(settings["disk_color"])))
	if settings.has("edge_color"):
		canvas.set_edge_color(RokuroTimeline.color_from_json(str(settings["edge_color"])))
	canvas.physics.apply_dict(settings.get("physics", {}))
	canvas.physics.angular_velocity = 0.0
	dialogue_label.text = ""
	background_rect.texture = null
	time = 0.0
	_next_event = 0
	_advance_to(clampf(t, 0.0, duration))


func _apply_event(e: Dictionary) -> void:
	var data: Dictionary = e.get("data", {})
	match str(e["type"]):
		"init":
			canvas.set_shape(str(data.get("shape", "circle")))
			canvas.physics.apply_dict(data.get("physics", {}))
			if data.has("disk_color"):
				canvas.set_disk_color(RokuroTimeline.color_from_json(str(data["disk_color"])))
			if data.has("edge_color"):
				canvas.set_edge_color(RokuroTimeline.color_from_json(str(data["edge_color"])))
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
		"clear":
			canvas.clear_strokes()
		"spin_impulse":
			canvas.physics.impulse(float(data.get("delta_velocity", 0.0)))
		"set_physics":
			canvas.physics.apply_dict(data)
		"set_shape":
			canvas.set_shape(str(data.get("shape", "circle")))
		"set_disk_color":
			canvas.set_disk_color(RokuroTimeline.color_from_json(
				str(data.get("color", "#ffffffff"))))
		"set_edge_color":
			canvas.set_edge_color(RokuroTimeline.color_from_json(
				str(data.get("color", "#000000ff"))))
		"disk_image":
			var name := str(data.get("asset", ""))
			canvas.set_disk_image(AssetLoader.texture_from_bytes(assets[name], name)
				if assets.has(name) else null)
		"dialogue_show":
			dialogue_label.text = str(data.get("text", ""))
		"dialogue_hide":
			dialogue_label.text = ""
		"background":
			var bg := str(data.get("asset", ""))
			if assets.has(bg):
				background_rect.texture = AssetLoader.texture_from_bytes(assets[bg], bg)
		"music_start":
			var song := str(data.get("asset", ""))
			if playing and assets.has(song):
				var stream := AssetLoader.audio_from_bytes(assets[song], song)
				if stream:
					audio.stream = stream
					audio.play()
		"music_stop":
			audio.stop()
		"scratch_begin":
			canvas.physics.scratch_begin()
			canvas.physics.scratch_set_angle(float(data.get("angle", 0.0)))
		"scratch_sample":
			canvas.physics.scratch_set_angle(float(data.get("angle", canvas.physics.angle)))
		"scratch_end":
			canvas.physics.scratch_set_angle(float(data.get("angle", canvas.physics.angle)))
			canvas.physics.scratch_end(float(data.get("velocity", 0.0)))
		_:
			# 未知のイベント型（不足プラグイン等）は読み飛ばす。落とさない。
			pass


func _store_session() -> void:
	manifest["duration"] = timeline.duration()
	manifest["required_plugins"] = registry.required_for_events(timeline.events)
	RokuroSession.store(manifest, timeline.to_dict(), assets)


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
	var missing := registry.missing(manifest.get("required_plugins", []))
	var unknown := registry.unknown_event_types(timeline.events)
	var note := ""
	if not missing.is_empty():
		note += " 不足プラグイン: " + ", ".join(missing) + "（該当部分は読み飛ばします）"
	if not unknown.is_empty():
		note += " 未知のイベント: " + ", ".join(unknown)
	_refresh()
	_set_status("読み込み完了: %dイベント。%s" % [timeline.events.size(), note])


func _export_pack(path: String) -> void:
	if not path.ends_with(".rokuro"):
		path += ".rokuro"
	manifest["duration"] = timeline.duration()
	manifest["required_plugins"] = registry.required_for_events(timeline.events)
	var err := RokuroPack.save_pack(path, manifest, timeline.to_dict(), assets)
	_set_status("パック書き出し完了: " + path if err == OK
		else "パック書き出し失敗: error %d" % err)


func _pick_file(filters: PackedStringArray, callback: Callable,
		save: bool = false) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if save \
		else FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = filters
	dialog.file_selected.connect(func(path: String) -> void:
		callback.call(path)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))


## タイムラインを開く。.rokuro はパック、.json は記録JSONとして読む。
func _open_timeline_file(path: String) -> void:
	if path.ends_with(".rokuro"):
		_open_pack(path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY or not timeline.load_dict(parsed):
		_set_status("タイムラインJSONを読み込めませんでした: " + path)
		return
	manifest = {"title": path.get_file(), "author": "", "settings": {}}
	assets = {}
	_refresh()
	_set_status("タイムラインJSONを読み込み: %dイベント" % timeline.events.size())
