#!/usr/bin/env python3
"""Layer 1 (Real GUI Smoke) and Layer 2 (Deterministic Seeded UI Fuzzer) for macOS TailRemote."""

from __future__ import annotations

import argparse
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import threading

from viewer_host import ViewerHost
from viewer_display_host import ViewerDisplayHost
from pathlib import Path

DEFAULT_SEED = 0x5441494C52454D31
DEFAULT_STEPS = 240
DEFAULT_TIMEOUT_S = 15.0

FATAL_STDERR_RE = re.compile(
    r"(NSException|\*\*\* Terminating app|Fatal error:|Assertion failure|"
    r"EXC_BAD_ACCESS|Segmentation fault|objc_exception_throw|\[ui-test\] FAIL:)",
    re.IGNORECASE,
)


def list_crash_reports() -> set[Path]:
    dirs = [
        Path.home() / "Library" / "Logs" / "DiagnosticReports",
        Path("/Library/Logs/DiagnosticReports"),
    ]
    found: set[Path] = set()
    for d in dirs:
        if not d.is_dir():
            continue
        for p in d.iterdir():
            name = p.name
            if name.startswith(("TailRemote", "ExcUserFault_TailRemote")) and (name.endswith(".ips") or name.endswith(".crash")):
                found.add(p)
    return found


def run_phase(
    bin_path: Path,
    phase: str,
    args: list[str],
    expected_marker: str,
    timeout_s: float,
    isolated_home: Path,
) -> float:
    env = os.environ.copy()
    env["HOME"] = str(isolated_home)
    env["TMPDIR"] = str(isolated_home / "tmp")
    env["TAILREMOTE_SETTINGS_PATH"] = str(isolated_home / "settings.json")
    (isolated_home / "tmp").mkdir(parents=True, exist_ok=True)

    t0 = time.monotonic()
    try:
        proc = subprocess.run(
            [str(bin_path), *args],
            env=env,
            capture_output=True,
            text=True,
            timeout=timeout_s,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        elapsed = time.monotonic() - t0
        sys.stderr.write(f"[{phase}] TIMEOUT after {elapsed:.2f}s (limit {timeout_s:.1f}s)\n")
        if exc.stdout:
            sys.stderr.write(f"--- stdout ---\n{exc.stdout}\n")
        if exc.stderr:
            sys.stderr.write(f"--- stderr ---\n{exc.stderr}\n")
        raise SystemExit(1)

    elapsed = time.monotonic() - t0
    stdout = proc.stdout or ""
    stderr = proc.stderr or ""

    if stdout.strip():
        for line in stdout.strip().splitlines():
            print(f"  {line}")

    if proc.returncode != 0:
        sys.stderr.write(f"[{phase}] FAIL: exit code {proc.returncode} ({elapsed:.2f}s)\n")
        if stderr.strip():
            sys.stderr.write(f"--- stderr ---\n{stderr}\n")
        raise SystemExit(1)

    fatal_match = FATAL_STDERR_RE.search(stderr) or FATAL_STDERR_RE.search(stdout)
    if fatal_match:
        sys.stderr.write(f"[{phase}] FAIL: fatal output matched {fatal_match.group(0)!r}\n")
        if stderr.strip():
            sys.stderr.write(f"--- stderr ---\n{stderr}\n")
        raise SystemExit(1)

    clean_exit = "[ui-test] terminating cleanly" in stdout
    if expected_marker not in stdout or clean_exit == (args == ["--ui-quit"]):
        sys.stderr.write(f"[{phase}] FAIL: missing expected completion markers in stdout\n")
        if stderr.strip():
            sys.stderr.write(f"--- stderr ---\n{stderr}\n")
        raise SystemExit(1)

    return elapsed


def main() -> int:
    parser = argparse.ArgumentParser(description="Run macOS Release GUI smoke (L1) and seeded UI fuzzer (L2).")
    parser.add_argument(
        "--app",
        default="macos/.build/TailRemote.app",
        help="Path to Release TailRemote.app bundle",
    )
    parser.add_argument("--seed", type=int, default=DEFAULT_SEED, help="Deterministic 64-bit PRNG seed for L2")
    parser.add_argument("--steps", type=int, default=DEFAULT_STEPS, help="Number of UI fuzz actions for L2")
    parser.add_argument("--viewer-timeout", type=float, default=60)
    parser.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT_S, help="Total timeout budget in seconds")
    parser.add_argument(
        "--mode",
        choices=("all", "smoke", "fuzz", "viewer"),
        default="all",
        help="Which layers to execute",
    )
    ns = parser.parse_args()

    app_path = Path(ns.app).resolve()
    bin_path = app_path / "Contents" / "MacOS" / "TailRemote"
    if not bin_path.is_file():
        sys.stderr.write(f"FAIL: Release binary not found at {bin_path}\n")
        return 1

    with (app_path / "Contents" / "Info.plist").open("rb") as plist:
        if plistlib.load(plist).get("CFBundleIdentifier") != "com.reddawn.tailremote.uitest":
            sys.stderr.write("FAIL: build the isolated GUI test app with --ui-test first\n")
            return 1

    if ns.steps < 200 and ns.mode in ("all", "fuzz"):
        sys.stderr.write(f"FAIL: --steps must be >= 200 (got {ns.steps})\n")
        return 1

    before_crashes = list_crash_reports()
    try:
        result = run_layers(ns, app_path, bin_path)
    finally:
        new_crashes = sorted(list_crash_reports() - before_crashes)
        for report in new_crashes:
            sys.stderr.write(f"FAIL: new TailRemote crash report {report}\n")
    return 1 if new_crashes else result


def run_viewer(app_path, bin_path, phase, host_type, extra, deadline):
    with tempfile.TemporaryDirectory(prefix="tailremote-viewer-") as home, host_type(
        app_path / "Contents/Resources/Web"
    ) as host:
        thread = threading.Thread(target=host.serve_forever, daemon=True)
        thread.start()
        try:
            run_phase(bin_path, phase, ["--ui-viewer", str(host.server_port), *extra],
                      "[ui-viewer] PASS", deadline - time.monotonic(), Path(home))
            host.verify()
        finally:
            print("viewer trace", host.pages, host.sessions, host.deleted, host.keys)
            host.finish.set()
            host.resume.set()
            host.shutdown()
            with host.lock:
                for waiter in host.pending.values():
                    waiter.put(None)
                host.pending.clear()
            thread.join()


def run_layers(ns, app_path, bin_path):

    total_start = time.monotonic()
    deadline = total_start + ns.timeout

    tmp_home = Path(tempfile.mkdtemp(prefix="tailremote-ui-test-"))
    try:
        if ns.mode in ("all", "smoke"):
            for args in (["stop"], ["stop", "--daemon"], ["stop", "extra"]):
                result = subprocess.run([str(bin_path), *args], capture_output=True, text=True,
                                        timeout=deadline - time.monotonic())
                if result.returncode != 1 or result.stdout or "menu bar" not in result.stderr:
                    raise SystemExit(f"Unexpected stop result: {result}")
            help_text = subprocess.check_output([str(bin_path), "--help"], text=True,
                                                timeout=deadline - time.monotonic())
            if "Disabled on macOS" not in help_text or "Start in the menu bar" not in help_text:
                raise SystemExit("Missing menu bar usage in --help")
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                sys.stderr.write(f"[L1-smoke] TIMEOUT: total budget {ns.timeout:.1f}s exhausted before start\n")
                return 1
            print(f"==> Layer 1: macOS Release GUI Smoke ({app_path.name})")
            dt = run_phase(
                bin_path=bin_path,
                phase="L1-smoke",
                args=["--ui-smoke"],
                expected_marker="[ui-smoke] PASS",
                timeout_s=remaining,
                isolated_home=tmp_home,
            )
            run_phase(bin_path, "confirm-quit", ["--ui-quit"], "[ui-quit] confirming",
                      deadline - time.monotonic(), tmp_home)
            print(f"    L1 PASS ({dt:.2f}s)")

        if ns.mode in ("all", "fuzz"):
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                sys.stderr.write(f"[L2-fuzz] TIMEOUT: total budget {ns.timeout:.1f}s exhausted before start\n")
                return 1
            print(f"==> Layer 2: macOS Deterministic UI Fuzzer (seed={ns.seed}, steps={ns.steps})")
            dt = run_phase(
                bin_path=bin_path,
                phase="L2-fuzz",
                args=["--ui-fuzz", "--seed", str(ns.seed), "--steps", str(ns.steps)],
                expected_marker=f"[ui-fuzz] PASS seed={ns.seed} steps={ns.steps}",
                timeout_s=remaining,
                isolated_home=tmp_home,
            )
            print(f"    L2 PASS ({dt:.2f}s)")
    finally:
        shutil.rmtree(tmp_home, ignore_errors=True)

    total_elapsed = time.monotonic() - total_start
    if ns.mode != "viewer":
        if total_elapsed > ns.timeout:
            raise SystemExit("smoke/fuzz exceeded total timeout")
        print(f"macOS GUI Smoke + Fuzzer PASS (total {total_elapsed:.2f}s)")
    if ns.mode in ("all", "viewer"):
        deadline = time.monotonic() + ns.viewer_timeout
        for phase, host_type, extra in (("viewer", ViewerHost, []), ("viewer-displays", ViewerDisplayHost, ["--displays"])):
            run_viewer(app_path, bin_path, phase, host_type, extra, deadline)
        if time.monotonic() > deadline:
            raise SystemExit("viewer exceeded timeout including cleanup")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
