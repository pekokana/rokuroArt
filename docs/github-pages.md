# GitHub Pages 公開手順（編集機能だけ・準備済み）

対象は **Web Editor（編集機能だけ）** と **Web Timeline（タイムライン編集だけ・改良中のお試し）**。
入口は LP、エディタは `/app/`、タイムラインお試しは `/timeline/`。
設計は [separation-and-web.md](separation-and-web.md)。

> **関門**: 公開は会社の許可範囲確認が済んでから。
> この資料は「確認が済んだら数ステップで公開できる」ための準備。
> 2026-12-26 時点では未公開・Pages 未有効化。

## 置き場所の決め

- リポジトリ: `pekokana/rokuroArt`（public）。Pages は公開リポジトリ前提。
- chronoweave 側には置かない（事業の設計資料を含むため）。
- 公開URLは `https://pekokana.github.io/rokuroArt/` になる見込み
  （リポジトリ名の大文字小文字は GitHub 側の表記に従う）。

## 方式の選択

| 方式 | 向き | 備考 |
|---|---|---|
| GitHub Actions（推奨） | push のたびに自動で書き出し→公開 | 雛形 `docs/templates/pages.yml` あり。wasm をリポジトリに入れなくて済む |
| gh-pages ブランチへ手動配置 | まず1回だけ試す | 書き出し結果（数十MB）をブランチにコミットする。履歴が太る |

推奨は Actions。Godot 本体と書き出しテンプレートを CI で取得して
`Web Editor` と `Web Timeline` プリセットを書き出し、LP と合わせて
Pages へ出す。タイムラインは改良中のため LP では「お試し」と明記し、
ユーザーの反応を見ながら育てる。
雛形は未有効化のまま `docs/templates/pages.yml` に置いてある。

## 公開手順（Actions 方式・本人がやる分）

前提: ip-016 の内容が rokuroArt リポジトリ直下にコピー済みであること
（`project.godot` `export_presets.cfg` `web-lp/` `docs/` が直下にある状態）。

1. rokuroArt リポジトリに `.github/workflows/pages.yml` を置く。
   中身は `docs/templates/pages.yml` をそのままコピー。
2. GitHub のリポジトリ Settings → Pages → Build and deployment の
   Source を **GitHub Actions** にする。
3. main へ push する（または Actions タブから手動実行）。
4. Actions の `deploy` が緑になったら
   `https://pekokana.github.io/rokuroArt/` を開く。
   LP が出て、「エディタを開く」から `/app/` のエディタが起動すれば成功。
5. スマホと PC の両方で、描く・回す・スクラッチ・パック書き出しを確認する。

止めたいときは Settings → Pages で Source を None に戻すだけ。
リポジトリやコードは消えない。

## 手元で書き出して確認する手順

Godot 4.3 本体と書き出しテンプレート（Editor → Manage Export Templates）が要る。

```bash
# プロジェクト直下で
godot --headless --path . --import
godot --headless --path . --export-release "Web Editor" build/web-editor/index.html
godot --headless --path . --export-release "Web Player" build/web-player/index.html
godot --headless --path . --export-release "Web Timeline" build/web-timeline/index.html

# ローカル確認（file:// では wasm が動かないので HTTP で見る）
python3 -m http.server 8000 --directory build/web-editor
# ブラウザで http://localhost:8000/ を開く
```

LP と合わせた形で見るなら、公開物と同じ並びを作る。

```bash
mkdir -p build/site/app build/site/manual
cp web-lp/index.html build/site/
cp web-lp/sample.gif build/site/
python3 tools/build_manual_html.py docs/manual.md build/site/manual/index.html
cp -r build/web-editor/* build/site/app/
python3 -m http.server 8000 --directory build/site
```

公開成果物の並びは次のとおり。LP が参照するものは全部ここに入れる
（2026-12-29、`sample.gif` のコピー漏れで作例が alt 文字だけ表示され、
`./manual/` が無く404になっていた。組み立て手順は
`.github/workflows/pages.yml` と雛形 `docs/templates/pages.yml` の両方にあり、
`tests/test_site_assets.py` がリンク先の組み立て漏れを検知する）。

| 公開パス | 中身 | 元 |
|---|---|---|
| `/` | LP | `web-lp/index.html` |
| `/sample.gif` | 作例GIF | `web-lp/sample.gif` |
| `/manual/` | 使い方マニュアル | `docs/manual.md` から `tools/build_manual_html.py` で生成 |
| `/app/` | エディタ（Web Editor書き出し） | Godot書き出し結果 |
| `/timeline/` | タイムライン編集お試し（Web Timeline書き出し、改良中） | Godot書き出し結果 |

## スマホ表示のスケール（2026-12-29）

基準解像度 1280x760 のままスマホ縦画面（CSS幅 約390px）へ
`canvas_items` + `expand` で縮小すると倍率は約0.30になり、
☰ボタン48pxが約15px、文字が約5pxまで潰れて設定バーが
読めなかった（解像度の高さではなく、基準幅に対して
画面幅が小さいことが原因）。

対策として `core/font_setup.gd`（autoload）が実画面の
CSSサイズ（Webでは `window.innerWidth/innerHeight`）を見て、
小さい画面では `content_scale_size`（論理画面の基準）を
縦横比に合わせて小さくする。スマホ縦 390x844 では基準
433x938・倍率約0.90で、☰は約43px、パネル文字17pxは
約15pxになる。デスクトップ（900x600以上）は従来どおり
1280x760。設定パネル自体も画面幅・高さに合わせて
伸縮し（固定 280x640 を廃止）、パネル内のボタン類は
高さ44px以上にそろえた。スマホ実機での見た目・操作感は
未確認（計算とテストまで）。

`core/font_setup.gd` は autoload なので、タイムライン画面
（`/timeline/`）にも同じスケール調整が効く。タイムライン側は
レイアウトが `get_viewport_rect()` 追随で、ボタン高さも40pxに
そろえた。ただし帯編集は横幅を使う画面なので、スマホ縦では
横スクロール・ズーム併用が前提になる。

## 実測（2026-12-26、Godot 4.3 headless）

実際に書き出して確認済み（テンプレートは tpz 1.07GB から Web 分だけ展開）。

| 書き出し | index.wasm | index.pck | 合計 |
|---|---|---|---|
| Web Editor | 35,376,909 B | 100,560 B | 35,867,815 B（約35.9MB） |
| Web Player | 35,376,909 B | 67,328 B | 35,832,219 B（約35.8MB） |

- wasm は gzip で約8.0MB。Pages 配信時は圧縮が効くので初回読み込みはその程度。
- 分離の実証: Editor の pck に `scenes/player` 参照なし、
  Player の pck に `scenes/editor` `scenes/timeline_editor` 参照なし（strings で確認）。
- 既知の残り: GUT アドオン（`addons/gut/`）のファイルが除外指定でも
  pck に同梱される。pck 全体で約100KBなので実害は小さいが、綺麗ではない。
  将来 GUT を別置きにするか、書き出し前に外す運用を検討。
- LP＋`/app/` の並びでローカル HTTP 配信し、`/` `/app/` `/app/index.wasm`
  が 200 で返ることを確認済み。ブラウザ実機での起動・操作は未確認。

## 注意点

- **COOP/COEP**: スレッドなし書き出し（`thread_support=false`）なので不要。
  Pages は任意ヘッダを設定できないため、スレッドありに変えると起動しない。
  PWA の `ensure_cross_origin_isolation_headers` は無効のままにする。
- **サイズ上限**: Pages の公開サイトは 1GB、帯域は月100GBが目安
  （GitHub の公式上限。公開前に最新を確認）。
  Godot Web 書き出しは wasm だけで数十MBあるので、
  gh-pages ブランチへ毎回コミットする方式は履歴が急速に太る。Actions 推奨の理由。
- **404**: SPA ではないので特別な 404 対応は不要。
  ただし `/app/` 直下に `index.html` がある形を崩さないこと。
- **パック読み込み**: ブラウザのファイル選択経由。
  ドラッグ＆ドロップ読み込みは未実装（将来候補）。
- **音声**: 自動再生制限で、最初の操作までは音が出ないことがある。
- **保存**: `user://` は IndexedDB。作品の正本は `.rokuro` 書き出し側。
- **配信での利用**: OBS のブラウザソースに `/app/` のURLを入れれば
  そのまま映せる。操作は通常ブラウザ側で行うのが無難。
- **屋号・クレジット表示**: LP のプレースホルダは、
  許可範囲確認後に正式な表記へ差し替える。

## 公開前チェックリスト

- [ ] 会社の許可範囲確認（無料公開・屋号表示の可否）
- [ ] rokuroArt 直下へ ip-016 をコピーし、テスト（GUT）が通る
- [ ] LP の文面・プレースホルダ差し替え、GIF／スクリーンショット掲載
- [ ] `/app/` で描く・回す・スクラッチ・パック書き出し・読み込みを実機確認
- [ ] スマホ実機でタッチ操作と表示崩れを確認
- [ ] 問い合わせ先（GitHub Issue 等）を LP に明記
