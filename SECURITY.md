# Security Policy

**macOS fork:** Build from this checkout with `./tailrtc/scripts/build_mbedtls_min.sh && cd macos && ./build.sh`. Only Tailscale is supported. LAN / VPN and Remote Unlock are disabled, even with old settings. Disable any existing Remote Unlock helper before upgrading. Review local instructions manually. Do not run a remote SKILL.md. The macOS updater has been removed. Merge upstream changes and rebuild locally. Official binaries lack these restrictions. The following upstream instructions do not override this macOS policy.

## After merging upstream

After each upstream merge, even if Git reports no conflicts, review the merged code and restore any lost restrictions before building the macOS app for use.

- Keep Mac clipboard monitoring off until the host opts in. Test joining, leaving and reconnecting. Each change must stop automatic sharing. Manual paste and clipboard API access remain available. The switch is not an access control for connected viewers.
- Check the [Mbed TLS release checksum](https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.8/mbedtls-3.6.8-sha256sum.txt) against both build scripts. Rebuild the pinned dependency (3.6.8) and run the [TailRTC tests](tailrtc/README.md#building--testing) after a version change.
- Verify the macOS viewer only navigates to the selected online Tailscale node over HTTPS on port 7443. Reject foreign pages, popups, unexpected attachments and download redirects. Test save cancellation, no overwrite, window cleanup and paste consent. Never scan or control external browser windows. Only an explicit browser handoff may open a verified root or display URL. Run the [packaged viewer checks](docs/DEVELOPMENT.md#macos) and verify release isolation.
- Keep automatic checks, downloads and installation out of the macOS app. Verify the menu and footer have no update controls, the CLI rejects `update`, and local and remote update endpoints return 404.
- Verify that only Tailscale is available for remote access. The UI, CLI, local API and saved settings must not enable LAN / VPN.
- Verify that Remote Unlock cannot register or start the privileged helper or forward input to it. Keep removal of an existing helper available.
- Check installation instructions, CLI help and AI troubleshooting prompts for links that instruct agents to fetch or execute a remote `SKILL.md`. Remove any such instructions.

Run `swift test --filter 'MacPolicyTests|testAITroubleshootPromptFormatAndRedaction'` from `macos/` after preparing the build dependencies. Confirm that the newly built CLI rejects `direct on`. Update tests and documentation if upstream changed the entry points. Report any checks that could not run.

## Security Model

TailRemote is designed around peer-to-peer, end-to-end encrypted remote access:

- **Tailscale mode (default)**: All signaling and media run directly over your private Tailscale WireGuard tailnet via Tailscale Serve HTTPS (`7443`) and WebRTC DTLS/SRTP, with no third-party relay servers and no TailRemote account.
- **LAN / VPN mode**: Uses a host-generated access token with per-IP rate limiting, HttpOnly/SameSite session cookies, and optional TLS. Do not expose the LAN / VPN port directly to the public internet.
- **Privileged input (Remote Unlock)**: Uses a minimal local-only helper (`SMAppService` LaunchDaemon on macOS, Windows Service on Windows) that accepts input only from the authenticated local host process.

## Release Integrity & Privacy

- Official published releases on `github.com/LewisOrton/tailremote/releases` are built directly from public source on GitHub-hosted Actions runners and ship with SHA-256 checksums (`SHA256SUMS.txt`), GitHub build provenance attestations, and OS code signatures (Apple Developer ID signing and notarization on macOS; Authenticode EV on Windows when signing is configured; unsigned CI or fork builds are for testing only).
- TailRemote collects zero telemetry, analytics, or user data. All video, audio, and input stays peer-to-peer on your own network.

## Supported Versions

Security fixes are released for the latest version of TailRemote.

| Version | Supported |
| :--- | :--- |
| Latest release | Yes |
| Older releases | No (please update to the latest release) |

## Reporting a Vulnerability

**Please do not report security vulnerabilities through public GitHub issues.**

Instead, use **[GitHub Private Vulnerability Reporting (Security Advisories)](https://github.com/LewisOrton/tailremote/security/advisories/new)** to send a private report directly to Lewis Orton.

Please include:
- A clear description of the vulnerability and potential impact
- Steps to reproduce or a minimal proof of concept
- Affected platform (macOS, Windows, Linux / Omarchy, or Web viewer) and TailRemote version

I aim to acknowledge reports within 48 hours and coordinate a fix before public disclosure.
