extends Node

## 日本語フォントを確実に既定フォントへ設定する。
## Web書き出しにはOSのシステムフォントが無いため、同梱フォントを
## ThemeDBのフォールバックと既定テーマの両方へ明示的に入れる。
## project.godot の gui/theme/custom_font / custom と二重化している。
##
## あわせて画面サイズに応じた表示スケール調整を行う。
## 基準解像度 1280x760 のままスマホ縦画面（CSS幅 約390px）へ
## canvas_items + expand で縮小すると、倍率は約0.30になり
## ☰ボタン48pxが約15px、文字16pxが約5pxまで潰れてしまう。
## そこで小さい画面では content_scale_size（論理画面の基準）を
## 画面の縦横比に合わせて小さくし、倍率が約0.85〜0.9に
## なるようにする。デスクトップ（900x600以上）は従来どおり。

const FONT_PATH := "res://assets/fonts/NotoSansJP-Regular.ttf"
const DESKTOP_BASE := Vector2i(1280, 760)

func _ready() -> void:
	var font: Font = load(FONT_PATH)
	if font == null:
		push_warning("font_setup: フォントを読み込めません: " + FONT_PATH)
	else:
		ThemeDB.fallback_font = font
		var theme := ThemeDB.get_project_theme()
		if theme != null:
			theme.default_font = font
	_apply_responsive_scale()
	get_tree().root.size_changed.connect(_apply_responsive_scale)


## 実画面のCSSピクセル相当サイズ。Webではブラウザの
## innerWidth/innerHeight（devicePixelRatioで膨らまない値）を使う。
func _css_window_size() -> Vector2:
	if OS.has_feature("web"):
		# JavaScriptBridge はWeb以外に存在しないため動的に取る。
		var bridge: Object = Engine.get_singleton("JavaScriptBridge")
		if bridge != null:
			var win: Object = bridge.call("get_interface", "window")
			if win != null:
				var w := float(win.get("innerWidth"))
				var h := float(win.get("innerHeight"))
				if w > 0.0 and h > 0.0:
					return Vector2(w, h)
	var size := DisplayServer.window_get_size()
	return Vector2(size)


## CSSサイズから論理画面の基準サイズを決める。
## 倍率 = CSS幅 / 基準幅（縦画面）・CSS高 / 基準高（横画面）が
## 約0.85〜0.9になるよう基準を寄せる。
static func responsive_base_size(css: Vector2) -> Vector2i:
	if css.x >= 900.0 and css.y >= 600.0:
		return DESKTOP_BASE
	if css.x < css.y:
		# 縦画面（スマホ縦・タブレット縦）
		var w := clampf(css.x / 0.9, 400.0, 620.0)
		return Vector2i(roundi(w), roundi(w * css.y / css.x))
	# 横画面で高さが足りない場合（スマホ横）
	var h := clampf(css.y / 0.9, 460.0, 760.0)
	return Vector2i(roundi(h * css.x / css.y), roundi(h))


func _apply_responsive_scale() -> void:
	var css := _css_window_size()
	if css.x <= 0.0 or css.y <= 0.0:
		return
	var base := responsive_base_size(css)
	var root := get_tree().root
	# 同じ値なら触らない（size_changed の再帰防止）。
	if absi(root.content_scale_size.x - base.x) > 2 \
			or absi(root.content_scale_size.y - base.y) > 2:
		root.content_scale_size = base
