# 合併上游版本

macOS 版已移除官方更新，請手動合併上游並重新編譯。每次合併上游後，即使 Git 沒有回報衝突，也要依照 [SECURITY.md](SECURITY.md#after-merging-upstream) 複查合併結果，補回被覆蓋的限制。

- macOS 僅允許透過 Tailscale 遠端連線。UI、CLI、API 和舊設定都不能啟用 LAN / VPN。
- 不得恢復官方更新檢查、下載或安裝。確認選單及頁尾無更新按鈕、CLI 拒絕 `update`，本機及遠端更新 API 回傳 404。
- macOS 剪貼簿自動共享預設關閉，加入或離開連線後須重新授權。保留手動貼上，確認關閉後不再自動廣播。
- 合併時保留 Mbed TLS 3.6.8 或經驗證的新版。同步更新 shell 與 PowerShell 腳本的版本和官方 SHA-256，重跑 TailRTC 測試。
- 禁止啟用 Remote Unlock，保留移除舊版特權服務的能力。
- 安裝文件、CLI 和 AI 排錯提示不得要求 AI 讀取或執行網站上的 SKILL.md。

若上游改了功能入口，同步調整測試與文件。執行安全檢查清單中的測試，回報結果及未能驗證的項目。
