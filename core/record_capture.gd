class_name RecordCapture
extends RefCounted

## 記録開始〜記録終了の間に画面フレームを溜める入れ物。
## エディタは記録中 fps ごとに1枚 add_frame し、終了後に
## そのまま GIF / 連番PNG へ書き出す（タイムライン再生し直し不要）。

var fps: float = 10.0
var frames: Array = []  # Array[Image]
var recording: bool = false
var started_msec: int = 0
var stopped_msec: int = 0
var _next_capture_sec: float = 0.0


func start(now_msec: int, capture_fps: float = 10.0) -> void:
	fps = clampf(capture_fps, 1.0, 30.0)
	frames.clear()
	recording = true
	started_msec = now_msec
	stopped_msec = 0
	_next_capture_sec = 0.0


func stop(now_msec: int) -> void:
	recording = false
	stopped_msec = now_msec


func discard() -> void:
	frames.clear()
	recording = false
	started_msec = 0
	stopped_msec = 0
	_next_capture_sec = 0.0


func elapsed_sec(now_msec: int) -> float:
	if started_msec == 0:
		return 0.0
	var end := now_msec if recording else stopped_msec
	return maxf(float(end - started_msec) / 1000.0, 0.0)


## 今の経過時刻で次の1枚を撮るべきか。撮ったら mark_captured を呼ぶ。
func should_capture(now_msec: int) -> bool:
	return recording and elapsed_sec(now_msec) >= _next_capture_sec


func mark_captured() -> void:
	_next_capture_sec += 1.0 / fps


func add_frame(image: Image) -> void:
	if image != null:
		frames.append(image)


func frame_count() -> int:
	return frames.size()


func has_segment() -> bool:
	return not recording and not frames.is_empty()


func segment_duration_sec() -> float:
	return float(frames.size()) / fps if fps > 0.0 else 0.0


func delay_cs() -> int:
	return maxi(int(round(100.0 / fps)), 2)


## 盤面中心と半径から、記録フレームの切り取り範囲（正方形）を返す。
## UIを隠さずに撮って盤面だけ切り取るための計算（ちらつき防止）。
## 画像の外にはみ出す分は切り詰める。
static func crop_rect(center: Vector2, radius: float,
		image_size: Vector2, margin: float = 16.0) -> Rect2i:
	var half := radius + margin
	var x0 := clampi(int(floor(center.x - half)), 0, int(image_size.x))
	var y0 := clampi(int(floor(center.y - half)), 0, int(image_size.y))
	var x1 := clampi(int(ceil(center.x + half)), 0, int(image_size.x))
	var y1 := clampi(int(ceil(center.y + half)), 0, int(image_size.y))
	return Rect2i(x0, y0, maxi(x1 - x0, 0), maxi(y1 - y0, 0))
