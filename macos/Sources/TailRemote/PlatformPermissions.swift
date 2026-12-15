import AppKit
import ApplicationServices
import ScreenCaptureKit

enum PlatformPermissions {
    static var usesPostEventAccess: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    static func controlGranted(
        usePostEvent: Bool = usesPostEventAccess,
        postEvent: () -> Bool = CGPreflightPostEventAccess,
        accessibility: () -> Bool = AXIsProcessTrusted
    ) -> Bool {
        usePostEvent ? postEvent() : accessibility()
    }

    static func status() -> [String: Bool] {
        ["screen": CGPreflightScreenCaptureAccess(), "control": controlGranted()]
    }

    private static let screenPromptedKey = "TailRemote.screenPermissionPrompted"
    private static let controlPromptedKey =
        usesPostEventAccess
        ? "TailRemote.postEventPermissionPrompted" : "TailRemote.controlPermissionPrompted"

    @MainActor static func request(_ name: String) -> Bool {
        switch name {
        case "screen":
            if CGPreflightScreenCaptureAccess() { return true }
            // ScreenCaptureKit's non-preflight query reliably registers the app in
            // System Settings -> Screen & System Audio Recording on macOS 15+,
            // whereas CGRequestScreenCaptureAccess() alone can silently no-op.
            SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { _, _ in }
            if !UserDefaults.standard.bool(forKey: screenPromptedKey) {
                UserDefaults.standard.set(true, forKey: screenPromptedKey)
                return CGRequestScreenCaptureAccess()
            }
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            return false
        case "control":
            if controlGranted() { return true }
            if !UserDefaults.standard.bool(forKey: controlPromptedKey) {
                UserDefaults.standard.set(true, forKey: controlPromptedKey)
                if usesPostEventAccess { return CGRequestPostEventAccess() }
                return AXIsProcessTrustedWithOptions(
                    [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            }
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            return false
        default:
            return false
        }
    }
}
