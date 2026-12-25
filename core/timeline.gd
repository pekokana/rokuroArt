class_name RokuroTimeline
extends RefCounted

## タイムライン記録。イベントは JSON にそのまま入る素の型だけを使う。
## 座標は [x, y] 配列、色は "#rrggbbaa" 文字列。Vector2/Color は入れない。
## イベント形式: {"t": 秒(float), "type": 文字列, "data": {...}}
## type: init / stroke / spin_impulse / set_physics / set_shape / clear /
##       set_disk_color / set_edge_color / disk_image /
##       dialogue_show / dialogue_hide / background / music_start / music_stop
## set_disk_color / set_edge_color の data: {"color": "#rrggbbaa"}
## disk_image の data: {"asset": "ファイル名"}（外すときは ""）
## scratch_begin data: {"angle": 開始角度} / scratch_sample {"angle": 角度} /
##   scratch_end {"angle": 角度, "velocity": 離した瞬間の角速度}
##   スクラッチは角度サンプル列で記録する。速度の積分に頼らないので
##   再生が決定論的になる（サンプル間は線形補間）。
## stroke data 追加: "layer": int, "symmetry": int（対称分割数、1=なし）
## undo_stroke / redo_stroke: 直前の線を取り消す/戻す
##   redo_stroke の data は stroke と同じ形式。

var events: Array = []


func add(type: String, t: float, data: Dictionary = {}) -> void:
	events.append({"t": snappedf(t, 0.001), "type": type, "data": data})
	# オーバーダビング（再生中の追記）でも時刻順を保つ
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["t"]) < float(b["t"]))


func clear() -> void:
	events.clear()


func duration() -> float:
	var d := 0.0
	for e in events:
		d = maxf(d, float(e.get("t", 0.0)))
	return d


func to_dict() -> Dictionary:
	return {"format": "rokuro-timeline", "format_version": 1, "events": events}


func load_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != "rokuro-timeline":
		return false
	var raw: Array = d.get("events", [])
	events.clear()
	for e in raw:
		if e is Dictionary and e.has("t") and e.has("type"):
			events.append(e)
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["t"]) < float(b["t"]))
	return true


static func points_to_json(points: Array) -> Array:
	var out: Array = []
	for p in points:
		var v: Vector2 = p
		out.append([snappedf(v.x, 0.1), snappedf(v.y, 0.1)])
	return out


static func points_from_json(raw: Array) -> Array:
	var out: Array = []
	for pair in raw:
		if pair is Array and pair.size() >= 2:
			out.append(Vector2(float(pair[0]), float(pair[1])))
	return out


static func color_to_json(c: Color) -> String:
	return "#" + c.to_html(true)


static func color_from_json(s: String) -> Color:
	return Color.html(s) if Color.html_is_valid(s) else Color.BLACK
