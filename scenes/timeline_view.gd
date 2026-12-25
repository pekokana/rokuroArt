class_name TimelineView
extends Control

## タイムライン専用画面の下半分。ルーラー＋トラック帯＋再生ヘッド＋
## 範囲選択を描く。トラックは PluginRegistry の track 登録順に並ぶ。
## 操作: ドラッグ=範囲選択 / クリック=シーク / 帯クリック=そのイベントへ。
## マウスとタッチを同じ意図に寄せる。

signal seek_requested(time: float)
signal range_selected(start: float, end: float)
signal band_clicked(band: Dictionary)

const LABEL_WIDTH := 92.0
const RULER_HEIGHT := 22.0
const TRACK_HEIGHT := 30.0

var registry: PluginRegistry
var bands: Array = []
var duration: float = 12.0
var playhead: float = 0.0
var selection_start: float = -1.0
var selection_end: float = -1.0

var _dragging: bool = false
var _drag_start_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, RULER_HEIGHT + TRACK_HEIGHT * 5 + 8)


func set_data(p_registry: PluginRegistry, p_bands: Array,
		p_duration: float) -> void:
	registry = p_registry
	bands = p_bands
	duration = maxf(p_duration, 1.0)
	queue_redraw()


func set_playhead(t: float) -> void:
	playhead = t
	queue_redraw()


func clear_selection() -> void:
	selection_start = -1.0
	selection_end = -1.0
	queue_redraw()


func _lane_rect() -> Rect2:
	return Rect2(LABEL_WIDTH, RULER_HEIGHT,
		maxf(size.x - LABEL_WIDTH - 8.0, 10.0),
		TRACK_HEIGHT * _track_count())


func _track_count() -> int:
	return registry.list("track").size() if registry else 0


func _time_to_x(t: float) -> float:
	var lane := _lane_rect()
	return lane.position.x + clampf(t / duration, 0.0, 1.0) * lane.size.x


func _x_to_time(x: float) -> float:
	var lane := _lane_rect()
	return clampf((x - lane.position.x) / lane.size.x, 0.0, 1.0) * duration


func _track_index(track_id: String) -> int:
	var tracks := registry.list("track")
	for i in range(tracks.size()):
		if str(tracks[i]["id"]) == track_id:
			return i
	return -1


func _draw() -> void:
	if registry == null:
		return
	var font := get_theme_default_font()
	var lane := _lane_rect()
	# ルーラー（2秒刻み、長尺では間引く）
	var step := 2.0
	while duration / step > 24.0:
		step *= 2.0
	var t := 0.0
	while t <= duration + 0.001:
		var x := _time_to_x(t)
		draw_line(Vector2(x, RULER_HEIGHT - 6), Vector2(x, lane.position.y + lane.size.y),
			Color(1, 1, 1, 0.12))
		draw_string(font, Vector2(x - 10, 14), "%ds" % int(t),
			HORIZONTAL_ALIGNMENT_LEFT, 40, 11, Color(0.85, 0.85, 0.85))
		t += step
	# トラック行
	var tracks := registry.list("track")
	for i in range(tracks.size()):
		var y := lane.position.y + TRACK_HEIGHT * i
		draw_string(font, Vector2(6, y + 19), str(tracks[i]["name"]),
			HORIZONTAL_ALIGNMENT_LEFT, LABEL_WIDTH - 10, 13,
			Color(0.92, 0.92, 0.92))
		draw_rect(Rect2(lane.position.x, y + 3, lane.size.x, TRACK_HEIGHT - 6),
			Color(1, 1, 1, 0.07))
	# 帯
	for band in bands:
		var idx := _track_index(str(band["track_id"]))
		if idx < 0:
			continue
		var track: Dictionary = tracks[idx]
		var color := Color.html(str(track.get("color", "#888888")))
		var x0 := _time_to_x(float(band["start"]))
		var x1 := maxf(_time_to_x(float(band["end"])), x0 + 6.0)
		var y := lane.position.y + TRACK_HEIGHT * idx + 5
		draw_rect(Rect2(x0, y, x1 - x0, TRACK_HEIGHT - 10), color)
		var label := str(band["label"])
		if x1 - x0 > 34.0 and label != "":
			draw_string(font, Vector2(x0 + 4, y + 14), label,
				HORIZONTAL_ALIGNMENT_LEFT, x1 - x0 - 6, 11, Color.WHITE)
	# 範囲選択
	if selection_start >= 0.0:
		var x0 := _time_to_x(minf(selection_start, selection_end))
		var x1 := _time_to_x(maxf(selection_start, selection_end))
		draw_rect(Rect2(x0, lane.position.y, x1 - x0, lane.size.y),
			Color(0.9, 0.49, 0.13, 0.22))
		draw_line(Vector2(x0, lane.position.y),
			Vector2(x0, lane.position.y + lane.size.y), Color(0.9, 0.49, 0.13), 2.0)
		draw_line(Vector2(x1, lane.position.y),
			Vector2(x1, lane.position.y + lane.size.y), Color(0.9, 0.49, 0.13), 2.0)
	# 再生ヘッド
	var hx := _time_to_x(playhead)
	draw_line(Vector2(hx, 0), Vector2(hx, lane.position.y + lane.size.y),
		Color(0.9, 0.3, 0.24), 2.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(hx - 6, 0), Vector2(hx + 6, 0), Vector2(hx, 9)]),
		Color(0.9, 0.3, 0.24))


func _band_at(pos: Vector2) -> Dictionary:
	var lane := _lane_rect()
	if not lane.has_point(pos):
		return {}
	var tracks := registry.list("track")
	for band in bands:
		var idx := _track_index(str(band["track_id"]))
		if idx < 0:
			continue
		var x0 := _time_to_x(float(band["start"]))
		var x1 := maxf(_time_to_x(float(band["end"])), x0 + 6.0)
		var y := lane.position.y + TRACK_HEIGHT * idx
		if pos.x >= x0 and pos.x <= x1 and pos.y >= y and pos.y < y + TRACK_HEIGHT:
			return band
	return {}


func _press(pos: Vector2) -> void:
	_dragging = true
	_drag_start_time = _x_to_time(pos.x)
	selection_start = _drag_start_time
	selection_end = _drag_start_time
	queue_redraw()


func _drag(pos: Vector2) -> void:
	if _dragging:
		selection_end = _x_to_time(pos.x)
		queue_redraw()


func _release(pos: Vector2) -> void:
	if not _dragging:
		return
	_dragging = false
	selection_end = _x_to_time(pos.x)
	if absf(selection_end - selection_start) < 0.15:
		# クリック: 帯の上なら帯選択、それ以外はシーク
		var band := _band_at(pos)
		clear_selection()
		if not band.is_empty():
			band_clicked.emit(band)
		else:
			seek_requested.emit(_x_to_time(pos.x))
	else:
		range_selected.emit(minf(selection_start, selection_end),
			maxf(selection_start, selection_end))
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(mb.position)
			else:
				_release(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		_drag((event as InputEventMouseMotion).position)
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_press(touch.position)
		else:
			_release(touch.position)
		accept_event()
	elif event is InputEventScreenDrag:
		_drag((event as InputEventScreenDrag).position)
