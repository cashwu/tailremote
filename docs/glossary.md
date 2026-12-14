# 術語表

[選單列計畫](menu-bar.md) · [待辦任務](task.md)

| 術語 | 定義 | 程式碼名稱 | 備註 |
|---|---|---|---|
| 常駐 | 主機程序維持運作，App 不要求顯示 Dock 圖示 | `LSUIElement`、`.accessory`、`statusItem` | MB-T1，不保證網路永不中斷 |
| 主視窗 | 選單「開啟」顯示的控制介面 | `HubWindow`、`MainWindowController` | MB-T1 |
| 收起 | 主視窗不可見且未縮到 Dock，主機繼續運作 | `HubWindow.performClose`、`windowWillClose` | MB-T1，包含黃色按鈕 |
| 再次開啟 | 已常駐時由 Finder 發出的開啟要求 | `applicationShouldHandleReopen` | MB-T1，與冷啟動區分 |
| 確認結束 | 從選單提出要求後明確按下結束按鈕 | `menu.quit`、`NSAlert`、`NonModalAlert.present` | MB-T1，取消不退出 |
| 停止指令 | macOS CLI 仍辨識但拒絕的命令 | `tailremote stop` | MB-T1，其他平台不變 |
