# 術語表

[連線視窗計畫](viewer.md) · [選單列計畫](menu-bar.md) · [待辦任務](task.md)

| 術語 | 定義 | 程式碼名稱 | 備註 |
|---|---|---|---|
| 常駐 | 主機程序維持運作，App 不要求顯示 Dock 圖示 | `LSUIElement`、`.accessory`、`statusItem` | MB-T1，不保證網路永不中斷 |
| 主視窗 | 選單「開啟」顯示的控制介面 | `HubWindow`、`MainWindowController` | MB-T1 |
| 收起 | 主視窗不可見且未縮到 Dock，主機繼續運作 | `HubWindow.performClose`、`windowWillClose` | MB-T1，包含黃色按鈕 |
| 再次開啟 | 已常駐時由 Finder 發出的開啟要求 | `applicationShouldHandleReopen` | MB-T1，與冷啟動區分 |
| 確認結束 | 從選單提出要求後明確按下結束按鈕 | `menu.quit`、`NSAlert`、`NonModalAlert.present` | MB-T1，取消不退出 |
| 停止指令 | macOS CLI 仍辨識但拒絕的命令 | `tailremote stop` | MB-T1，其他平台不變 |
| 連線視窗 | TailRemote 管理、內含 WKWebView 的遠端操作視窗 | `ViewerWindows`、`WKWebView` | WV-T1，與主視窗分開 |
| 裝置 | Tailscale 節點，以 ID 識別，不靠名稱或視窗標題 | `TSAccess.Node.ID`、`DesktopPeer.id` | WV-T1 |
| 連線來源 | 已核對的節點 HTTPS 網址之協定、主機和連接埠 | `TSAccess.Node.url`、`TSAccess.remotePort` | WV-T1，固定於該視窗 |
| 另開顯示器 | 顯示器清單的 ↗，與直接切換區分 | `/display/<id>`、`WKNavigationAction.targetFrame` | WV-T1 |
| 遠端觀看狀態 | 遠端依來源位址回報是否有觀看者 | `DesktopPeer.viewing`、`PeerDiscovery.probeViewing` | WV-T1，不代表本機視窗存在 |
| 切換瀏覽器 | 使用者從連線視窗主動交由預設瀏覽器開啟 | `NSWorkspace.open` | WV-T1，不自動觸發 |
| 近期裝置名稱 | 原有探索流程用的裝置 ID 與名稱，跨次啟動保留 | `AppDelegate.recent`、`RecentDesktopNames` | WV-T1，不代表焦點 |
| 視窗使用順序 | 每台裝置存活視窗的取得焦點順序，只留在記憶體 | `ViewerWindows` | WV-T1，與近期裝置名稱分開 |
| SCTP 封包校驗 | CRC32C 計算時將位元組 8–11 視為零 | `sctp_packet_crc32c` | PF-T1，至少 12 bytes |
| 探索快照 | 每次可用裝置回覆時，包含已回覆離線裝置的有序清單 | `PeerDiscovery.accumulate`、`onPartial` | PF-T2，同序依回覆順序 |
