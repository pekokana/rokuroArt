"""連番PNG（プレイヤーの「連番PNG書き出し」）をGIFに変換する。

使い方（uv）:
    uv run --with pillow python tools/frames_to_gif.py <フレームフォルダ> [出力.gif] [fps]

動画（mp4）にしたい場合は ffmpeg:
    ffmpeg -framerate 15 -i frame_%04d.png -c:v libx264 -pix_fmt yuv420p out.mp4
"""
import glob
import sys


def main() -> None:
    if len(sys.argv) < 2:
        print(__doc__)
        raise SystemExit(1)
    folder = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) > 2 else "rokuro.gif"
    fps = float(sys.argv[3]) if len(sys.argv) > 3 else 15.0
    from PIL import Image

    paths = sorted(glob.glob(folder + "/frame_*.png"))
    if not paths:
        raise SystemExit(f"frame_*.png がありません: {folder}")
    frames = [Image.open(p).convert("RGB") for p in paths]
    frames[0].save(out, save_all=True, append_images=frames[1:],
                   duration=int(1000 / fps), loop=0)
    print(f"{len(frames)}枚 -> {out}")


if __name__ == "__main__":
    main()
