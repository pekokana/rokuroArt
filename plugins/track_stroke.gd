extends RefCounted

## 同梱プラグイン: 描画トラック。
## stroke / redo_stroke / undo_stroke / clear をタイムライン画面の
## 「描画」トラックに帯として出す。


static func definition() -> Dictionary:
	return {
		"id": "track.stroke",
		"name": "描画",
		"kind": "track",
		"version": "1.0.0",
		"description": "盤面に描いた線（レイヤー・対称分割つき）",
		"event_types": ["stroke", "redo_stroke", "undo_stroke", "clear"],
		"color": "#c0392b",
		"settings_schema": {
			"layer": {"type": "int", "default": 0, "description": "レイヤー番号 0〜3"},
			"symmetry": {"type": "int", "default": 1, "description": "対称分割数"},
		},
	}


## 帯のラベル。data から短い説明を作る。
static func band_label(event: Dictionary) -> String:
	match str(event.get("type", "")):
		"clear":
			return "全部消す"
		"undo_stroke":
			return "取り消し"
		_:
			var data: Dictionary = event.get("data", {})
			var sym := int(data.get("symmetry", 1))
			return "線（%d分割）" % sym if sym > 1 else "線"
