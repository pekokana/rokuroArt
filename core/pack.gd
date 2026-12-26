class_name RokuroPack
extends RefCounted

## .rokuro パック = zip。
##   manifest.json  題名・作者・設定・アセット一覧
##   timeline.json  RokuroTimeline.to_dict()
##   assets/<名前>  背景画像・音声などのバイト列
## 詳細は docs/pack-format.md。

const FORMAT := "rokuro-pack"
const FORMAT_VERSION := 1
## 既定の保存先（FB3）。res:// はエクスポート版では読み取り専用なので
## 書き込み先にしない。user:// はOSごとのアプリ用フォルダ。
const DEFAULT_DIR := "user://packs"
const RECORDINGS_DIR := "user://recordings"


## 題名から安全なファイル名を作る（パス区切り等を除去）。
static func sanitize_filename(title: String) -> String:
	var name := title.strip_edges()
	for bad in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		name = name.replace(bad, "_")
	name = name.trim_suffix(".rokuro").strip_edges()
	return name if name != "" else "rokuro-pack"


## user://packs/<題名>.rokuro。同名があれば連番を付けて上書きを避ける。
static func default_pack_path(title: String) -> String:
	DirAccess.make_dir_recursive_absolute(DEFAULT_DIR)
	var base := DEFAULT_DIR + "/" + sanitize_filename(title)
	var path := base + ".rokuro"
	var n := 2
	while FileAccess.file_exists(path):
		path = "%s_%d.rokuro" % [base, n]
		n += 1
	return path


## 書き込み可能か。res:// は常に不可（エクスポート版で書けない）。
static func is_writable_path(path: String) -> bool:
	return path != "" and not path.begins_with("res://")


static func save_pack(path: String, manifest: Dictionary, timeline: Dictionary,
		assets: Dictionary) -> Error:
	if not is_writable_path(path):
		push_warning("res:// へは保存できません: " + path)
		return ERR_FILE_CANT_WRITE
	var parent := path.get_base_dir()
	if parent != "":
		DirAccess.make_dir_recursive_absolute(parent)
	manifest = manifest.duplicate(true)
	manifest["format"] = FORMAT
	manifest["format_version"] = FORMAT_VERSION
	manifest["assets"] = assets.keys()
	var zip := ZIPPacker.new()
	var err := zip.open(path)
	if err != OK:
		return err
	zip.start_file("manifest.json")
	zip.write_file(JSON.stringify(manifest, "  ").to_utf8_buffer())
	zip.close_file()
	zip.start_file("timeline.json")
	zip.write_file(JSON.stringify(timeline, "  ").to_utf8_buffer())
	zip.close_file()
	for name in assets.keys():
		zip.start_file("assets/" + str(name))
		zip.write_file(assets[name])
		zip.close_file()
	zip.close()
	return OK


## 戻り値: {"ok": bool, "error": String, "manifest": Dictionary,
##          "timeline": Dictionary, "assets": {名前: PackedByteArray}}
static func load_pack(path: String) -> Dictionary:
	var result := {"ok": false, "error": "", "manifest": {}, "timeline": {}, "assets": {}}
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		result["error"] = "パックを開けませんでした: " + path
		return result
	var files := zip.get_files()
	if "manifest.json" not in files or "timeline.json" not in files:
		result["error"] = "manifest.json / timeline.json がありません"
		zip.close()
		return result
	var manifest: Variant = JSON.parse_string(zip.read_file("manifest.json").get_string_from_utf8())
	var timeline: Variant = JSON.parse_string(zip.read_file("timeline.json").get_string_from_utf8())
	if not (manifest is Dictionary) or not (timeline is Dictionary):
		result["error"] = "JSONの解析に失敗しました"
		zip.close()
		return result
	if str(manifest.get("format", "")) != FORMAT:
		result["error"] = "rokuroパックではありません"
		zip.close()
		return result
	var assets := {}
	for f in files:
		if f.begins_with("assets/") and not f.ends_with("/"):
			assets[f.trim_prefix("assets/")] = zip.read_file(f)
	zip.close()
	result["ok"] = true
	result["manifest"] = manifest
	result["timeline"] = timeline
	result["assets"] = assets
	return result


## .rokuro（zip）と .json（タイムライン単体 / manifest+timeline 形式）の両方を開く。
## プレイヤーの読み込みボタン用。戻り値は load_pack と同じ形。
static func load_any(path: String) -> Dictionary:
	if path.to_lower().ends_with(".json"):
		return load_json(path)
	return load_pack(path)


static func load_json(path: String) -> Dictionary:
	var result := {"ok": false, "error": "", "manifest": {}, "timeline": {}, "assets": {}}
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		result["error"] = "ファイルを開けませんでした: " + path
		return result
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		result["error"] = "JSONの解析に失敗しました"
		return result
	if parsed.has("timeline"):
		result["manifest"] = parsed.get("manifest", {})
		result["timeline"] = parsed["timeline"]
	elif parsed.has("events"):
		# タイムライン単体JSON。題名はファイル名から付ける。
		result["manifest"] = {"title": path.get_file().get_basename(), "author": ""}
		result["timeline"] = parsed
	else:
		result["error"] = "タイムラインJSONではありません（events がありません）"
		return result
	result["ok"] = true
	return result


## user:// 配下に保存されたパック（.rokuro / .json）を再帰的に探す。
## プレイヤーの「保存済みパック」一覧用。パス文字列の配列を返す。
static func list_packs(root: String = "user://") -> Array:
	var found: Array = []
	_scan_packs(root, found)
	found.sort()
	return found


static func _scan_packs(dir_path: String, found: Array) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full := dir_path.path_join(name)
			if dir.current_is_dir():
				_scan_packs(full, found)
			elif name.to_lower().ends_with(".rokuro") or name.to_lower().ends_with(".json"):
				found.append(full)
		name = dir.get_next()
	dir.list_dir_end()
