extends RefCounted

## 同梱プラグイン: セリフトラック。
## dialogue_show〜dialogue_hide を1帯にまとめる。


static func definition() -> Dictionary:
	return {
		"id": "track.dialogue",
		"name": "セリフ",
		"kind": "track",
		"version": "1.0.0",
		"description": "物語のセリフ表示",
		"event_types": ["dialogue_show", "dialogue_hide"],
		"color": "#27ae60",
		"settings_schema": {
			"text": {"type": "String", "default": ""},
		},
	}


static func band_label(event: Dictionary) -> String:
	if str(event.get("type", "")) == "dialogue_show":
		return str(event.get("data", {}).get("text", "セリフ"))
	return "セリフを消す"
