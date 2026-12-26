# .rokuro パック形式

ロクロアートの作品配布単位。実体は zip ファイルで、拡張子は `.rokuro`。

## 中身

```
manifest.json   題名・作者・設定・アセット一覧
timeline.json   タイムライン（イベント列）
assets/         背景画像・音声などのバイト列（元のファイル名のまま）
```

## manifest.json

```json
{
  "format": "rokuro-pack",
  "format_version": 1,
  "title": "作品名",
  "author": "作者名",
  "created": "2026-12-25T12:40:00",
  "app_version": "2.1.0",
  "license": "remix-ok",
  "credit": "原作: pekokana",
  "remix_of": "",
  "duration": 42.5,
  "required_plugins": ["track.stroke", "track.rotation",
    "track.dialogue", "tool.stamp_pen"],
  "settings": {
    "shape": "circle",
    "radius": 250.0,
    "disk_color": "#fdf6e3ff",
    "edge_color": "#e67e22ff",
    "disk_image": "disk.png",
    "physics": {"mode": "friction", "decay": 0.35,
                "target_speed": 1.5, "approach_rate": 2.0,
                "angular_velocity": 0.0, "bpm": 120.0,
                "beats_per_rotation": 4.0},
    "loop": {"enabled": true, "count": 0}
  },
  "assets": ["background.png", "disk.png", "song.mp3"]
}
```

## timeline.json

```json
{
  "format": "rokuro-timeline",
  "format_version": 1,
  "events": [
    {"t": 0.0, "type": "init", "data": {"shape": "circle", "physics": {},
      "disk_color": "#fdf6e3ff", "edge_color": "#e67e22ff",
      "disk_image": "disk.png"}},
    {"t": 0.2, "type": "set_disk_color", "data": {"color": "#1a2a4aff"}},
    {"t": 0.3, "type": "set_edge_color", "data": {"color": "#ffffffff"}},
    {"t": 0.4, "type": "disk_image", "data": {"asset": "disk.png"}},
    {"t": 0.5, "type": "stroke", "data": {
      "points": [[0.0, -100.0], [50.0, -80.0]],
      "color": "#1a2a4aff", "size": 4.0, "pen_shape": "circle"}},
    {"t": 1.2, "type": "spin_impulse", "data": {"delta_velocity": 2.0}},
    {"t": 2.0, "type": "dialogue_show", "data": {"text": "セリフ"}},
    {"t": 3.0, "type": "background", "data": {"asset": "background.png"}},
    {"t": 3.0, "type": "music_start", "data": {"asset": "song.mp3"}}
  ]
}
```

- `t` は記録開始からの秒。座標は盤面ローカル座標の `[x, y]` 配列、色は `#rrggbbaa`。
- イベント種別: `init` / `stroke` / `spin_impulse` / `set_physics` / `set_shape` /
  `set_disk_color` / `set_edge_color` / `disk_image` / `clear` /
  `dialogue_show` / `dialogue_hide` / `background` / `music_start` / `music_stop` /
  `scratch_begin` / `scratch_sample` / `scratch_end` / `undo_stroke` / `redo_stroke`
- `stroke` の data には `layer`（0〜3）と `symmetry`（対称分割数、1=なし）が付く。
  対称の回転コピーは再生側で展開する。
- スクラッチは角度サンプル列（約60Hz）で記録し、再生はサンプル間を補間する。
  速度の積分に頼らないので決定論的。
- `settings.loop` はループ演奏の設定。`count` 0 は無限。
- `license` / `credit` / `remix_of` はリミックス配布用。
  エディタでパックを開くと続きを描けて、元の題名・作者が `remix_of` に残る。
- `disk_image` は盤面にはめ込む画像。盤面の形で切り抜かれ、盤面と一緒に回る。
  `data.asset` が空文字なら画像を外す。画像本体は `assets/` に入る。
- 盤面の色・縁の色は manifest の `settings`（初期状態）と
  `set_disk_color` / `set_edge_color` イベント（途中変更）の両方で再現する。
- 再生は固定ステップ（1/120秒）で先頭から再計算する決定論的方式。
  シークしても同じ時刻では同じ絵になる。

## 対応アセット

- 画像: png / jpg / webp
- 音声: mp3 / ogg（wav は未対応）

## 将来の配布・販売について（未実装）

- アーティストが有料でパックを配布する、またはマーケットを作って販売する構想がある。
  現時点ではストア・決済・ライセンス管理は実装していない。
- 将来入れるなら: manifest への `license` / `price` / 作者IDの追加、
  パックの署名（改変検知）、プレイヤー側の購入済み確認。
  形式は後方互換を保ち、`format_version` を上げて拡張する。
- 音楽・背景画像の権利は作者側で確認すること。パックに同梱した時点で再配布になる。

- `required_plugins` は再生に必要なアプリ内プラグインのID配列。
  書き出し時にイベント列から自動算出する。プレイヤーは不足プラグインを
  警告し、未知のイベント型は読み飛ばす（落とさない）。
  プラグインの作り方は [plugin-guide.md](plugin-guide.md)。

## 保存先（2026-12-26 FB3）

- 既定の保存先は `user://packs/<題名>.rokuro`（`RokuroPack.DEFAULT_DIR`）。
  同名ファイルがあるときは連番を付けて上書きを避ける。
- ファイルダイアログから任意の場所へ書き出し/読み込みもできる
  （ダイアログの初期フォルダは `user://packs`）。
- `res://` へは保存しない（エクスポート版で読み取り専用のため。
  `RokuroPack.save_pack` が `ERR_FILE_CANT_WRITE` を返す）。
- 記録JSONは `user://recordings/`、設定は `user://rokuro_settings.cfg`。
