"""End-to-end playback checks for a fresh, disposable Android emulator."""

import argparse
import contextlib
import json
import re
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit


APP = "com.sn1derhere.kazumi.tv"
PORT = 18763
OUT = Path("build/tv-playback")
DEFAULT_APK = "build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk"


def command(*args, timeout=35):
    return subprocess.check_output([str(arg) for arg in args], timeout=timeout)


def make_card(dest):
    # Red until 8 s, blue until 18 s, green thereafter. Black and white
    # stripes at the sides make letterboxing and wrong scaling visible.
    command(
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
        "-f", "lavfi", "-i", "color=c=0xe63737:s=320x180:r=12:d=120",
        "-vf", "drawbox=c=0x2959df:t=fill:enable='gte(t,8)',"
        "drawbox=c=0x24c358:t=fill:enable='gte(t,18)',"
        "drawbox=x=8:w=18:c=white:t=fill,drawbox=x=294:w=18:c=black:t=fill",
        "-an", "-c:v", "libx264", "-profile:v", "baseline", "-pix_fmt", "yuv420p",
        "-preset", "veryfast", "-g", 12, "-movflags", "+faststart", dest,
    )


def dominant(path):
    rgb = command(
        "ffmpeg", "-v", "error", "-i", path, "-frames:v", 1,
        "-vf", "crop=iw/4:ih/5,scale=2:2:flags=area",
        "-pix_fmt", "rgb24", "-f", "rawvideo", "-",
    )
    values = [sum(rgb[i::3]) // 4 for i in range(3)]
    best, other, _ = sorted(values, reverse=True)
    return "rgb"[values.index(best)] if best - other > 55 and best > 115 else "?"


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        path = urlsplit(self.path).path
        media = path in ("/card1.mp4", "/card2.mp4")
        start = 0
        status = 200
        if media:
            data = self.server.card
        elif path == "/search":
            data = b'<article class="result"><h2><a href="/list">ColorCards</a></h2></article>'
        elif path == "/list":
            data = (b'<div class="road"><a href="/play1">EP1</a>'
                    b'<a href="/play2">EP2</a></div>')
        elif path in ("/play1", "/play2"):
            src = f"http://127.0.0.1:{PORT}/card{path[-1]}.mp4"
            data = f'<video preload="metadata" muted src="{src}"></video>'.encode()
        else:
            self.send_error(404)
            return
        if not media:
            data = b"<!doctype html><html><body>" + data + b"</body></html>"
        end = len(data) - 1
        header = self.headers.get("Range", "")
        if media and header:
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", header)
            if not match or int(match[1]) >= len(data):
                self.send_error(416)
                return
            start = int(match[1])
            end = min(end, int(match[2] or end))
            if end < start:
                self.send_error(416)
                return
            status = 206
        self.server.seen.add(path)
        self.send_response(status)
        self.send_header("Content-Type", "video/mp4" if media else "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(end - start + 1))
        if media:
            self.send_header("Accept-Ranges", "bytes")
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
        self.end_headers()
        if self.command != "HEAD":
            with contextlib.suppress(ConnectionResetError, BrokenPipeError):
                self.wfile.write(data[start:end + 1])


@contextlib.contextmanager
def serve():
    with tempfile.TemporaryDirectory() as folder:
        card = Path(folder) / "card.mp4"
        make_card(card)
        with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
            server.card = card.read_bytes()
            server.seen = set()
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                yield server
            finally:
                server.shutdown()


class Lab:
    def __init__(self):
        serial = command("adb", "get-serialno").decode().strip()
        if not re.fullmatch(r"emulator-\d+", serial):
            raise RuntimeError("Select one disposable Android emulator")
        self.serial = serial
        if self.adb("shell", "getprop", "ro.kernel.qemu").strip() != b"1":
            raise RuntimeError("An emulator is required")
        self.samples = []
        self.last = None

    def adb(self, *args, timeout=35):
        return command("adb", "-s", self.serial, *args, timeout=timeout)

    def key(self, key):
        self.adb("shell", "input", "keyevent", "KEYCODE_" + key)

    def double(self, key):
        # One Android shell command keeps adb startup out of the tap interval.
        code = "KEYCODE_" + key
        self.adb("shell", "input", "keyevent", code, code)

    def sample(self):
        rows = self.adb("logcat", "-d", "-v", "raw", "-s", "flutter:I").decode(
            errors="replace").splitlines()
        for line in reversed(rows):
            if "KZLAB {" in line:
                return json.loads(line.split("KZLAB ", 1)[1])
        return None

    def wait(self, label, check, timeout=30):
        limit = time.monotonic() + timeout
        while time.monotonic() < limit:
            state = self.sample()
            if state:
                self.last = state
                if check(state):
                    print(label, state, flush=True)
                    self.samples.append({"step": label, **state})
                    return state
            time.sleep(0.35)
        raise RuntimeError(f"Timed out waiting for {label}. Last sample: {self.last}")

    def shot(self, label, color=None):
        path = OUT / (label + ".png")
        for _ in range(5):
            path.write_bytes(self.adb("exec-out", "screencap", "-p"))
            if color is None or dominant(path) == color:
                return
            time.sleep(0.45)
        raise AssertionError(f"{label}: expected {color}, got {dominant(path)}")

    def launch(self, saved=0):
        self.adb("logcat", "-c")
        result = self.adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN",
                          "-c", "android.intent.category.LEANBACK_LAUNCHER",
                          "-n", APP + "/com.example.kazumi.MainActivity")
        if b"Status: ok" not in result:
            raise RuntimeError(f"Activity launch failed: {result!r}")
        state = self.wait("Source ready", lambda s: s["source"] and not s["video"], 65)
        if state["history"] != saved:
            raise AssertionError(f"Expected persisted progress {saved}, got {state['history']}")
        time.sleep(1.5)
        # Leave Android's initial touch mode, then move from the source
        # header to its only result. Further Down events stay on this row.
        self.key("DPAD_DOWN")
        time.sleep(0.5)
        self.key("DPAD_DOWN")
        time.sleep(0.6)
        self.shot("07-reopened" if saved else "01-source")
        self.key("DPAD_CENTER")
        self.wait("Real video page", lambda s: s["video"], 20)
        self.wait("Playing", lambda s: s["playing"] and s["duration"] >= 119000
                  and s["episode"] == 1 and s["url"].endswith("/card1.mp4")
                  and s["offset"] == saved // 1000
                  and saved + 800 <= s["position"] <= saved + 7000, 55)

    def change_rate(self, speed_up):
        self.double("DPAD_DOWN")
        time.sleep(1.5)
        self.shot("11-speed" if speed_up else "12-restore")
        for key in ["DPAD_DOWN", "DPAD_DOWN"] + (["DPAD_RIGHT"] if speed_up else []):
            self.key(key)
            time.sleep(0.4)
        self.key("DPAD_CENTER")
        # Compare media time with elapsed time, independently of the menu label.
        # Fit the slope over several 500 ms updates to smooth log sampling jitter.
        time.sleep(1.5)
        points = []
        for _ in range(17):
            before = time.monotonic()
            state = self.sample()
            if not state or not state["playing"] or state["episode"] != 2:
                raise AssertionError(f"Lost playback during speed check: {state}")
            points.append(((before + time.monotonic()) / 2, state["position"] / 1000))
            time.sleep(0.5)
        mean_time = sum(t for t, _ in points) / len(points)
        rate = sum((t - mean_time) * pos for t, pos in points) / sum(
            (t - mean_time) ** 2 for t, _ in points)
        expected = 1.25 if speed_up else 1.0
        self.samples.append({"step": "Speed", "expected": expected, "measured": rate})
        print(f"Requested {expected}x, measured {rate:.3f}x", flush=True)
        if abs(rate - expected) > 0.11:
            raise AssertionError("Playback speed did not follow the remote control")

    def exercise(self, episodes):
        self.launch()
        self.key("DPAD_CENTER")
        state = self.wait("Paused", lambda s: s["video"] and not s["playing"]
                          and s["duration"] >= 119000, 10)
        self.shot("02-paused", "r")
        time.sleep(1.2)
        still = self.sample()
        if still["playing"] or abs(still["position"] - state["position"]) > 450:
            raise AssertionError("Pause did not hold")
        for step, key, delta, color in [
            ("03-forward", "DPAD_RIGHT", 10000, "b"),
            ("04-rewind", "DPAD_LEFT", -10000, "r"),
            ("05-forward", "DPAD_RIGHT", 10000, "b"),
            ("06-forward", "DPAD_RIGHT", 10000, "g"),
        ]:
            target = state["position"] + delta
            self.key(key)
            state = self.wait(step, lambda s: not s["playing"]
                              and abs(s["position"] - target) < 1800, 12)
            self.shot(step, color)
        self.key("DPAD_CENTER")
        self.wait("History updated", lambda s: s["playing"] and s["history"] >= 19000
                  and s["historyEpisode"] == 1 and s["position"] > state["position"] + 1500, 15)
        self.key("BACK")
        closed = self.wait("Exited player", lambda s: not s["video"] and s["history"] >= 19000)
        time.sleep(1)
        self.adb("shell", "am", "force-stop", APP)
        self.launch(closed["history"])
        self.shot("08-cold-resume", "g")
        if episodes:
            self.key("DPAD_UP")
            time.sleep(0.65)
            self.key("DPAD_RIGHT")
            self.wait("Top row", lambda s: s["button"] == "画中画", 8)
            self.shot("08-top-row")
            self.key("BACK")
            self.wait("Back hides controls", lambda s: s["video"] and not s["bar"], 8)
            self.double("DPAD_UP")
            self.wait("Episode picker", lambda s: s["picker"], 8)
            self.shot("08-episodes")
            self.key("BACK")
            self.wait("Close picker", lambda s: s["video"] and not s["picker"], 8)
            time.sleep(0.6)
            self.double("DPAD_DOWN")
            time.sleep(1.5)
            self.shot("09-controls")
            self.key("DPAD_RIGHT")
            time.sleep(0.5)
            self.key("DPAD_CENTER")
            self.wait("Episode 2", lambda s: s["playing"] and s["episode"] == 2
                      and s["url"].endswith("/card2.mp4") and s["offset"] == 0
                      and 700 <= s["position"] <= 7000, 45)
            self.shot("10-next-episode", "r")
            self.change_rate(True)
            self.change_rate(False)
            self.key("DPAD_DOWN")
            self.wait("Bottom row", lambda s: s["button"] == "打开弹幕", 8)
            self.shot("13-bottom-row")
            self.key("DPAD_CENTER")
            self.wait("Show TV comments", lambda s: s["comments"] == 50 and s["danmaku"], 15)
            time.sleep(2.5)
            self.shot("13-comments")
            for mode, steps in [("sharpen", 1), ("efficiency", 1), ("off", -2)]:
                self.key("DPAD_DOWN")
                self.wait("Comment toggle", lambda s: s["button"] == "关闭弹幕", 8)
                self.key("DPAD_RIGHT")
                self.wait("Comment settings", lambda s: s["button"] == "弹幕设置", 8)
                self.key("DPAD_RIGHT")
                self.wait("Resolution button", lambda s: s["button"] == "超分辨率", 8)
                self.shot("14-button-" + mode)
                self.key("DPAD_CENTER")
                time.sleep(0.8)
                for _ in range(abs(steps)):
                    self.key("DPAD_DOWN" if steps > 0 else "DPAD_UP")
                    time.sleep(0.35)
                time.sleep(0.7)
                self.shot("14-select-" + mode)
                self.key("DPAD_CENTER")
                self.wait("Super resolution: " + mode, lambda s: s["sr"] == mode, 15)
                time.sleep(1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", default=DEFAULT_APK)
    parser.add_argument("--episodes", action="store_true")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    lab = Lab()
    with serve() as server:
        lab.adb("reverse", f"tcp:{PORT}", f"tcp:{server.server_port}")
        try:
            lab.adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
            lab.adb("shell", "wm", "dismiss-keyguard")
            lab.adb("shell", "wm", "density", "213")
            lab.adb("shell", "am", "force-stop", APP)
            lab.adb("install", "-r", args.apk, timeout=130)
            lab.exercise(args.episodes)
            expected = {"/search", "/list", "/play1", "/card1.mp4"}
            if args.episodes:
                expected.update({"/play2", "/card2.mp4"})
            if not expected.issubset(server.seen):
                raise AssertionError(f"Missing fixture requests: {expected - server.seen}")
            print("Playback checks passed", flush=True)
        except Exception:
            with contextlib.suppress(Exception):
                lab.shot("failure")
            raise
        finally:
            (OUT / "measurements.json").write_text(
                json.dumps({"paths": sorted(server.seen), "samples": lab.samples,
                            "last": lab.last}, indent=2), encoding="utf-8")
            (OUT / "runtime.log").write_bytes(
                lab.adb("logcat", "-d", "-s", "flutter:I", "AndroidRuntime:E", "libc:F"))
            lab.adb("reverse", "--remove", f"tcp:{PORT}")


if __name__ == "__main__":
    main()
