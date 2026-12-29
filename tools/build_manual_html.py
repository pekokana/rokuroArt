#!/usr/bin/env python3
"""docs/manual.md を GitHub Pages 用の単体HTMLへ変換する。

LP（web-lp/index.html）の「使い方マニュアル」リンク先
/manual/ へ置くページを、Markdown正本から生成する。
外部ライブラリなし（標準ライブラリのみ）で、見出し・段落・
箇条書き・番号付きリスト・表・強調・コード・リンクに対応する。

使い方:
    python3 tools/build_manual_html.py docs/manual.md build/site/manual/index.html
"""
import html
import re
import sys
from pathlib import Path

CSS = """
:root{--accent:#e8710a;--accent-dark:#c25e06;--ink:#26221d;--muted:#6b6459;
--bg:#fffaf3;--card:#ffffff;--line:#eadfce}
*{box-sizing:border-box}
body{margin:0;font-family:"Hiragino Kaku Gothic ProN","Noto Sans JP",sans-serif;
color:var(--ink);background:var(--bg);line-height:1.8}
.wrap{max-width:820px;margin:0 auto;padding:32px 20px 64px}
h1{font-size:1.9rem;border-bottom:4px solid var(--accent);padding-bottom:10px}
h2{font-size:1.35rem;border-left:6px solid var(--accent);padding-left:12px;margin-top:2em}
h3{font-size:1.1rem;margin-top:1.6em}
a{color:var(--accent-dark)}
code{background:#f3e8d8;border-radius:4px;padding:1px 5px;font-size:.92em}
table{border-collapse:collapse;width:100%;background:var(--card);margin:1em 0}
th,td{border:1px solid var(--line);padding:8px 10px;text-align:left;vertical-align:top}
th{background:#fdeeda}
.back{display:inline-block;margin-bottom:8px}
footer{border-top:1px solid var(--line);margin-top:48px;padding-top:20px;color:var(--muted);font-size:.9rem}
"""


def inline(text):
    """行内の強調・コード・リンクを変換する（先にエスケープ）。"""
    text = html.escape(text)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', text)
    return text


def is_table_row(line):
    return line.strip().startswith("|") and line.strip().endswith("|")


def table_cells(line):
    return [c.strip() for c in line.strip().strip("|").split("|")]


def convert(md):
    lines = md.splitlines()
    out = []
    i = 0
    para = []

    def flush_para():
        if para:
            out.append("<p>" + inline("".join(para)) + "</p>")
            para.clear()

    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if not stripped:
            flush_para()
            i += 1
            continue
        m = re.match(r"^(#{1,3})\s+(.*)$", stripped)
        if m:
            flush_para()
            level = len(m.group(1))
            out.append(f"<h{level}>{inline(m.group(2))}</h{level}>")
            i += 1
            continue
        if is_table_row(line) and i + 1 < len(lines) \
                and re.match(r"^\|[\s:|-]+\|$", lines[i + 1].strip()):
            flush_para()
            head = table_cells(line)
            i += 2
            rows = []
            while i < len(lines) and is_table_row(lines[i]):
                rows.append(table_cells(lines[i]))
                i += 1
            out.append("<table><thead><tr>"
                       + "".join(f"<th>{inline(c)}</th>" for c in head)
                       + "</tr></thead><tbody>")
            for row in rows:
                out.append("<tr>"
                           + "".join(f"<td>{inline(c)}</td>" for c in row)
                           + "</tr>")
            out.append("</tbody></table>")
            continue
        if stripped.startswith("- "):
            flush_para()
            items = []
            while i < len(lines) and lines[i].strip().startswith("- "):
                item = lines[i].strip()[2:]
                i += 1
                # 継続行（インデントされた続き）を同じ項目へつなぐ
                while i < len(lines) and lines[i].startswith("  ") \
                        and lines[i].strip() \
                        and not lines[i].strip().startswith("- "):
                    item += lines[i].strip()
                    i += 1
                items.append(item)
            out.append("<ul>" + "".join(
                f"<li>{inline(it)}</li>" for it in items) + "</ul>")
            continue
        if re.match(r"^\d+\.\s", stripped):
            flush_para()
            items = []
            while i < len(lines) and re.match(r"^\d+\.\s", lines[i].strip()):
                item = re.sub(r"^\d+\.\s", "", lines[i].strip())
                i += 1
                while i < len(lines) and lines[i].startswith("   ") \
                        and lines[i].strip() \
                        and not re.match(r"^\d+\.\s", lines[i].strip()):
                    item += lines[i].strip()
                    i += 1
                items.append(item)
            out.append("<ol>" + "".join(
                f"<li>{inline(it)}</li>" for it in items) + "</ol>")
            continue
        para.append(stripped)
        i += 1
    flush_para()
    return "\n".join(out)


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    src, dst = Path(argv[1]), Path(argv[2])
    body = convert(src.read_text(encoding="utf-8"))
    page = f"""<!DOCTYPE html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>ロクロアート 使い方マニュアル</title>
<meta name="description" content="ロクロアートの操作説明書。描く・回す・記録する・パックで配るまでの使い方。">
<style>{CSS}</style>
</head>
<body>
<div class="wrap">
<a class="back" href="../">← ロクロアート トップへ</a>
{body}
<footer><a href="../app/">エディタを開いて描いてみる</a> ／
<a href="../">トップへ戻る</a></footer>
</div>
</body>
</html>
"""
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(page, encoding="utf-8")
    print(f"wrote {dst} ({len(page)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
