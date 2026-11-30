"""Exercise the fnOS media UI and playback against a local contract fixture."""

import contextlib
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request, urlopen


SCRIPT = Path(__file__).resolve().parents[1] / "src/common/scripts/emby"
USER = "fixture-user"
PASSWORD = "fixture-password"
TOKEN = "mock-fnos-token"
PREFIX = "/v/api/v1"
STUB = """
local utils = require("mp.utils")
local menu
mp.register_script_message("open-menu", function(value)
    menu = utils.parse_json(value)
    mp.set_property_native("user-data/test-menu", menu)
end)
mp.register_script_message("close-menu", function()
    menu = nil
    mp.del_property("user-data/test-menu")
end)
mp.register_script_message("activate", function(index)
    if not menu then return end
    mp.commandv("script-message-to", "emby", "menu-callback", utils.format_json({
        type = "activate", value = menu.items[tonumber(index)].value,
    }))
end)
"""


def wait(callback, label):
    until = time.monotonic() + 15
    while time.monotonic() < until:
        if (value := callback()):
            return value
        time.sleep(0.05)
    raise AssertionError("timed out waiting for " + label)


class Player:
    def __init__(self, conn):
        self.conn = conn
        self.inbox = conn.makefile()
        self.number = 0

    def call(self, *command):
        self.number += 1
        self.conn.sendall(json.dumps({"command": command, "request_id": self.number}).encode() + b"\n")
        for line in self.inbox:
            reply = json.loads(line)
            if reply.get("request_id") == self.number:
                assert reply["error"] in ("success", "property unavailable", "property not found"), reply["error"]
                return reply.get("data")
        raise AssertionError("closed IPC connection")

    def get(self, name):
        return self.call("get_property", name)

    def menu(self, title, entry=None):
        def current():
            menu = self.get("user-data/test-menu")
            if menu and menu["title"] == title:
                labels = [row["title"] for row in menu["items"]]
                if entry is None or entry in labels:
                    return labels
        return wait(current, title)

    def pick(self, title, entry):
        index = self.menu(title, entry).index(entry) + 1
        previous = self.get("user-data/test-menu")
        self.call("script-message-to", "uosc", "activate", str(index))
        wait(lambda: self.get("user-data/test-menu") != previous, "menu action " + entry)

    def enter(self, value):
        time.sleep(0.45)
        for char in value:
            self.call("keypress", "SPACE" if char == " " else char)
            time.sleep(0.015)
        self.call("keypress", "ENTER")
        time.sleep(0.18)


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, data, content_type="application/json", status=200, headers=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def reply(self, data=None, code=0):
        self.send(json.dumps({"code": code, "data": data}).encode())

    def do_POST(self):
        self.route(json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))) or b"{}"))

    def do_GET(self):
        self.route({})

    def route(self, body):
        path = urlsplit(self.path).path.removeprefix(PREFIX)
        server = self.server
        if path == "/login":
            if body.get("username") == USER and body.get("password") == PASSWORD:
                server.logins += 1
                self.reply({"token": TOKEN, "uid": "1"})
            else:
                self.reply(code=401)
            return
        if path == "/fixture.mkv":
            assert self.headers.get("Authorization") is None
            self.send(server.clip, "video/x-matroska")
            return
        if self.headers.get("Authorization") != TOKEN:
            self.reply(code=401)
            return
        movie = {"guid": "film-1", "type": "Movie", "title": "Fixture Movie",
                 "duration": 24, "poster": "/v/poster.jpg"}
        series = {"guid": "show-1", "type": "TV", "title": "Fixture Series"}
        episodes = [{"guid": f"ep-{i}", "title": f"Episode {i}", "type": "Episode", "parent_guid": "season-1",
                     "episode_number": i, "duration": 24} for i in (1, 2)]
        items = {x["guid"]: x for x in [movie, *episodes]}
        if path == "/user/info":
            self.reply({"uid": "1"})
        elif path == "/mediadb/list":
            self.reply([{"guid": "library-1", "name": "Test Videos"}])
        elif path in ("/item/list", "/search/list"):
            self.reply({"list": [movie, series], "total": 2})
        elif path == "/season/list/show-1":
            self.reply([{"guid": "season-1", "title": "Season 1"}])
        elif path == "/episode/list/season-1":
            self.reply(episodes)
        elif path == "/play/list":
            self.reply([{**items[key], "ts": value} for key, value in server.positions.items()])
        elif path == "/play/info":
            identifier = body["item_guid"]
            self.reply({"item": items[identifier], "ts": server.positions.get(identifier, 0),
                        "parent_guid": items[identifier].get("parent_guid"), "media_guid": "original"})
        elif path.startswith("/stream/list/"):
            self.reply({"video_streams": [{"media_guid": "original", "guid": "video-1", "title": "Original"}],
                        "subtitle_streams": [{"guid": "subtitle-1", "is_external": 1, "format": "srt"}]})
        elif path == "/stream":
            assert body["media_guid"] == "original"
            self.reply({})
        elif path == "/play/record":
            assert body["media_guid"] == "original" and body["video_guid"] == "video-1"
            server.positions[body["item_guid"]] = body["ts"]
            self.reply()
        elif path == "/media/range/original":
            content = server.clip
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
            if match:
                start = int(match[1])
                end = min(len(content) - 1, int(match[2])) if match[2] else len(content) - 1
                server.ranges.append(start)
                self.send(content[start:end + 1], "video/x-matroska", 206,
                          {"Content-Range": f"bytes {start}-{end}/{len(content)}", "Accept-Ranges": "bytes"})
            else:
                self.send(content, "video/x-matroska", headers={"Accept-Ranges": "bytes"})
        elif path == "/subtitle/dl/subtitle-1":
            self.send(b"1\n00:00:00,000 --> 00:00:18,000\nfnOS fixture\n", "text/plain")
        elif path == "/v/poster.jpg":
            self.send(server.poster, "image/jpeg")
        elif path == "/logout":
            self.reply()
        else:
            self.reply(code=404)


@contextlib.contextmanager
def player(root, exe, script):
    ipc = root / "mpv.sock"
    ipc.unlink(missing_ok=True)
    stub = root / "uosc.lua"
    stub.write_text(STUB)
    logfile = root / "mpv.log"
    with logfile.open("w") as output:
        proc = subprocess.Popen([exe, "--config-dir=" + str(root), "--idle=yes", "--pause=yes", "--vo=null",
                                 "--ao=null", "--cache=no", "--script-opts=emby-library-open_browser=no",
                                 "--script=" + str(script), "--script=" + str(stub), "--input-ipc-server=" + str(ipc)],
                                stdout=output, stderr=output,
                                env={**os.environ, "TMPDIR": str(root), "XDG_CACHE_HOME": str(root / "cache"),
                                     "PATH": str(root) + os.pathsep + os.environ["PATH"], "TEST_KEYRING": str(root / "keyring"),
                                     "TEST_CLIPBOARD": str(root / "clipboard"), "WAYLAND_DISPLAY": ""})
        try:
            wait(ipc.exists, "IPC")
            with socket.socket(socket.AF_UNIX) as conn:
                conn.settimeout(12)
                conn.connect(str(ipc))
                client = Player(conn)
                client.call("script-message-to", "emby", "uosc-version")
                yield client
                client.call("quit")
                proc.wait(timeout=10)
            log = logfile.read_text()
            assert PASSWORD not in log and TOKEN not in log
            assert "Lua error" not in log
        except BaseException:
            print(logfile.read_text().replace(PASSWORD, "[password]").replace(TOKEN, "[token]"), file=sys.stderr)
            raise
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()


def bridge(root):
    ready = wait(lambda: next(root.glob("mpv-emby-*/ready.json"), None), "poster bridge")
    url = json.loads(ready.read_text())["url"]
    addr, key = url.split("/#")
    def request(endpoint, body=None):
        payload = json.dumps(body).encode() if body is not None else None
        req = Request(addr + "/api/" + endpoint, data=payload,
                      headers={"X-MPV-Library": key, "Content-Type": "application/json"})
        with urlopen(req, timeout=20) as response:
            return response.read()
    return request


def verify(exe, script):
    with tempfile.TemporaryDirectory(prefix="mpv-fnos-") as temp, ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        root = Path(temp)
        keyring = root / "secret-tool"
        keyring.write_text('''#!/bin/sh
case "$1" in
    store) cat > "$TEST_KEYRING" ;;
    lookup) cat "$TEST_KEYRING" ;;
    clear) rm -f "$TEST_KEYRING" ;;
    *) exit 1 ;;
esac
''')
        keyring.chmod(0o700)
        for command in ("xclip", "wl-paste"):
            tool = root / command
            tool.write_text('#!/bin/sh\ncat "$TEST_CLIPBOARD"\n')
            tool.chmod(0o700)
        clip = root / "clip.mkv"
        poster = root / "poster.jpg"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=320x180:r=15",
                        "-t", "24", "-c:v", "mpeg4", "-g", "15", "-q:v", "2", str(clip)], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-i", str(clip), "-frames:v", "1", "-threads", "1", str(poster)], check=True)
        server.clip, server.poster = clip.read_bytes(), poster.read_bytes()
        server.positions, server.ranges, server.logins = {"ep-2": 4}, [], 0
        threading.Thread(target=server.serve_forever, daemon=True).start()
        base = f"http://127.0.0.1:{server.server_port}"
        with player(root, exe, script) as p:
            p.call("script-message-to", "emby", "media-library", "en")
            p.pick("Add server account", "Service")
            p.pick("Service", "fnOS Media")
            p.pick("Add server account", "fnOS Media server URL (http:// or https://)")
            p.enter(base)
            p.pick("Add server account", "fnOS Media username")
            p.enter(USER)
            p.pick("Add server account", "Sign in")
            p.enter(PASSWORD)
            home = USER + " · fnOS Media"
            p.pick(home, "Media libraries")
            p.pick("Media libraries", "Test Videos")
            p.pick("Test Videos", "Fixture Series")
            p.pick("Fixture Series · Choose season", "Season 1")
            p.pick("Season 1", "Episode 2")
            p.pick("Episode 2", "Continue watching")
            wait(lambda: (p.get("time-pos") or 0) >= 3.5, "resume at four seconds")
            wait(lambda: any(x.get("external") for x in (p.get("track-list") or [])), "external subtitles")
            assert p.get("playlist-count") == 2
            p.call("seek", 12, "absolute+exact")
            wait(lambda: (p.get("time-pos") or 0) >= 11.8, "seek to 12 seconds")
            p.call("stop")
            wait(lambda: server.positions.get("ep-2", 0) >= 11, "stop progress")
            assert server.ranges
            p.call("script-message-to", "emby", "media-library", "en")
            p.pick(home, "Open poster library")
            get = bridge(root)
            assert json.loads(get("session"))["provider"] == "fnos"
            assert json.loads(get("home"))["resume"][0]["position"] >= 11
            assert get("image?id=film-1&tag=fnos&kind=Primary") == server.poster
            assert json.loads(get("play", {"id": "film-1"}))["ok"]
            p.call("stop")
            wait(lambda: p.get("idle-active"), "stop from posters")
            p.call("script-message-to", "emby", "media-library", "en")
            p.pick(home, "Paste media URL")
            (root / "clipboard").write_text(base + "/fixture.mkv")
            p.call("keypress", "Ctrl+v")
            time.sleep(0.3)
            p.call("keypress", "ENTER")
            wait(lambda: p.get("media-title") == "Network video" and p.get("video-format"), "pasted direct URL")
            p.call("stop")
        saved = (root / "media-library-profiles.json").read_text()
        assert TOKEN not in saved and PASSWORD not in saved
        assert json.loads(saved)["accounts"][0]["provider"] == "fnos"
        with player(root, exe, script) as p:
            p.call("script-message-to", "emby", "media-library", "en")
            p.pick("Media library", USER)
            p.enter(PASSWORD)
            p.pick(home, "Search titles")
            p.enter("Fixture")
            p.pick("Fixture", "Fixture Movie")
            p.menu("Fixture Movie", "Play")
            p.call("script-message-to", "emby", "media-library", "en")
            p.pick(home, "Switch or add account")
            p.pick("Media library", "Add server account")
            p.pick("Add server account", "Service")
            p.pick("Service", "fnOS Media")
            p.pick("Add server account", "fnOS Media server URL (http:// or https://)")
            p.enter(base)
            p.pick("Add server account", "fnOS Media username")
            p.enter(USER)
            p.pick("Add server account", "[ ] Sign in automatically (system keyring)")
            p.pick("Add server account", "Sign in")
            p.enter(PASSWORD)
            p.menu(home)
        saved = (root / "media-library-profiles.json").read_text()
        assert TOKEN not in saved and json.loads(saved)["accounts"][0]["auto_login"]
        with player(root, exe, script) as p:
            p.call("script-message-to", "emby", "media-library", "en")
            p.pick(home, "Manage account")
            p.pick(home, "Forget account")
            p.menu("Media library", "Add server account")
            wait(lambda: not (root / "keyring").exists(), "keyring removal")
        assert json.loads((root / "media-library-profiles.json").read_text())["accounts"] == []
        assert server.logins == 3
    print("PASS: fnOS mock login, persistence, browse/season, subtitle, Range, seek, stop/resume, posters, search, paste, keyring restore and forget")


if __name__ == "__main__":
    verify(sys.argv[1], Path(sys.argv[2]) if len(sys.argv) > 2 else SCRIPT)
