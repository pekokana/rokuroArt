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
static func paste(events: Array, clipboard: Array, at: float) -> Array:
	if clipboard.is_empty():
		return _sorted(events)
	var length := 0.0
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
