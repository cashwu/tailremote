# macOS 內建連線視窗

[完成紀錄 WV-T1](task-done.md#macos-內建連線視窗) · [術語表](glossary.md) · [安全政策](../SECURITY.md)

## 問題與成功條件

MacBook Pro 從主視窗或選單列連 MacMini，現行程式優先啟動 Chrome 獨立視窗，並用輔助使用權限找外部視窗。兩個入口應直接在 TailRemote 操作遠端桌面，不需安裝或啟動外部瀏覽器。保留影音、鍵鼠、剪貼簿、全螢幕、檔案傳輸與多顯示器，關閉單一連線不停止主機。

## 不做

- 不內嵌 Chromium、不另寫串流客戶端、不載入本機副本。由遠端提供相配的網頁和 API，避免要求 MacMini 跟著升級。
- 不加瀏覽器偏好、網址列、任意導覽或全域快捷鍵。切換瀏覽器只由使用者發起。不匯入 Chrome、Safari 的登入或偏好，不用輔助使用權限操控它們。
- 不改 CLI、網頁協定、其他平台、主視窗收起與確認結束規則。不擴大 LAN、更新、Remote Unlock 或剪貼簿權限。保留主機遠端輸入原本需要的權限。
- 不承諾特定編碼、幀率或優於 Chrome 的延遲。合成測試不能推得實機效能。

## 行為

1. 同一裝置的「連線」「切換」和選單列項目共用入口。優先帶回最近使用且未關閉的連線視窗，解除最小化、取得焦點，不重新載入。沒有才建立。連按、交錯點擊或兩個同名裝置都依 ID 處理。外部視窗即使存在也不接管。
2. 另開顯示器依裝置和顯示器 ID 找視窗，含載入中的目標。找到就帶回，沒有才新增。直接切換保留網頁的同顯示器讓位機制。偏好沿用網頁的網站隔離與儲存方式。
3. 紅鈕、⌘W 關閉該連線。黃鈕、⌘M 原生最小化保留連線，接受連線視窗可能出現 Dock 縮圖。主視窗照舊收起，App 全程 .accessory。⌘Q 不結束、不彈框。連線視窗在網頁處理前攔截單獨的 ⌘W、⌘M、⌘Q，含 Caps Lock，主鍵按下與放開都不轉送，不留下修飾鍵。⌘H、⌘反引號、⌃⌘F 不另攔截，遵循系統及 WebKit。支援原生和網頁全螢幕，Esc 優先退出網頁全螢幕。其餘鍵鼠遵循系統和網頁，保留手動貼上。背景剪貼簿寫入被拒時沿用網頁手動複製，不提供原生讀寫橋接。
4. 連線視窗標題列的「⋯」選單提供「重試」與「用預設瀏覽器開啟」，載入失敗、影音失敗也可用，原生全螢幕時移至頂端叫回標題列，網頁全螢幕先按 Esc 再操作，不在遠端畫面覆蓋新控制項。網站內既有重連流程保留。僅系統接受外開後才關閉來源視窗，不表示外部已連線。拒絕時保留並提示。
5. 上傳保留網頁拖放與貼上。下載由使用者選擇儲存位置。關閉或成功切換瀏覽器取消該視窗尚未完成的傳輸，清理本機未完成下載。無法撤回遠端已收到的資料。

### 授權由 Codex 決定的邊界

- 選單與主視窗維持不可用裝置的既有禁用或喚醒行為。已開視窗斷線時保留錯誤與重試。找不到節點、解析失敗或離線時不建立新連線，首次開啟沿用 App 錯誤提示。重試、另開與外開須重新確認相同 ID 的線上節點和連線來源。來源變更時不自動改連，提示關閉舊視窗再從裝置入口開啟。仍可聚焦原視窗，關閉中的視窗不復活。
- 一般連線以最近取得焦點為準。直接切換造成兩窗同一路徑時，另開該顯示器選最近切入該路徑的視窗，平手取最近使用的視窗。已讓位的舊視窗可保留網頁提示，視窗定位不推論串流狀態。已切換路徑就移除舊對應。顯示器失效時沿用網頁既有回退或提示。
- 只允許已驗證的裝置來源。禁止將任意頁面、下載網址、查詢字串或片段交給系統。以目前已核對顯示器路徑，或尚未選定時的根路徑重試及外開。載入前失敗保留已驗證的請求目標。逾期回呼、重複外開或舊視窗回呼不得影響新視窗。
- 限該網站、該視窗的下載。拒絕重新導向、任意彈窗、未經允許的路徑與非預期附件。檔名只作建議，拒絕路徑穿越。取消不落檔，已存在時提示另選，不覆寫。失敗、取消、關閉、App 正常退出都只清理本次建立的暫存，不刪既有檔案或其他傳輸。網站程序終止時保留可重試介面並清理傳輸。

## 模組與介面變更

### I1 視窗所有權

同一 Swift 目標內新增主執行緒管理的 `ViewerWindows`。AppDelegate 持有一份，負責連線視窗存活、最近使用順序、載入中的目標、導覽、傳輸和關閉清理。呼叫端不持有 WKWebView，也不另存視窗對照表。

- `MainWindow.swift` → `HubViewModel.connect(to:display:)` → `onOpenPeer` 和 `openDesktop(_:)` → `AppDelegate.openPeer(id:fallbackTitle:display:)` 皆使用 `try await viewerWindows.open(peerID: id, fallbackTitle: title, display: display)`，選單列的 `openDesktop(_:)` 不傳 `display`。介面為 `open(peerID: String, fallbackTitle: String, display: ViewerDisplay? = nil) async throws -> Void`。省略 `display` 時照本節的規則開啟或聚焦。主視窗的連線選單會傳入 `.original` 或 `.virtual`，先向已核對的裝置查詢或建立螢幕，再聚焦看該螢幕的視窗或另開，規則見[虛擬螢幕計畫 R4](virtual-display.md#r4-連線選單)。完成表示已顯示或聚焦，節點驗證或建立失敗拋錯。沿用 AppDelegate.openingPeerIDs 同步 HubViewModel.connectingPeerIDs 管理入口忙碌，所有返回路徑解除。建立前重新查重。開窗或聚焦成功由 AppDelegate 依現有 peers 名稱（無則 fallbackTitle）更新近期裝置名稱。視窗使用順序僅由 ViewerWindows 維護，關窗移除。
- 另開顯示器、重試與切換瀏覽器由同一管理者處理，不讓 AppDelegate 逐步協調。確認退出後由 `applicationWillTerminate` 呼叫 `viewerWindows.closeAll()` 同步撤銷本機資源，取消退出不呼叫。關窗先移除可重用資格，停止輸入及傳輸，明確卸載網頁並釋放。保留到卸載完成或失敗，程序失效及逾時也要釋放。不可單靠 orderOut 或 ARC。沿用網頁 pagehide → retireOnPageHide → 關閉 peer connection 和盡力 DELETE 自己的 session，退出或網路中斷不保證送達，不以來源 IP 批次斷線。
- 移除 App.swift 的 `resolveViewerAppModeTarget`、Chrome 清單、外部標題與 AX 選單搜尋、`openViewerURL` 舊路徑及純供其使用的輔助程式。更新 HostUnitTests.swift 中五個 ViewerBrowserSelectionTests，改驗新行為。不以開窗推測觀看狀態，移除 openPeer 的樂觀寫入、冷卻等待和單次探測。用以下既有探索更新，避免再加一條呼叫鏈。
- 主視窗可見時由 HubViewModel.refreshPeers 的完整探索取得 true 和 false（開窗、回焦與既有 8 秒背景輪詢）。以串流建立後下一輪成功取得該裝置 /api/device 為更新點，網路失敗或沒有有效回報不捏造狀態。收起時不額外輪詢。只開選單且 hubModel 為 nil 時沿用選單探索，主視窗之後首次顯示仍完整探索。遠端觀看狀態由 HubViewModel.peers 經 onPeersUpdated 同步給 AppDelegate，選單自行探索不回寫主視窗。保留 refreshViewingPeers 對已觀看者的快速確認，不靠它發現新串流。完整探索與快速確認以裝置 ID 和同一來源區分，較早開始的結果不得覆蓋較新已採用結果，含部分探索回呼。沿用並檢查 viewingEpoch、reconcileViewing、setPeerViewing 的時序。其他觀看者仍在時不因本機關窗清為 false。
- 不採每次開窗由 AppDelegate 自行分派、再掃標題的做法，因同名、最小化與載入中無法可靠定位。接受管理者持有活動視窗，換取兩個呼叫端不需知道 WebKit 生命週期。沒有公開 Swift API 或新產品參數。

### I2 既有網頁契約與本機限制

- 由 `TSAccess.peers()` 取得 `TSAccess.Node.ID`、`Online`、`url`。核對 URL 與該節點 DNSName，使用 HTTPS 與 TSAccess.remotePort（目前 7443），不接受任意主機、帳密、IP、不同連接埠或降級。不忽略憑證錯誤，不改 ATS。限制主文件、新視窗和下載各自的請求與回應，不把導覽委派當成子資源防火牆。不授予相機、麥克風或原生檔案系統能力。
- 依 web/app.js 的根路徑與 `/display/<encodeURIComponent(id)>` 契約，同一合法網址可 reload，401 的網頁內提示不授權新來源。依實際 URL 追蹤 history 和完整載入。由顯示器 ID 產生網址時用 `ViewerSource.url(display:)`，結果必須能解析回相同 ID 才開啟。只接受有效的單一編碼段，解碼一次，拒絕空白 ID、相對路徑跳脫、分隔符或畸形編碼。web/panels.js 的使用者連結（target=_blank、noopener）轉成另開顯示器，取消原彈窗，其他彈窗拒絕。web/display-mode.js 的同來源顯示器導覽可用。內部卸載空白頁不能當作產品導覽。web/session.js 的 BroadcastChannel 讓位與 WebRTC 重連不另做原生副本。
- 使用 App 自有持久網站資料，依來源沿用 localStorage 的 tailremote.lastDisplay、tailremote.display.* 等偏好和網頁的幀率調整。web/input.js、web/transfer.js 繼續處理輸入與剪貼簿。連線視窗先交由 WebKit 處理 ⌘V。若 WebKit 未消化快捷鍵，且焦點仍在該網頁、未開面板，透過標準 responder 的 paste: 觸發一次原生貼上。不得重送 keyDown，以免 AppKit 與 WebKit 遞迴轉送。網頁仍使用原有 paste 事件及 80 ms 逾時後的 navigator.clipboard 備援。只將該來源 `/api/files/download?token=…` 的既有下載操作交給 WKDownload 及儲存面板，不記錄 token、不讓網頁指定路徑，不靜默開檔。選好目標後使用尚不存在的暫存檔，完成才無覆寫地移入目標。上傳保留網頁原有的使用者選擇，不提供任意讀檔。
- 以 repo 的 web/app.js、panels.js、display-mode.js、transfer.js 為路徑與輸入來源，測試由實際頁面產生連結及下載，不另建第二份協定。接受依賴現有遠端網頁，換取舊主機無須部署新 JS 橋接。若現有頁面無法滿足必要操作，停下確認跨版本策略。無新增 HTTP、事件、資料庫、設定鍵、共用格式或 CLI 介面。

### I3 文件與驗證入口

- 按 AppLanguage.t、AppLanguageStrings 的九語系表新增 `viewer.retry`、`viewer.openBrowser`、`viewer.loadFailed`、`viewer.sourceChanged`、`viewer.downloadFailed`，分別供重試、外開、載入與外開失敗的通用提示、來源變更、下載失敗使用。沿用系統按鈕，避免網址或 token 進入提示。更新 README.md 的連線步驟、No WebView、桌面視窗及快捷鍵說明，保留一般瀏覽器用法。同步 docs/DEVELOPMENT.md 的實機流程，SECURITY.md 的合併檢查列出導覽、下載、剪貼簿與禁止外部視窗操控的驗證。根 AGENTS.md 只補長期限制及檢查入口。
- 既有 `--ui-test` 打包與 UITestHarness、tests/macos/ui_smoke_fuzz.py 加入實際 WKWebView 案例。保留原 --mode all/smoke/fuzz 和 --timeout（原階段共用預設 15 秒），增加 --mode viewer 及獨立 --viewer-timeout（預設 60 秒，包含啟動與清理，屬測試預算，非效能承諾）。all 先跑完原階段再跑 viewer，原 total_elapsed 在進入 viewer 前結算，單跑 viewer 不套用舊總預算。各自逾時或缺完成標記即失敗，崩潰檢查涵蓋兩階段。僅 release.yml 的 macOS GUI 工作使用 TAILREMOTE_UI_TEST=1 ./macos/build.sh --release 及預設 all，ci-checks.yml 沒有此工作。保留 CLI、主機與 headless 驗證。Chrome 的 tests/e2e/viewer.mjs、tests/web_smoke.py 只驗瀏覽器，不能當成內建視窗驗收。已查 Windows、Linux 的 --app=、既有 CLI、主機 API、偏好、歷史紀錄，均不遷移。未盤點 repo 外自動化。

macos-26 runner 尚未實測。發行工作須檢查桌面、WebRTC、canvas.captureStream 與雙窗收幀。缺能力、逾時或無 GUI 時保留失敗階段及環境紀錄，工作失敗並阻擋發行，不靜默略過、不以 Chrome 或本機通過代替。修好環境後重驗，改驗收層級須另確認。規劃與本機驗收不觸發對外發行，未跑的遠端工作另列未驗證。

### I4 隔離測試

- tests/macos 的 Python 標準庫測試主機以隨機 loopback 埠供應打包 Web 資源，模擬兩個顯示器、/api/status、/api/device、/api/offer、session 更新、統計、DELETE 與檔案端點。Python 負責信令和記錄，不負責編解碼。測試限定的 JS 對端在獨立的輔助 WKWebView 執行，使用另一份 nonPersistent 資料區與合成頁，不載入 viewer、不加入讓位頻道，不向產品頁注入對端。輔助視窗在測試期間保留，待 Python 收齊預期請求才關閉。以 RTCPeerConnection、canvas.captureStream 產生 answer、合成影像及 input／mouse 通道，從 input 發 clipboard-file 測試訊息。Python 每收一筆 offer 先配置唯一 sessionID，連同 displayID、SDP 交給對端，依 sessionID 回填原請求的 answer，不能依抵達順序配對。逾期、未知、重複回覆不套到別筆，測試結束清掉等待者。兩個顯示器提供可區分的影像，讓回覆逆序返回，驗證各自首幀。關閉一窗時由 Python 獨立斷言收到相符 sessionID 的 DELETE，另一窗未被刪除且幀數繼續增加。測試對端不得改寫 viewer 的 API 或替它送 DELETE。使用現有 Swift、Python 和 WebKit，不加入 WebRTC SDK 或真實螢幕擷取。
- 連線選單用另一個測試主機 `viewer_display_host.py` 與 `--ui-viewer <埠> --displays` 單獨執行，不改雙窗情境。它可切換對方有沒有實體螢幕、虛擬螢幕與暫時虛擬螢幕的支援，並核對收到的建立請求、頁面與 offer 數。
- 保留 UITestHarness、isEnabled 本身及既有呼叫端的 `#if !TAILREMOTE_RELEASE_APP || TAILREMOTE_UI_TEST`，一般 debug 的 smoke、fuzz 與退出測試維持原行為。只將新增的 --ui-viewer 辨識、分派與執行分支、測試裝置、合成對端和 loopback 例外放進巢狀或獨立的 `#if TAILREMOTE_UI_TEST`。測試腳本向測試程序傳本次埠號，僅允許 127.0.0.1 及該埠，依測試腳本管理的裝置 ID 映射，不接受任意網址。App.swift、UITestHarness 需涵蓋此模式，避免連正式主機與註冊登入。網頁同一次測試共用新的 nonPersistent 資料區，不沿用前次內容。正常版用持久資料區。兩者都不改 ATS。測試替代探索來源與外部系統邊界，保留產品導覽、視窗管理及 WebKit 委派。測試裝置不得寫入正式 RecentDesktopNames。
- --ui-viewer 在專用建置下令 isEnabled 回傳 true。AppDelegate 沿用測試啟動隔離，HubViewModel 不寫入 ShareTab，MainWindowController 沿用開窗、回焦和計時器不自動刷新資料的行為。A8 自動化主動觸發實際探索與快速確認，驗回覆先後及畫面更新。正常版的開窗、回焦、8 秒背景輪詢與收起停止刷新交由實機驗收。
- **本機**先檢查 `swift build --package-path macos` 的普通 debug 執行檔，不得含 `--ui-viewer` 或測試裝置識別字串，不要求有 App bundle。接著建置並驗證 UI 測試版，將執行檔與 Info.plist 複製到獨立暫存目錄，再重建正常 release。兩版共用輸出路徑，最後保留正常版供實機驗收。
- **發行 CI** 只比對 UI 測試版與正常 release。GUI 步驟先保存測試版證據，release.sh 重建後，在 headless 步驟檢查正式版。
- 兩處都要確認 UI 測試版含上述專用字串，正常 release 不含，核對兩個 App 的 bundle ID 和 ATS 設定。另驗正式來源規則拒絕 HTTP loopback。負向檢查採靜態比對與來源規則測試，不用測試參數啟動正式主機。
- 自動化以合成剪貼資料作外部邊界，禁止存取真實剪貼簿。測試版隔離 Web Clipboard API，僅在測試 WKWebView 收到原生 paste: 時派送合成資料，驗 /api/clipboard 的內容和 input 通道先後。原生 paste 事件、授權與接收端實際文字另由實機驗收。

## 驗收範例

| 案例 | 前提、操作與可觀察結果 |
|---|---|
| A1 | 主視窗未建立時從選單開 MacMini，或從主視窗連線。兩個入口交錯連按，只載入一次並取得焦點。外部已開同名頁也不操控它，不啟動瀏覽器。同名不同 ID 可分開。離線無新請求，失敗後可再次操作。 |
| A2 | A、B 兩個顯示器，最近使用 B。按裝置回 B。從 A 按 ↗ B，載入中、最小化或全螢幕都重用 B，不新增 offer。直接切到 B 時由目前視窗接手，舊 B 顯示讓位，下一次 ↗ B 回接手者。關一窗不停止另一個顯示器。 |
| A3 | 紅鈕或 ⌘W 後服務端確認該場正常連線結束，無自動重開、殘留按鍵或舊回呼關錯視窗。立即再開可用。黃鈕或 ⌘M 後連線未主動斷開，還原可操作。主視窗收起、⌘Q 或取消退出皆不斷線，確認結束才結束 App 與全部連線。 |
| A4 | 載入失敗或網頁程序終止能重試。影音失敗保留網頁提示與選單，不自動外開。手動切換只交出目前核對過的顯示器網址。系統拒絕則原窗仍可操作，接受只關該窗。離線、換來源或已關閉時，遲到的結果不開新頁。 |
| A5 | 合法根頁、顯示器連結與同來源切換可用。跨站重新導向、不同埠、http、file、帶帳密、假顯示器路徑、腳本彈窗、無效憑證及下載重新導向不能導至其他頁面、外開或寫檔。取消導覽不誤報成需要外開。 |
| A6 | MacMini 畫面更新、有聲音且可靜音，鍵鼠、捲動、拖曳、修飾鍵放開可觀察。進出兩種全螢幕，網頁全螢幕時 Esc 返回，再從標題列「⋯」找到兩個操作，畫面無額外覆蓋。隱藏還原後影像與輸入可恢復。關閉再啟動後，相同來源沿用上次顯示器和偏好，另一來源不共用。 |
| A7 | 只用測試資料。以不同的本機和遠端測試文字驗證 ⌘V。本機測試文字使用 currentHostOnly，先以遠端選單貼上確認未被「通用剪貼板」同步，允許系統提示，驗提示造成焦點變化時不漏貼或重貼，使用者授權後遠端必須只貼上一次本機測試文字，拒絕不得繞過權限或傳出本機內容。主機自動共享預設關閉，明確授權後才廣播，加入或離開後停止。背景寫入被拒時由使用者手動複製成功。拖放測試檔上傳與點擊下載後選址，檔案內容相符。取消、同名、失敗及傳輸中關窗不覆寫或遺留本機半檔，其他視窗傳輸不受影響。 |
| A8 | 開窗但未建立串流不自行宣告觀看，以可控回覆先 false 再 true，驅動下一輪完整探索，「連線」變「切換」。其他觀看者仍在時關窗不強制清除狀態。關閉最後觀看者後下一輪成功探索恢復「連線」。較舊請求最後回來不蓋過新結果。外部觀看者存在且沒有連線視窗，按「切換」仍開內建視窗。 |

## 探針結果與待驗證

基準 ba2047f。以下是規劃時 macOS 27.2.1 的暫存實測，均未連線 MacMini。腳本與輸出位於 `/tmp/tailremote-wk.BIrWnp`，非建置依賴。HTTP loopback 只供隔離測試，不能加入正常版白名單。

- `python3 run.py` 以隨機 loopback 網頁和實際 web/codec.js 的 setViewerOffer 建立本機兩端。offer 有 H264、Opus 和資料通道，input、mouse 兩個通道各送出自己的標籤到對端，沒有量測輸入延遲。接收能力列有 H265，不代表已解碼。全螢幕旗標為真，剪貼簿 read、writeText 存在，keyboard.lock 不存在。
- `python3 media.py` 合成色塊回送，videoWidth 320，觀測到 26 幀。未量測延遲，未證明實機解析度、聲音或私網 UDP 可用。
- `swift close.swift` 保留網頁時，原生視窗已關閉，觀察的半秒內沒有 pagehide，導向空白後收到。不能據此保證遠端 DELETE 已送達。`python3 history.py` 觀察到 /、/display/one 和 /display/two，關窗後仍可能收到路徑變化。`swift popup.swift` 以視窗內點擊驗證 ↗ 的等價連結，取得 linkActivated、空 targetFrame 與 /display/test。
- `python3 end.py` 載入本機原始 web/，由合成 JS 對端與 Python 假主機配對。/api/offer 成功、/display/one 畫面寬 320、28 幀，關窗後導向空白收到 DELETE /api/sessions/synthetic。統計端點回 404，未驗統計、壓縮資源或實際主機。
- `bash packed.sh` 用專案 Info.plist 副本更換識別與執行檔、目標 macOS 13、臨時簽署，未加 ATS 例外。在本機 27.2.1 兩個 WKWebView 共用一次性資料區，皆載入 loopback，收到 BroadcastChannel 的 claim-B 和無主選單下的 KeyV、KeyC。已 preventDefault，未讀取剪貼簿，不能證明原生貼上或實際讓位。目標版本不代表已在 13 上執行。
- `python3 pair.py` 在兩個實際網頁外使用獨立 WKWebView 合成影像。以 sessionID 配對，one 先送、two 先回，兩頁分別取得 320、300 像素寬的畫面。關閉 one 後此觀察期僅見 one 的 DELETE，two 取樣共 48 幀。未比較關窗前後幀數增量，實作時仍須驗持續收幀。這是本機原始網頁測試，非發行 runner 的驗收。
- 程式碼推論見 I1–I4。現有 web/app.js 與 session.js 處理讓位、連線回復與釋放，尚未驗證 WKWebView 的真實 Tailscale、系統權限、檔案、全螢幕和跨版本行為。WV-T1 實作時先在打包版確認，MacMini 與 macOS 13 相容性分別記錄，未實測的版本不宣稱通過。維持 macOS 13 最低版本，不依賴 14 專屬資料區。實機另核對正常打包的 ATS、偏好跨次啟動與發行簽章條件（無 hardened runtime 時記為未驗）。如 13、跨視窗讓位、貼上或其他必要行為不成立，保留手動外開，阻擋交付並保持未完成，回報具體限制再決定，不改用自動外開或放寬限制。

## 順序

WV-T1 一次交付。先驗證實際 WKWebView 與現有網頁的串接，再接入兩個入口、移除舊分派、完成傳輸與視窗驗收。兩個入口、相依測試和文件一起切換，避免留下兩套產品路徑。MB-T1 已有程式碼可用，跨裝置驗收另見 MB-T1 完成紀錄。
