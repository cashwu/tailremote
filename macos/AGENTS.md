# macOS 開發

遵守[根目錄規則](../AGENTS.md#合併上游版本)及[安全政策](../SECURITY.md)。套件與相依關係以 [Package.swift](Package.swift) 為準。

- `Sources/TailRemote` 包含主程式與 CLI。不同入口要一致執行安全限制，讀取舊設定也要測試。
- `CTailRTC` 橋接共用的 TailRTC，`VirtualDisplay` 處理虛擬顯示器。`RTCAudioDeviceSupport` 與 WebRTC 供媒體測試使用，避免讓主程式依賴測試用接收端。
- Swift 公開 API 用 `///` 說明呼叫條件與失敗語意。依 [.swift-format](.swift-format) 檢查本次變更，避免順手重排上游檔案。

從 repo 根目錄依[驗證指南](../docs/tdd.md#macos)準備依賴，執行 `swift build --package-path macos` 和 `swift test --package-path macos`。涉及系統權限、剪貼簿或實際輸入時，另列實機驗證結果。
