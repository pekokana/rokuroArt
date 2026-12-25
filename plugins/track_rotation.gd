extends RefCounted

## 同梱プラグイン: 回転トラック。
## 勢い（spin_impulse）・物理設定（set_physics）・DJスクラッチを
## 「回転」トラックに出す。スクラッチは begin〜end を1帯にまとめる
## （帯生成は core/timeline_bands.gd）。


static func definition() -> Dictionary:
	return {
		"id": "track.rotation",
		"name": "回転",
		"kind": "track",
		"version": "1.0.0",
		"description": "勢い・減衰設定・DJスクラッチ",
		"event_types": ["spin_impulse", "set_physics",
			"scratch_begin", "scratch_sample", "scratch_end"],
		"color": "#2980b9",
		"settings_schema": {
			"mode": {"type": "String", "default": "friction",
				"description": "friction/linear/none/target"},
			"decay": {"type": "float", "default": 0.35},
		},
	}


static func band_label(event: Dictionary) -> String:
	match str(event.get("type", "")):
		"spin_impulse":
			return "勢い"
		"set_physics":
			return "回転設定"
		"scratch_begin":
			return "スクラッチ"
		_:
			return "回転"
