# 分離設計とWeb書き出し（2026-12-26）

起動画面（メインメニュー）からエディタ／タイムライン編集／プレイヤーへ
分かれる今の形は、開発中の確認用の「全部入り」。
正規の使わせ方では、作る側と見る側を分離して配る。
この資料はその設計と、実装済みの分離対応の記録。

## 結論

- コードは1プロジェクトのまま。書き出しプリセットで分ける（1プロジェクト2書き出し）。
- 公開の第一歩は **編集機能だけの Web 版を GitHub Pages** に置く形。
  入口はランディングページ（LP）で、エディタ本体は `/app/` 配下。
- ただし公開そのものは、会社の許可範囲確認が済んでから（後述の関門）。

## 何を共有し、何を分けるか

| 部分 | 中身 | エディタ版 | プレイヤー版 |
|---|---|---|---|
| `core/` | 物理・盤面の形・タイムライン・パック読み書き・プラグイン登録簿・GIF | ○ | ○ |
| `plugins/` | トラック／道具／エフェクト／形の登録 | ○ | ○ |
| `scenes/disk_canvas.gd` | 盤面描画（描く・スクラッチ・対称・粒子） | ○ | ○ |
| `scenes/editor.*` | 描く・設定・記録・パック書き出し | ○ | × |
| `scenes/timeline_editor.*` `timeline_view.gd` | 帯で編集・オーバーダビング | ○ | × |
| `scenes/player.*` | パック再生・シーク・速度・ループ・PNG/GIF書き出し | × | ○ |
| `scenes/main_menu.*` | 入口。分離版では直行の踏み台、全部入りでは選択画面 | ○（踏み台） | ○（踏み台） |
| `docs/` `tests/` `addons/gut/` `web-lp/` | 資料・テスト・LP | × | × |

契約は2つだけ。

1. **パック形式**（`.rokuro` = manifest.json + timeline.json + assets/、
   [pack-format.md](pack-format.md)）。エディタで作ったものが
   プレイヤーで必ず再生できる、という約束はここで守る。
2. **プラグイン登録簿**（`core/plugin_registry.gd`、
   [plugin-guide.md](plugin-guide.md)）。トラック種別や道具は登録制なので、
   エディタとプレイヤーが同じ登録簿を読む限り、解釈がずれない。
   パックの `required_plugins` で不足を警告して読み飛ばす挙動も共通。

画面間の作品受け渡し（`core/session.gd`）はエディタ⇔タイムライン編集の
内部事情で、プレイヤー版には関係しない。

## 分離の仕組み（実装済み）

Godot の書き出しプリセットには「起動シーンの差し替え」項目が無いので、
次の2段構えにした。

1. **カスタムフィーチャで形を決める**
   `export_presets.cfg` の各プリセットに `custom_features` を付ける。
   - `Web Editor` → `editor_only`
   - `Web Player` → `player_only`
   - `Web Timeline` → `timeline_only`（タイムライン編集だけ。
     改良中のお試し公開用で、Pages の `/timeline/` に置く）
   - `Web All-in-one` → なし（開発確認用）
2. **起動時に直行し、無い画面への導線を隠す**
   `core/build_flavor.gd`（`RokuroBuild`）がフィーチャを判定する。
   - `scenes/main_menu.gd`: 分離版ではメニューを出さず、
     エディタ／プレイヤーへ即遷移する。
   - `scenes/editor.gd`: editor_only では「プレイヤーへ」「メニューへ戻る」を出さない。
   - `scenes/player.gd`: player_only では「エディタへ」「メニューへ」を出さない。
   - `scenes/timeline_editor.gd`: editor_only では「メニューへ」を出さない。
     timeline_only では「エディタへ」「メニューへ」を出さず、
     タイトルと見本ステータスに「改良中・お試し」と明記する。
     作品が無いときは見本タイムラインで帯編集を試せる。
3. **ファイル除外で実際に軽くする**
   プリセットの `exclude_filter` で、相手側の画面・docs・tests・
   GUT・LP をパック（.pck）から外す。導線を隠すだけの見せかけ分離ではなく、
   ファイル自体が入らない。

判定とプリセットの対応は `tests/gut/test_build_flavor.gd` で固定した
（フィーチャ名の一致、Web がスレッドなしであること）。

### なぜこの形か

- プロジェクトを2つに割ると `core/` の同期が手作業になり、必ずずれる。
- 起動シーン差し替えを project.godot のフィーチャ上書き
  （`run/main_scene.editor_only` 等）に頼る案もあるが、
  カスタムフィーチャでの上書き可否は版依存で読みにくい。
  踏み台シーン方式は挙動がコードで追えて、テストも書ける。
- 将来プレイヤーだけ別リポジトリに切り出したくなったら、
  `core/` + `plugins/` + `disk_canvas` + `player` を持ち出すだけ。
  パック形式と登録簿が契約なので、切り出しの境界は既に引いてある。

## Web書き出しの条件

- Godot 4.3 / Compatibility レンダラ（`gl_compatibility`）/ GDScriptのみ。
  この組み合わせは Web 書き出しの素直な範囲。
- `variant/thread_support=false`（スレッドなし）。
  Godot 4.3 以降の既定で、**COOP/COEP ヘッダが不要**。
  GitHub Pages は任意ヘッダを設定できないので、ここが要。
  スレッドありにすると Pages では起動しない。
- 出力先は `build/web-editor/` `build/web-player/` `build/web-all/`
  （`.gitignore` 済み。wasm/pck は大きいのでリポジトリに入れない）。
- 手順と実測サイズは [github-pages.md](github-pages.md)。

### Web版の制限（先に知っておく）

- ファイル選択ダイアログはブラウザ経由になる。パックの保存は
  ダウンロード、読み込みはアップロード選択という形で、
  デスクトップ版の「フォルダに直接保存」とは感触が違う。
- 音声はブラウザの自動再生制限を受ける。最初のクリック／タップまでは
  音が出ないことがある（音楽つきパックの冒頭が無音になりうる）。
- 保存先 `user://` はブラウザの IndexedDB。ブラウザのデータ削除で消える。
  作品の正本は書き出した `.rokuro` ファイル側に置く運用にする。
- スマホブラウザでも動く前提だが、タッチ感触は実機未確認。

## 公開の関門（重要）

**この準備は「公開できる形」までで、公開そのものではない。**

- 一般公開・販売・課金・屋号の対外表示は、会社の許可範囲確認が済むまでしない。
- 置き場所は public な `pekokana/rokuroArt` 側が自然。
  chronoweave 側（事業の設計資料を含む）は出さない。
- 現在の GitHub トークンは chronoweave 用で rokuroArt へ書けないため、
  公開作業は本人が ip-016 からコピーする流れに乗せる。
  手順は [github-pages.md](github-pages.md) に数ステップで書いた。

## LP（ランディングページ）との関係

将来発展させる入口として、LP をトップに置き、エディタを `/app/` に置く。

```
/            LP（web-lp/index.html）— 何か、触るボタン、使い方、将来構想
/app/        Web Editor 書き出し（index.html + wasm + pck）
/manual/     （将来）Webマニュアル。まずは docs/manual.md へのリンク
```

LP の雛形は `web-lp/index.html`。オレンジの差し色、レスポンシブ、
外部リソースなし（1ファイル）。屋号の対外表示はプレースホルダのままにしてある。
