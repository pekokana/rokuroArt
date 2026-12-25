class_name RokuroPack
extends RefCounted

## .rokuro パック = zip。
##   manifest.json  題名・作者・設定・アセット一覧
##   timeline.json  RokuroTimeline.to_dict()
##   assets/<名前>  背景画像・音声などのバイト列
## 詳細は docs/pack-format.md。

const FORMAT := "rokuro-pack"
const FORMAT_VERSION := 1


static func save_pack(path: String, manifest: Dictionary, timeline: Dictionary,
		assets: Dictionary) -> Error:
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
