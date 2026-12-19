# Development, Packaging & Testing

This document covers building TailRemote from source, signing/notarizing macOS releases, and running end-to-end tests.

---

## Build from Source

### macOS
Requires Xcode Command Line Tools (Swift 5.10+) on Apple Silicon (macOS 13.0+):

```sh
./macos/install.sh
open ~/Applications/TailRemote.app
```

This builds `TailRemote.app`, installs it to `~/Applications/TailRemote.app`, and symlinks the CLI to `/opt/homebrew/bin/tailremote`.

For a single JavaScript file, install esbuild with `brew install esbuild` and check
`esbuild --version`, or set `export ESBUILD_PATH=/absolute/path/to/esbuild` and
run `"$ESBUILD_PATH" --version`. The build never downloads esbuild. Local release
builds (including `--ui-test`) warn and keep separate modules if bundling fails.
Packaging and release CI require bundling. To check without publishing, run

```sh
TAILREMOTE_REQUIRE_WEB_BUNDLE=1 ./macos/build.sh --release
find macos/.build/TailRemote.app/Contents/Resources/Web -name '*.js'
```

Only `app.js` should appear. Debug builds copy the original assets.

Settings are persisted in `~/Library/Application Support/TailRemote/settings.json`.

For local macOS GUI tests, run `./macos/build.sh --ui-test` followed by `python3 tests/macos/ui_smoke_fuzz.py` from the repository root in a logged-in desktop session. The test bundle uses `com.reddawn.tailremote.uitest` to isolate it from the installed app. The default run gives smoke and fuzz a shared 15 seconds, then runs the two viewer scenarios (dual windows, then the display choice menu) with a separate 60 seconds in total including cleanup. Use `--mode viewer --viewer-timeout 60` for the viewer alone. This uses a random loopback port, synthetic media and isolated WebKit storage. A missing desktop, WebRTC, canvas capture, any video stream or a completion marker fails the release job. The macOS 26 runner needs separate verification.

From the repo root, check the ordinary debug binary before building the UI app. After the GUI tests, preserve the UI evidence before rebuilding in the same location.

```sh
swift build --package-path macos
python3 tests/macos/viewer_bundle.py debug macos/.build/debug/TailRemote
./macos/build.sh --ui-test
python3 tests/macos/ui_smoke_fuzz.py
evidence=$(mktemp -d)/viewer
python3 tests/macos/viewer_bundle.py save "$evidence"
TAILREMOTE_UI_TEST=0 ./macos/build.sh --release
python3 tests/macos/viewer_bundle.py compare "$evidence"
```

Use the normal release and MacMini for [A1–A8](viewer.md#驗收範例). Check both entry points, two displays, browser handoff, both fullscreen modes, real audio and input, paste permission and denial, clipboard opt-in, upload and download, and preferences across launches. Verify discovery on opening and refocusing the main window, its eight-second refresh and stopping when hidden. The synthetic test drives refresh explicitly. Record macOS 13 compatibility and hardened runtime separately. Chrome tests cover only the browser.

### Windows
Requires CMake 3.24+ and Visual Studio 2022 Build Tools. See [windows/README.md](../windows/README.md) for full Windows setup and build instructions:

```powershell
.\windows\build.ps1 -Architecture x64
```

### Omarchy / Arch Linux
Requires CMake, Ninja, GCC, `wayland`, `wayland-protocols`, `libpipewire`, `wl-clipboard`, and `curl`:

```sh
./tailrtc/scripts/build_mbedtls_min.sh
cmake -S linux -B linux/build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build linux/build
ctest --test-dir linux/build --output-on-failure
```

### Slim WebRTC Source Build (macOS Benchmark / Receiver Harness Only)
Production macOS, Windows, and Linux builds use the in-tree C `tailrtc/` engine. If you want to run the macOS head-to-head `MediaTransport` benchmark against libwebrtc M158 as a reference receiver:

```sh
# macOS: build slim WebRTC.xcframework for the reference receiver / benchmark harness
./scripts/webrtc/build-macos.sh
TAILREMOTE_WEBRTC_LOCAL_PATH=/path/to/WebRTC.xcframework swift test --package-path macos
```

---

## Packaging & Notarization (macOS Release)

For local releases, put the 40-character SHA-1 fingerprint of an Apple Development identity from `security find-identity -v -p codesigning` in the ignored file `macos/.local-sign-identity`. Run `./macos/release.sh` to reuse it across builds. An invalid or unavailable pinned identity fails signing. Explicit `SIGN_IDENTITY` or notarization bypasses this local setting. Switching from ad-hoc signing may require granting permissions again.

To build a signed `.dmg` and `.zip` for distribution (requires a `Developer ID Application` certificate):

```sh
# One-time setup for Apple notarization credentials
xcrun notarytool store-credentials tailremote \
  --apple-id <your-apple-id> \
  --team-id <YOUR_TEAM_ID> \
  --password <app-specific-password>

# Build, sign with hardened runtime, notarize, and staple
NOTARY_PROFILE=tailremote ./macos/release.sh
```

Output artifacts are written to `macos/dist/`.

---

## End-to-End Tests

With a virtual display active on macOS, run the visual input fixture on the host:

```sh
swift tests/e2e/input-fixture.swift
```

On the viewer machine (Chrome + Node.js 22+):

```sh
HEADED=1 node tests/e2e/viewer.mjs "$HOST_URL/display/virtual" --fixture
```
