import XCTest
@testable import TailRemote

final class MenuBarTests: XCTestCase {
    func testStopDispatch() {
        XCTAssertFalse(TailRemoteCLI.shouldHandle(["tailremote"]))
        for suffix in [[], ["--daemon"], ["extra"]] {
            XCTAssertTrue(TailRemoteCLI.shouldHandle(["tailremote", "stop"] + suffix))
        }
    }

    @MainActor
    func testQuitStrings() {
        let expected = [
            "en": ["Quit TailRemote", "Cancel", "{count} connected"],
            "zh-Hant": ["結束 TailRemote", "取消", "{count} 個已連線"],
        ]
        XCTAssertEqual(Set(AppLanguage.strings.keys), Set(expected.keys))
        for (code, values) in expected {
            let table = AppLanguage.strings[code] ?? [:]
            XCTAssertEqual(table["menu.quit"], values[0])
            XCTAssertEqual(table["alert.cancel"], values[1])
            XCTAssertEqual(table["status.connected"], values[2])
            XCTAssertTrue(table["alert.quitTitle"]?.contains("TailRemote") == true)
            XCTAssertFalse((table["alert.quitMessage"] ?? "").isEmpty)
        }
    }

    // Quitting a Mac that someone is controlling would cut them off with no way back in.
    @MainActor
    func testQuitBlockedWhileControlled() {
        XCTAssertTrue(AppDelegate.canQuit(sessionCount: 0))
        XCTAssertFalse(AppDelegate.canQuit(sessionCount: 1))
        XCTAssertFalse(AppDelegate.canQuit(sessionCount: 3))
        XCTAssertEqual(AppLanguage.strings["zh-Hant"]?["menu.quitBlocked"], "遠端連線中無法結束。")
        XCTAssertEqual(AppLanguage.strings["en"]?["menu.quitBlocked"], "Can’t quit while a remote session is connected.")
    }

    // Only English and Traditional Chinese remain, and the system language no longer decides.
    @MainActor
    func testDefaultsToTraditionalChinese() {
        let lang = AppLanguage.shared
        let saved = lang.overrideCode
        defer { lang.overrideCode = saved }
        lang.overrideCode = nil
        XCTAssertEqual(lang.resolvedCode, "zh-Hant")
        XCTAssertEqual(lang.t("menu.quit"), "結束 TailRemote")
        XCTAssertEqual(Set(AppLanguage.strings.keys), ["en", "zh-Hant"])
    }
}
