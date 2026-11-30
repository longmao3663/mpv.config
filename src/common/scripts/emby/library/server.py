"""Serve the Emby library on loopback for a single logged-in mpv process."""
import argparse
from collections import OrderedDict
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
from threading import Lock, Thread
import time
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, quote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
import webbrowser


ROOT = Path(__file__).resolve().parent
STATIC = {"/": ("index.html", "text/html; charset=utf-8"),
          "/app.css": ("app.css", "text/css; charset=utf-8"),
          "/app.js": ("app.js", "text/javascript; charset=utf-8")}
ITEM_TYPES = "Movie,Series,Episode,Video,Folder,CollectionFolder,BoxSet"
VIDEO_TYPES = "Movie,Series,Episode,Video"
IMAGE_TYPES = {"image/jpeg", "image/png", "image/webp", "image/avif", "image/gif"}
POSTER_BUDGET = 32 * 1024 * 1024
PLAY_TIMEOUT = 45
HEARTBEAT_TIMEOUT = 18


class ApiError(Exception):
    def __init__(self, status, code):
        self.status = status
        self.code = code


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def item_id(value):
    if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.:-]{0,127}", value):
        raise ApiError(400, "invalid")
    return quote(value, safe="")


def image_for(item, kind):
    images = item.get("ImageTags") or {}
    if kind == "Primary":
        if images.get("Primary"):
            return {"id": item["Id"], "tag": images["Primary"], "kind": kind}
        if item.get("SeriesId") and item.get("SeriesPrimaryImageTag"):
            return {"id": item["SeriesId"], "tag": item["SeriesPrimaryImageTag"], "kind": kind}
    if kind == "Backdrop":
        if item.get("BackdropImageTags"):
            return {"id": item["Id"], "tag": item["BackdropImageTags"][0], "kind": kind}
        if item.get("ParentBackdropItemId") and item.get("ParentBackdropImageTags"):
            return {"id": item["ParentBackdropItemId"], "tag": item["ParentBackdropImageTags"][0], "kind": kind}
    return None


def media(item, detailed=False):
    user_data = item.get("UserData") or {}
    dto = {
        "id": item["Id"], "title": item.get("Name") or "Emby", "type": item.get("Type"),
        "folder": item.get("IsFolder", False), "series": item.get("SeriesName"),
        "year": item.get("ProductionYear"), "episode": item.get("IndexNumber"),
        "season": item.get("ParentIndexNumber"), "rating": item.get("CommunityRating"),
        "duration": (item.get("RunTimeTicks") or 0) / 10_000_000,
        "position": (user_data.get("PlaybackPositionTicks") or 0) / 10_000_000,
        "played": user_data.get("Played", False),
        "poster": image_for(item, "Primary"), "backdrop": image_for(item, "Backdrop"),
    }
    if detailed:
        dto.update(overview=item.get("Overview") or "", genres=item.get("Genres") or [],
                   certificate=item.get("OfficialRating"),
                   people=[{"name": person.get("Name"), "role": person.get("Role") or person.get("Type"),
                            "portrait": image_for({"Id": person.get("Id"),
                                                   "ImageTags": {"Primary": person.get("PrimaryImageTag")}},
                                                  "Primary") if person.get("Id") else None}
                           for person in (item.get("People") or [])[:18]],
                   versions=[{"id": source["Id"], "name": source.get("Name") or source["Id"],
                              "height": next((stream.get("Height") for stream in source.get("MediaStreams", [])
                                              if stream.get("Type") == "Video"), None)}
                             for source in (item.get("MediaSources") or []) if source.get("Id")])
    return dto


def slice_items(result):
    items = result.get("Items") or []
    return {"items": [media(item) for item in items if item.get("Id")],
            "total": result.get("TotalRecordCount") or 0}


def write_json(path, data):
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    temp.replace(path)


class Library:
    def __init__(self, directory, session):
        self.directory = directory
        self.session = session
        self.base = session["base"]
        self.user = item_id(session["user"])
        self.items = f"/Users/{self.user}/Items"
        self.opener = build_opener(NoRedirect())
        self.key = secrets.token_urlsafe(32)
        self.images = OrderedDict()
        self.image_bytes = 0
        self.cache_lock = Lock()
        self.play_lock = Lock()

    def emby(self, path, **params):
        return json.loads(self.fetch(path, params, "application/json")[0])

    def fetch(self, path, params, accept, body=None, headers=None):
        url = self.base + path + ("?" + urlencode(params) if params else "")
        headers = headers if headers is not None else {
            "X-Emby-Authorization": self.session["authorization"], "Accept": accept,
        }
        request = Request(url, data=body, headers=headers)
        try:
            with self.opener.open(request, timeout=8) as response:
                result = response.read(4 * 1024 * 1024 + 1)
                if len(result) > 4 * 1024 * 1024:
                    raise ApiError(502, "response_large")
                return result, response.headers.get_content_type()
        except HTTPError as error:
            if error.code in (401, 403, 404):
                if error.code == 401:
                    try:
                        (self.directory / "expired").touch()
                    except FileNotFoundError:
                        pass
                raise ApiError(error.code, {401: "auth", 403: "forbidden", 404: "missing"}[error.code]) from None
            raise ApiError(502, "server") from None
        except (TimeoutError, URLError, OSError):
            raise ApiError(502, "unreachable") from None

    def get(self, route, query):
        if route == "session":
            return {"name": self.session["username"], "locale": self.session["locale"]}
        if route == "views":
            return slice_items(self.emby(f"/Users/{self.user}/Views"))
        if route == "home":
            recent = self.emby(self.items + "/Latest", Limit=12, GroupItems="true",
                               IncludeItemTypes=VIDEO_TYPES, Fields="Overview")
            resume = slice_items(self.emby(self.items + "/Resume", MediaTypes="Video", Limit=12,
                                           EnableUserData="true"))
            return {"latest": [media(item) for item in recent if item.get("Id")], "resume": resume["items"]}
        if route == "items":
            return self.browse(query)
        if route == "genres":
            args = dict(UserId=self.user, Recursive="true", IncludeItemTypes=VIDEO_TYPES,
                        SortBy="SortName", Limit=100)
            if query.get("parent"):
                args["ParentId"] = item_id(query["parent"])
            return {"genres": [item["Name"] for item in self.emby("/Genres", **args).get("Items", [])
                               if item.get("Name")]}
        if route == "detail":
            return media(self.emby(self.items + "/" + item_id(query.get("id")),
                                   Fields="Overview,People,Genres,MediaSources,ParentId",
                                   EnableUserData="true"), detailed=True)
        if route == "seasons":
            return slice_items(self.emby("/Shows/" + item_id(query.get("id")) + "/Seasons", UserId=self.user))
        if route == "episodes":
            args = dict(UserId=self.user, SeasonId=item_id(query.get("season")), EnableUserData="true",
                        Fields="Overview", Limit=40, StartIndex=self.offset(query))
            return slice_items(self.emby("/Shows/" + item_id(query.get("id")) + "/Episodes", **args))
        raise ApiError(404, "missing")

    @staticmethod
    def offset(query):
        return min(1_000_000, max(0, int(query.get("start") or "0")))

    def browse(self, query):
        args = dict(Limit=36, StartIndex=self.offset(query), EnableUserData="true", Fields="Overview")
        scope = query.get("scope")
        if scope == "resume":
            args["MediaTypes"] = "Video"
            return slice_items(self.emby(self.items + "/Resume", **args))
        text = query.get("q", "").strip()[:160]
        genre = query.get("genre", "")[:80]
        sort = query.get("sort")
        args["SortBy"], args["SortOrder"] = {
            "recent": ("DateCreated", "Descending"), "year": ("ProductionYear,SortName", "Descending"),
            "rating": ("CommunityRating,SortName", "Descending"),
        }.get(sort, ("SortName", "Ascending"))
        kind = query.get("kind")
        args["IncludeItemTypes"] = kind if kind in ("Movie", "Series", "Episode") else ITEM_TYPES
        if query.get("parent"):
            args["ParentId"] = item_id(query["parent"])
        if text:
            args["SearchTerm"] = text
        if genre:
            args["Genres"] = genre
        if query.get("watched") in ("true", "false"):
            args["IsPlayed"] = query["watched"]
        if text or genre or query.get("watched") or kind or scope == "latest" or not query.get("parent"):
            args["Recursive"] = "true"
            if args["IncludeItemTypes"] == ITEM_TYPES:
                args["IncludeItemTypes"] = VIDEO_TYPES
        return slice_items(self.emby(self.items, **args))

    def poster(self, params):
        identifier = item_id(params.get("id"))
        tag = params.get("tag", "")[:128]
        kind = params.get("kind")
        if kind not in ("Primary", "Backdrop") or not tag:
            raise ApiError(400, "invalid")
        width = 1440 if kind == "Backdrop" else 420
        key = (identifier, kind, tag)
        now = time.monotonic()
        with self.cache_lock:
            stored = self.images.pop(key, None)
            if stored and now < stored[2]:
                self.images[key] = stored
                return stored[:2]
            if stored:
                self.image_bytes -= len(stored[0])
        result, content_type = self.fetch(f"/Items/{identifier}/Images/{kind}",
                                          {"MaxWidth": width, "Tag": tag, "Quality": 85}, "image/*")
        if content_type not in IMAGE_TYPES:
            raise ApiError(502, "invalid")
        with self.cache_lock:
            old_value = self.images.pop(key, None)
            if old_value:
                self.image_bytes -= len(old_value[0])
            while self.images and (self.image_bytes + len(result) > POSTER_BUDGET or len(self.images) >= 160):
                _, old_value = self.images.popitem(last=False)
                self.image_bytes -= len(old_value[0])
            self.images[key] = (result, content_type, now + 900)
            self.image_bytes += len(result)
        return result, content_type

    def play(self, data):
        identifier = data.get("id")
        item_id(identifier)
        source = data.get("source")
        if source is not None:
            item_id(source)
        if not self.play_lock.acquire(blocking=False):
            raise ApiError(409, "busy")
        ticket = secrets.token_hex(12)
        request = self.directory / "play.json"
        reply = self.directory / f"reply-{ticket}.json"
        try:
            # Only this process writes play.json, and mpv removes it when claimed.
            write_json(request, {"ticket": ticket, "id": identifier, "source": source,
                                 "restart": data.get("restart") is True, "expires": time.time() + PLAY_TIMEOUT})
            deadline = time.monotonic() + PLAY_TIMEOUT
            while time.monotonic() < deadline:
                if reply.exists():
                    result = json.loads(reply.read_text(encoding="utf-8"))
                    if result.get("ok"):
                        return result
                    raise ApiError(409, result.get("error", "playback"))
                time.sleep(0.1)
            raise ApiError(504, "play_timeout")
        finally:
            request.unlink(missing_ok=True)
            reply.unlink(missing_ok=True)
            self.play_lock.release()


class FnLibrary(Library):
    def __init__(self, directory, session):
        super().__init__(directory, {**session, "user": "fnos"})
        self.media_items = OrderedDict()

    def headers(self, accept):
        return {"Authorization": self.session["authorization"], "Cookie": "mode=relay", "Accept": accept,
                "Content-Type": "application/json"}

    def fn(self, path, params=None, body=None):
        post = json.dumps(body).encode() if body is not None else None
        response = json.loads(self.fetch("/v/api/v1" + path, params, "application/json", post,
                                         self.headers("application/json"))[0])
        status = response.get("code")
        if status in ("401", 401):
            (self.directory / "expired").touch()
            raise ApiError(401, "auth")
        if status in ("403", 403):
            raise ApiError(403, "forbidden")
        if status not in ("0", 0):
            raise ApiError(502, "unreachable")
        return response.get("data")

    @staticmethod
    def array(data):
        if isinstance(data, dict):
            data = data.get("list") or data.get("items")
        return data if isinstance(data, list) else []

    def item(self, raw, kind=None):
        if not isinstance(raw, dict):
            return None
        identifier = raw.get("item_guid") or raw.get("itemGuid") or raw.get("guid") or raw.get("mdb_guid")
        try:
            item_id(identifier)
        except ApiError:
            return None
        kind = kind or {"TV": "Series", "Directory": "Folder"}.get(raw.get("type"), raw.get("type"))
        if kind not in {"Series", "Folder", "Movie", "Video", "Episode", "Season", "CollectionFolder"}:
            return None
        poster = raw.get("poster") or raw.get("posters")
        # Resolve only server-provided, same-origin image paths. The renderer receives an opaque tag.
        poster_path = None
        if isinstance(poster, str):
            parsed = urlsplit(poster)
            if not parsed.scheme and not parsed.netloc and parsed.path.startswith("/v/") and not parsed.fragment:
                poster_path = poster
        with self.cache_lock:
            previous = self.media_items.pop(identifier, {})
            self.media_items[identifier] = {**previous, **raw, "normalized_type": kind,
                                            "poster_path": poster_path or previous.get("poster_path")}
            while len(self.media_items) > 2048:
                self.media_items.popitem(last=False)
        duration = raw.get("duration") or 0
        return {"id": identifier, "title": raw.get("title") or raw.get("name") or raw.get("mdb_name") or identifier,
                "type": kind, "folder": kind in ("Folder", "CollectionFolder"), "series": raw.get("tv_title"),
                "year": str(raw.get("release_date") or "")[:4], "episode": raw.get("episode_number"),
                "season": raw.get("season_number"), "rating": raw.get("vote_average"),
                "duration": duration, "position": raw.get("ts") or raw.get("watched_ts") or 0,
                "played": raw.get("watched") in (True, 1, "1"),
                "poster": {"id": identifier, "tag": "fnos", "kind": "Primary"} if poster_path else None}

    def listed(self, data, kind=None):
        results = [item for raw in self.array(data) if (item := self.item(raw, kind)) is not None]
        return {"items": results, "total": int(data.get("total") or len(results)) if isinstance(data, dict) else len(results)}

    def get(self, route, query):
        if route == "session":
            return {**super().get(route, query), "provider": "fnos"}
        if route == "views":
            return self.listed(self.fn("/mediadb/list"), "CollectionFolder")
        if route == "home":
            return {"latest": self.browse({"sort": "recent"})["items"][:12],
                    "resume": self.listed(self.fn("/play/list"))["items"][:12]}
        if route == "items":
            return self.browse(query)
        if route == "genres":
            return {"genres": []}
        if route == "detail":
            identifier = query.get("id")
            quoted_id = item_id(identifier)
            with self.cache_lock:
                raw = self.media_items.get(identifier, {}).copy()
            kind = raw.get("normalized_type")
            if kind == "Series":
                info, versions = {}, []
            else:
                info = self.fn("/play/info", body={"item_guid": identifier}) or {}
                raw.update(info.get("item") or {})
                raw["ts"] = info.get("ts") or raw.get("ts")
                streams = self.fn("/stream/list/" + quoted_id) or {}
                versions = [{"id": video["media_guid"], "name": video.get("title") or video["media_guid"],
                             "height": video.get("height")}
                            for video in streams.get("video_streams", []) if video.get("media_guid")]
            item = self.item(raw, kind)
            if not item:
                raise ApiError(404, "missing")
            return {**item, "overview": raw.get("overview") or "", "genres": [], "people": [], "versions": versions}
        if route == "seasons":
            return self.listed(self.fn("/season/list/" + item_id(query.get("id"))), "Season")
        if route == "episodes":
            items = self.listed(self.fn("/episode/list/" + item_id(query.get("season"))), "Episode")
            offset = self.offset(query)
            return {"items": items["items"][offset:offset + 40], "total": len(items["items"])}
        raise ApiError(404, "missing")

    def browse(self, query):
        scope = query.get("scope")
        offset = self.offset(query)
        if scope == "resume":
            items = self.listed(self.fn("/play/list"))["items"]
        elif query.get("q"):
            items = self.listed(self.fn("/search/list", {"q": query["q"][:160]}))["items"]
        else:
            parent = query.get("parent")
            with self.cache_lock:
                folder = self.media_items.get(parent, {}).get("normalized_type") == "Folder"
            kinds = {"Movie": "Movie", "Series": "TV", "Episode": "Episode"}
            sort = {"recent": "create_time", "year": "release_date", "rating": "vote_average"}.get(query.get("sort"))
            body = {"page": offset // 36 + 1, "page_size": 36, "exclude_grouped_video": 0 if folder else 1,
                    "sort_column": sort or "sort_title", "sort_type": "DESC" if sort else "ASC",
                    "tags": {"type": [kinds[query["kind"]]] if query.get("kind") in kinds else ["TV", "Movie", "Directory", "Video"]}}
            if parent:
                item_id(parent)
                body["parent_guid" if folder else "ancestor_guid"] = parent
            if query.get("watched") in ("true", "false"):
                body["tags"]["watched"] = [1 if query["watched"] == "true" else 0]
            return self.listed(self.fn("/item/list", body=body))
        return {"items": items[offset:offset + 36], "total": len(items)}

    def poster(self, params):
        with self.cache_lock:
            path = self.media_items.get(params.get("id"), {}).get("poster_path")
        if not path:
            raise ApiError(404, "missing")
        result, result_type = self.fetch(path, None, "image/*", headers=self.headers("image/*"))
        if result_type not in IMAGE_TYPES:
            raise ApiError(502, "invalid")
        return result, result_type


class Handler(BaseHTTPRequestHandler):
    timeout = 10

    def log_message(self, *_args):
        pass

    def respond(self, status, data, content_type="application/json; charset=utf-8"):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; "
                         "img-src 'self' blob:; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'")
        self.end_headers()
        if data:
            self.wfile.write(data)

    def json(self, status, data):
        self.respond(status, json.dumps(data, ensure_ascii=False).encode())

    def handle_request(self, is_post):
        library = self.server.library
        host = "127.0.0.1:" + str(self.server.server_port)
        try:
            if self.headers.get("Host") != host:
                raise ApiError(403, "forbidden")
            url = urlsplit(self.path)
            if not is_post and url.path in STATIC:
                filename, content_type = STATIC[url.path]
                self.respond(200, (ROOT / filename).read_bytes(), content_type)
                return
            key = self.headers.get("X-MPV-Library", "")
            if not key.isascii() or not hmac.compare_digest(key, library.key) or (
                self.headers.get("Origin") not in (None, "http://" + host)
            ):
                raise ApiError(403, "forbidden")
            if is_post:
                if url.path != "/api/play":
                    raise ApiError(404, "missing")
                if self.headers.get_content_type() != "application/json":
                    raise ApiError(400, "invalid")
                length = int(self.headers.get("Content-Length", "0"))
                if not 1 <= length <= 4096:
                    raise ApiError(400, "invalid")
                data = json.loads(self.rfile.read(length))
                if not isinstance(data, dict):
                    raise ApiError(400, "invalid")
                self.json(200, library.play(data))
                return
            query = {key: values[-1] for key, values in parse_qs(url.query, max_num_fields=16).items()}
            if url.path == "/api/image":
                data, media_type = library.poster(query)
                self.respond(200, data, media_type)
            elif url.path.startswith("/api/"):
                self.json(200, library.get(url.path.removeprefix("/api/"), query))
            else:
                raise ApiError(404, "missing")
        except ApiError as error:
            self.json(error.status, {"error": error.code})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except (ValueError, KeyError, TypeError):
            self.json(400, {"error": "invalid"})

    def do_GET(self):
        self.handle_request(False)

    def do_POST(self):
        self.handle_request(True)


def open_window(url):
    names = ("msedge", "chrome") if os.name == "nt" else ("google-chrome", "chromium", "chromium-browser", "microsoft-edge")
    browsers = [shutil.which(name) for name in names]
    if os.name == "nt":
        browsers.extend(Path(os.environ[var]) / product / "Application" / executable
                        for var in ("PROGRAMFILES", "PROGRAMFILES(X86)", "LOCALAPPDATA") if var in os.environ
                        for product, executable in (("Microsoft/Edge", "msedge.exe"), ("Google/Chrome", "chrome.exe")))
    elif sys.platform == "darwin":
        browsers.extend(Path("/Applications") / bundle / "Contents/MacOS" / executable
                        for bundle, executable in (("Google Chrome.app", "Google Chrome"),
                                                   ("Microsoft Edge.app", "Microsoft Edge")))
    for candidate in browsers:
        if candidate and Path(candidate).is_file():
            try:
                subprocess.Popen([str(candidate), "--app=" + url], stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=os.name != "nt")
                return True
            except OSError:
                continue
    return webbrowser.open_new(url)


def serve(directory, launch):
    session = json.loads(os.environ.pop("MPV_EMBY_LIBRARY"))
    library = FnLibrary(directory, session) if session.get("provider") == "fnos" else Library(directory, session)
    heartbeat = directory / "alive"
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        server.library = library
        server.timeout = 0.5
        url = f"http://127.0.0.1:{server.server_port}/#{library.key}"
        write_json(directory / "ready.json", {"url": url})
        if launch:
            def launch_browser():
                if not open_window(url):
                    (directory / "browser-failed").touch()

            Thread(target=launch_browser, daemon=True).start()
        while not (directory / "close").exists() and time.time() - heartbeat.stat().st_mtime < HEARTBEAT_TIMEOUT:
            server.handle_request()


def discard(directory):
    for child in directory.iterdir():
        if child.name in {"ready.json", "ready.tmp", "play.json", "play.tmp", "close", "browser-failed", "alive", "expired"} or (
            re.fullmatch(r"reply-[a-f0-9]{24}\.(json|tmp)", child.name)
        ):
            child.unlink(missing_ok=True)
    try:
        directory.rmdir()
    except OSError:
        pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("prepare", "serve", "open", "discard"))
    parser.add_argument("directory", nargs="?")
    parser.add_argument("--no-open", action="store_true")
    args = parser.parse_args()
    if sys.version_info < (3, 9):
        parser.error("Python 3.9 or newer is required")
    if args.action == "prepare":
        directory = Path(tempfile.mkdtemp(prefix="mpv-emby-"))
        (directory / "alive").touch()
        print(json.dumps({"directory": str(directory)}))
        return
    if not args.directory:
        parser.error("missing private directory")
    directory = Path(args.directory).resolve()
    if directory.parent != Path(tempfile.gettempdir()).resolve() or not directory.name.startswith("mpv-emby-"):
        parser.error("invalid private directory")
    if args.action == "discard":
        discard(directory)
        return
    if args.action == "open":
        open_window(json.loads((directory / "ready.json").read_text(encoding="utf-8"))["url"])
        return
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    try:
        serve(directory, not args.no_open)
    finally:
        discard(directory)


if __name__ == "__main__":
    main()
