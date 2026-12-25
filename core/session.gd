class_name RokuroSession
extends RefCounted

## 画面遷移（エディタ⇔タイムライン画面）で作品状態を受け渡す置き場。
## シーンを変えるとノードは消えるので、静的変数に預ける。
## パック形式そのもの（manifest/timeline/assets）で持つ。

static var manifest: Dictionary = {}
static var timeline: Dictionary = {}
static var assets: Dictionary = {}
static var has_work: bool = false


static func store(p_manifest: Dictionary, p_timeline: Dictionary,
		p_assets: Dictionary) -> void:
	manifest = p_manifest.duplicate(true)
	timeline = p_timeline.duplicate(true)
	assets = p_assets.duplicate()
	has_work = true


static func clear() -> void:
	manifest = {}
	timeline = {}
	assets = {}
	has_work = false
