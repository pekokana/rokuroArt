extends Node2D

## タイムライン専用画面。上に盤面プレビュー、下にトラック帯。
## トラックは PluginRegistry の track 登録から並ぶ（プラグインで増やせる）。
## 再生しながら描く・スクラッチすると再生ヘッド位置に追記される
## （オーバーダビング）。範囲選択してコピー/切り取り/貼り付け/削除/ずらし。
## 帯クリックで選択し、右のインスペクタで開始/終了時刻と内容を編集できる
## （FB1）。横スクロール/ズームは TimelineView（FB4）。編集は Undo/Redo 可。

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
var clipboard_length: float = 0.0  # コピー元範囲の長さ（貼り付けの詰め幅）
var undo_stack: Array = []
var redo_stack: Array = []
var selected_band: Dictionary = {}
var inspector: PanelContainer
var inspector_box: VBoxContainer
var _insp_fields: Dictionary = {}
var _insp_orig_start: float = 0.0
var _insp_orig_end: float = 0.0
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
	if RokuroBuild.is_timeline_only():
		# お試し公開（/timeline/）ではエディタが無いので案内を変える。
		_set_status("見本を表示中（改良中のお試し）。帯を触って編集を試せます。「タイムラインを開く」で .rokuro / JSON も開けます")
	else:
		_set_status("見本を表示中。「タイムラインを開く」かエディタから来ると作品を編集できます")


func _build_ui() -> void:
	var title := Label.new()
	title.text = "タイムライン編集（改良中・お試し）" \
		if RokuroBuild.is_timeline_only() else "タイムライン編集"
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
	_button(transport, "保存(user://packs)", func() -> void:
		_export_pack(RokuroPack.default_pack_path(
			str(manifest.get("title", "rokuro-pack")))))
	_button(transport, "書き出し(場所を選ぶ)", func() -> void:
		_pick_file(PackedStringArray(["*.rokuro ; ロクロパック"]), _export_pack, true))
	# timeline_only（お試し公開）ではエディタ画面が含まれないので出さない。
	if not RokuroBuild.is_timeline_only():
		_button(transport, "エディタへ", func() -> void:
			_store_session()
			get_tree().change_scene_to_file("res://scenes/editor.tscn"))
	# editor_only / timeline_only ではメニューが無い（起動直行）ので出さない。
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
		_select_band(band))

	var edits := HBoxContainer.new()
	edits.name = "EditBar"
	add_child(edits)
	_button(edits, "コピー", func() -> void: _edit_op("copy"))
	_button(edits, "切り取り", func() -> void: _edit_op("cut"))
	_button(edits, "貼り付け", func() -> void: _edit_op("paste"))
	_button(edits, "範囲削除", func() -> void: _edit_op("delete"))
	_button(edits, "範囲を+1秒", func() -> void: _edit_op("shift+"))
	_button(edits, "範囲を-1秒", func() -> void: _edit_op("shift-"))
	_button(edits, "Undo", _undo)
	_button(edits, "Redo", _redo)
	_button(edits, "ズーム－", func() -> void: view.zoom_out())
	_button(edits, "ズーム＋", func() -> void: view.zoom_in())
	_button(edits, "全体表示", func() -> void: view.show_all())
	_build_inspector()

	status_label = Label.new()
	status_label.name = "Status"
	add_child(status_label)


func _button(parent: Container, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	# スマホでも押せる高さ（表示スケール調整と合わせて約36px相当）。
	button.custom_minimum_size = Vector2(0, 40)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _layout() -> void:
	var vp := get_viewport_rect().size
	var view_height := 210.0
	var shift := 170.0 if inspector != null and inspector.visible else 0.0
	canvas.position = Vector2(vp.x / 2.0 - shift,
		(vp.y - view_height - 130.0) / 2.0 + 30.0)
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
	if inspector != null:
		inspector.position = Vector2(vp.x - 332.0, 48.0)
		inspector.size = Vector2(324.0, vp.y - view_height - 160.0)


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
	# Undo履歴は操作の区切りで1回だけ（sample列で埋めない）
	if type in ["stroke", "spin_impulse", "scratch_begin"]:
		_push_history()
	timeline.add(type, time, data)
	# 挿入で添字がずれるため、適用済み位置を数え直す。これをしないと
	# 次の再生で既適用イベントを再適用し、追記分が飛ぶ（FB2で発見）。
	_next_event = 0
	for e in timeline.events:
		if float(e["t"]) <= time + 0.0005:
			_next_event += 1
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
			clipboard_length = selection_end - selection_start
			_set_status("コピー: %dイベント" % clipboard.size())
		"cut":
			clipboard = TimelineOps.copy_range(timeline.events,
				selection_start, selection_end)
			clipboard_length = selection_end - selection_start
			_push_history()
			timeline.events = TimelineOps.cut_range(timeline.events,
				selection_start, selection_end)
			_set_status("切り取り完了。残り%dイベント" % timeline.events.size())
		"paste":
			if clipboard.is_empty():
				_set_status("貼り付けるものがありません（先にコピー）")
				return
			_push_history()
			timeline.events = TimelineOps.paste(timeline.events, clipboard,
				time, clipboard_length)
			_set_status("貼り付け完了。全%dイベント" % timeline.events.size())
		"delete":
			_push_history()
			timeline.events = TimelineOps.delete_range(timeline.events,
				selection_start, selection_end)
			_set_status("削除完了。残り%dイベント" % timeline.events.size())
		"shift+":
			_push_history()
			timeline.events = TimelineOps.shift_range(timeline.events,
				selection_start, selection_end, 1.0)
			_set_status("範囲を+1秒ずらしました")
		"shift-":
			_push_history()
			timeline.events = TimelineOps.shift_range(timeline.events,
				selection_start, selection_end, -1.0)
			_set_status("範囲を-1秒ずらしました")
	_refresh()


func _process(delta: float) -> void:
	if playing:
		var target := time + delta
		if target >= duration:
			if loop_enabled:
				# はみ出し分を持ち越す。音楽は頭で止め直す（重なり防止）。
				audio.stop()
				_rebuild(target - duration)
			else:
				_advance_to(duration)
				playing = false
				play_button.text = "再生"
		else:
			_advance_to(target)
	view.set_playhead(time, playing)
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
	# シークで前の時刻の状態が残らないよう全部初期化する（FB2:
	# 盤面画像・物理モード・スクラッチ中フラグ・音楽が残っていた）。
	audio.stop()
	canvas.clear_strokes()
	canvas.physics = RokuroPhysics.new()
	var settings: Dictionary = manifest.get("settings", {})
	canvas.set_shape(str(settings.get("shape", "circle")))
	canvas.set_disk_color(RokuroTimeline.color_from_json(
		str(settings.get("disk_color", "#fdf6e3ff"))))
	canvas.set_edge_color(RokuroTimeline.color_from_json(
		str(settings.get("edge_color", "#e67e22ff"))))
	var disk_image := str(settings.get("disk_image", ""))
	canvas.set_disk_image(AssetLoader.texture_from_bytes(
		assets[disk_image], disk_image) if assets.has(disk_image) else null)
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
			if data.has("disk_image"):
				var init_image := str(data["disk_image"])
				canvas.set_disk_image(AssetLoader.texture_from_bytes(
					assets[init_image], init_image)
					if assets.has(init_image) else null)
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
			background_rect.texture = AssetLoader.texture_from_bytes(
				assets[bg], bg) if assets.has(bg) else null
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
	undo_stack.clear()
	redo_stack.clear()
	_close_inspector()
	_refresh()
	_set_status("読み込み完了: %dイベント。%s" % [timeline.events.size(), note])


func _export_pack(path: String) -> void:
	if not path.ends_with(".rokuro"):
		path += ".rokuro"
	manifest["duration"] = timeline.duration()
	manifest["required_plugins"] = registry.required_for_events(timeline.events)
	var err := RokuroPack.save_pack(path, manifest, timeline.to_dict(), assets)
	_set_status("パック保存完了: %s（%s）" % [path,
		ProjectSettings.globalize_path(path)] if err == OK
		else "パック保存失敗: error %d（%s）" % [err, path])


func _pick_file(filters: PackedStringArray, callback: Callable,
		save: bool = false) -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if save \
		else FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = filters
	# 既定は user://packs（FB3）。そこから任意の場所へ移動して保存/読込できる。
	DirAccess.make_dir_recursive_absolute(RokuroPack.DEFAULT_DIR)
	dialog.current_dir = ProjectSettings.globalize_path(RokuroPack.DEFAULT_DIR)
	if save:
		dialog.current_file = RokuroPack.sanitize_filename(
			str(manifest.get("title", "rokuro-pack"))) + ".rokuro"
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
	undo_stack.clear()
	redo_stack.clear()
	_close_inspector()
	_refresh()
	_set_status("タイムラインJSONを読み込み: %dイベント" % timeline.events.size())


## ---- Undo/Redo（編集操作・インスペクタ・オーバーダビング共通） ----
func _push_history() -> void:
	undo_stack.append(timeline.events.duplicate(true))
	if undo_stack.size() > 50:
		undo_stack.pop_front()
	redo_stack.clear()


func _undo() -> void:
	if undo_stack.is_empty():
		_set_status("Undoできる編集がありません")
		return
	redo_stack.append(timeline.events.duplicate(true))
	timeline.events = undo_stack.pop_back()
	_close_inspector()
	_refresh()
	_set_status("Undoしました。全%dイベント" % timeline.events.size())


func _redo() -> void:
	if redo_stack.is_empty():
		_set_status("Redoできる編集がありません")
		return
	undo_stack.append(timeline.events.duplicate(true))
	timeline.events = redo_stack.pop_back()
	_close_inspector()
	_refresh()
	_set_status("Redoしました。全%dイベント" % timeline.events.size())


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	# 文字入力中は Ctrl+Z 等を入力欄に譲る
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if key.ctrl_pressed and key.keycode == KEY_Z:
		if key.shift_pressed:
			_redo()
		else:
			_undo()
		get_viewport().set_input_as_handled()
	elif key.ctrl_pressed and key.keycode == KEY_Y:
		_redo()
		get_viewport().set_input_as_handled()


## ---- インスペクタ（FB1: 帯を選んで設定変更） ----
func _build_inspector() -> void:
	inspector = PanelContainer.new()
	inspector.name = "Inspector"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.09, 0.13, 0.97)
	style.border_color = Color(0.9, 0.5, 0.13, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(10)
	inspector.add_theme_stylebox_override("panel", style)
	inspector.z_index = 50
	inspector.visible = false
	add_child(inspector)
	var scroll := ScrollContainer.new()
	inspector.add_child(scroll)
	inspector_box = VBoxContainer.new()
	inspector_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inspector_box)


func _close_inspector() -> void:
	selected_band = {}
	_insp_fields.clear()
	if inspector != null:
		inspector.visible = false
	if view != null:
		view.set_selected_band({})
	_layout()


func _select_band(band: Dictionary) -> void:
	selected_band = band.duplicate(true)
	view.set_selected_band(band)
	_rebuild(float(band["start"]))
	_show_inspector(band)
	_set_status("選択: 「%s」 %.1f〜%.1f秒（%s）。右の欄で編集できます" % [
		str(band["label"]), float(band["start"]), float(band["end"]),
		str(band["type"])])


func _insp_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspector_box.add_child(label)
	return label


func _insp_spin(key: String, label_text: String, value: float,
		min_v: float, max_v: float, step: float = 0.1) -> SpinBox:
	_insp_label(label_text)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.value = value
	inspector_box.add_child(spin)
	_insp_fields[key] = spin
	return spin


func _insp_line(key: String, label_text: String, value: String) -> LineEdit:
	_insp_label(label_text)
	var edit := LineEdit.new()
	edit.text = value
	inspector_box.add_child(edit)
	_insp_fields[key] = edit
	return edit


func _insp_option(key: String, label_text: String, items: Array,
		current: String) -> OptionButton:
	_insp_label(label_text)
	var option := OptionButton.new()
	for item in items:
		option.add_item(str(item))
		option.set_item_metadata(option.item_count - 1, str(item))
	var idx := items.find(current)
	option.selected = maxi(idx, 0)
	inspector_box.add_child(option)
	_insp_fields[key] = option
	return option


func _show_inspector(band: Dictionary) -> void:
	for child in inspector_box.get_children():
		child.queue_free()
	_insp_fields.clear()
	var event_index := int(band["event_index"])
	if event_index < 0 or event_index >= timeline.events.size():
		_close_inspector()
		return
	var event: Dictionary = timeline.events[event_index]
	var type := str(event["type"])
	var data: Dictionary = event.get("data", {})
	_insp_orig_start = float(band["start"])
	_insp_orig_end = float(band["end"])
	var title := _insp_label("項目の編集: %s" % str(band["label"]))
	title.add_theme_font_size_override("font_size", 18)
	_insp_label("種類: %s / トラック: %s" % [type, str(band["track_id"])])
	var start_spin := _insp_spin("start", "開始時刻（秒）",
		_insp_orig_start, 0.0, maxf(duration + 60.0, 60.0))
	if type == "init":
		start_spin.editable = false
		_insp_label("※初期状態の開始時刻は0秒固定です")
	var paired := int(band.get("end_event_index", -1)) >= 0 \
		and int(band["end_event_index"]) != event_index
	var end_spin := _insp_spin("end", "終了時刻（秒）",
		_insp_orig_end, 0.0, maxf(duration + 60.0, 60.0))
	end_spin.editable = paired
	if not paired:
		_insp_label("※終了イベントが無い項目は終了時刻を変更できません")
	match type:
		"dialogue_show":
			_insp_line("text", "セリフ", str(data.get("text", "")))
		"background", "music_start", "disk_image":
			var names: Array = [""]
			names.append_array(assets.keys())
			if str(data.get("asset", "")) not in names:
				names.append(str(data.get("asset", "")))
			_insp_option("asset", "アセット（空=なし）", names,
				str(data.get("asset", "")))
		"spin_impulse":
			_insp_spin("delta_velocity", "勢い（角速度の増分 rad/s）",
				float(data.get("delta_velocity", 0.0)), -16.0, 16.0, 0.1)
		"scratch_begin":
			_insp_spin("angle", "開始角度（rad）",
				float(data.get("angle", 0.0)), -TAU, TAU, 0.01)
		"scratch_end":
			_insp_spin("angle", "終了角度（rad）",
				float(data.get("angle", 0.0)), -TAU, TAU, 0.01)
			_insp_spin("velocity", "離した瞬間の角速度（rad/s）",
				float(data.get("velocity", 0.0)), -16.0, 16.0, 0.1)
		"stroke", "redo_stroke":
			_insp_line("color", "ペンの色（#rrggbbaa）",
				str(data.get("color", "#000000ff")))
			_insp_spin("size", "ペンの太さ", float(data.get("size", 4.0)),
				0.5, 40.0, 0.5)
			_insp_option("pen_shape", "ペンの形",
				["circle", "square", "star", "heart", "note"],
				str(data.get("pen_shape", "circle")))
			_insp_spin("layer", "レイヤー（0〜3）",
				float(data.get("layer", 0)), 0.0, 3.0, 1.0)
			_insp_option("symmetry", "対称分割数", ["1", "2", "3", "4", "6", "8"],
				str(int(data.get("symmetry", 1))))
		"set_shape":
			_insp_option("shape", "盤面の形", Array(DiskShape.SHAPES),
				str(data.get("shape", "circle")))
		"set_disk_color", "set_edge_color":
			_insp_line("color", "色（#rrggbbaa）",
				str(data.get("color", "#ffffffff")))
		"set_physics":
			_insp_physics_fields(data)
		"init":
			_insp_option("shape", "盤面の形", Array(DiskShape.SHAPES),
				str(data.get("shape", "circle")))
			_insp_line("disk_color", "盤面の色（#rrggbbaa）",
				str(data.get("disk_color", "#fdf6e3ff")))
			_insp_line("edge_color", "縁の色（#rrggbbaa）",
				str(data.get("edge_color", "#e67e22ff")))
			_insp_physics_fields(data.get("physics", {}))
		_:
			_insp_label("この種類は時刻だけ変更できます")
	var apply_button := Button.new()
	apply_button.text = "適用"
	apply_button.custom_minimum_size = Vector2(0, 38)
	apply_button.pressed.connect(_apply_inspector)
	inspector_box.add_child(apply_button)
	var delete_button := Button.new()
	delete_button.text = "この項目を削除"
	delete_button.custom_minimum_size = Vector2(0, 38)
	delete_button.disabled = type == "init"
	delete_button.pressed.connect(_delete_selected_band)
	inspector_box.add_child(delete_button)
	var close_button := Button.new()
	close_button.text = "閉じる"
	close_button.custom_minimum_size = Vector2(0, 38)
	close_button.pressed.connect(_close_inspector)
	inspector_box.add_child(close_button)
	inspector.visible = true
	_layout()


func _insp_physics_fields(physics: Dictionary) -> void:
	_insp_option("mode", "回転モード（friction/linear/none/target）",
		["friction", "linear", "none", "target"],
		str(physics.get("mode", "friction")))
	_insp_spin("decay", "減衰の強さ", float(physics.get("decay", 0.35)),
		0.0, 2.0, 0.01)
	_insp_spin("target_speed", "目標速度（rad/s）",
		float(physics.get("target_speed", 1.5)), -16.0, 16.0, 0.1)
	_insp_spin("approach_rate", "目標への近づき方",
		float(physics.get("approach_rate", 2.0)), 0.0, 10.0, 0.1)
	_insp_spin("bpm", "BPM", float(physics.get("bpm", 120.0)), 1.0, 400.0, 1.0)
	_insp_spin("beats_per_rotation", "何拍で1回転",
		float(physics.get("beats_per_rotation", 4.0)), 0.25, 64.0, 0.25)


func _field_value(key: String) -> Variant:
	var field: Control = _insp_fields.get(key)
	if field is SpinBox:
		return (field as SpinBox).value
	if field is LineEdit:
		return (field as LineEdit).text
	if field is OptionButton:
		var option := field as OptionButton
		return str(option.get_item_metadata(option.selected))
	return null


func _collect_inspector_data(type: String, old_data: Dictionary) -> Dictionary:
	# 戻り値 {"ok":bool, "error":String, "data":Dictionary}
	var data := {}
	match type:
		"dialogue_show":
			data["text"] = str(_field_value("text"))
		"background", "music_start", "disk_image":
			data["asset"] = str(_field_value("asset"))
		"spin_impulse":
			data["delta_velocity"] = float(_field_value("delta_velocity"))
		"scratch_begin":
			data["angle"] = float(_field_value("angle"))
		"scratch_end":
			data["angle"] = float(_field_value("angle"))
			data["velocity"] = float(_field_value("velocity"))
		"stroke", "redo_stroke":
			var color := str(_field_value("color")).strip_edges()
			if not Color.html_is_valid(color):
				return {"ok": false, "error": "色は #rrggbbaa 形式で入れてください"}
			data = {"color": color, "size": float(_field_value("size")),
				"pen_shape": str(_field_value("pen_shape")),
				"layer": int(_field_value("layer")),
				"symmetry": int(str(_field_value("symmetry")))}
		"set_shape":
			data["shape"] = str(_field_value("shape"))
		"set_disk_color", "set_edge_color":
			var color := str(_field_value("color")).strip_edges()
			if not Color.html_is_valid(color):
				return {"ok": false, "error": "色は #rrggbbaa 形式で入れてください"}
			data["color"] = color
		"set_physics":
			data = _collect_physics(old_data)
		"init":
			for key in ["disk_color", "edge_color"]:
				if not Color.html_is_valid(str(_field_value(key)).strip_edges()):
					return {"ok": false,
						"error": "色は #rrggbbaa 形式で入れてください"}
			data = {"shape": str(_field_value("shape")),
				"disk_color": str(_field_value("disk_color")).strip_edges(),
				"edge_color": str(_field_value("edge_color")).strip_edges(),
				"physics": _collect_physics(old_data.get("physics", {}))}
	return {"ok": true, "error": "", "data": data}


func _collect_physics(old_physics: Dictionary) -> Dictionary:
	var physics := old_physics.duplicate(true)
	physics["mode"] = str(_field_value("mode"))
	physics["decay"] = float(_field_value("decay"))
	physics["target_speed"] = float(_field_value("target_speed"))
	physics["approach_rate"] = float(_field_value("approach_rate"))
	physics["bpm"] = float(_field_value("bpm"))
	physics["beats_per_rotation"] = float(_field_value("beats_per_rotation"))
	return physics


func _apply_inspector() -> void:
	if selected_band.is_empty():
		return
	var event_index := int(selected_band["event_index"])
	if event_index < 0 or event_index >= timeline.events.size():
		_set_status("項目が見つかりません。選び直してください")
		_close_inspector()
		return
	var event: Dictionary = timeline.events[event_index]
	var type := str(event["type"])
	var collected := _collect_inspector_data(type, event.get("data", {}))
	if not bool(collected["ok"]):
		_set_status(str(collected["error"]))
		return
	var new_start := float(_field_value("start"))
	var new_end := float(_field_value("end"))
	# 開始だけ変えたら長さを保って終了もずらす
	if absf(new_end - _insp_orig_end) < 0.0005 \
			and absf(new_start - _insp_orig_start) >= 0.0005:
		new_end += new_start - _insp_orig_start
	var result := TimelineOps.edit_band(timeline.events, event_index,
		int(selected_band.get("end_event_index", -1)),
		new_start, new_end, collected["data"])
	if not bool(result["ok"]):
		_set_status(str(result["error"]))
		return
	_push_history()
	timeline.events = result["events"]
	_refresh()
	_set_status("適用しました: %s %.1f秒（Undoで戻せます）" % [type, new_start])
	_reselect(type, new_start)


func _delete_selected_band() -> void:
	if selected_band.is_empty():
		return
	var result := TimelineOps.delete_band(timeline.events,
		int(selected_band["event_index"]),
		int(selected_band.get("end_event_index", -1)))
	if not bool(result["ok"]):
		_set_status(str(result["error"]))
		return
	_push_history()
	timeline.events = result["events"]
	_close_inspector()
	_refresh()
	_set_status("項目を削除しました。残り%dイベント（Undoで戻せます）"
		% timeline.events.size())


## 適用後に同じ項目を選び直す（並び替えで添字が変わるため時刻+種類で探す）。
func _reselect(type: String, start: float) -> void:
	for band in TimelineBands.build(timeline.events, registry, duration):
		if str(band["type"]) == type \
				and absf(float(band["start"]) - start) < 0.01:
			_select_band(band)
			return
	_close_inspector()
