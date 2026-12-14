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
            "zh-Hans": ["退出 TailRemote", "取消", "{count} 个已连接"],
            "zh-Hant": ["結束 TailRemote", "取消", "{count} 個已連線"],
            "ja": ["TailRemote を終了", "キャンセル", "{count} 件接続中"],
            "ko": ["TailRemote 종료", "취소", "{count}개 연결됨"],
            "de": ["TailRemote beenden", "Abbrechen", "{count} verbunden"],
            "fr": ["Quitter TailRemote", "Annuler", "{count} connecté(s)"],
            "es": ["Salir de TailRemote", "Cancelar", "{count} conectado(s)"],
            "pt": ["Sair do TailRemote", "Cancelar", "{count} conectado(s)"],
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
}
