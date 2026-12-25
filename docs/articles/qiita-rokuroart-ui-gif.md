# Godotアプリのメニューが透けて重なる問題を直し、タブ化とGIF書き出しを足した話

回る盤面に描いて、音楽とセリフで物語にするアプリ「ロクロアート」を
Godot 4で作っています。実機で触ってもらったところ、UIまわりで
3つの指摘と要望が出ました。その修正記録です。

## 指摘1: メニューの文字が全面で重なって見える

☰ボタンで開閉する設定パネル（オーバーレイ表示）で、パネルの背景が
半透明だったため、後ろにある盤面やラベルの文字が透けて、パネル内の
文字と重なって非常に読みにくくなっていました。

対策はシンプルで、パネルに不透明な背景スタイルを明示し、最前面に置くこと。

```gdscript
var panel_style := StyleBoxFlat.new()
panel_style.bg_color = Color(0.09, 0.09, 0.13, 1.0)  # アルファ1.0で不透明
panel_style.border_color = Color(0.9, 0.5, 0.13, 1.0)
panel_style.set_border_width_all(2)
panel_style.set_corner_radius_all(10)
panel.add_theme_stylebox_override("panel", panel_style)
panel.z_index = 50
panel.clip_contents = true
```

Godotの `PanelContainer` はテーマ次第で背景が薄くなります。
「オーバーレイにするなら背景は自分で不透明を保証する」が教訓でした。
☰ボタン自体はパネルよりさらに前面（z_index 60）に置いています。

## 指摘2: 機能が全部1列に並んでいる

盤面・ペン・回転・物語・編集・配布の6タブに分けました。
`TabContainer` の各タブに `ScrollContainer`＋`VBoxContainer` を入れる形です。

```gdscript
func _make_tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box
```

既存のコントロール生成コードは、追加先の `box` をタブごとに切り替えるだけで
移行できました。生成コードを「どの箱に入れるか」と分離しておくと、
こういう組み替えが楽です。

## 指摘3: タイムライン情報を開く機能はあるか

パック（`.rokuro`）を開く機能はありましたが、記録JSON単体を開く導線が
なく、見つけにくい状態でした。エディタとタイムライン画面の両方に
「タイムラインを開く（.rokuro / .json）」ボタンを置き、拡張子で
読み方を切り替えるようにしました。

## 要望: note掲載用に動画GIFを直接出力したい

タイムラプスの連番PNG書き出しはありましたが、noteなどに載せるなら
アニメーションGIFがそのまま使えます。外部ツールに頼らずアプリ内で
書き出せるよう、GIF89aエンコーダを純GDScriptで実装しました
（`core/gif_encoder.gd`）。

- 色は3-3-2カラーキューブ256色へ量子化（高速で決定的）
- LZW圧縮、フレーム遅延、NETSCAPE2.0の無限ループ拡張
- プレイヤーに「GIF書き出し」ボタンと幅選択（320/480/720）を追加。
  10fpsで再生をなぞってフレームを集め、エンコードして保存します。
  連番PNG書き出しも従来どおり残しています。

### ハマったところ: GDScriptのラムダはローカル変数を値で捕捉する

最初、LZWのビット出力関数をラムダで書いたら、生成したGIFが
壊れていました。GDScriptのラムダはローカル変数を値で捕捉するため、
ラムダの中で更新したビットバッファやコードサイズが外に反映されません。
状態をインスタンス変数に移して解決しました。

検証は、生成したGIFをPythonのPillowで開いて全フレームをデコードできる
ことまで確認しています。ノイズ画像（辞書が大きく育つケース）でも
壊れないことをテストに入れました。

## 説明書はどう置くか

最近のアプリは、紙やPDFの説明書同梱よりも、アプリ内ヘルプ＋
Webマニュアル＋動画が主流です。ロクロアートでは、アプリ内に
「使い方」ボタン（要約表示）を置き、全文はMarkdownの操作説明書
（`docs/manual.md`）としてGitHubやストアページにそのまま載せられる
形にしました。PDFが必要になればMarkdownから生成できます。

## テスト

- GUT（Godot用テストフレームワーク）24/24合格
  （GIFのヘッダ・ループ・トレーラー・ノイズ画像を含む）
- Python鏡写しテスト20件OK
- 4シーン（メニュー／エディタ／プレイヤー／タイムライン）の
  headless起動スモーク、エラーなし
- 生成GIFをPillowで全フレームデコード確認

GUIの見た目の最終確認は実機で触ってもらってから、という状態です。
タブの並びやボタンの大きさは、使ってみた感想でまた直していきます。

## 参考

- Godot公式ドキュメント: https://docs.godotengine.org/
- GUT: https://github.com/bitwes/Gut
