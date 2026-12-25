class_name DiskCanvas
extends Node2D

## エディタとプレイヤーが共有するロクロ盤面。
## 回転の正本は RokuroPhysics だけ。このノードの rotation は physics.angle の写し。
## 線の点はすべて盤面ローカル座標で保持する。マウス座標の変換は
## to_local() を1回だけ通す（旧コードの二重回転・二重追加の修正）。

signal stroke_finished(stroke: Dictionary)
signal spin_impulse_applied(delta_velocity: float)
signal scratch_began(angle: float)
signal scratch_sampled(angle: float)
signal scratch_ended(angle: float, velocity: float)
signal stroke_undone
signal stroke_redone(stroke: Dictionary)

var physics := RokuroPhysics.new()
var shape: String = "circle"
var radius: float = 250.0
var disk_color: Color = Color(0.992, 0.965, 0.89)  # 生成り色
var edge_color: Color = Color(0.902, 0.494, 0.133)  # CHRONOWEAVEオレンジ
var disk_image: Texture2D = null  # 盤面にはめ込む画像。形で切り抜かれ盤面と一緒に回る
var input_enabled: bool = true
var auto_step: bool = true  # プレイヤーは決定論的再生のため自前で進める

var pen_color: Color = Color.BLACK
var pen_size: float = 4.0
var pen_shape: String = "circle"  # circle / square / star / heart / note
var symmetry: int = 1  # 対称分割数。1=なし、2/3/4/6/8=万華鏡
var current_layer: int = 0
var layer_visible: Array[bool] = [true, true, true, true]
var sparkle: bool = false  # 回転で光る粒子
var scratch_rim_ratio: float = 0.82  # 半径のこの割合より外側を掴むとスクラッチ

var strokes: Array = []  # {points: Array[Vector2], color: Color, size: float, pen_shape: String}
var _current_points: Array = []
var _drawing: bool = false
var _scratching: bool = false
var _scratch_last_pointer_angle: float = 0.0
var _scratch_velocity: float = 0.0
var _scratch_last_time: float = 0.0
var _scratch_last_sample_time: float = 0.0
var _redo_stack: Array = []
var _particles: CPUParticles2D


const StampPen = preload("res://plugins/tool_stamp_pen.gd")
const Sparkle = preload("res://plugins/effect_sparkle.gd")


func _ready() -> void:
	_particles = CPUParticles2D.new()
	# 粒子設定は effect.sparkle プラグインが正本
	Sparkle.configure_particles(_particles, radius)
	add_child(_particles)


func _process(delta: float) -> void:
	if auto_step:
		physics.step(delta)
		rotation = physics.angle
	if _particles:
		_particles.emission_sphere_radius = radius * 0.9
		_particles.emitting = Sparkle.should_emit(sparkle, physics.angular_velocity)


func set_shape(new_shape: String) -> void:
	shape = new_shape
	queue_redraw()


func set_disk_color(color: Color) -> void:
	disk_color = color
	queue_redraw()


func set_edge_color(color: Color) -> void:
	edge_color = color
	queue_redraw()


func set_disk_image(texture: Texture2D) -> void:
	disk_image = texture
	queue_redraw()


func clear_strokes() -> void:
	strokes.clear()
	_current_points.clear()
	queue_redraw()


func add_stroke(stroke: Dictionary) -> void:
	strokes.append(stroke)
	queue_redraw()


## 対称分割で線を回転コピー展開する。記録は元の線＋symmetry数だけ持ち、
## 描画と再生の両方がここで展開する（データが膨らまない）。
static func expand_symmetry(points: Array, divisions: int) -> Array:
	if divisions <= 1:
		return [points]
	var out: Array = []
	for i in range(divisions):
		var a := TAU * float(i) / float(divisions)
		var rotated: Array = []
		for p in points:
			rotated.append((p as Vector2).rotated(a))
		out.append(rotated)
	return out


func undo_stroke() -> bool:
	if strokes.is_empty():
		return false
	_redo_stack.append(strokes.pop_back())
	queue_redraw()
	stroke_undone.emit()
	return true


func redo_stroke() -> bool:
	if _redo_stack.is_empty():
		return false
	var stroke: Dictionary = _redo_stack.pop_back()
	strokes.append(stroke)
	queue_redraw()
	stroke_redone.emit(stroke)
	return true


func apply_impulse(delta_velocity: float) -> void:
	physics.impulse(delta_velocity)
	spin_impulse_applied.emit(delta_velocity)


func _pointer_angle(pos: Vector2) -> float:
	return (pos - global_position).angle()


func _is_rim(pos: Vector2) -> bool:
	return (pos - global_position).length() >= radius * scratch_rim_ratio


func _begin_scratch(pos: Vector2) -> void:
	_scratching = true
	_scratch_last_pointer_angle = _pointer_angle(pos)
	_scratch_velocity = 0.0
	_scratch_last_time = Time.get_ticks_msec() / 1000.0
	_scratch_last_sample_time = _scratch_last_time
	physics.scratch_begin()
	scratch_began.emit(physics.angle)


func _update_scratch(pos: Vector2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var a := _pointer_angle(pos)
	var da := wrapf(a - _scratch_last_pointer_angle, -PI, PI)
	physics.scratch_set_angle(physics.angle + da)
	rotation = physics.angle
	var dt := maxf(now - _scratch_last_time, 0.001)
	# 速度は指数移動平均。離した瞬間の勢い（慣性）に使う。
	_scratch_velocity = lerpf(_scratch_velocity, da / dt, 0.45)
	_scratch_last_pointer_angle = a
	_scratch_last_time = now
	# 記録用サンプルは約60Hzに間引く（毎フレーム記録の旧バグ回避）
	if now - _scratch_last_sample_time >= 1.0 / 60.0:
		_scratch_last_sample_time = now
		scratch_sampled.emit(physics.angle)


func _end_scratch() -> void:
	_scratching = false
	var v := clampf(_scratch_velocity, -16.0, 16.0)
	physics.scratch_end(v)
	scratch_ended.emit(physics.angle, v)


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	# タッチとマウスを同じ意図（描く／スクラッチ）に寄せる
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_press(touch.position, false)
		else:
			_release()
	elif event is InputEventScreenDrag:
		_drag((event as InputEventScreenDrag).position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			apply_impulse(0.6)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			apply_impulse(-0.6)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(mb.position, false)
			else:
				_release()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			# 右ドラッグはどこを掴んでもスクラッチ
			if mb.pressed:
				_begin_scratch(mb.position)
			elif _scratching:
				_end_scratch()
	elif event is InputEventMouseMotion:
		_drag((event as InputEventMouseMotion).position)


func _press(pos: Vector2, _force_scratch: bool) -> void:
	var local := to_local(pos)
	if DiskShape.contains(shape, local, radius):
		if _is_rim(pos):
			# 縁を掴んだらDJスクラッチ
			_begin_scratch(pos)
		else:
			_drawing = true
			_current_points = [local]
			queue_redraw()


func _drag(pos: Vector2) -> void:
	if _drawing:
		var local := to_local(pos)
		if DiskShape.contains(shape, local, radius):
			if _current_points.is_empty() or (_current_points[-1] as Vector2).distance_to(local) > 2.0:
				_current_points.append(local)
				queue_redraw()
	elif _scratching:
		_update_scratch(pos)


func _release() -> void:
	if _drawing:
		_finish_stroke()
	elif _scratching:
		_end_scratch()


func _finish_stroke() -> void:
	_drawing = false
	if _current_points.size() >= 1:
		var stroke := {
			"points": _current_points.duplicate(),
			"color": pen_color,
			"size": pen_size,
			"pen_shape": pen_shape,
			"layer": current_layer,
			"symmetry": symmetry,
		}
		strokes.append(stroke)
		_redo_stack.clear()
		stroke_finished.emit(stroke)
	_current_points.clear()
	queue_redraw()


## Catmull-Rom補間。旧コードは u = t / 2.0 で u が1を超えていた。
static func smooth_points(points: Array, segments: int = 4) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.size() < 3:
		for p in points:
			out.append(p)
		return out
	for i in range(points.size() - 1):
		var p0: Vector2 = points[maxi(i - 1, 0)]
		var p1: Vector2 = points[i]
		var p2: Vector2 = points[i + 1]
		var p3: Vector2 = points[mini(i + 2, points.size() - 1)]
		for s in range(segments):
			var u := float(s) / float(segments)
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * u
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u * u
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * u * u * u))
	out.append(points[-1])
	return out


func _draw() -> void:
	var poly := DiskShape.polygon_points(shape, radius)
	draw_colored_polygon(poly, disk_color)
	if disk_image != null:
		# 画像を盤面の形で切り抜いてはめ込む。UVは盤面の外接正方形に合わせる。
		var uvs := PackedVector2Array()
		for p in poly:
			uvs.append((p / (radius * 2.0)) + Vector2(0.5, 0.5))
		draw_polygon(poly, PackedColorArray([Color.WHITE]), uvs, disk_image)
	var outline := poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, edge_color, 5.0, true)
	# 回転が見えるよう中心と目印を描く
	draw_circle(Vector2.ZERO, 4.0, Color(0.6, 0.6, 0.6))
	draw_circle(Vector2(0, -radius + 14.0), 5.0, Color(0.85, 0.45, 0.2))
	for layer in range(layer_visible.size()):
		if not layer_visible[layer]:
			continue
		for stroke in strokes:
			if int(stroke.get("layer", 0)) == layer:
				_draw_stroke(stroke)
	if _current_points.size() >= 1:
		_draw_stroke({"points": _current_points, "color": pen_color,
			"size": pen_size, "pen_shape": pen_shape,
			"layer": current_layer, "symmetry": symmetry})


func _draw_stroke(stroke: Dictionary) -> void:
	var color: Color = stroke["color"]
	var size: float = stroke["size"]
	for points in expand_symmetry(stroke["points"], int(stroke.get("symmetry", 1))):
		if points.size() == 1:
			_draw_pen_cap(points[0], str(stroke["pen_shape"]), size, color)
			continue
		draw_polyline(smooth_points(points), color, size, true)
		_draw_pen_cap(points[0], str(stroke["pen_shape"]), size, color)
		_draw_pen_cap(points[-1], str(stroke["pen_shape"]), size, color)


func _draw_pen_cap(point: Vector2, cap_shape: String, size: float, color: Color) -> void:
	# 星・ハート・音符は tool.stamp_pen プラグインが描く
	if StampPen.draw_cap(self, point, cap_shape, size, color):
		return
	match cap_shape:
		"square":
			draw_rect(Rect2(point - Vector2.ONE * size / 2.0, Vector2.ONE * size), color)
		_:
			draw_circle(point, size / 2.0, color)
