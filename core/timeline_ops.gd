class_name TimelineOps
extends RefCounted

## タイムライン編集の純粋操作。GUIなしでテストできるよう、
## イベント配列（DictionaryのArray）だけを受け取って新しい配列を返す。
## 時刻は秒。範囲は [start, end) の半開区間。
## init イベント（t=0 の初期状態）は範囲操作の対象から守る。


static func _sorted(events: Array) -> Array:
	var out := events.duplicate(true)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["t"]) < float(b["t"]))
	return out


## 範囲内のイベントを、範囲開始を0に詰めたコピーとして返す。
static func copy_range(events: Array, start: float, end: float) -> Array:
	var out: Array = []
	for e in events:
		var t := float(e["t"])
		if t >= start and t < end and str(e["type"]) != "init":
			var copy: Dictionary = e.duplicate(true)
			copy["t"] = snappedf(t - start, 0.001)
			out.append(copy)
	return _sorted(out)


## 範囲内のイベントを削除し、後ろのイベントを範囲の長さだけ前に詰める。
static func cut_range(events: Array, start: float, end: float) -> Array:
	var length := maxf(end - start, 0.0)
	var out: Array = []
	for e in events:
		var t := float(e["t"])
		if str(e["type"]) == "init":
			out.append(e.duplicate(true))
		elif t >= start and t < end:
			continue
		elif t >= end:
			var copy: Dictionary = e.duplicate(true)
			copy["t"] = snappedf(t - length, 0.001)
			out.append(copy)
		else:
			out.append(e.duplicate(true))
	return _sorted(out)


## 範囲内のイベントだけ削除する（後ろは詰めない＝空白が残る）。
static func delete_range(events: Array, start: float, end: float) -> Array:
	var out: Array = []
	for e in events:
		var t := float(e["t"])
		if str(e["type"]) != "init" and t >= start and t < end:
			continue
		out.append(e.duplicate(true))
	return _sorted(out)


## clipboard（copy_range の戻り値）を at の位置に挿入する。
## at 以降の既存イベントは挿入分の長さだけ後ろへずらす（上書きしない）。
## length はコピー元範囲の長さ。省略時は clipboard の最大時刻から推定するが、
## 範囲末尾に空白があると推定が短くなり、既存イベントと貼り付け分が
## 入り交じる（2026-12-26 FB2で発見）。呼び出し側は範囲長を渡すこと。
static func paste(events: Array, clipboard: Array, at: float,
		length: float = -1.0) -> Array:
	if clipboard.is_empty():
		return _sorted(events)
	if length < 0.0:
		length = 0.0
		for e in clipboard:
			length = maxf(length, float(e["t"]))
		length += 0.001
	var out: Array = []
	for e in events:
		var t := float(e["t"])
		if str(e["type"]) != "init" and t >= at:
			var copy: Dictionary = e.duplicate(true)
			copy["t"] = snappedf(t + length, 0.001)
			out.append(copy)
		else:
			out.append(e.duplicate(true))
	for e in clipboard:
		var copy: Dictionary = e.duplicate(true)
		copy["t"] = snappedf(at + float(e["t"]), 0.001)
		out.append(copy)
	return _sorted(out)


## 範囲内のイベントを delta 秒だけずらす（0未満にはしない）。
static func shift_range(events: Array, start: float, end: float,
		delta: float) -> Array:
	var out: Array = []
	for e in events:
		var t := float(e["t"])
		if str(e["type"]) != "init" and t >= start and t < end:
			var copy: Dictionary = e.duplicate(true)
			copy["t"] = snappedf(maxf(t + delta, 0.0), 0.001)
			out.append(copy)
		else:
			out.append(e.duplicate(true))
	return _sorted(out)


## 時刻 t にイベントを1件挿入する（オーバーダビング用）。
static func insert_event(events: Array, event: Dictionary) -> Array:
	var out := events.duplicate(true)
	out.append(event.duplicate(true))
	return _sorted(out)


## インスペクタ編集（FB1）: 帯1件の開始/終了時刻と data を差し替える。
## end_event_index が開始と別（対の帯）なら終了イベントも動かし、
## スクラッチ帯では間の scratch_sample を新しい区間へ比例配分する。
## init の開始時刻は 0 に固定（初期状態のため）。
## 戻り値 {"ok": bool, "error": String, "events": Array}
static func edit_band(events: Array, event_index: int, end_event_index: int,
		new_start: float, new_end: float, new_data: Dictionary) -> Dictionary:
	if event_index < 0 or event_index >= events.size():
		return {"ok": false, "error": "項目が見つかりません", "events": events}
	var out := events.duplicate(true)
	var event: Dictionary = out[event_index]
	var type := str(event.get("type", ""))
	var old_start := float(event["t"])
	if type == "init":
		new_start = 0.0
	new_start = snappedf(maxf(new_start, 0.0), 0.001)
	var paired := end_event_index >= 0 and end_event_index != event_index \
		and end_event_index < out.size()
	var old_end := old_start
	if paired:
		old_end = float(out[end_event_index]["t"])
		if new_end <= new_start + 0.049:
			return {"ok": false, "error": "終了時刻は開始より後ろにしてください",
				"events": events}
		out[end_event_index]["t"] = snappedf(new_end, 0.001)
	event["t"] = new_start
	if not new_data.is_empty():
		var data: Dictionary = event.get("data", {}).duplicate(true)
		for key in new_data.keys():
			data[key] = new_data[key]
		event["data"] = data
	if type == "scratch_begin" and paired and old_end > old_start:
		for i in range(out.size()):
			if i == event_index or i == end_event_index:
				continue
			var sample: Dictionary = out[i]
			if str(sample.get("type", "")) != "scratch_sample":
				continue
			var t := float(sample["t"])
			if t > old_start and t < old_end:
				var ratio := (t - old_start) / (old_end - old_start)
				sample["t"] = snappedf(new_start + ratio * (new_end - new_start),
					0.001)
	return {"ok": true, "error": "", "events": _sorted(out)}


## インスペクタの「この項目を削除」。対の帯は終了イベントも、
## スクラッチ帯は間の sample も一緒に消す。init は消せない。
static func delete_band(events: Array, event_index: int,
		end_event_index: int) -> Dictionary:
	if event_index < 0 or event_index >= events.size():
		return {"ok": false, "error": "項目が見つかりません", "events": events}
	var event: Dictionary = events[event_index]
	if str(event.get("type", "")) == "init":
		return {"ok": false, "error": "初期状態（init）は削除できません",
			"events": events}
	var drop := {event_index: true}
	var paired := end_event_index >= 0 and end_event_index != event_index \
		and end_event_index < events.size()
	if paired:
		drop[end_event_index] = true
		if str(event.get("type", "")) == "scratch_begin":
			var start := float(event["t"])
			var end := float(events[end_event_index]["t"])
			for i in range(events.size()):
				var t := float(events[i]["t"])
				if str(events[i].get("type", "")) == "scratch_sample" \
						and t > start and t < end:
					drop[i] = true
	var out: Array = []
	for i in range(events.size()):
		if not drop.has(i):
			out.append(events[i].duplicate(true))
	return {"ok": true, "error": "", "events": _sorted(out)}
