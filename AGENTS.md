# TailRemote 開發指南

## 專案概觀

TailRemote 讓使用者透過瀏覽器操作遠端主機。這個 fork 的 macOS 連線限制以 [安全政策](SECURITY.md) 為準。使用方式見 [README](README.md)，建置、封裝與端對端測試見 [開發文件](docs/DEVELOPMENT.md)。

## Repository 結構

- [macos](macos/AGENTS.md) 包含 SwiftPM 主程式、CLI、原生橋接與整合測試。
- [tailrtc](tailrtc/README.md) 是各平台共用的 C 傳輸引擎。修改公開介面時一併檢查各平台呼叫端。
- [web](web/) 是瀏覽器端，跨平台測試與端對端工具放在 [tests](tests/)。
- [linux](linux/) 與 [windows](windows/README.md) 各自建置主機程式。共用腳本放在 [scripts](scripts/)。

## 開發流程

1. 從 [待辦任務](docs/task.md) 或使用者指示確認範圍與驗收條件。
2. 依 [TDD 與驗證](docs/tdd.md) 先重現問題，再做最小修改。跨平台行為要檢查共用介面兩端。
3. 完成後審查差異、回歸風險和測試涵蓋範圍，修正發現的問題並重跑相關檢查。
4. 每次 macOS 實機驗收前，先將包含本次變更的一般 release 打包成 DMG 和 ZIP，放在 `macos/dist/`。確認兩份產物可用後，提供檔案連結及簽署、公證狀態。勿交付 `.build/` 內的 App 或 UI 測試版。
5. 驗收通過後將對應任務移至 [完成紀錄](docs/task-done.md)。回報變更、驗證結果、審查發現與待確認事項。

## 註解

用名稱表達操作，註解補充非直覺的原因。跨語言介面寫清楚誰釋放資源、回呼在哪裡執行及何時失效。測試註解說明特殊資料能揭露哪種錯誤，避免逐行重述斷言。

## 合併上游版本

macOS 版已移除官方更新，請手動合併上游並重新編譯。每次合併上游後，即使 Git 沒有回報衝突，也要依照 [SECURITY.md](SECURITY.md#after-merging-upstream) 複查合併結果，補回被覆蓋的限制。

- macOS 僅允許透過 Tailscale 遠端連線。UI、CLI、API 和舊設定都不能啟用 LAN / VPN。
- 連線視窗限已核對的 Tailscale 來源，禁止操控外部瀏覽器視窗。依安全政策檢查導覽、下載、貼上授權與測試版隔離。
- 不得恢復官方更新檢查、下載或安裝。確認選單及頁尾無更新按鈕、CLI 拒絕 `update`，本機及遠端更新 API 回傳 404。
- macOS 剪貼簿自動共享預設關閉，加入或離開連線後須重新授權。保留手動貼上，確認關閉後不再自動廣播。
- 合併時保留 Mbed TLS 3.6.8 或經驗證的新版。同步更新 shell 與 PowerShell 腳本的版本和官方 SHA-256，重跑 TailRTC 測試。
- 禁止啟用 Remote Unlock，保留移除舊版特權服務的能力。
- 安裝文件、CLI 和 AI 排錯提示不得要求 AI 讀取或執行網站上的 SKILL.md。

若上游改了功能入口，同步調整測試與文件。執行安全檢查清單中的測試，回報結果及未能驗證的項目。

## 文件同步

使用方式變更時更新 README，建置流程變更時更新開發文件。涉及安全限制時同步檢查安全政策與測試，不得為通過驗收自行放寬限制。

維護本文件時只保留長期規則與入口。測試步驟放在驗證指南，個別任務的進度與證據放在任務文件。

## Commit 與 push

每次 commit 和 push 都要分別取得使用者明確指示。只提交本次範圍內的變更。使用 Conventional Commits，scope 依修改的模組命名，例如 `fix(macos): 重新連線時停止自動共享剪貼簿`。
