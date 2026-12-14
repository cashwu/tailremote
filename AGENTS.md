# 合併上游版本

保留官方更新機制。每次合併上游後，即使 Git 沒有回報衝突，也要依照 [SECURITY.md](SECURITY.md#after-merging-upstream) 複查合併結果，補回被覆蓋的限制。

- macOS 僅允許透過 Tailscale 遠端連線。UI、CLI、API 和舊設定都不能啟用 LAN / VPN。
- 禁止啟用 Remote Unlock，保留移除舊版特權服務的能力。
- 安裝文件、CLI 和 AI 排錯提示不得要求 AI 讀取或執行網站上的 SKILL.md。

若上游改了功能入口，同步調整測試與文件。執行安全檢查清單中的測試，回報結果及未能驗證的項目。
