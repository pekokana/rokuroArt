# プラグインの作り方（アプリ内プラグイン）

ロクロアートのプラグインは **Godotエディタ用プラグインではなく、
アプリ内プラグイン**。トラック種類・ペン道具・エフェクト・盤面の形を
登録制にして、本体を書き換えずに足せるようにしたもの。
設計の経緯は [design.md](design.md)、将来構想は末尾。

## 仕組み

- 登録簿は `core/plugin_registry.gd`（`PluginRegistry`）。
- 同梱プラグインは `plugins/` に1ファイル1プラグイン。
  `PluginRegistry.BUILTIN_PATHS` に1行足すと有効化される。
- タイムライン画面（`scenes/timeline_editor.gd`）は、登録された
  `track` プラグインを登録順に並べるだけ。トラックを増やせば
  画面に自動で出る。
- パック（`.rokuro`）の manifest には `required_plugins`（IDの配列）が
  入る。プレイヤーは不足プラグインを警告し、未知のイベント型は
  読み飛ばす（落とさない）。

## プラグイン定義の契約

各プラグインファイルは `static func definition() -> Dictionary` を持つ。

| キー | 必須 | 内容 |
|---|---|---|
| `id` | ○ | 一意なID。例 `track.stroke`、`tool.stamp_pen`。パックにはこのIDだけが入る |
| `name` | ○ | 表示名 |
| `kind` | ○ | `track` / `tool` / `effect` / `shape` |
| `event_types` | trackは○ | 扱うタイムラインイベント型の配列 |
| `version` | | プラグイン版 |
| `description` | | 説明 |
| `color` | | トラック帯の色 `#rrggbb`（track） |
| `settings_schema` | | 設定項目の説明 `{項目名: {"type": ..., "default": ...}}` |
| `hooks` | | Callableの辞書。例 `{"draw_cap": draw_cap}`。JSONには入らないので、再生側は登録簿から引く |

任意で `static func band_label(event) -> String` を持つと、
タイムライン帯のラベルをカスタマイズできる。

## 最小例: 新しいトラック

`plugins/track_stamp_events.gd` を作る:

```gdscript
extends RefCounted

## スタンプ専用トラックの例。

static func definition() -> Dictionary:
	return {
		"id": "track.stamp_events",
		"name": "スタンプ",
		"kind": "track",
		"version": "0.1.0",
		"description": "スタンプを押した記録",
		"event_types": ["stamp"],
		"color": "#16a085",
		"settings_schema": {
			"stamp": {"type": "String", "default": "heart"},
		},
	}

static func band_label(event: Dictionary) -> String:
	return "スタンプ " + str(event.get("data", {}).get("stamp", ""))
```

あとは `core/plugin_registry.gd` の `BUILTIN_PATHS` に
`"res://plugins/track_stamp_events.gd"` を足すだけ。
タイムライン画面に「スタンプ」トラックが増え、`stamp` イベントを
含む作品は `required_plugins` に `track.stamp_events` が入る。

## 同梱プラグイン一覧

| ID | 種類 | ファイル | 役割 |
|---|---|---|---|
| `track.stroke` | track | plugins/track_stroke.gd | 描画 |
| `track.rotation` | track | plugins/track_rotation.gd | 回転・スクラッチ |
| `track.dialogue` | track | plugins/track_dialogue.gd | セリフ |
| `track.background_music` | track | plugins/track_background_music.gd | 背景・音楽 |
| `track.disk_settings` | track | plugins/track_disk_settings.gd | 盤面設定 |
| `tool.stamp_pen` | tool | plugins/tool_stamp_pen.gd | 星・ハート・音符スタンプ（サンプル） |
| `effect.sparkle` | effect | plugins/effect_sparkle.gd | 回転で光る粒子（サンプル） |
| `shape.disk_shapes` | shape | plugins/shape_disk_shapes.gd | 盤面の形 |

道具・エフェクトのサンプルは実際に本体から呼ばれている:
スタンプ描画は `DiskCanvas._draw_pen_cap` が
`tool_stamp_pen.draw_cap` に委譲し、粒子設定は
`effect_sparkle.configure_particles / should_emit` が正本。

## 守ること

- イベントの data は JSON に入る素の型だけ（配列・文字列・数値・辞書）。
  Vector2 / Color は入れない（座標は `[x, y]`、色は `#rrggbbaa`）。
- 未知のイベント型を受けても落とさない。再生側は読み飛ばす前提。
- IDは一度公開したら変えない（過去のパックが参照する）。

## 将来構想（未実装・記録のみ）

他の人もプラグインを作れるようにする構想。今回は実装せず、設計情報
として残す。

- **配布形式**: プラグイン単体パッケージ（`.rokuro-plugin` 等のzipに
  manifest＋スクリプト＋アセット）。パックの `required_plugins` から
  取得先を辿れるようにする。
- **サンドボックス/セキュリティ**: 他人のGDScriptをそのまま実行するのは
  危険。宣言的プラグイン（設定とデータだけ）を先に許し、コード実行型は
  権限宣言（ファイル・ネットワーク不可等）と審査を通したものだけにする。
- **バージョニング/互換**: プラグインAPI版（`api_version`）と
  本体互換範囲を manifest に持たせ、パック側は必要版を宣言する。
  ID不変・イベント型の後方互換を原則にする。
- **マーケット/ギャラリー**: パック販売と同じ棚でプラグインも配布・
  販売できる形。無料/有料、作者ページ、評価。
- **署名/審査**: 配布物の署名（改変検知）と、公開前の自動チェック＋
  人手審査。悪意あるプラグインの失効リスト。
- **API安定ポリシー**: 登録簿の契約（この文書）を版管理し、破壊的変更は
  メジャー版でのみ。非推奨期間を置く。
