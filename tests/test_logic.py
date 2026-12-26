"""Godotなしで回せる論理テスト。

core/rokuro_physics.gd と core/pack.gd / timeline の仕様を Python で鏡写しし、
減衰式・パック往復・JSONスキーマを検証する。GDScript側の式を変えたらここも直す。
実行: python3 -m unittest discover -s tests -v
"""
import json
import math
import unittest
import zipfile
import io


class Physics:
    def __init__(self, mode="friction", decay=0.35, target=1.5, approach=2.0):
        self.angle = 0.0
        self.w = 0.0
        self.mode = mode
        self.decay = decay
        self.target = target
        self.approach = approach

    def step(self, dt):
        if self.mode == "friction":
            self.w *= math.exp(-self.decay * dt)
            if abs(self.w) < 0.0005:
                self.w = 0.0
        elif self.mode == "linear":
            self.w = move_toward(self.w, 0.0, self.decay * dt)
        elif self.mode == "target":
            self.w = move_toward(self.w, self.target, self.approach * dt)
        self.angle = (self.angle + self.w * dt) % (2 * math.pi)


def move_toward(v, target, delta):
    if abs(target - v) <= delta:
        return target
    return v + math.copysign(delta, target - v)


class TestPhysics(unittest.TestCase):
    def run_steps(self, p, seconds, dt=1 / 120):
        for _ in range(int(seconds / dt)):
            p.step(dt)

    def test_friction_decays_to_stop(self):
        p = Physics(mode="friction", decay=0.5)
        p.w = 4.0
        self.run_steps(p, 20)
        self.assertEqual(p.w, 0.0)

    def test_friction_matches_exponential(self):
        p = Physics(mode="friction", decay=0.35)
        p.w = 3.0
        self.run_steps(p, 2.0)
        self.assertAlmostEqual(p.w, 3.0 * math.exp(-0.7), places=3)

    def test_none_keeps_spinning(self):
        p = Physics(mode="none")
        p.w = 2.0
        self.run_steps(p, 10)
        self.assertEqual(p.w, 2.0)

    def test_linear_stops_in_finite_time(self):
        p = Physics(mode="linear", decay=1.0)
        p.w = 2.5
        self.run_steps(p, 2.4)
        self.assertGreater(p.w, 0.0)
        self.run_steps(p, 0.2)
        self.assertEqual(p.w, 0.0)

    def test_target_reaches_speed(self):
        p = Physics(mode="target", target=1.5, approach=2.0)
        self.run_steps(p, 2.0)
        self.assertEqual(p.w, 1.5)

    def test_deterministic_replay(self):
        def simulate():
            p = Physics(mode="friction", decay=0.35)
            events = [(0.0, 3.0), (1.5, -1.0), (4.0, 2.0)]
            t = 0.0
            for et, impulse in events:
                while t < et:
                    p.step(1 / 120)
                    t += 1 / 120
                p.w += impulse
            while t < 8.0:
                p.step(1 / 120)
                t += 1 / 120
            return p.angle, p.w

        self.assertEqual(simulate(), simulate())


def make_pack(manifest, timeline, assets):
    manifest = dict(manifest, format="rokuro-pack", format_version=1,
                    assets=list(assets.keys()))
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2))
        z.writestr("timeline.json", json.dumps(timeline, ensure_ascii=False, indent=2))
        for name, data in assets.items():
            z.writestr("assets/" + name, data)
    return buf.getvalue()


class TestPack(unittest.TestCase):
    def test_round_trip(self):
        timeline = {"format": "rokuro-timeline", "format_version": 1, "events": [
            {"t": 0.0, "type": "init", "data": {"shape": "circle"}},
            {"t": 0.5, "type": "stroke", "data": {
                "points": [[0.0, -100.0], [50.0, -80.0]],
                "color": "#1a2a4aff", "size": 4.0, "pen_shape": "circle"}},
            {"t": 1.0, "type": "dialogue_show", "data": {"text": "こんにちは、{世界}"}},
            {"t": 1.2, "type": "spin_impulse", "data": {"delta_velocity": 2.0}},
        ]}
        blob = make_pack({"title": "テスト", "author": "pekokana"}, timeline,
                         {"bg.png": b"\x89PNG", "song.mp3": b"ID3"})
        with zipfile.ZipFile(io.BytesIO(blob)) as z:
            self.assertEqual(set(z.namelist()),
                             {"manifest.json", "timeline.json",
                              "assets/bg.png", "assets/song.mp3"})
            manifest = json.loads(z.read("manifest.json"))
            loaded = json.loads(z.read("timeline.json"))
        self.assertEqual(manifest["format"], "rokuro-pack")
        self.assertEqual(loaded, timeline)

    def test_events_are_json_safe(self):
        # 旧バグ: Vector2/Color を生で入れていた。素の型だけであることを保証する。
        event = {"t": 0.5, "type": "stroke", "data": {
            "points": [[1.0, 2.0]], "color": "#000000ff", "size": 4.0}}
        self.assertEqual(json.loads(json.dumps(event)), event)


class TestDiskAppearance(unittest.TestCase):
    """盤面の色・縁の色・盤面画像（2026-12-25 UI改修）。"""

    def test_pack_round_trip_with_disk_image_and_colors(self):
        timeline = {"format": "rokuro-timeline", "format_version": 1, "events": [
            {"t": 0.0, "type": "init", "data": {
                "shape": "hexagon", "physics": {},
                "disk_color": "#fdf6e3ff", "edge_color": "#e67e22ff",
                "disk_image": "disk.png"}},
            {"t": 0.2, "type": "set_disk_color", "data": {"color": "#1a2a4aff"}},
            {"t": 0.3, "type": "set_edge_color", "data": {"color": "#ffffffff"}},
            {"t": 0.4, "type": "disk_image", "data": {"asset": "disk2.jpg"}},
            {"t": 0.5, "type": "disk_image", "data": {"asset": ""}},
        ]}
        manifest = {"title": "盤面テスト", "author": "pekokana",
                    "settings": {"shape": "hexagon", "radius": 250.0,
                                 "disk_color": "#fdf6e3ff",
                                 "edge_color": "#e67e22ff",
                                 "disk_image": "disk.png"}}
        blob = make_pack(manifest, timeline,
                         {"disk.png": b"\x89PNG-disk", "disk2.jpg": b"\xff\xd8jpg"})
        with zipfile.ZipFile(io.BytesIO(blob)) as z:
            self.assertIn("assets/disk.png", z.namelist())
            self.assertEqual(z.read("assets/disk.png"), b"\x89PNG-disk")
            loaded_manifest = json.loads(z.read("manifest.json"))
            loaded = json.loads(z.read("timeline.json"))
        self.assertEqual(loaded, timeline)
        self.assertEqual(loaded_manifest["settings"]["disk_image"], "disk.png")
        self.assertEqual(loaded_manifest["settings"]["edge_color"], "#e67e22ff")

    def test_disk_appearance_events_json_safe(self):
        for event in [
            {"t": 0.0, "type": "set_disk_color", "data": {"color": "#fdf6e3ff"}},
            {"t": 0.0, "type": "set_edge_color", "data": {"color": "#e67e22ff"}},
            {"t": 0.0, "type": "disk_image", "data": {"asset": "disk.png"}},
            {"t": 0.0, "type": "disk_image", "data": {"asset": ""}},
        ]:
            self.assertEqual(json.loads(json.dumps(event)), event)

    def test_disk_image_uv_mapping(self):
        # disk_canvas.gd: uv = p / (radius*2) + (0.5, 0.5)
        radius = 250.0
        for (x, y), expected in [((-250.0, -250.0), (0.0, 0.0)),
                                 ((0.0, 0.0), (0.5, 0.5)),
                                 ((250.0, 250.0), (1.0, 1.0))]:
            uv = (x / (radius * 2.0) + 0.5, y / (radius * 2.0) + 0.5)
            self.assertEqual(uv, expected)


class TestSmoothing(unittest.TestCase):
    def test_catmull_rom_u_in_range(self):
        # 旧バグ u = t / 2.0 は u>1 になる。正しくは u = s / segments。
        segments = 4
        us = [s / segments for s in range(segments)]
        self.assertTrue(all(0.0 <= u < 1.0 for u in us))


def copy_range(events, start, end):
    return sorted(
        [dict(e, t=round(e["t"] - start, 3)) for e in events
         if start <= e["t"] < end and e["type"] != "init"],
        key=lambda e: e["t"])


def cut_range(events, start, end):
    length = max(end - start, 0.0)
    out = []
    for e in events:
        if e["type"] == "init" or e["t"] < start:
            out.append(dict(e))
        elif e["t"] >= end:
            out.append(dict(e, t=round(e["t"] - length, 3)))
    return sorted(out, key=lambda e: e["t"])


class TestTimelineOps(unittest.TestCase):
    EVENTS = [
        {"t": 0.0, "type": "init", "data": {}},
        {"t": 1.0, "type": "stroke", "data": {}},
        {"t": 2.0, "type": "dialogue_show", "data": {}},
        {"t": 3.0, "type": "stroke", "data": {}},
        {"t": 5.0, "type": "spin_impulse", "data": {}},
    ]

    def test_copy_range(self):
        clip = copy_range(self.EVENTS, 1.0, 3.0)
        self.assertEqual([e["t"] for e in clip], [0.0, 1.0])

    def test_cut_range(self):
        out = cut_range(self.EVENTS, 1.0, 3.0)
        self.assertEqual([e["t"] for e in out], [0.0, 1.0, 3.0])
        self.assertEqual(out[0]["type"], "init")


class TestScratchAndLoop(unittest.TestCase):
    def test_scratch_samples_deterministic(self):
        # 角度サンプル列の再生は積分に依存しない
        samples = [(0.0, 0.0), (0.1, 0.4), (0.2, 0.2), (0.3, -0.3)]
        def angle_at(t):
            for (t0, a0), (t1, a1) in zip(samples, samples[1:]):
                if t0 <= t <= t1:
                    da = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
                    return a0 + da * (t - t0) / (t1 - t0)
            return samples[-1][1]
        self.assertAlmostEqual(angle_at(0.15), 0.3)
        self.assertEqual(angle_at(0.15), angle_at(0.15))

    def test_bpm_speed(self):
        self.assertAlmostEqual(2 * math.pi * (120 / 60) / 4, math.pi)

    def test_loop_settings_json_safe(self):
        settings = {"loop": {"enabled": True, "count": 0},
                    "license": "remix-ok"}
        self.assertEqual(json.loads(json.dumps(settings)), settings)



# --- プラグイン機構の鏡写し（core/plugin_registry.gd / timeline_bands.gd） ---
TRACK_EVENTS = {
    "track.stroke": ["stroke", "redo_stroke", "undo_stroke", "clear"],
    "track.rotation": ["spin_impulse", "set_physics",
                       "scratch_begin", "scratch_sample", "scratch_end"],
    "track.dialogue": ["dialogue_show", "dialogue_hide"],
    "track.background_music": ["background", "music_start", "music_stop"],
    "track.disk_settings": ["init", "set_shape", "set_disk_color",
                            "set_edge_color", "disk_image"],
}
KNOWN_IDS = set(TRACK_EVENTS) | {"tool.stamp_pen", "effect.sparkle",
                                 "shape.disk_shapes"}


def required_for_events(events):
    out = set()
    for e in events:
        for tid, types in TRACK_EVENTS.items():
            if e["type"] in types:
                out.add(tid)
        if e["type"] in ("stroke", "redo_stroke") and \
                e.get("data", {}).get("pen_shape") in ("heart", "note", "star"):
            out.add("tool.stamp_pen")
    return sorted(out)


def unknown_event_types(events):
    known = {t for types in TRACK_EVENTS.values() for t in types}
    return sorted({e["type"] for e in events if e["type"] not in known})


class TestPlugins(unittest.TestCase):
    EVENTS = [
        {"t": 0.0, "type": "init", "data": {}},
        {"t": 0.5, "type": "stroke", "data": {"pen_shape": "heart"}},
        {"t": 1.0, "type": "dialogue_show", "data": {"text": "やあ"}},
        {"t": 4.0, "type": "future_hologram", "data": {}},
    ]

    def test_required_plugins(self):
        req = required_for_events(self.EVENTS)
        self.assertIn("tool.stamp_pen", req)
        self.assertIn("track.dialogue", req)
        self.assertTrue(set(req) <= KNOWN_IDS)

    def test_unknown_events(self):
        self.assertEqual(unknown_event_types(self.EVENTS),
                         ["future_hologram"])

    def test_plugin_settings_dict_json_safe(self):
        settings = {"effect.sparkle": False, "tool.stamp_pen": True,
                    "track.stroke": True}
        self.assertEqual(json.loads(json.dumps(settings)), settings)

    def test_missing_plugins(self):
        req = ["track.stroke", "effect.unknown_fx"]
        self.assertEqual([r for r in req if r not in KNOWN_IDS],
                         ["effect.unknown_fx"])

if __name__ == "__main__":
    unittest.main()
