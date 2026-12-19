"""A remote Mac whose displays change while the packaged app chooses between them."""
import io
import json
import time
from pathlib import Path
from queue import Empty

from viewer_host import Handler, ViewerHost


class ViewerDisplayHost(ViewerHost):
    max_sessions = 5

    def __init__(self, root):
        self.options = dict(supported=True, physical=True, virtual=False, invalid=False)
        self.created = []
        self.refused = 0
        super().__init__(root)

    @property
    def handler(self):
        return DisplayHandler

    def displays(self):
        rows = [row("one", primary=True)] if self.options["physical"] else []
        return rows + ([row("virtual")] if self.options["virtual"] else [])

    def verify(self):
        displays = list(self.sessions.values())
        print("pages", self.pages, "sessions", displays, "created", self.created, "refused", self.refused)
        if self.pages != ["/display/one", "/display/virtual", "/display/virtual", "/display/one", "/"]:
            raise RuntimeError("unexpected windows or reloads")
        if displays != ["one", "virtual", "virtual", "one", "one"]:
            raise RuntimeError("unexpected offers")
        # (supported, virtual) when each request arrived: invalid ID, new, reuse, new again.
        # The older host and the missing device never receive one.
        if [state for state, _ in self.created] != [[True, False], [True, False], [True, True], [True, False]]:
            raise RuntimeError("unexpected creation requests")
        for _, body in self.created:
            size = [body.pop(key, None) for key in ("width", "height")]
            if body.pop("hiDPI", None) not in (True, False) or body != {"temporary": True} or not all(
                    type(value) is int and value > 0 for value in size):
                raise RuntimeError("unexpected creation body")


def row(name, primary=False, width=320, height=180):
    return dict(id=name, name=name, width=width, height=height, pixelWidth=width, pixelHeight=height,
                refreshRate=60, primary=primary, isVirtual=name == "virtual")


class DisplayHandler(Handler):
    def do_GET(self):
        host = self.server
        if self.path == "/api/status":
            status = dict(name="Viewer", platform="macos", screenRecording=True, accessibility=True,
                          sameDevice=False, language="en", codecs=["H264"], displays=host.displays())
            if host.options["supported"]:
                status["temporaryVirtualDisplays"] = True
            return self.reply(status)
        if self.path == "/api/device":
            time.sleep(0.15)
        if self.path == "/sender":
            js = Path(__file__).with_name("viewer_sender.js").read_bytes()
            return self.reply(b"<script>globalThis.inOrder = true;" + js + b"</script>", mime="text/html")
        if self.path.startswith("/next/"):
            try:
                return self.reply(host.offers.get(timeout=60))
            except Empty:
                return self.reply(status=408)
        if self.path == "/state":
            return self.reply(dict(offers=len(host.sessions), refused=host.refused))
        if self.path == "/" or self.path.startswith("/display/"):
            host.pages.append(self.path)
            self.path = "/index.html"
        return super().do_GET()

    def do_POST(self):
        host = self.server
        if self.path not in ("/configure", "/api/displays", "/api/displays/virtual/mode", "/api/offer"):
            return super().do_POST()
        raw = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        body = json.loads(raw)
        if self.path == "/configure":
            host.options.update(body)
            return self.reply()
        if self.path == "/api/displays":
            if self.headers.get("Origin") != f"http://127.0.0.1:{host.server_port}":
                return self.reply(status=403)
            host.created.append(([host.options["supported"], host.options["virtual"]], body))
            if host.options["invalid"]:
                return self.reply(dict(row("virtual"), id="../api/files"))
            host.options["virtual"] = True
            return self.reply(row("virtual", width=body["width"], height=body["height"]))
        if self.path == "/api/displays/virtual/mode":
            return self.reply(row("virtual", width=body["width"], height=body["height"]))
        if body["displayID"] not in [display["id"] for display in host.displays()]:
            host.refused += 1
            return self.reply(dict(error="This display is unavailable."), status=404)
        self.rfile = io.BytesIO(raw)
        return super().do_POST()
