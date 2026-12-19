# 術語表

[連線視窗計畫](viewer.md) · [選單列計畫](menu-bar.md) · [虛擬螢幕計畫](virtual-display.md) · [待辦任務](task.md)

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
| 虛擬螢幕 | TailRemote 以軟體建立的螢幕，一台主機最多一個 | `TVVirtualMonitor`、`isVirtual`、顯示器 ID `virtual` | VD-T1，README 既有用語。主視窗與新文件不用「虛擬顯示器」，現有網頁文字不改 |
| 永久虛擬螢幕 | 寫入設定、重開後建回來的虛擬螢幕 | 設定鍵 `virtualDisplay` | VD-T1，從連線畫面或 CLI 建立 |
| 暫時虛擬螢幕 | 不寫入設定、閒置後自動移除的虛擬螢幕 | `temporary`、`temporaryVirtualDisplays` | VD-T1，無螢幕時或從連線選單建立 |
| 實體螢幕 | 不是虛擬螢幕，也不是系統預設無螢幕顯示器的螢幕 | `isVirtual`、`isPlaceholder` 皆非真 | VD-T1，含內建螢幕。介面文字稱「原本的螢幕」 |
| 連線選單 | 裝置列「連線」旁的箭頭選單，選項為原本的螢幕或虛擬螢幕 | 選項為 `ViewerDisplay` | VD-T3，與選單列無關 |
