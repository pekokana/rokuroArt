"""GitHub Pages 公開物のリンク切れ防止テスト（Godotなしで回せる）。

LP（web-lp/index.html）が参照する相対リンク先が、
pages.yml の組み立て手順で公開成果物へ入ることを確認する。
2026-12-29、sample.gif のコピー漏れで作例が alt 文字だけ表示され、
./manual/ が生成されず404になっていた再発防止。

実行: python3 -m unittest discover -s tests -v
"""
import importlib.util
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


class TestPagesAssembly(unittest.TestCase):
    def test_lp_relative_links_are_assembled(self):
        lp = read("web-lp/index.html")
        # 組み立ての正は雛形。workflow本体は本人が雛形をコピーして
        # 同期する分（トークンのWorkflows権限不足のため）。
        workflow = read("docs/templates/pages.yml")
        # LP内の相対リンク（./app/ ./sample.gif ./manual/）を集める
        links = set(re.findall(r'(?:href|src)="\./([^"]*)"', lp))
        self.assertIn("app/", links)
        self.assertIn("sample.gif", links)
        self.assertIn("manual/", links)
        self.assertIn("timeline/", links)
        # 組み立て手順が各リンク先を用意していること
        self.assertIn("build/site/app/", workflow)
        self.assertIn("cp web-lp/sample.gif build/site/sample.gif", workflow)
        self.assertIn("build/site/manual/index.html", workflow)
        self.assertIn("tools/build_manual_html.py", workflow)
        # タイムラインお試し（/timeline/）の書き出しと組み立て
        self.assertIn('"Web Timeline"', workflow)
        self.assertIn("build/site/timeline/", workflow)
        self.assertIn("test -f build/site/timeline/index.html", workflow)

    def test_timeline_trial_preset_and_flavor(self):
        presets = read("export_presets.cfg")
        self.assertIn('name="Web Timeline"', presets)
        self.assertIn('custom_features="timeline_only"', presets)
        # お試し版にエディタ／プレイヤーが混ざらないこと
        timeline_preset = presets[presets.index('name="Web Timeline"'):]
        self.assertIn("scenes/editor.gd", timeline_preset)
        self.assertIn("scenes/player.gd", timeline_preset)
        flavor = read("core/build_flavor.gd")
        self.assertIn('FEATURE_TIMELINE_ONLY := "timeline_only"', flavor)
        self.assertIn("res://scenes/timeline_editor.tscn", flavor)
        # お試し版では「エディタへ」ボタンを出さない
        editor = read("scenes/timeline_editor.gd")
        self.assertIn("is_timeline_only()", editor)
        # LPに改良中である旨が書かれていること
        self.assertIn("改良中", read("web-lp/index.html"))

    def test_sample_gif_exists_in_repo(self):
        gif = ROOT / "web-lp" / "sample.gif"
        self.assertTrue(gif.is_file())
        self.assertGreater(gif.stat().st_size, 10000)

    def test_workflow_and_template_match(self):
        workflow = read(".github/workflows/pages.yml")
        template = read("docs/templates/pages.yml")
        if workflow != template:
            # 雛形更新直後は本人のコピー待ち。同期前であることを
            # 明示してskipし、コピー後は完全一致を要求する。
            self.skipTest(
                "pages.yml 未同期: docs/templates/pages.yml を "
                ".github/workflows/pages.yml へコピーしてpushすること")
        self.assertEqual(workflow, template)

    def test_manual_html_generation(self):
        spec = importlib.util.spec_from_file_location(
            "build_manual_html", ROOT / "tools" / "build_manual_html.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        body = mod.convert(read("docs/manual.md"))
        self.assertIn("<h1>", body)
        self.assertIn("<table>", body)
        self.assertIn("困ったとき", body)
        # Markdown記号が素のまま残っていないこと
        self.assertNotIn("**", body)
        self.assertNotIn("|---|", body)


class TestResponsiveScale(unittest.TestCase):
    """core/font_setup.gd の responsive_base_size の鏡写し。

    GDScript側の式を変えたらここも直す。
    """

    @staticmethod
    def base(css_w, css_h):
        if css_w >= 900 and css_h >= 600:
            return (1280, 760)
        if css_w < css_h:
            w = min(620.0, max(400.0, css_w / 0.9))
            return (round(w), round(w * css_h / css_w))
        h = min(760.0, max(460.0, css_h / 0.9))
        return (round(h * css_w / css_h), round(h))

    def test_phone_portrait_not_tiny(self):
        # スマホ縦 390x844: 旧方式の倍率0.30から約0.90へ
        w, h = self.base(390, 844)
        scale = 390 / w
        self.assertGreater(scale, 0.8)
        # ☰ボタン48px・文字17pxが読める大きさになる
        self.assertGreater(48 * scale, 40)
        self.assertGreater(17 * scale, 14)

    def test_phone_landscape(self):
        w, h = self.base(844, 390)
        self.assertGreater(390 / h, 0.8)

    def test_desktop_unchanged(self):
        self.assertEqual(self.base(1280, 800), (1280, 760))
        self.assertEqual(self.base(1920, 1080), (1280, 760))


if __name__ == "__main__":
    unittest.main()
