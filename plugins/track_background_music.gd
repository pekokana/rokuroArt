extends RefCounted

## 同梱プラグイン: 背景・音楽トラック。
## background は次の background まで、music_start〜music_stop を帯にする。


static func definition() -> Dictionary:
	return {
		"id": "track.background_music",
		"name": "背景・音楽",
		"kind": "track",
		"version": "1.0.0",
		"description": "背景画像とBGM",
		"event_types": ["background", "music_start", "music_stop"],
		"color": "#8e44ad",
		"settings_schema": {
			"asset": {"type": "String", "default": "",
				"description": "assets/ 内のファイル名"},
		},
	}


static func band_label(event: Dictionary) -> String:
	var asset := str(event.get("data", {}).get("asset", ""))
	match str(event.get("type", "")):
		"background":
			return "背景 " + asset
		"music_start":
			return "音楽 " + asset
		_:
			return "音楽停止"
