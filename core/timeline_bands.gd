class_name TimelineBands
extends RefCounted

## イベント列を、タイムライン画面に描く「帯」に変換する純粋関数。
## GUIなしでテストできる。トラック割り当ては PluginRegistry が正本。
##
## 帯: {"track_id", "start", "end", "label", "event_index",
##       "end_event_index", "type"}
## end_event_index は対の終了イベント（dialogue_hide等）の添字。
## 対が無い/終端まで開いている帯は -1（インスペクタで終了時刻を編集不可）。
## まとめ方:
## - scratch_begin〜scratch_end、dialogue_show〜dialogue_hide、
##   music_start〜music_stop は1帯（途中の sample は帯にしない）
## - background は次の background / 終端まで
## - それ以外は点イベントとして min_duration の長さの帯
## - 未知のイベント型は帯にしない（読み飛ばし対象）

const MIN_DURATION := 0.4


static func build(events: Array, registry: PluginRegistry,
		duration: float) -> Array:
	var bands: Array = []
	var open: Dictionary = {}  # まとめ中: キー -> 帯
	for i in range(events.size()):
		var e: Dictionary = events[i]
		var type := str(e.get("type", ""))
		var t := float(e.get("t", 0.0))
		var track := registry.track_for_event(type)
		if track.is_empty():
			continue
		match type:
			"scratch_sample":
				continue
			"scratch_begin", "dialogue_show", "music_start":
				var key := _pair_key(type)
				# 前の帯が閉じずに次が始まった場合、終了イベントは無い（-1）。
				_close(open, key, t, bands, -1)
				open[key] = _band(track, t, t, e, i)
			"scratch_end", "dialogue_hide", "music_stop":
				var key := _pair_key(type)
				if open.has(key):
					_close(open, key, maxf(t, float(open[key]["start"]) + 0.05), bands, i)
				else:
					bands.append(_band(track, t, t + MIN_DURATION, e, i))
			"background":
				_close(open, "background", t, bands, -1)
				open["background"] = _band(track, t, t, e, i)
			_:
				bands.append(_band(track, t, t + MIN_DURATION, e, i))
	for key in open.keys():
		_close(open, key, maxf(duration, float(open[key]["start"]) + MIN_DURATION),
			bands)
	bands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["start"]) < float(b["start"]))
	return bands


static func _pair_key(type: String) -> String:
	match type:
		"scratch_begin", "scratch_end":
			return "scratch"
		"dialogue_show", "dialogue_hide":
			return "dialogue"
		"music_start", "music_stop":
			return "music"
	return type


static func _band(track: Dictionary, start: float, end: float,
		event: Dictionary, index: int) -> Dictionary:
	return {
		"track_id": str(track["id"]),
		"start": start,
		"end": end,
		"label": _label(track, event),
		"event_index": index,
		# 点イベントは自分自身が終了。対の帯は _close で上書きされる。
		"end_event_index": index,
		"type": str(event.get("type", "")),
	}


static func _close(open: Dictionary, key: String, end: float,
		bands: Array, end_event_index: int = -1) -> void:
	if not open.has(key):
		return
	var band: Dictionary = open[key]
	band["end"] = maxf(end, float(band["start"]) + 0.05)
	band["end_event_index"] = end_event_index
	bands.append(band)
	open.erase(key)


## ラベルはプラグインの band_label があれば使う。なければ型名。
static func _label(track: Dictionary, event: Dictionary) -> String:
	var script_path := _script_path_for(str(track["id"]))
	if script_path != "":
		var script: GDScript = load(script_path)
		if script != null and script.has_method("band_label"):
			return str(script.band_label(event))
	return str(event.get("type", ""))


static func _script_path_for(plugin_id: String) -> String:
	for path in PluginRegistry.BUILTIN_PATHS:
		var script: GDScript = load(path)
		if script != null and script.has_method("definition"):
			if str(script.definition().get("id", "")) == plugin_id:
				return path
	return ""
