# macOS 選單列常駐

[完成紀錄 MB-T1](task-done.md#macos-選單列常駐) · [術語表](glossary.md)

## 問題與成功條件

使用者回報從 Dock 結束會中斷遠端服務。讓主視窗與主機生命週期分開，從啟動到再次開啟都不顯示 App 的 Dock 圖示或縮圖。產品提供的正常退出入口只留選單列，確認結束才退出。

## 不做

- 不攔截系統登出、關機、強制結束或外部程序管理。需求限產品入口，避免阻礙系統維護。使用者自行釘選的 Dock 捷徑不由 App 移除。
- 不改登入註冊、Tailscale、權限提示、剪貼簿、更新或 Remote Unlock。常駐不需要變更安全政策或新增連線能力。
- 不加偏好開關、全域熱鍵、其他平台變更或新停止 API。單一行為即可避免誤關。

## 行為

- 一般冷啟動、登入啟動和背景啟動只建立選單列入口，不自動開主視窗。主機照常監聽、恢復顯示器並連線。保留既有選單，從「開啟」或再次開啟叫出同一主視窗並取得焦點。
- 主視窗作用中，紅黃按鈕及 ⌘W、⌘M 都收起，停止視窗輪詢，重新顯示時恢復。⌘Q 不結束也不觸發確認。快捷鍵限本 App，不影響其他 App。
- 有遠端連線（有人正在控制這台 Mac）時，選單「結束」反灰並以提示說明原因，避免遠端使用者被切斷後無法重新開啟。確認框開著時才有連線進來，按結束也不退出。
- 沒有遠端連線時，無論主視窗是否顯示，選單「結束」一律顯示前景確認框，說明結束將中斷遠端連線。預設取消，Return、Esc 或未明確確認均保留原狀。只有明確選結束才退出。停止指令一律拒絕。

## 模組與介面變更

- I1 視窗與選單。沿用 AppDelegate 的 statusItem、openMainWindow() 及再次開啟事件。HubWindow 新增視窗層按鍵處理，⌘W、⌘M 收起，⌘Q 忽略，其他按鍵照常傳遞（含 ⌘R），不新增主選單。攔截黃色按鈕的最小化動作，與快捷鍵一起走紅色按鈕的 performClose → MainWindowController.windowWillClose，單一位置停止輪詢，不走原生縮小。保留 Info.plist 的 LSUIElement 和啟動的 .accessory，移除 show 與關窗時的政策切換。接受主視窗不出現在一般 App 切換清單，換取全程常駐。動態切換政策會重現 Dock 圖示。沿用既有入口，不新增公開 Swift 介面。
- I2 結束。AppDelegate 的選單動作負責確認，移除 q 綁定。用 NonModalAlert.present(alert, tag: "quit-confirm", onResponse: …) 呈現 NSAlert，重複選取時將同一個確認框帶回前景。第一顆取消為 Return 預設，由確認框取得焦點時單獨處理 Esc 取消，避免同一按鈕重複設定 keyEquivalent，不依賴英文標題。第二顆結束不綁快捷鍵，僅 .alertSecondButtonReturn 呼叫 NSApp.terminate，關框的 .cancel 不退出。沿用 menu.quit，新增 AppLanguage.t("alert.quitTitle")、t("alert.quitMessage")、t("alert.cancel") 取得標題、警告及取消文字。以 AppLanguageStrings 的 rawKeys 和各語系值表為準，逐語系驗證鍵值對齊與相鄰文案。選單負責確認可維持測試工具和系統退出流程，代價是新增產品出口時須再審查。全域攔截終止會連帶影響系統要求。
- I3 CLI。無參數 tailremote 冷啟動常駐，已有程序時沿用 open -a 轉送再次開啟。CLI 直接連到 App 執行檔，無參數冷啟動不保證關閉終端機後仍運作。長期常駐建議用 Finder、登入項目或 tailremote start。同步修正 help 的無參數說明，供人與依 --help 操作的工具查閱。腳本呼叫 tailremote stop（含一般附加參數，stop 辨識優先於 App.swift 對 --daemon 的提前返回，其他命令不變）時回傳 1，stderr 提示從選單列結束，無成功輸出、不啟動 GUI、不發終止要求。沿用 TailRemoteCLI 的命令分派與 fail，移除 runStop 的終止行為。直接移除 stop 辨識會落入 GUI 啟動。同步 --help 與 README 的平台說明，保留其他平台用法。外部腳本須改由使用者操作，無法盤點 repo 外呼叫端。
- MB-T1 同步更新上述消費者與 UITestHarness、tests/macos/ui_smoke_fuzz.py。release.yml 的 GUI 工作沿用預設 smoke/fuzz，保留正式版 --headless 與 SIGTERM 檢查，不需改工作流。查核 macOS 打包、安裝、現有測試和命令字串，未見需遷移的持久設定、HTTP 契約、共用 fixture 或排程。CLI start、既有無參數轉送與系統登入入口沿用，不新增產品參數。

## 驗收範例

| 編號 | 情境與預期 |
|---|---|
| A1 | 分別在未執行時從 Finder、登入項目、無參數 tailremote、CLI start 啟動。只有選單列圖示，無主視窗，主機在可用環境可連線。 |
| A2 | 選單開啟、Finder 或無參數 tailremote 再次開啟、已顯示時再開。單一主視窗可操作，無 Dock 圖示。 |
| A3 | 連線中分別使用紅、黃、⌘W、⌘M，每次收起後無縮圖，遠端可繼續操作，再開能刷新狀態。 |
| A4 | 主視窗及展開的選單按 ⌘Q 不彈框也不退出。無連線時，收起或顯示主視窗都能從選單結束，且一定提醒。重選結束沿用同一確認框。取消、Return、Esc 後主機及原有連線保持，視窗可見性不變。 |
| A5 | 有遠端連線時選單「結束」反灰無法點選，提示說明原因。連線結束後再開選單即可點選，明確確認後程序退出、圖示消失。 |
| A6 | 主機執行中與未啟動時分別呼叫停止指令，含 stop --daemon 均符合 I3，執行中的程序仍可用，未啟動時不產生主機。help 不再建議用它停止。 |

## 探針結果與待驗證

基準 73557ad。從 App.swift、MainWindowController.swift、CLI.swift 推論，一般啟動會開窗並切到 .regular，關窗有切回 .accessory 的流程，選單直接終止，stop 向執行中 App 發送終止要求。未在現有產品重現。未找到主選單或主視窗的 ⌘W、⌘M 處理，選單有 q 綁定，實際按鍵結果未測，MB-T1 先測基準再驗新行為。
本機執行 swift probe.swift，獨立 AppKit 程序設 .accessory 成功，兩次 makeKeyAndOrderFront 和 performClose 後，顯示時 isVisible、canBecomeKey 均真，關閉後 isVisible、isMiniaturized 均假，政策不變。未測實際焦點、黃色按鈕、Dock 外觀或遠端連線。這些需要打包 App 和另一台裝置，依 MB-T1 分層驗證。失敗時保留未完成，重新檢查視窗事件與啟動路徑，若需改變行為先確認。

## 順序

MB-T1 一次交付。先修正測試對啟動即有主視窗的假設，再同步調整入口、文件與驗證，避免留下替代退出路徑。
