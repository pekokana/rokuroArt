# Godotのテスト自動化（調査と採用）2026-12-25

結論: **GUT（Godot Unit Test）9.3.0 を採用し、headlessで実際に回した。**
Godot本体にテストランナーは内蔵されていないため、アドオンを入れるのが標準。

## 候補比較

| | GUT | gdUnit4 |
|---|---|---|
| 対応 | Godot 4.x は 9.x 系（エンジン版ごとにリリースが分かれる） | Godot 4.x。最新系は新しいエンジン前提 |
| 書き方 | `extends GutTest`、`test_` 始まりの関数、assert系 | `extends GdUnitTestSuite`、流暢なassert、モック/スパイ |
| headless実行 | `gut_cmdln.gd` を `-s` で実行。失敗時exit非0 | `GdUnitCmdTool.gd`。headlessは `--ignoreHeadlessMode` が必要 |
| レポート | JUnit XML出力可 | JUnit XML＋HTML |
| CI | GitHub Actionsで公式バイナリを落として実行する例が多い | 公式Action（gdUnit4-action）あり |
| 向き | 軽い。pytestに近い素直さ | 高機能。シーンランナーで入力シミュレーションも可 |

このプロジェクトは Godot 4.2+ 前提で、論理（物理・タイムライン・パック）の
単体テストが中心なので、軽くて版対応が明確なGUTを選んだ。
将来シーン操作のテストが要れば gdUnit4 併用を検討する。

注意: どちらのランナーも「テストが1件も走らなかった」場合に exit 0 に
なりうる（パス間違い等）。CIではレポートの存在や件数も確認すること。

## 採用構成

- `addons/gut/` に GUT 9.3.0 を同梱（Godot 4.3で動作確認。
  エンジンを上げる時はGUTの対応版も上げる）
- テストは `tests/gut/test_rokuro.gd`（14件）
- Python鏡写しテスト `tests/test_logic.py`（17件）も併用。
  Godotなしで式と形式だけ素早く確認できる。

## 実行方法

```bash
# 1. プロジェクトを一度インポート（class_name の登録に必要）
godot --headless --path . --import
# 2. GUT実行
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/gut -gexit
# Python側
python3 -m unittest discover -s tests -v
```

Windowsでは `godot` を Godot の実行ファイルパスに読み替える。
エディタ内では GUT パネルからも実行できる（プラグイン有効化が必要）。

## GitHub Actions 例

```yaml
name: tests
on: [push, pull_request]
jobs:
  gut:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Download Godot
        run: |
          curl -L -o godot.zip https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_linux.x86_64.zip
          unzip godot.zip
          chmod +x Godot_v4.3-stable_linux.x86_64
      - name: Import
        run: ./Godot_v4.3-stable_linux.x86_64 --headless --path . --import
      - name: Run GUT
        run: ./Godot_v4.3-stable_linux.x86_64 --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/gut -gexit
      - name: Python mirror tests
        run: python3 -m unittest discover -s tests -v
```

## 実測（2026-12-25）

- Godot 4.3.stable headless（Linux x86_64）＋ GUT 9.3.0: **14/14 passed**
- メニュー／エディタ／プレイヤーの3シーン headless 起動スモーク: エラーなし
- Python鏡写し: **17件 OK**
- GUIの見た目・タッチ感触は実機未確認（headlessでは描画確認ができない）
