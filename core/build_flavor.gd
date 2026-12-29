class_name RokuroBuild
extends RefCounted

## 書き出しプリセットのカスタムフィーチャで決まる「配布の形」。
##
## - editor_only: エディタ版（作る）。プレイヤー画面は含めない。
##   GitHub Pages で公開する編集機能だけの Web 版はこれ。
## - player_only: プレイヤー版（見る）。エディタ／タイムライン編集は含めない。
## - timeline_only: タイムライン編集だけ（改良中のお試し公開）。
##   GitHub Pages の /timeline/ に置く。エディタ／プレイヤーは含めない。
##   作品が無いときは見本タイムラインで帯編集を試せる。
## - どれも無い: 全部入り（開発・確認用）。メインメニューから選ぶ。
##
## 判定は export_presets.cfg の custom_features と対になっている。
## 設計の全体像は docs/separation-and-web.md。

const FEATURE_EDITOR_ONLY := "editor_only"
const FEATURE_PLAYER_ONLY := "player_only"
const FEATURE_TIMELINE_ONLY := "timeline_only"


static func is_editor_only() -> bool:
	return OS.has_feature(FEATURE_EDITOR_ONLY)


static func is_player_only() -> bool:
	return OS.has_feature(FEATURE_PLAYER_ONLY)


static func is_timeline_only() -> bool:
	return OS.has_feature(FEATURE_TIMELINE_ONLY)


static func is_all_in_one() -> bool:
	return not is_editor_only() and not is_player_only() \
		and not is_timeline_only()


## 起動直後に直行すべき画面。全部入りなら ""（メニューを表示）。
static func boot_scene() -> String:
	if is_editor_only():
		return "res://scenes/editor.tscn"
	if is_player_only():
		return "res://scenes/player.tscn"
	if is_timeline_only():
		return "res://scenes/timeline_editor.tscn"
	return ""
