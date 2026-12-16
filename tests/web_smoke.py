#!/usr/bin/env python3
"""Headless Chromium runtime smoke test for TailRemote's minified web UI.

Zero third-party Python dependencies. Stages and minifies web/ into a temp
directory using scripts/minify-web.py, serves it on 127.0.0.1:0 with mock
/api/status and /api/config endpoints, launches an isolated headless Chrome
instance via CDP, exercises page boot + UI/keyboard/pointer interactions, and
fails on any app console error, uncaught exception, or HTTP >= 400 response.
"""

from __future__ import annotations

import base64
import functools
import hashlib
import http.server
import json
import os
import platform
import queue
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable


REPO_ROOT = Path(__file__).resolve().parent.parent
WEB_SRC_DIR = REPO_ROOT / "web"
MINIFY_SCRIPT = REPO_ROOT / "scripts" / "minify-web.py"

EXTENSION_PREFIXES = ("chrome-extension://", "moz-extension://")

MOCK_STATUS = {
    "name": "smoke-host",
    "platform": "darwin",
    "screenRecording": True,
    "accessibility": True,
    "virtualDisplays": True,
    "sameDevice": False,
    "displays": [],
    "language": "en",
    "update": None,
}


# ---------------------------------------------------------------------------
# Minimal RFC 6455 WebSocket + CDP client (stdlib, matching release_smoke.py)
# ---------------------------------------------------------------------------

class SimpleWebSocket:
    def __init__(self, url: str, timeout: float = 15.0) -> None:
        parsed = urllib.parse.urlparse(url)
        if parsed.scheme != "ws":
            raise RuntimeError(f"Unsupported WebSocket scheme: {parsed.scheme}")
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or 80
        path = parsed.path or "/"
        if parsed.query:
            path += "?" + parsed.query

        self._sock = socket.create_connection((host, port), timeout=timeout)
        self._send_lock = threading.Lock()
        self._closed = False
        self._buf = bytearray()

        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n"
            f"\r\n"
        ).encode("ascii")
        self._sock.sendall(req)

        while b"\r\n\r\n" not in self._buf:
            chunk = self._sock.recv(4096)
            if not chunk:
                raise RuntimeError("Connection closed during WebSocket handshake")
            self._buf.extend(chunk)

        header_end = self._buf.index(b"\r\n\r\n")
        header_bytes = bytes(self._buf[:header_end])
        del self._buf[: header_end + 4]

        lines = header_bytes.decode("iso-8859-1").split("\r\n")
        if not lines or "101" not in lines[0]:
            raise RuntimeError(f"WebSocket handshake failed: {lines[0] if lines else 'empty'}")

        expected = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode("ascii")).digest()
        ).decode("ascii")
        headers = {}
        for line in lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()
        if headers.get("sec-websocket-accept") != expected:
            raise RuntimeError("Invalid Sec-WebSocket-Accept in WebSocket handshake")
        self._sock.settimeout(None)

    def _recv_exact(self, n: int) -> bytes:
        while len(self._buf) < n:
            chunk = self._sock.recv(max(4096, n - len(self._buf)))
            if not chunk:
                raise EOFError("WebSocket closed")
            self._buf.extend(chunk)
        out = bytes(self._buf[:n])
        del self._buf[:n]
        return out

    def _send_frame(self, opcode: int, payload: bytes) -> None:
        mask = os.urandom(4)
        length = len(payload)
        header = bytearray([0x80 | (opcode & 0x0F)])
        if length < 126:
            header.append(0x80 | length)
        elif length < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", length))
        header.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        with self._send_lock:
            if self._closed:
                raise RuntimeError("WebSocket is closed")
            self._sock.sendall(bytes(header) + masked)

    def send_text(self, text: str) -> None:
        self._send_frame(0x1, text.encode("utf-8"))

    def recv_text(self) -> str:
        fragments: list[bytes] = []
        while True:
            b1, b2 = self._recv_exact(2)
            fin = (b1 & 0x80) != 0
            opcode = b1 & 0x0F
            masked = (b2 & 0x80) != 0
            length = b2 & 0x7F
            if length == 126:
                (length,) = struct.unpack("!H", self._recv_exact(2))
            elif length == 127:
                (length,) = struct.unpack("!Q", self._recv_exact(8))
            mask = self._recv_exact(4) if masked else b""
            payload = self._recv_exact(length)
            if masked:
                payload = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))

            if opcode == 0x8:
                raise EOFError("WebSocket close frame received")
            if opcode == 0x9:
                try:
                    self._send_frame(0xA, payload)
                except Exception:
                    pass
                continue
            if opcode == 0xA:
                continue
            if opcode in (0x0, 0x1, 0x2):
                fragments.append(payload)
                if fin:
                    return b"".join(fragments).decode("utf-8")

    def close(self) -> None:
        if self._closed:
            return
        self._closed = True
        try:
            self._sock.shutdown(socket.SHUT_RDWR)
        except Exception:
            pass
        try:
            self._sock.close()
        except Exception:
            pass


class CDPClient:
    def __init__(self, ws_url: str) -> None:
        self._ws = SimpleWebSocket(ws_url)
        self._lock = threading.Lock()
        self._next_id = 0
        self._pending: dict[int, queue.Queue[dict[str, Any]]] = {}
        self._listeners: list[Callable[[str, dict[str, Any]], None]] = []
        self._closed = False
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()

    def on_event(self, callback: Callable[[str, dict[str, Any]], None]) -> None:
        with self._lock:
            self._listeners.append(callback)

    def _read_loop(self) -> None:
        try:
            while not self._closed:
                msg = json.loads(self._ws.recv_text())
                if "id" in msg:
                    with self._lock:
                        q = self._pending.pop(msg["id"], None)
                    if q is not None:
                        q.put(msg)
                elif "method" in msg:
                    method = msg["method"]
                    params = msg.get("params") or {}
                    with self._lock:
                        listeners = list(self._listeners)
                    for cb in listeners:
                        try:
                            cb(method, params)
                        except Exception:
                            pass
        except Exception:
            pass
        finally:
            self._closed = True
            with self._lock:
                pending = list(self._pending.values())
                self._pending.clear()
            for q in pending:
                q.put({"error": {"message": "CDP connection closed"}})

    def call(
        self,
        method: str,
        params: dict[str, Any] | None = None,
        session_id: str | None = None,
        timeout: float = 15.0,
    ) -> dict[str, Any]:
        with self._lock:
            if self._closed:
                raise RuntimeError("CDP connection closed")
            self._next_id += 1
            req_id = self._next_id
            q: queue.Queue[dict[str, Any]] = queue.Queue(maxsize=1)
            self._pending[req_id] = q

        payload: dict[str, Any] = {"id": req_id, "method": method, "params": params or {}}
        if session_id:
            payload["sessionId"] = session_id
        self._ws.send_text(json.dumps(payload))

        try:
            resp = q.get(timeout=timeout)
        except queue.Empty as exc:
            with self._lock:
                self._pending.pop(req_id, None)
            raise TimeoutError(f"CDP call timed out: {method}") from exc

        if "error" in resp:
            raise RuntimeError(f"CDP {method} failed: {resp['error'].get('message', resp['error'])}")
        return resp.get("result") or {}

    def evaluate(
        self,
        expression: str,
        session_id: str,
        *,
        await_promise: bool = True,
        timeout: float = 15.0,
    ) -> Any:
        res = self.call(
            "Runtime.evaluate",
            {
                "expression": expression,
                "returnByValue": True,
                "awaitPromise": await_promise,
            },
            session_id=session_id,
            timeout=timeout,
        )
        if "exceptionDetails" in res:
            details = res["exceptionDetails"]
            desc = (details.get("exception") or {}).get("description") or details.get("text") or str(details)
            raise RuntimeError(f"JS evaluation error: {desc}")
        return (res.get("result") or {}).get("value")

    def close(self) -> None:
        self._closed = True
        self._ws.close()


# ---------------------------------------------------------------------------
# Chrome discovery & isolated headless launch
# ---------------------------------------------------------------------------

def find_chrome() -> str:
    candidates: list[str] = []
    env_chrome = os.environ.get("CHROME")
    if env_chrome:
        candidates.append(env_chrome)

    system = platform.system()
    if system == "Darwin":
        candidates.extend([
            "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            "/Applications/Google Chrome Canary.app/Contents/MacOS/Google Chrome Canary",
            "/Applications/Chromium.app/Contents/MacOS/Chromium",
            "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
        ])
    elif system == "Windows":
        for root in (
            os.environ.get("PROGRAMFILES", r"C:\Program Files"),
            os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)"),
            os.environ.get("LOCALAPPDATA", ""),
        ):
            if not root:
                continue
            candidates.append(os.path.join(root, "Google", "Chrome", "Application", "chrome.exe"))
            candidates.append(os.path.join(root, "Microsoft", "Edge", "Application", "msedge.exe"))
    else:
        for name in ("google-chrome", "google-chrome-stable", "chromium", "chromium-browser"):
            found = shutil.which(name)
            if found:
                candidates.append(found)

    for path in candidates:
        if path and os.path.isfile(path):
            return path
    raise FileNotFoundError("Could not locate Chrome/Chromium executable. Set CHROME env var.")


def launch_chrome(chrome_path: str, profile_dir: Path) -> tuple[subprocess.Popen[bytes], str]:
    flags = [
        chrome_path,
        "--headless=new",
        "--disable-extensions",
        "--no-first-run",
        "--no-default-browser-check",
        f"--user-data-dir={profile_dir}",
        "--remote-debugging-port=0",
        "--window-size=1280,900",
    ]
    if platform.system() == "Linux":
        flags.extend(["--no-sandbox", "--disable-dev-shm-usage"])
    flags.append("about:blank")

    proc = subprocess.Popen(
        flags,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    port_file = profile_dir / "DevToolsActivePort"
    deadline = time.monotonic() + 15.0
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise RuntimeError(f"Chrome exited unexpectedly with code {proc.returncode}")
        if port_file.is_file():
            try:
                lines = port_file.read_text(encoding="utf-8").strip().splitlines()
                if len(lines) >= 2 and lines[0].isdigit():
                    return proc, f"ws://127.0.0.1:{lines[0]}{lines[1]}"
            except OSError:
                pass
        time.sleep(0.05)

    proc.terminate()
    raise TimeoutError("Timed out waiting for Chrome DevToolsActivePort")


# ---------------------------------------------------------------------------
# Diagnostics capture (ignoring browser extension noise)
# ---------------------------------------------------------------------------

def _is_extension_url(url: str | None) -> bool:
    return bool(url) and any(url.startswith(p) for p in EXTENSION_PREFIXES)


def _stack_has_extension(stack: dict[str, Any] | None) -> bool:
    while stack:
        for frame in stack.get("callFrames") or []:
            if _is_extension_url(frame.get("url")):
                return True
        stack = stack.get("parent")
    return False


@dataclass
class Diagnostics:
    console_errors: list[str] = field(default_factory=list)
    page_errors: list[str] = field(default_factory=list)
    http_errors: list[str] = field(default_factory=list)
    lock: threading.Lock = field(default_factory=threading.Lock)

    def handle_event(self, method: str, params: dict[str, Any]) -> None:
        if method == "Runtime.exceptionThrown":
            details = params.get("exceptionDetails") or {}
            if _is_extension_url(details.get("url")) or _stack_has_extension(details.get("stackTrace")):
                return
            text = (details.get("exception") or {}).get("description") or details.get("text") or "Uncaught exception"
            with self.lock:
                self.page_errors.append(str(text).splitlines()[0][:240])
        elif method == "Runtime.consoleAPICalled":
            if params.get("type") != "error":
                return
            if _stack_has_extension(params.get("stackTrace")):
                return
            parts = []
            for arg in params.get("args") or []:
                if "value" in arg:
                    parts.append(str(arg["value"]))
                elif "description" in arg:
                    parts.append(str(arg["description"]))
            msg = " ".join(parts) or "console.error"
            with self.lock:
                self.console_errors.append(msg.splitlines()[0][:240])
        elif method == "Network.responseReceived":
            resp = params.get("response") or {}
            url = str(resp.get("url") or "")
            if _is_extension_url(url):
                return
            status = int(resp.get("status") or 0)
            if status >= 400:
                with self.lock:
                    self.http_errors.append(f"HTTP {status} {url}")


# ---------------------------------------------------------------------------
# Mock HTTP server for minified web/ assets
# ---------------------------------------------------------------------------

class SmokeHTTPHandler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".js": "text/javascript; charset=utf-8",
        ".mjs": "text/javascript; charset=utf-8",
        ".css": "text/css; charset=utf-8",
        ".html": "text/html; charset=utf-8",
        ".svg": "image/svg+xml",
        ".png": "image/png",
        ".json": "application/json",
        ".webmanifest": "application/manifest+json",
    }

    status_state: dict[str, Any] = MOCK_STATUS

    def log_message(self, format: str, *args: Any) -> None:
        pass

    def _send_json(self, payload: dict[str, Any], status: int = 200) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        path = urllib.parse.urlsplit(self.path).path
        if path == "/api/status":
            self._send_json(self.status_state)
            return
        if path == "/api/config":
            self._send_json({})
            return
        if path == "/favicon.ico":
            self.send_response(204)
            self.end_headers()
            return
        if path.startswith("/display/"):
            self.path = "/index.html"
        super().do_GET()

    def do_POST(self) -> None:
        length = int(self.headers.get("Content-Length") or 0)
        if length > 0:
            self.rfile.read(length)
        path = urllib.parse.urlsplit(self.path).path
        if path == "/api/offer":
            self._send_json({"sessionID": "smoke-1", "sdp": ""})
            return
        self._send_json({"ok": True})

    def do_DELETE(self) -> None:
        self._send_json({"ok": True})


def check_offer_timing(cdp: CDPClient, session: str, port: int) -> None:
    def evaluate(js):
        return cdp.evaluate(js, session)

    def wait_for(js):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if evaluate(js):
                return
            time.sleep(0.02)
        raise RuntimeError(f"{case}: timed out waiting for {js}")

    # Hold only the measurement deadline. Drive animation frames independently of wall time.
    source = """
      const frames = [], offers = [], modes = [], streams = [];
      // The fake host returns empty SDP. Rejecting it would trigger an unrelated reconnect.
      RTCPeerConnection.prototype.setRemoteDescription = async () => {};
      window.requestAnimationFrame = cb => frames.push(cb);
      let deadline;
      const timer = window.setTimeout;
      window.setTimeout = (cb, ms, ...args) => {
        if (ms !== 400 || deadline) return timer(cb, ms, ...args);
        deadline = cb;
        return -1;
      };
      function tick(hz) {
        for (let i = 1; i <= 15; i++) frames.splice(0).forEach(cb => cb(i * 1000 / hz));
      }
      const original = window.fetch;
      window.fetch = (path, options) => {
        if (path.endsWith('/mode')) {
          modes.push(path);
          return Promise.resolve(Response.json({...target, refreshRate:120}));
        }
        if (path.endsWith('/stream')) streams.push(options.body);
        if (path === '/api/offer') {
          const {displayID, fps, maxBitrateMbps} = JSON.parse(options.body);
          offers.push([displayID, fps, maxBitrateMbps]);
        }
        return original(path, options);
      };
    """
    # Host Hz, viewer Hz (0 = timeout), negotiated fps, special case.
    for case, (rate, viewer, fps, kind) in enumerate([
        (60, 120, 60, ''), (60, 120, 30, 'saver'), (None, 120, 60, ''),
        (0, 120, 60, ''), ('bad', 120, 60, ''), (81, 120, 60, ''),
        (82, 120, 90, ''), (109, 120, 90, ''), (110, 120, 120, ''),
        (120, 90, 90, ''), (120, 0, 60, ''), (60, 120, 120, 'virtual'),
        (120, 120, 60, 'switch'), (120, 60, 60, 'manual'), (60, 60, 60, 'limited'),
        (120, 60, 120, 'saved'), (60, 60, 60, 'saved'), (120, 120, 120, 'headless'),
    ]):
        target = dict(id='target', name='Target', width=321, height=180, isVirtual=kind == 'virtual')
        if rate is not None:
            target['refreshRate'] = rate
        status = dict(MOCK_STATUS, codecs=['H264'], displays=[target, dict(target, id='low', refreshRate=60)])
        route = 'display/target'
        if kind == 'headless':
            route = ''
            target['isVirtual'] = True
            status['displays'][1].update(id='pending', primary=True, isPlaceholder=True)
        setup = f"""
          const target = {json.dumps(target)};
          window.__trInitialStatus = {json.dumps(status)};
          localStorage.setItem('tailremote.display.target', JSON.stringify({{dataSaver:{json.dumps(kind == 'saver')}, manualFps:{120 if kind == 'saved' else 0}}}));
          localStorage.setItem('tailremote.lastDisplay', 'pending');
          window.testCase = {case};
        """
        hook = cdp.call("Page.addScriptToEvaluateOnNewDocument", {"source": source + setup}, session_id=session)
        cdp.call("Page.navigate", {"url": f"http://127.0.0.1:{port}/{route}?case={case}"}, session_id=session)
        wait_for(f"window.testCase === {case} && window.__trInitialStatus === null && !!deadline")
        cdp.call("Page.removeScriptToEvaluateOnNewDocument", {"identifier": hook["identifier"]}, session_id=session)
        if kind == 'virtual' or isinstance(rate, int) and rate >= 82:
            if evaluate("modes.length || offers.length || localStorage.getItem('tailremote.lastDisplay') !== 'pending'"):
                raise RuntimeError(f"{case}: selected before measurement")
        if kind == 'switch':
            evaluate(f"""window.__trInitialStatus = {json.dumps(status)};
                history.pushState(null, '', '/display/low'); dispatchEvent(new PopStateEvent('popstate'))""")
        if fps <= 60 and viewer and kind != 'manual':
            wait_for("offers.length === 1")
        evaluate(f"tick({viewer})" if viewer else "deadline()")
        wait_for("offers.length >= 1")
        time.sleep(0.15)
        actual = evaluate("[offers, modes, streams, localStorage.getItem('tailremote.lastDisplay')]")
        selected = 'low' if kind == 'switch' else 'target'
        expected = [[[selected, fps, 3 if kind == 'saver' else None]],
                    ['/api/displays/target/mode'] if kind in ('virtual', 'headless') else [], [], selected]
        if actual != expected:
            raise RuntimeError(f"{case}: expected {expected}, got {actual}")

        if kind in ('manual', 'limited'):
            evaluate("document.getElementById('qualityButton').click()")
            choices = evaluate("Array.from(document.querySelectorAll('#streamFps option'), o => o.value)")
            expected = ['auto', '30', '60'] + (['90', '120'] if kind == 'manual' else []) + ['saver']
            if choices != expected:
                raise RuntimeError(f"{kind}: unexpected FPS choices {choices}")
        if kind == 'manual':
            for index, (value, target_fps, bitrate) in enumerate([
                ('120', 120, None), ('90', 90, None), ('30', 30, None), ('saver', 30, 3), ('auto', 60, None)
            ]):
                evaluate(f"streamFps.value = '{value}'; streamFps.dispatchEvent(new Event('change'))")
                wait_for(f"streams.length === {index + 1}")
                saved = evaluate("JSON.parse(localStorage.getItem('tailremote.display.target')).manualFps")
                if saved != (int(value) if value.isdigit() else 0):
                    raise RuntimeError(f"{value}: unexpected saved FPS {saved}")
                update = evaluate("JSON.parse(streams.at(-1))")
                if update != dict(fps=target_fps, updateBitrate=True, maxBitrateMbps=bitrate):
                    raise RuntimeError(f"{value}: unexpected stream update {update}")


def check_mode_fps(cdp: CDPClient, session: str, port: int) -> None:
    def evaluate(js):
        return cdp.evaluate(js, session)

    def wait_for(js):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if evaluate(js):
                return
            time.sleep(0.02)
        raise RuntimeError(f"{kind}: timed out waiting for {js}")

    failures = []
    for kind, before, after, expected in [
        ('yielded', 120, 60, 60), ('retry', 60, 60, 60),
        ('windows', 120, 60, 60), ('refresh', 60, 120, 90),
        ('measuring', 60, 120, 90),
        ('live', 60, 120, 90), ('pending', 60, 120, 90), ('down', 120, 60, 60),
        ('pendingSame', 60, 60, 60), ('same', 90, 100, 90), ('saver', 60, 120, 30), ('stale', 60, 120, 60),
    ]:
        target = dict(id='mode', name='Mode', width=800, height=600, pixelWidth=800,
                      pixelHeight=600, refreshRate=before, canRestore=True, isVirtual=False)
        status = dict(MOCK_STATUS, codecs=['H264'], displays=[target, dict(target, id='other')])
        if kind == 'windows':
            status['platform'] = 'windows'
        source = f"""
          window.modeCase = '{kind}';
          const statusData = window.__trInitialStatus = {json.dumps(status)};
          localStorage.setItem('tailremote.display.mode', JSON.stringify({{dataSaver: modeCase === 'saver'}}));
          const offers = [], streams = [], frames = [];
          window.requestAnimationFrame = cb => frames.push(cb);
          if (modeCase === 'measuring') {{
            // Keep the 400 ms fallback from finishing measurement during the mode request.
            const timer = window.setTimeout;
            window.setTimeout = (cb, ms, ...args) => {{
              if (ms !== 400) return timer(cb, ms, ...args);
              window.setTimeout = timer;
              return -1;
            }};
          }}
          let connections = 0;
          window.RTCPeerConnection = class extends RTCPeerConnection {{
            constructor(config) {{ super(config); connections++; }}
          }};
          RTCPeerConnection.prototype.setRemoteDescription = async () => {{ window.answered = true; }};
          const original = window.fetch;
          window.fetch = (path, options) => {{
            if (path.endsWith('/modes')) return Promise.resolve(Response.json([]));
            if (path === '/api/status') return Promise.resolve(Response.json(window.refreshed
              ? {{...statusData, displays:[refreshed]}} : statusData));
            if (path === '/api/offer') {{
              const {{displayID, fps}} = JSON.parse(options.body);
              offers.push([displayID, fps]);
              if (modeCase.startsWith('pending') && offers.length === 1) return new Promise(() => {{}});
            }}
            if (path.endsWith('/stream')) streams.push([path, JSON.parse(options.body).fps]);
            if (path === '/api/displays/mode/mode') return new Promise(resolve => {{
              window.finishMode = () => resolve(Response.json({{...statusData.displays[0],
                width:1280, height:720, pixelWidth:1280, pixelHeight:720, canRestore:false, refreshRate:{after}}}));
            }});
            return original(path, options);
          }};
        """
        hook = cdp.call("Page.addScriptToEvaluateOnNewDocument", {"source": source}, session_id=session)
        cdp.call("Page.navigate", {"url": f"http://127.0.0.1:{port}/display/mode?{kind}"}, session_id=session)
        wait_for(f"window.modeCase === '{kind}' && window.__trInitialStatus === null && frames.length")
        cdp.call("Page.removeScriptToEvaluateOnNewDocument", {"identifier": hook["identifier"]}, session_id=session)
        measure = "for (let i=1; i<=15; i++) frames.splice(0).forEach(cb => cb(i*1000/90))"
        if kind != 'measuring':
            evaluate(measure)
        wait_for("offers.length" if kind.startswith('pending') else "window.answered")
        if kind in ('yielded', 'retry'):
            wait_for("!document.getElementById('sound').disabled")
            evaluate("new BroadcastChannel('tailremote.sessions').postMessage({type:'claim', displayId:'mode'})")
            wait_for("document.getElementById('sound').disabled")
        if kind in ('refresh', 'yielded'):
            evaluate(f"window.refreshed = {{...statusData.displays[0], refreshRate:{after}}}")
        evaluate("document.getElementById('displayButton').click()")
        if kind == 'yielded':
            wait_for("JSON.parse(localStorage.getItem('tailremote.display.mode')).fps === 60")
            if evaluate("[offers, streams, connections]") != [[['mode', 90]], [], 1]:
                failures.append("passive refresh reclaimed the session")
            continue
        if kind == 'refresh':
            wait_for("streams.length")
            if evaluate("[offers, streams, connections]") != [[['mode', 60]], [['/api/sessions/smoke-1/stream', 90]], 1]:
                failures.append("refresh sent incorrect stream settings")
            continue
        wait_for("!!document.querySelector('.modeHost [data-restore]')")
        evaluate("window.box = document.querySelector('.modeHost fieldset'); box.querySelector('[data-restore]').click()")
        wait_for("window.finishMode !== undefined")
        initial = 30 if kind == 'saver' else min(before, 90)
        wanted = [['mode', initial]]
        if kind == 'stale':
            evaluate("history.pushState(null, '', '/display/other'); dispatchEvent(new PopStateEvent('popstate'))")
            wait_for("offers.length === 2")
            wanted.append(['other', 60])
        evaluate("finishMode()")
        if kind == 'measuring':
            # Restore disappears when the mode response has been rendered, before onChange completes.
            wait_for("box.querySelector('[data-restore]').hidden")
            if not evaluate("box.disabled && !streams.length && offers.length === 1"):
                raise RuntimeError("mode settled before viewer measurement")
            evaluate(measure)
        wait_for("!box.disabled")
        if kind in ('pending', 'windows', 'retry'):
            wait_for("offers.length === 2")
            wanted.append(['mode', expected])
        updates = []
        if kind in ('measuring', 'live', 'down'):
            updates = [['/api/sessions/smoke-1/stream', expected]]
            label = evaluate("document.querySelector('#qualityButton .btnLabel').textContent")
            if label != f"{expected} fps":
                failures.append(f"{kind}: expected quality label {expected} fps, got {label!r}")
        actual = evaluate("[offers, streams, connections]")
        if actual != [wanted, updates, len(wanted)]:
            failures.append(f"{kind}: expected {[wanted, updates, len(wanted)]}, got {actual}")
    if failures:
        raise RuntimeError(' | '.join(failures))


def main() -> int:
    start = time.monotonic()
    chrome_path = find_chrome()

    with tempfile.TemporaryDirectory(prefix="tailremote-web-smoke-") as td:
        tmp = Path(td)
        web_dir = tmp / "web"
        profile_dir = tmp / "chrome-profile"
        profile_dir.mkdir()

        shutil.copytree(WEB_SRC_DIR, web_dir)
        subprocess.run([sys.executable, str(MINIFY_SCRIPT), str(web_dir)], check=True)

        status_state = dict(MOCK_STATUS)
        handler_cls = type("BoundSmokeHTTPHandler", (SmokeHTTPHandler,), {"status_state": status_state})
        handler = functools.partial(handler_cls, directory=str(web_dir))
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        port = server.server_address[1]
        server_thread = threading.Thread(target=server.serve_forever, daemon=True)
        server_thread.start()

        proc: subprocess.Popen[bytes] | None = None
        cdp: CDPClient | None = None
        try:
            proc, ws_url = launch_chrome(chrome_path, profile_dir)
            cdp = CDPClient(ws_url)
            diag = Diagnostics()
            cdp.on_event(diag.handle_event)

            target_id = cdp.call("Target.createTarget", {"url": "about:blank"})["targetId"]
            session_id = cdp.call("Target.attachToTarget", {"targetId": target_id, "flatten": True})["sessionId"]

            cdp.call("Page.enable", session_id=session_id)
            cdp.call("Runtime.enable", session_id=session_id)
            cdp.call("Network.enable", session_id=session_id)

            cdp.call("Page.navigate", {"url": f"http://127.0.0.1:{port}/"}, session_id=session_id)

            # Wait for app.js to boot, fetch /api/status, and render the no-display state
            deadline = time.monotonic() + 10.0
            booted = False
            while time.monotonic() < deadline:
                state = cdp.evaluate(
                    """(() => {
                      const viewer = document.getElementById('viewer');
                      const addBtn = document.getElementById('addVirtualButton');
                      const title = document.getElementById('connectionTitle');
                      return {
                        ready: document.readyState === 'complete',
                        viewerVisible: Boolean(viewer && !viewer.hidden),
                        addBtnVisible: Boolean(addBtn && !addBtn.hidden),
                        titleText: title ? title.textContent.trim() : '',
                      };
                    })()""",
                    session_id,
                )
                if state and state["ready"] and state["viewerVisible"] and state["addBtnVisible"] and state["titleText"]:
                    booted = True
                    break
                time.sleep(0.05)

            if not booted:
                raise RuntimeError("Timed out waiting for minified web app to boot and process /api/status")

            # Exercise toolbar pin toggle and reveal button, plus stage key/pointer/wheel events
            ui_ok = cdp.evaluate(
                """(() => {
                  const pin = document.getElementById('pinBarButton');
                  const beforePin = pin.getAttribute('aria-pressed');
                  pin.click();
                  const afterPin = pin.getAttribute('aria-pressed');
                  pin.click();

                  const reveal = document.getElementById('revealBar');
                  reveal.click();
                  const toolbarVisible = !document.getElementById('toolbar').classList.contains('collapsed');

                  return {
                    pinToggled: beforePin !== afterPin,
                    toolbarVisible,
                  };
                })()""",
                session_id,
            )
            if not ui_ok or not ui_ok.get("pinToggled") or not ui_ok.get("toolbarVisible"):
                raise RuntimeError(f"UI interaction check failed: {ui_ok!r}")

            # Focus stage and exercise keyboard + pointer + wheel handlers
            cdp.evaluate("document.getElementById('stage').focus()", session_id)
            cdp.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "a", "code": "KeyA", "windowsVirtualKeyCode": 65}, session_id=session_id)
            cdp.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "a", "code": "KeyA", "windowsVirtualKeyCode": 65}, session_id=session_id)
            cdp.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "Escape", "code": "Escape", "windowsVirtualKeyCode": 27}, session_id=session_id)
            cdp.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "Escape", "code": "Escape", "windowsVirtualKeyCode": 27}, session_id=session_id)
            cdp.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": 400, "y": 300}, session_id=session_id)
            cdp.call("Input.dispatchMouseEvent", {"type": "mouseWheel", "x": 400, "y": 300, "deltaX": 0, "deltaY": -60}, session_id=session_id)

            # Regression: corrupted localStorage prefs, update-panel null refresh, and display-gone stale prefs
            cdp.evaluate("localStorage.setItem('tailremote.display.disp-1', '{bad-json')", session_id)
            status_state["displays"] = [{
                "id": "disp-1",
                "name": "Built-in Display",
                "width": 1440,
                "height": 900,
                "pixelWidth": 2880,
                "pixelHeight": 1800,
                "refreshRate": 60,
                "primary": True,
                "isVirtual": False,
                "canRestore": False,
            }]
            status_state["codecs"] = ["H264"]
            status_state["update"] = {"current": "1.0.0", "available": "1.1.0", "state": "available"}
            cdp.evaluate("document.getElementById('reconnect').click()", session_id)
            deadline = time.monotonic() + 5.0
            while time.monotonic() < deadline:
                if cdp.evaluate("location.pathname === '/display/disp-1'", session_id):
                    break
                time.sleep(0.05)
            else:
                raise RuntimeError("Failed to recover from corrupted localStorage prefs and select display")

            panel_ok = cdp.evaluate(
                """(() => {
                  const panel = document.getElementById('panel');
                  document.getElementById('qualityButton').click();
                  const qualOpen = panel.open;
                  document.getElementById('updateButton').click();
                  const updOpen = panel.open;
                  // Leave Display panel open before display removal to verify reconnect closes it
                  document.getElementById('displayButton').click();
                  const dispOpen = panel.open;
                  return { dispOpen, qualOpen, updOpen };
                })()""",
                session_id,
            )
            if not panel_ok or not all(panel_ok.values()):
                raise RuntimeError(f"Panel open regression check failed: {panel_ok!r}")

            # Host drops update and displays while Display panel is open -> reload state via reconnect
            status_state["displays"] = []
            status_state["update"] = None
            cdp.evaluate("document.getElementById('reconnect').click()", session_id)
            deadline = time.monotonic() + 5.0
            while time.monotonic() < deadline:
                if cdp.evaluate(
                    "document.getElementById('connection').classList.contains('failed') && !document.getElementById('reconnect').hidden",
                    session_id,
                ):
                    break
                time.sleep(0.05)
            else:
                raise RuntimeError("Timed out waiting for display-gone state after display removal")

            # Existing Display panel must close on reload, and toolbar buttons must stay blocked with display === null
            stale_ok = cdp.evaluate(
                """(() => {
                  const panel = document.getElementById('panel');
                  const closedOnReload = !panel.open;
                  document.getElementById('displayButton').click();
                  const dispBlocked = !panel.open;
                  document.getElementById('qualityButton').click();
                  const qualBlocked = !panel.open;
                  document.getElementById('sound').click();
                  return { closedOnReload, dispBlocked, qualBlocked };
                })()""",
                session_id,
            )
            if not stale_ok or not all(stale_ok.values()):
                raise RuntimeError(f"Stale display/update regression check failed: {stale_ok!r}")

            time.sleep(0.15)

            check_offer_timing(cdp, session_id, port)
            check_mode_fps(cdp, session_id, port)
            with diag.lock:
                errors = (
                    [f"console.error: {e}" for e in diag.console_errors]
                    + [f"pageerror: {e}" for e in diag.page_errors]
                    + [f"http: {e}" for e in diag.http_errors]
                )
            if errors:
                print("web_smoke.py: FAIL", file=sys.stderr)
                for err in errors:
                    print(f"  - {err}", file=sys.stderr)
                return 1

            elapsed = time.monotonic() - start
            print(f"web_smoke.py: PASS ({elapsed:.2f}s, 0 console/page/HTTP errors)")
            return 0
        finally:
            if cdp is not None:
                try:
                    cdp.call("Browser.close")
                except Exception:
                    pass
                cdp.close()
            if proc is not None and proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=3.0)
                except subprocess.TimeoutExpired:
                    proc.kill()
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    sys.exit(main())
