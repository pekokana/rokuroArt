class_name TimelineView
extends Control

## タイムライン専用画面の下半分。ルーラー＋トラック帯＋再生ヘッド＋
## 範囲選択を描く。トラックは PluginRegistry の track 登録順に並ぶ。
## 操作（FB1/FB4 2026-12-26）:
## - 帯クリック=選択（インスペクタで編集）/ 空きクリック=シーク
## - 左ドラッグ=範囲選択 / 右・中ドラッグ=横パン
## - ホイール=横スクロール / Ctrl+ホイール・ピンチ=ズーム
## - 下の横スクロールバーでも移動。再生中は再生ヘッドを追う。
## 全体が1画面に入らない長さでも、ズームした分だけ横に流れる。

signal seek_requested(time: float)
signal range_selected(start: float, end: float)
signal band_clicked(band: Dictionary)

const LABEL_WIDTH := 92.0
const RULER_HEIGHT := 22.0
const TRACK_HEIGHT := 30.0
const SCROLLBAR_HEIGHT := 16.0
const MAX_PPS := 400.0  # 最大ズーム（ピクセル/秒）
const CLICK_PIXELS := 6.0  # これ未満の移動はクリック（秒換算だと長尺で誤判定）

var registry: PluginRegistry
var bands: Array = []
var duration: float = 12.0
var playhead: float = 0.0
var selection_start: float = -1.0
var selection_end: float = -1.0
var selected_event_index: int = -1

## 横スクロール/ズーム状態。fit=true の間は全体を1画面に収める。
var view_start: float = 0.0
var pixels_per_second: float = 40.0
var fit_all: bool = true

var _dragging: bool = false
var _drag_start_time: float = 0.0
var _drag_start_pos: Vector2 = Vector2.ZERO
var _panning: bool = false
var _pan_start_x: float = 0.0
var _pan_start_view: float = 0.0
var _scrollbar: HScrollBar
var _syncing_scrollbar: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(0,
		RULER_HEIGHT + TRACK_HEIGHT * 5 + SCROLLBAR_HEIGHT + 8)
	_scrollbar = HScrollBar.new()
	_scrollbar.min_value = 0.0
	_scrollbar.step = 0.01
	_scrollbar.value_changed.connect(func(v: float) -> void:
		if not _syncing_scrollbar:
			view_start = clampf(v, 0.0, _max_view_start())
			queue_redraw())
	add_child(_scrollbar)
	_layout_scrollbar()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_scrollbar()
		_clamp_view()
		queue_redraw()


func _layout_scrollbar() -> void:
	if _scrollbar == null:
		return
	_scrollbar.position = Vector2(LABEL_WIDTH, size.y - SCROLLBAR_HEIGHT)
	_scrollbar.size = Vector2(maxf(size.x - LABEL_WIDTH - 8.0, 10.0),
		SCROLLBAR_HEIGHT)
	_sync_scrollbar()


func set_data(p_registry: PluginRegistry, p_bands: Array,
		p_duration: float) -> void:
	registry = p_registry
	bands = p_bands
	duration = maxf(p_duration, 1.0)
	_clamp_view()
	_sync_scrollbar()
	queue_redraw()


func set_playhead(t: float, follow: bool = false) -> void:
	playhead = t
	if follow and not fit_all:
		var visible := _visible_duration()
		if playhead < view_start or playhead > view_start + visible:
			# 再生ヘッドが画面外へ出たら、少し左寄りに置いて追う。
			view_start = clampf(playhead - visible * 0.1, 0.0,
				_max_view_start())
			_sync_scrollbar()
	queue_redraw()


func set_selected_band(band: Dictionary) -> void:
	selected_event_index = int(band.get("event_index", -1)) \
		if not band.is_empty() else -1
	queue_redraw()


func clear_selection() -> void:
	selection_start = -1.0
	selection_end = -1.0
	queue_redraw()


## ズーム。center_time を画面上の同じ位置に保つ。
func zoom_by(factor: float, center_time: float = -1.0) -> void:
	var lane := _lane_rect()
	var center := center_time if center_time >= 0.0 else playhead
	var center_x := _time_to_x(center)
	fit_all = false
	pixels_per_second = clampf(_pps() * factor, _fit_pps(), MAX_PPS)
	if pixels_per_second <= _fit_pps() + 0.001:
		fit_all = true
		view_start = 0.0
	else:
		view_start = center - (center_x - lane.position.x) / pixels_per_second
	_clamp_view()
	_sync_scrollbar()
	queue_redraw()


func zoom_in() -> void:
	zoom_by(1.5)


func zoom_out() -> void:
	zoom_by(1.0 / 1.5)


func show_all() -> void:
	fit_all = true
	view_start = 0.0
	_sync_scrollbar()
	queue_redraw()


func scroll_by(delta_seconds: float) -> void:
	if fit_all:
		return
	view_start = clampf(view_start + delta_seconds, 0.0, _max_view_start())
	_sync_scrollbar()
	queue_redraw()


func _lane_rect() -> Rect2:
	return Rect2(LABEL_WIDTH, RULER_HEIGHT,
		maxf(size.x - LABEL_WIDTH - 8.0, 10.0),
		TRACK_HEIGHT * _track_count())


func _track_count() -> int:
	return registry.list("track").size() if registry else 0


func _fit_pps() -> float:
	return _lane_rect().size.x / duration


func _pps() -> float:
	return _fit_pps() if fit_all else pixels_per_second


func _visible_duration() -> float:
	return _lane_rect().size.x / maxf(_pps(), 0.001)


func _max_view_start() -> float:
	return maxf(duration - _visible_duration(), 0.0)


func _clamp_view() -> void:
	if fit_all:
		view_start = 0.0
	else:
		pixels_per_second = clampf(pixels_per_second, _fit_pps(), MAX_PPS)
		view_start = clampf(view_start, 0.0, _max_view_start())


func _sync_scrollbar() -> void:
	if _scrollbar == null:
		return
	_syncing_scrollbar = true
	_scrollbar.max_value = maxf(_max_view_start(), 0.001)
	_scrollbar.page = _visible_duration()
	_scrollbar.value = view_start
	_scrollbar.visible = not fit_all and _max_view_start() > 0.001
	_syncing_scrollbar = false


func _time_to_x(t: float) -> float:
	var lane := _lane_rect()
	return lane.position.x + (t - view_start) * _pps()


func _x_to_time(x: float) -> float:
	var lane := _lane_rect()
	return clampf(view_start + (x - lane.position.x) / _pps(), 0.0, duration)


func _track_index(track_id: String) -> int:
	var tracks := registry.list("track")
	for i in range(tracks.size()):
		if str(tracks[i]["id"]) == track_id:
			return i
	return -1


func _ruler_step() -> float:
	for step in [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 30.0, 60.0,
			120.0, 300.0, 600.0]:
		if step * _pps() >= 48.0:
			return step
	return 600.0


func _draw() -> void:
	if registry == null:
		return
	var font := get_theme_default_font()
	var lane := _lane_rect()
	var lane_right := lane.position.x + lane.size.x
	var view_end := view_start + _visible_duration()
	# ルーラー（見えている範囲だけ）
	var step := _ruler_step()
	var t := floorf(view_start / step) * step
	while t <= minf(view_end, duration) + 0.001:
		var x := _time_to_x(t)
		if x >= lane.position.x - 1.0 and x <= lane_right + 1.0:
			draw_line(Vector2(x, RULER_HEIGHT - 6),
				Vector2(x, lane.position.y + lane.size.y),
				Color(1, 1, 1, 0.12))
			var label := "%ds" % int(t) if step >= 1.0 else "%.1fs" % t
			draw_string(font, Vector2(x - 10, 14), label,
				HORIZONTAL_ALIGNMENT_LEFT, 48, 11, Color(0.85, 0.85, 0.85))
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
	# 帯（レーンで切り取る）
	for band in bands:
		var idx := _track_index(str(band["track_id"]))
		if idx < 0:
			continue
		var track: Dictionary = tracks[idx]
		var color := Color.html(str(track.get("color", "#888888")))
		var x0 := _time_to_x(float(band["start"]))
		var x1 := maxf(_time_to_x(float(band["end"])), x0 + 6.0)
		if x1 < lane.position.x or x0 > lane_right:
			continue
		var y := lane.position.y + TRACK_HEIGHT * idx + 5
		var rect := Rect2(maxf(x0, lane.position.x), y,
			minf(x1, lane_right) - maxf(x0, lane.position.x),
			TRACK_HEIGHT - 10)
		draw_rect(rect, color)
		if int(band.get("event_index", -2)) == selected_event_index:
			draw_rect(rect, Color.WHITE, false, 2.0)
		var label := str(band["label"])
		if rect.size.x > 34.0 and label != "":
			draw_string(font, Vector2(rect.position.x + 4, y + 14), label,
				HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 6, 11, Color.WHITE)
	# 範囲選択
	if selection_start >= 0.0:
		var x0 := clampf(_time_to_x(minf(selection_start, selection_end)),
			lane.position.x, lane_right)
		var x1 := clampf(_time_to_x(maxf(selection_start, selection_end)),
			lane.position.x, lane_right)
		draw_rect(Rect2(x0, lane.position.y, x1 - x0, lane.size.y),
			Color(0.9, 0.49, 0.13, 0.22))
		draw_line(Vector2(x0, lane.position.y),
			Vector2(x0, lane.position.y + lane.size.y), Color(0.9, 0.49, 0.13), 2.0)
		draw_line(Vector2(x1, lane.position.y),
			Vector2(x1, lane.position.y + lane.size.y), Color(0.9, 0.49, 0.13), 2.0)
	# 再生ヘッド（見えているときだけ）
	var hx := _time_to_x(playhead)
	if hx >= lane.position.x and hx <= lane_right:
		draw_line(Vector2(hx, 0), Vector2(hx, lane.position.y + lane.size.y),
			Color(0.9, 0.3, 0.24), 2.0)
		draw_colored_polygon(PackedVector2Array([
			Vector2(hx - 6, 0), Vector2(hx + 6, 0), Vector2(hx, 9)]),
			Color(0.9, 0.3, 0.24))


func _band_at(pos: Vector2) -> Dictionary:
	var lane := _lane_rect()
	if not lane.has_point(pos):
		return {}
	# 後ろの帯（新しい/手前）を優先。重なった点イベントで古い方が
	# 選ばれてしまう旧挙動の修正（FB2）。
	for i in range(bands.size() - 1, -1, -1):
		var band: Dictionary = bands[i]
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
	_drag_start_pos = pos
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
	if absf(pos.x - _drag_start_pos.x) < CLICK_PIXELS:
		# クリック: 帯の上なら帯選択、それ以外はシーク
		var band := _band_at(pos)
		clear_selection()
		if not band.is_empty():
			set_selected_band(band)
			band_clicked.emit(band)
		else:
			set_selected_band({})
			seek_requested.emit(_x_to_time(pos.x))
	else:
		range_selected.emit(minf(selection_start, selection_end),
			maxf(selection_start, selection_end))
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_press(mb.position)
				else:
					_release(mb.position)
				accept_event()
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				# 右・中ドラッグで横パン
				_panning = mb.pressed
				_pan_start_x = mb.position.x
				_pan_start_view = view_start
				accept_event()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var dir := -1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP \
						else 1.0
					if mb.ctrl_pressed:
						zoom_by(1.2 if dir < 0.0 else 1.0 / 1.2,
							_x_to_time(mb.position.x))
					else:
						scroll_by(dir * _visible_duration() * 0.15)
				accept_event()
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
				if mb.pressed:
					var dir := -1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_LEFT \
						else 1.0
					scroll_by(dir * _visible_duration() * 0.15)
				accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _panning:
			view_start = clampf(_pan_start_view
				- (motion.position.x - _pan_start_x) / _pps(),
				0.0, _max_view_start())
			_sync_scrollbar()
			queue_redraw()
		else:
			_drag(motion.position)
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_press(touch.position)
		else:
			_release(touch.position)
		accept_event()
	elif event is InputEventScreenDrag:
		_drag((event as InputEventScreenDrag).position)
	elif event is InputEventMagnifyGesture:
		var gesture := event as InputEventMagnifyGesture
		zoom_by(gesture.factor, _x_to_time(gesture.position.x))
		accept_event()
	elif event is InputEventPanGesture:
		var pan := event as InputEventPanGesture
		scroll_by(pan.delta.x / _pps())
		accept_event()
