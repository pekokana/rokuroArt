# Git管理対象の整理（rokuroArt / Godot 4.4）

2026-12-29 整理。`.gitignore` の定義と、その根拠。

## 結論

- **`.uid` ファイルは必要で、コミットする。** Godot 4.4 からスクリプト／
  シェーダの隣に自動生成される恒久ID（`uid://...`）で、シーンやリソースの
  参照はパスではなくこのIDで結ばれる。公式ブログ「UID changes coming to
  Godot 4.4」が「`.uid` ファイルはバージョン管理にコミットすること。
  `*.uid` を `.gitignore` に入れないこと」と明記している。
  入れないと、cloneした側で別のUIDが生成され、参照が壊れる。
  Godot外（エクスプローラや `git mv`）でスクリプトを移動するときは
  `.uid` も一緒に移動する。
- **`.import` ファイルもコミットする。** インポート設定（圧縮・フィルタ等）と
  UIDを含むメタデータで、公式ドキュメント「Import process」が
  「必ずバージョン管理にコミットすること」と明記している。
  以前の `.gitignore` にあった `*.import` は誤りだったため外した。
  `assets/fonts/NotoSansJP-Regular.ttf.import` が追跡対象になっていたのは
  事故ではなく正しい状態で、Godotが書き換えたらその変更もコミットしてよい。
- **除外するのは `.godot/` が中心。** インポート済みキャッシュ等で、
  消えても再生成される。公式が除外を挙げるのは `.godot/` と
  `*.translation`（CSVから生成されるバイナリ翻訳）。
- **`export_presets.cfg` はコミットする。** 分離設計（Editor / Player /
  All-in-one の書き分け）の一部。Godot 4.1以降、署名などの秘密情報は
  `.godot/export_credentials.cfg` 側に分かれるため、presets自体は公開してよい
  （現行ファイルにパスワード類が無いことも確認済み）。

出典:
- https://godotengine.org/article/uid-changes-coming-to-godot-4-4/
- https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/import_process.html
- https://docs.godotengine.org/en/4.2/tutorials/best_practices/version_control_systems.html

## 管理対象にするもの

| 対象 | 例 | 理由 |
|---|---|---|
| プロジェクト設定 | `project.godot`, `export_presets.cfg`, `.gitignore`, `.github/workflows/` | 起動・書き分け・公開の再現に必要 |
| コードとシーン | `*.gd`, `*.tscn`, `*.tres`, `plugin.cfg` | 本体 |
| UID | `*.gd.uid` 等の `*.uid` | 参照の恒久ID（上記） |
| インポート設定 | `*.import` | 素材の取り込み設定（上記） |
| 素材 | `icon.svg`, `assets/fonts/*.ttf`, `web-lp/sample.gif`, 記事画像 | 元データ。`.import` と対で管理 |
| アドオン | `addons/gut/` 一式（`.uid` / `.import` 含む） | テスト再現のため同梱のまま |
| ドキュメント | `docs/`, `README.md`, `web-lp/index.html` | 記事・マニュアル・LP |

## 管理対象にしないもの（.gitignore）

| 対象 | 理由 |
|---|---|
| `.godot/` | キャッシュ。再生成される。`export_credentials.cfg`（秘密情報）もここ |
| `*.translation` | CSVから生成されるバイナリ |
| `/android/`, `.mono/`, `mono_crash.*.json` | 将来のプラットフォーム生成物（現状未使用） |
| `build/`, `*.pck` | 書き出し成果物。Pages公開物もここに組み立てられる |
| `__pycache__/`, `*.py[cod]` | Python補助ツールの生成物 |
| `.DS_Store`, `Thumbs.db`, `*:Zone.Identifier`, `.vscode/`, `*~` | OS・エディタの個人ファイル。ダウンロード由来の付随ファイル混入防止 |

## 現在のリポジトリの点検結果（2026-12-29）

追跡ファイル321件を点検した。

- **追跡を外すべきファイルはない。** `.import` 23件・`.uid` 100件は
  すべて管理対象で正しい。`git rm --cached` は不要。
- **`core/font_setup.gd.uid` が無い。** `.gd` 101件中この1件だけUIDが
  未登録。Godotでプロジェクトを開く（またはスクリプトを保存する）と
  生成されるので、生成されたらコミットする。UIDは手で作らない。
- 大きめのファイルは `addons/gut/gui/OutputText.tscn`（約3MB）、
  `assets/fonts/NotoSansJP-Regular.ttf`（約2.8MB）、記事表紙PNG（約2MB）。
  現状Git LFSは不要。素材が増えてcloneが重くなったら再検討する。

## 手元での手順（PowerShell）

```powershell
cd D:\dev\rokuroArt
git pull
# Godotでプロジェクトを開いて core/font_setup.gd.uid が生成されたら
git status
git add core/font_setup.gd.uid
git commit -m "add missing uid for font_setup"
git push
```

`.import` の変更が `git status` に出たら、捨てずに内容を確認して
コミットする（インポート設定の変更として正しい差分）。
