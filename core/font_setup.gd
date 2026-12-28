extends Node

## 日本語フォントを確実に既定フォントへ設定する。
## Web書き出しにはOSのシステムフォントが無いため、同梱フォントを
## ThemeDBのフォールバックと既定テーマの両方へ明示的に入れる。
## project.godot の gui/theme/custom_font / custom と二重化している。

const FONT_PATH := "res://assets/fonts/NotoSansJP-Regular.ttf"

func _ready() -> void:
	var font: Font = load(FONT_PATH)
	if font == null:
		push_warning("font_setup: フォントを読み込めません: " + FONT_PATH)
		return
	ThemeDB.fallback_font = font
	var theme := ThemeDB.get_project_theme()
	if theme != null:
		theme.default_font = font
