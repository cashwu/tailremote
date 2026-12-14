"""Save the isolated app evidence, then compare it with the rebuilt release."""
import plistlib
import shutil
import sys
from pathlib import Path

contents = Path("macos/.build/TailRemote.app/Contents")
markers = (b"--ui-viewer", b"wv-test-device")


def check(binary, plist, isolated):
    data = binary.read_bytes()
    for marker in markers:
        if (marker in data) != isolated:
            raise SystemExit(f"Unexpected viewer marker state in {binary}: {marker!r}")
    if plist:
        info = plistlib.loads(plist.read_bytes())
        expected = "com.reddawn.tailremote" + (".uitest" if isolated else "")
        if info["CFBundleIdentifier"] != expected or "NSAppTransportSecurity" in info:
            raise SystemExit(f"Unexpected bundle ID or ATS settings in {plist}")
    print(f"Verified {binary}")


if __name__ == "__main__":
    mode, path = sys.argv[1:]
    evidence = Path(path)
    binary = contents / "MacOS/TailRemote"
    info = contents / "Info.plist"
    if mode == "debug":
        check(evidence, None, False)
    elif mode == "save":
        evidence.mkdir()
        shutil.copy2(binary, evidence)
        shutil.copy2(info, evidence)
        check(evidence / "TailRemote", evidence / "Info.plist", True)
    elif mode == "compare":
        check(evidence / "TailRemote", evidence / "Info.plist", True)
        check(binary, info, False)
    else:
        raise SystemExit("Expected debug, save or compare")
