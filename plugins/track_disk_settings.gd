extends RefCounted

## 同梱プラグイン: 盤面設定トラック。
## 形・盤面の色・縁の色・はめ込み画像・初期状態（init）を出す。


static func definition() -> Dictionary:
	return {
		"id": "track.disk_settings",
		"name": "盤面設定",
		"kind": "track",
		"version": "1.0.0",
		"description": "盤面の形・色・縁・はめ込み画像",
		"event_types": ["init", "set_shape", "set_disk_color",
			"set_edge_color", "disk_image"],
		"color": "#e67e22",
		"settings_schema": {
			"shape": {"type": "String", "default": "circle"},
			"disk_color": {"type": "String", "default": "#fdf6e3ff"},
			"edge_color": {"type": "String", "default": "#e67e22ff"},
		},
	}


static func band_label(event: Dictionary) -> String:
	match str(event.get("type", "")):
		"init":
			return "初期状態"
		"set_shape":
			return "形変更"
		"set_disk_color":
			return "盤面の色"
		"set_edge_color":
			return "縁の色"
		"disk_image":
			var asset := str(event.get("data", {}).get("asset", ""))
			return "画像はめ込み" if asset != "" else "画像を外す"
		_:
			return "盤面設定"
