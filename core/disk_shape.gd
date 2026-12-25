class_name DiskShape
extends RefCounted

## ディスク形状の唯一の定義。描画（頂点）と内側判定の両方がここを使う。
## 旧コードは Disk.gd と LineDrawer.gd に形状描画が重複していた。

const SHAPES: Array[String] = ["circle", "triangle", "square", "pentagon", "hexagon", "star"]
const LABELS := {
	"circle": "丸形",
	"triangle": "三角形",
	"square": "四角形",
	"pentagon": "五角形",
	"hexagon": "六角形",
	"star": "星形",
}


static func polygon_points(shape: String, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	match shape:
		"circle":
			for i in range(72):
				var a := TAU * float(i) / 72.0
				points.append(Vector2(cos(a), sin(a)) * radius)
		"triangle":
			points = _regular(3, radius)
		"square":
			points = PackedVector2Array([
				Vector2(-radius, -radius), Vector2(radius, -radius),
				Vector2(radius, radius), Vector2(-radius, radius)])
		"pentagon":
			points = _regular(5, radius)
		"hexagon":
			points = _regular(6, radius)
		"star":
			for i in range(10):
				var r := radius if i % 2 == 0 else radius * 0.45
				var a := deg_to_rad(36.0 * float(i) - 90.0)
				points.append(Vector2(cos(a), sin(a)) * r)
		_:
			points = polygon_points("circle", radius)
	return points


static func _regular(sides: int, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(sides):
		var a := deg_to_rad(360.0 / float(sides) * float(i) - 90.0)
		points.append(Vector2(cos(a), sin(a)) * radius)
	return points


static func contains(shape: String, point: Vector2, radius: float) -> bool:
	if shape == "circle":
		return point.length() <= radius
	return Geometry2D.is_point_in_polygon(point, polygon_points(shape, radius))
