import XCTest

@testable import TailRemote

final class PlatformPermissionsTests: XCTestCase {
    func testControlUsesOnlyTheSelectedPermission() {
        for modern in [true, false] {
            for allowed in [true, false] {
                let granted = PlatformPermissions.controlGranted(
                    usePostEvent: modern,
                    postEvent: {
                        XCTAssertTrue(modern); return allowed
                    },
                    accessibility: {
                        XCTAssertFalse(modern); return allowed
                    }
                )
                XCTAssertEqual(granted, allowed)
            }
        }
    }

    @MainActor
    func testControlSettingName() {
        if #available(macOS 27.3, *) {
            XCTAssertEqual(AppLanguage.t("perm.accessibilityName"), "覆蓋系統與 App 防護")
        } else {
            XCTAssertEqual(AppLanguage.t("perm.accessibilityName"), "輔助使用")
        }
    }

    @MainActor
    func testControlInstructionsExplainRestart() {
        if #available(macOS 27.3, *) {
            XCTAssertTrue(AppLanguage.t("perm.accessibilityDesc").contains("重新啟動 TailRemote"))
        }
    }
}
