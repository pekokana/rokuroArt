extends RefCounted

## 同梱プラグイン: 盤面の形。
## 形の実体は core/disk_shape.gd（唯一の定義）。ここは登録簿への
## 宣言だけを持つ。新しい形を足すときは DiskShape に頂点定義を
## 追加し、このプラグインの settings_schema に名前を足す。


static func definition() -> Dictionary:
	return {
		"id": "shape.disk_shapes",
		"name": "盤面の形（丸・三角・四角・五角・六角・星）",
		"kind": "shape",
		"version": "1.0.0",
		"description": "盤面形状の集合",
		"event_types": ["set_shape"],
		"settings_schema": {
			"shapes": {"type": "Array", "default": DiskShape.SHAPES},
		},
	}
