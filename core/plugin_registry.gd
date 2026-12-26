class_name PluginRegistry
extends RefCounted

## アプリ内プラグインの登録簿。
##
## プラグイン定義（Dictionary）の契約:
##   id: String          一意なID（例 "track.stroke"）。パックの
##                       required_plugins にはこのIDだけが入る。
##   name: String        表示名
##   kind: String        "track" / "tool" / "effect" / "shape"
##   version: String     プラグイン版（任意）
##   description: String 説明（任意）
##   event_types: Array[String]  このプラグインが扱うタイムライン
##                       イベント型。track は必須、それ以外は任意。
##   settings_schema: Dictionary 設定項目の説明（任意）。
##                       {項目名: {"type": "float", "default": 0.0, ...}}
##   color: String       トラック帯の色 "#rrggbb"（track のみ任意）
##   hooks: Dictionary   Callable の辞書（任意）。例:
##                       {"apply": func(ctx, event): ..., 
##                        "draw_cap": func(canvas, point, ...): ...}
##                       Callable はJSONに入らないので、パックへは
##                       id だけを記録し、再生側で登録簿から引く。
##
## 新しいトラック・道具・エフェクト・形は、本体を書き換えずに
## plugins/ に1ファイル置いて register するだけで足せる。
## 書き方は docs/plugin-guide.md。

const KINDS: Array[String] = ["track", "tool", "effect", "shape"]

## 同梱プラグイン。ここに1行足すだけで有効化される。
const BUILTIN_PATHS: Array[String] = [
	"res://plugins/track_stroke.gd",
	"res://plugins/track_rotation.gd",
	"res://plugins/track_dialogue.gd",
	"res://plugins/track_background_music.gd",
	"res://plugins/track_disk_settings.gd",
	"res://plugins/tool_stamp_pen.gd",
	"res://plugins/effect_sparkle.gd",
	"res://plugins/shape_disk_shapes.gd",
]

var _plugins: Dictionary = {}  # id -> 定義Dictionary
var _order: Array[String] = []  # 登録順（トラック表示順に使う）
var _enabled: Dictionary = {}  # id -> bool（エディタでの有効/無効）

## 基盤プラグイン。無効にすると描く・回す・盤面設定自体が壊れるので常時有効。
const CORE_IDS: Array[String] = ["track.stroke", "track.rotation",
	"track.disk_settings"]


## 同梱プラグインを全部登録した登録簿を作る。
static func create_default() -> PluginRegistry:
	var registry := PluginRegistry.new()
	for path in BUILTIN_PATHS:
		var script: GDScript = load(path)
		if script != null and script.has_method("definition"):
			registry.register(script.definition())
	return registry


## 定義を検証して登録する。失敗したら理由文字列、成功なら ""。
func register(definition: Dictionary) -> String:
	var id := str(definition.get("id", ""))
	if id == "":
		return "id がありません"
	if _plugins.has(id):
		return "id が重複しています: " + id
	var kind := str(definition.get("kind", ""))
	if kind not in KINDS:
		return "kind が不正です: " + kind
	if str(definition.get("name", "")) == "":
		return "name がありません: " + id
	if kind == "track" and (definition.get("event_types", []) as Array).is_empty():
		return "track には event_types が必要です: " + id
	_plugins[id] = definition.duplicate()
	_order.append(id)
	_enabled[id] = true
	return ""


func unregister(id: String) -> bool:
	if not _plugins.has(id):
		return false
	_plugins.erase(id)
	_order.erase(id)
	_enabled.erase(id)
	return true


func has(id: String) -> bool:
	return _plugins.has(id)


func get_plugin(id: String) -> Dictionary:
	return _plugins.get(id, {})


## kind で絞った定義一覧（登録順）。kind="" なら全部。
func list(kind: String = "") -> Array:
	var out: Array = []
	for id in _order:
		var def: Dictionary = _plugins[id]
		if kind == "" or str(def.get("kind", "")) == kind:
			out.append(def)
	return out


func ids(kind: String = "") -> Array:
	var out: Array = []
	for def in list(kind):
		out.append(str(def["id"]))
	return out


## イベント型を扱う track プラグイン定義。なければ {}。
func track_for_event(event_type: String) -> Dictionary:
	for def in list("track"):
		if event_type in (def.get("event_types", []) as Array):
			return def
	return {}


## 登録済みプラグインが扱えるイベント型の集合。
func known_event_types() -> Array:
	var out: Array = []
	for def in list():
		for t in def.get("event_types", []):
			if str(t) not in out:
				out.append(str(t))
	return out


## イベント列から、この作品の再生に必要なプラグインIDを集める。
## - イベント型に対応する track
## - スタンプペン（heart/note/star）を使った stroke なら tool.stamp_pen
## 未知のイベント型は集めない（再生側で読み飛ばす）。
func required_for_events(events: Array) -> Array:
	var out: Array = []
	for e in events:
		var type := str(e.get("type", ""))
		var track := track_for_event(type)
		if not track.is_empty() and str(track["id"]) not in out:
			out.append(str(track["id"]))
		if type in ["stroke", "redo_stroke"]:
			var pen := str(e.get("data", {}).get("pen_shape", "circle"))
			if pen in ["heart", "note", "star"] and has("tool.stamp_pen") \
					and "tool.stamp_pen" not in out:
				out.append("tool.stamp_pen")
	out.sort()
	return out


## required のうち、この登録簿に無いID（不足プラグイン）。
func missing(required: Array) -> Array:
	var out: Array = []
	for id in required:
		if not has(str(id)) and str(id) not in out:
			out.append(str(id))
	return out


## イベント列のうち、どのプラグインも扱えないイベント型。
## 再生側はこれを読み飛ばして通知する（落とさない）。
func unknown_event_types(events: Array) -> Array:
	var known := known_event_types()
	var out: Array = []
	for e in events:
		var type := str(e.get("type", ""))
		if type != "" and type not in known and type not in out:
			out.append(type)
	return out


## 基盤プラグインか（常時有効・トグル不可）。
func is_core(id: String) -> bool:
	return id in CORE_IDS


## 有効/無効を設定する。基盤プラグインは無効にできない。
func set_enabled(id: String, on: bool) -> void:
	if not _plugins.has(id):
		return
	_enabled[id] = true if is_core(id) else on


func is_enabled(id: String) -> bool:
	return bool(_enabled.get(id, true))


## 設定として保存できる形 {id: bool}。user:// 設定とパック manifest の
## settings.plugins に入れる。
func settings_dict() -> Dictionary:
	var out := {}
	for id in _order:
		out[id] = is_enabled(id)
	return out


## 保存した設定を反映する。未知IDは無視、基盤は常時有効に戻る。
func apply_settings(settings: Dictionary) -> void:
	for id in settings.keys():
		set_enabled(str(id), bool(settings[id]))
