extends RefCounted

## 同梱プラグイン（サンプル）: スタンプペン道具。
## 線の端に星・ハート・音符のスタンプを押す。
## 描画は DiskCanvas._draw_pen_cap から hooks 経由で呼ばれる。
## 道具プラグインの最小例として、この形を真似すれば新しいペンが作れる。


static func definition() -> Dictionary:
	return {
		"id": "tool.stamp_pen",
		"name": "スタンプペン",
		"kind": "tool",
		"version": "1.0.0",
		"description": "星・ハート・音符のスタンプペン先",
		"event_types": [],
		"settings_schema": {
			"pen_shape": {"type": "String", "default": "star",
				"description": "star / heart / note"},
		},
		"hooks": {"draw_cap": draw_cap},
	}


## canvas は DiskCanvas（CanvasItem）。draw_* は CanvasItem のメソッド。
static func draw_cap(canvas: CanvasItem, point: Vector2, cap_shape: String,
		size: float, color: Color) -> bool:
	match cap_shape:
		"star":
			var pts := PackedVector2Array()
			for p in DiskShape.polygon_points("star", size * 0.9):
				pts.append(p + point)
			canvas.draw_colored_polygon(pts, color)
			return true
		"heart":
			var s := size * 0.55
			canvas.draw_circle(point + Vector2(-s * 0.55, -s * 0.25), s * 0.62, color)
			canvas.draw_circle(point + Vector2(s * 0.55, -s * 0.25), s * 0.62, color)
			canvas.draw_colored_polygon(PackedVector2Array([
				point + Vector2(-s * 1.1, -s * 0.1),
				point + Vector2(s * 1.1, -s * 0.1),
				point + Vector2(0, s * 1.25)]), color)
			return true
		"note":
			var s := size * 0.55
			canvas.draw_circle(point + Vector2(-s * 0.4, s * 0.7), s * 0.62, color)
			canvas.draw_rect(Rect2(point + Vector2(s * 0.05, -s * 1.3),
				Vector2(size * 0.16, s * 2.0)), color)
			canvas.draw_colored_polygon(PackedVector2Array([
				point + Vector2(s * 0.05, -s * 1.3),
				point + Vector2(s * 1.05, -s * 0.95),
				point + Vector2(s * 1.05, -s * 0.25),
				point + Vector2(s * 0.05, -s * 0.6)]), color)
			return true
	return false
