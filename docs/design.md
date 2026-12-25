# 設計メモ（2026-12-25 作り替え）

## 理想像（本人 2026-12-25）

現実のロクロにペンで線や模様を書いて回すと、書いた絵が動いて見える楽しさをアプリにする。
回転は減衰あり／なしを設定でき、形は丸以外もあり、音楽・背景画像と合わせて再生することで
一つの物語を作る。最終的には編集と再生を分け、編集で作った内容をパックにして配布し、
アーティストの有料配布やマーケット販売もできる形にしたい。

## 構成

```
core/     rokuro_physics（回転の正本）/ disk_shape（形状の唯一の定義）/
          timeline（記録形式）/ pack（.rokuro入出力）/ asset_loader
scenes/   main_menu（入口）/ editor（作る）/ player（見る）/
          disk_canvas（エディタとプレイヤー共有の盤面）
docs/     pack-format.md / design.md
tests/    test_logic.py（Godotなしで回る論理テスト）
```

- 回転状態は `RokuroPhysics` だけが持つ。盤面ノードの rotation はその写し。
- 減衰モード: 摩擦（指数）/ 一定量 / なし / 目標速度。勢いはインパルスで与える
  （ボタン・←→キー・ホイール・右ドラッグのフリック）。
- 線の点は盤面ローカル座標のみ。マウス変換は `to_local()` 1回。
- プレイヤーは固定ステップで先頭から再計算する決定論的再生。シーク・速度変更対応。
- 記録先は `user://recordings/`、配布は `.rokuro` パック（zip）。

## 旧バグ → 修正

| 旧バグ | 修正 |
|---|---|
| Disk.gd と LineDrawer.gd の両方が回転し、子ノードのため二重回転 | 回転の正本を RokuroPhysics に一本化。盤面は1ノード |
| 描画座標の変換が不整合で、点が二重追加される | ローカル座標のみ保持、変換は1回、距離間引き後に1回だけ追加 |
| `interpolate_points` の `u = t / 2.0` で u が1を超える | `u = s / segments` の正しい Catmull-Rom |
| 記録に Vector2/Color を生で入れ JSON 化が壊れる | 座標は配列、色は16進文字列の素の型だけ |
| `res://recording.json` に書くためエクスポート版で失敗 | `user://recordings/` に保存 |
| `rotation_update` を毎フレーム記録し time も上書き | 回転はインパルスと設定変更のイベントだけ記録。再生は物理で再現 |
| `format_json` が文字列中のカンマ・波括弧で壊れる | `JSON.stringify(data, "  ")` を使用 |
| 再生機能がない | プレイヤー新設（パック読込・再生・シーク・速度） |
| 形状描画が Disk/LineDrawer に重複 | DiskShape に一本化。描画と内側判定が同じ定義を使う |
| ペン形状に star の選択肢がなく到達不能 | 丸/四角/星を選択可能に。盤面形状に三角・星を追加 |
| 回転速度スライダー初期値25がそのまま角速度になる | 勢い＋減衰モデルに置換。目標速度は rad/s で明示 |

## 未検証・今後

- Godot実機でのGUI確認は未実施（開発環境にGodotバイナリなし）。
  静的確認と Python 鏡写しテストのみ。
- wav 音声、動画/GIF書き出し、マーケット・決済は未実装。
- 盤面を掴むフリックの感触、描画の滑らかさは実機で調整が要る。

## UI改修（2026-12-25 承認モック反映）

- 設定パネルは固定サイドバーではなく、☰バーガーボタンで開閉する
  オーバーレイ。PC・スマホ共通で、狭い画面では最初から隠す。
- 盤面の色・縁の色をカラーピッカーで変更可能。盤面に画像をはめ込める
  （形で切り抜き、盤面と一緒に回転、外すことも可能）。
- ペンの色・太さ・形はパネルから変更。ボタンは指で押せるが
  大きすぎない統一サイズ（高さ34）。
- 盤面は画面中央に配置し、画面サイズで半径を自動調整。
  セリフ・ステータス・再生バーは画面下部にアンカー固定。
- 盤面色・縁色・盤面画像は `set_disk_color` / `set_edge_color` /
  `disk_image` イベントと manifest settings に記録し、プレイヤーが再現する。
- アーティスト目線の拡張案は docs/artist-ideas.md。


## 拡張（2026-12-25）

スクラッチ／タイムライン編集／ループ／Undo・レイヤー／対称／BPM同期／
タイムラプス書き出し／リミックス＋ライセンスを実装。
設計・組み込み・苦労点は [extension-log.md](extension-log.md)、
全体像は [extensions-roadmap.md](extensions-roadmap.md)。
テストはGUT導入でheadless実行可能になった（[test-automation.md](test-automation.md)）。

## プラグイン機構とタイムライン専用画面（2026-12-25）

- プラグインは Godotエディタ用ではなくアプリ内プラグイン。
  `core/plugin_registry.gd` が登録簿で、定義は Dictionary
  （id/name/kind/event_types/settings_schema/hooks）。
  kind は track / tool / effect / shape。
- 同梱8プラグイン（plugins/）: track 5種（描画・回転・セリフ・
  背景/音楽・盤面設定）、tool.stamp_pen、effect.sparkle、
  shape.disk_shapes。スタンプ描画と粒子設定は実際にプラグイン側が正本。
- タイムライン専用画面 `scenes/timeline_editor.gd` は、登録された
  track を並べるだけ。帯生成は `core/timeline_bands.gd` 純粋関数
  （scratch/dialogue/music の開始〜終了を1帯にまとめる）。
  範囲選択・シーク・帯クリック・編集ボタン・オーバーダビング対応。
  画面間の受け渡しは `core/session.gd`（静的置き場）。
- パック manifest に `required_plugins` を書き、プレイヤーは不足を
  警告して未知イベントを読み飛ばす。
- 大変だったところ: 既存の再生経路（editor/player の match 文）を
  壊さずに登録制を被せること。再生の実体は既存のまま、登録簿は
  「どのイベントがどのトラックか」「何が必要か」の宣言側に徹した。
  Callable（hooks）はJSONに入らないため、パックにはIDだけを記録する。
- 将来構想（他の人もプラグインを作れる配布・審査・API安定化）は
  docs/plugin-guide.md と extensions-roadmap.md に記録のみ。
