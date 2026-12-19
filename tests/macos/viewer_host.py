"""Loopback signaling for two packaged viewer pages and an independent WebKit sender."""
import json
import threading
import uuid
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from queue import Queue, Empty


class ViewerHost(ThreadingHTTPServer):
    max_sessions = 4

    @property
    def handler(self):
        return Handler

    def __init__(self, root):
        self.root = root
        self.offers = Queue()
        self.pending = {}
        self.sessions = {}
        self.answered = []
        self.deleted = []
        self.keys = []
        self.pastes = []
        self.downloads = 0
        self.viewing = False
        self.delay = False
        self.blocked = threading.Event()
        self.resume = threading.Event()
        self.lock = threading.Lock()
        self.pages = []
        self.failure_sent = False
        self.focused = threading.Event()
        self.finish = threading.Event()
        self.checkpoint = None
        super().__init__(("127.0.0.1", 0), self.handler)

    def verify(self):
        if not self.failure_sent:
            raise RuntimeError("initial 503 was not released by viewer focus")
        if self.checkpoint is None:
            raise RuntimeError("missing dual-stream checkpoint")
        pages, sessions, answered, deleted = self.checkpoint
        print("pages", self.pages, "sessions", self.sessions, "answers", self.answered,
              "DELETE", self.deleted, "keys", self.keys, "downloads", self.downloads)
        if pages != ["/", "/", "/display/two"] or list(sessions.values()) != ["one", "two"]:
            raise RuntimeError("unexpected page or offer count")
        one, two = sessions
        if answered != [two, one] or deleted != [one]:
            raise RuntimeError("answer order or session retirement")
        if list(self.sessions.values())[2:] != ["two", "one"] or list(self.sessions)[2] not in self.deleted:
            raise RuntimeError("reopened display did not yield")
        matches = self.pastes == [{"text": "viewer-test"}]
        synchronized = self.keys.count(["KeyV", 5, 1])
        print("paste count", len(self.pastes), "fixture match", matches, "synchronized KeyV", synchronized)
        if not matches or synchronized != 1:
            raise RuntimeError("paste was not synchronized")
        if any(key in ("KeyW", "KeyM", "KeyQ") for key, *_ in self.keys) or self.downloads != 3:
            raise RuntimeError("local shortcut escaped or missing transfer")


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, request, address, server):
        super().__init__(request, address, server, directory=str(server.root))

    def log_message(self, *args):
        pass  # Never print the download query.

    def reply(self, obj=None, status=200, mime="application/json"):
        body = obj if isinstance(obj, bytes) else json.dumps(obj or {}).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if mime == "application/octet-stream":
            self.send_header("Content-Disposition", 'attachment; filename="viewer.txt"')
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        host = self.server
        if self.headers.get("Host") != f"127.0.0.1:{host.server_port}":
            return self.reply(status=400)
        if self.path == "/api/status":
            return self.reply(dict(name="Viewer", platform="macos", screenRecording=True, accessibility=True,
                                   sameDevice=False, language="en", codecs=["H264"], displays=[
                                       dict(id=i, name=i, width=320, height=180, pixelWidth=320, pixelHeight=180,
                                            refreshRate=60, primary=i == "one", isVirtual=False) for i in ("one", "two")]))
        if self.path == "/api/device":
            value = host.viewing
            if host.delay:
                host.delay = False
                host.blocked.set()
                host.resume.wait(5)
            return self.reply(dict(service="tailremote", name="Menu refreshed" if host.finish.is_set() else "Viewer", viewing=value))
        if self.path == "/sender":
            js = Path(__file__).with_name("viewer_sender.js").read_bytes()
            return self.reply(b"<script>" + js + b"</script>", mime="text/html")
        if self.path.startswith("/next/"):
            try:
                return self.reply(host.offers.get(timeout=15))
            except Empty:
                return self.reply(status=408)
        if self.path == "/state":
            return self.reply(dict(yielded=len(host.sessions) >= 4 and list(host.sessions)[2] in host.deleted, blocked=host.blocked.is_set(), retired=bool(host.deleted),
                                   pasted=["KeyV", 5, 1] in host.keys, offers=len(host.sessions)))
        if self.path == "/api/files/download?token=redirect":
            self.send_response(302)
            self.send_header("Location", "/api/files/download?token=synthetic")
            self.end_headers()
            return
        if self.path == "/api/files/download?token=slow":
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", "65536")
            self.end_headers()
            self.wfile.write(b"x" * 32768)
            host.finish.wait(15)
            return
        if self.path == "/api/files/download?token=synthetic":
            host.downloads += 1
            return self.reply(b"test-data", mime="application/octet-stream")
        if self.path.startswith("/api/"):
            return self.reply()
        if self.path in ("/", "/display/two", "/display/one"):
            host.pages.append(self.path)
            if len(host.pages) == 1:
                if not host.focused.wait(10):
                    return self.reply(status=408)
                host.failure_sent = True
                return self.reply(b"Unavailable", status=503, mime="text/html")
            self.path = "/index.html"
        return super().do_GET()

    def do_POST(self):
        host = self.server
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path == "/sender-error":
            print("WebRTC sender failed")
        if self.path == "/ice":
            index, count, masked, state = json.loads(body)
            if all(type(n) is int for n in (index, count, masked)) and state in (
                    "new", "checking", "connected", "completed", "failed", "disconnected", "closed"):
                print("sender", index, "candidates", count, "masked", masked, "ICE", state)
        if self.path == "/focused":
            host.focused.set()
        if self.path == "/checkpoint":
            host.checkpoint = (host.pages.copy(), host.sessions.copy(), host.answered.copy(), host.deleted.copy())
        if self.path == "/finish":
            host.finish.set()
        if self.path == "/api/offer":
            if len(host.sessions) >= host.max_sessions:
                return self.reply(status=503)
            data = json.loads(body)
            print("offer candidates", data["sdp"].count("a=candidate:"))
            sid = uuid.uuid4().hex
            waiter = Queue()
            with host.lock:
                host.pending[sid] = waiter
                host.sessions[sid] = data["displayID"]
            host.offers.put(dict(sid=sid, display=data["displayID"], sdp=data["sdp"]))
            try:
                answer = waiter.get(timeout=20)
                return self.reply(dict(sessionID=sid, sdp=answer)) if answer else self.reply(status=408)
            except Empty:
                return self.reply(status=408)
            finally:
                with host.lock:
                    host.pending.pop(sid, None)
        if self.path.startswith("/answer/"):
            sid = self.path.split("/")[-1]
            with host.lock:
                waiter = host.pending.pop(sid, None)
                if waiter is None:
                    return self.reply(status=409)
                host.answered.append(sid)
                waiter.put(body.decode())
        elif self.path == "/api/clipboard":
            host.pastes.append(json.loads(body))
        elif self.path == "/key":
            host.keys.append([*json.loads(body), len(host.pastes)])
        elif self.path == "/watch":
            host.viewing = True
        elif self.path == "/delay":
            host.delay = True
        elif self.path == "/stop":
            host.viewing = False
        elif self.path == "/resume":
            host.resume.set()
        self.reply()

    def do_DELETE(self):
        self.server.deleted.append(self.path.split("/")[-1])
        self.reply()
