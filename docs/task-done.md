# 完成紀錄

從[待辦任務](task.md)移入已驗收的項目，保留原標題、範圍與驗收條件，補上完成日期、關鍵決定及驗證結果。追溯歷史時查閱，現行限制以[安全政策](../SECURITY.md)為準。

## 遠端連線首幀效能

- [x] **WK-T2** 讓 macOS 發行版穩定產出單一 JavaScript 檔（無前置任務，本機驗收通過，實機未驗）
  - [x] [打包工具](../scripts/minify-web.py) 已支援 esbuild，[發行工作](../.github/workflows/release.yml) 已安裝它。本機缺少工具或合併失敗時可能退回多檔。沿用既有工具與 `ESBUILD_PATH`，在[開發文件](DEVELOPMENT.md#macos)補安裝與檢查方式。維持 debug、其他平台與既有無 esbuild 模式，不自動下載工具。
  - [x] [正式發行](../macos/release.sh)與 macOS 發行 CI 的 UI 測試步驟都明確傳入 `TAILREMOTE_REQUIRE_WEB_BUNDLE=1` 並指定 `--release`。[build.sh](../macos/build.sh) 據此傳 `--require-bundle` 給打包工具，缺少 esbuild 或合併失敗須非零退出，不得繼續封裝。與 `--no-esbuild` 並用須報錯。一般本機 release（含 `--ui-test`）預設允許退回多檔，由 macOS 建置明確警告並提示修正方式。既有語法檢查失敗仍須中止。
  - [x] 在 [CI](../.github/workflows/ci-checks.yml) 執行的 `--check` 以暫存副本隔離工具搜尋。模擬缺少工具時須排除 `ESBUILD_PATH`、`PATH`、`/opt/homebrew/bin/esbuild` 和 `/usr/local/bin/esbuild`。缺少工具與合併失敗兩種情境都要核對一般與嚴格模式的退出碼和產物。補驗 macOS 呼叫端傳參及本機警告，成功路徑由本機及發行 CI 用真實 esbuild 驗證。成功時 `Contents/Resources/Web` 僅有一個 JS 檔 `app.js`，HTML 入口及預載引用均有效，WKWebView 實際只載入一個 JS 資源。多檔退路仍能載入。保留翻譯、內嵌狀態、原始檔、來源限制與 UI 測試隔離，檢查一般 release 及 UI 測試版產物，不執行發布。
  - [x] 固定刷新率邏輯，比較 JS 請求數、總位元組、offer 與首幀。初測 JS 13 → 1 檔，199,246 → 122,497 bytes。無延遲首幀均為 532 ms，每個靜態資源延遲 40 ms 時為 690.5 → 647 ms。以實際單檔載入、功能正常且無穩定首幀退步為準。

  - 2026-12-15 本機工作樹（含 WK-T1 變更）Web 驗證、打包版雙視窗回歸、一般 release 與 UI 測試版隔離比對通過。esbuild 0.28.2，WKWebView 實際載入 13 → 1 個 JS，檔案合計 199,007 → 122,345 bytes。固定內嵌 60 Hz 狀態，每組每版暖機後交錯 8 次。首次量測因合成對端缺少 `index` 全部失敗（36 次），修正測試程式後重測 36 次含暖機，無失敗或逾時。以下為多檔 → 單檔的中位數（最小–最大），單位 ms。

    | 每個靜態資源延遲 | offer | 首幀 |
    |---:|---|---|
    | 0 | 28（23–34）→ 22（21–29） | 299（297–383）→ 298（297–315） |
    | 40 | 120.5（115–165）→ 67（63–73） | 412.5（379–500）→ 346.5（330–348） |

  - 實機冷啟動、跨機連線與高刷新率未驗。未執行遠端發行 CI 或發布。

## macOS 打包版 viewer 穩定性

- [x] **WV-T2** 排查打包版 viewer 偶發首幀與視窗焦點逾時（PF-T2 驗收追蹤）
  - [x] 以 [WV-T1](viewer.md#驗收範例) 的隔離環境建置 UI 測試版，執行 `python3 tests/macos/ui_smoke_fuzz.py --mode viewer`。2026-12-15 原版與 PF-T2 都曾卡在 `first frame 320`。診斷副本中雙方已套用 offer 和 answer，ICE 仍為 `new`、無候選配對、收送 0 bytes。另有兩次分別停在 `failure dismissed` 與 `single focused window`，後者尚未送出 offer，須與 ICE 問題分開追查。
  - [x] 比對成功與失敗時的候選數、連線狀態、首幀與視窗焦點，不保存原始 SDP 或位址。釐清原因後修正，保留雙視窗首幀、交錯回覆、A8 探索與觀看狀態斷言，記錄固定批次所有結果，不以延長逾時或重試掩蓋失敗。驗完重建一般版。
  - 2026-12-15 本機驗證。成功時 offer 候選為 0，合成對端改寫前有 1 個 mDNS 候選。只讓第一窗名稱無法解析時，第一窗 ICE 停在 `new`，第二窗已連線；換成 loopback 即通過。測試對端僅替換 UDP host 候選的 mDNS 名稱，保留實際連接埠。對照可重現症狀，無法證明歷史每次逾時的原因。
  - 提示視窗先取得焦點可重現父窗焦點逾時。測試主機等父窗取得焦點才送 503，確認提示視窗取得焦點後才關閉。測試主動切窗時啟用 App，合成選單驗還原與選窗，未獨立驗背景喚醒。關閉第一窗後，在原本 10 秒內區分第二窗不可見或失焦與可見但幀數未增加。未增加重試。
  - 每批固定五次，以下依執行順序記錄。基準、首次修正均 5/5。第一輪審查後 2/5（第 2 次舊顯示器失焦，第 3、5 次來源窗失焦）。切窗修正後 5/5。第二輪審查後 3/5（第 3 次最小化後失焦，第 5 次貼上同步失敗，當時未記錄筆數，原因未定）。暫停操作對照 4/5（第 5 次關閉提示後失焦）。提示與選單修正後 4/5（第 1 次第二窗持續收幀逾時）。可見性修正後 5/5。逾時分類修正後及第四輪審查後各 5/5。
  - 最終兩批 10/10 通過，含 PF-T2 探索修改。每次雙窗首幀 320／300、交錯回覆、關窗後持續收幀、A8 及貼上均通過，四個對端皆連線，合成貼上及同步 KeyV 各一筆。Swift 建置、獨立剪貼簿副本 116 項測試、嚴格格式、debug 與兩版隔離比對通過，已用臨時簽署重建一般版。早期對照曾暫存含 SDP 的輸出，已刪除，後續只保存去敏摘要。

## 介面語言精簡

- [x] **LG-T1** 只保留繁中與英文，一律顯示繁中（使用者指示，2026-12-14 完成）
  - macOS App 的 `AppLanguageStrings` 與 `web/i18n.js` 移除簡中、日、韓、德、法、西、葡。`AppLanguage.resolvedCode` 與網頁 `detectBrowserLanguage` 固定回傳 zh-Hant，不再讀系統或瀏覽器語言，英文只作缺字後備。AI 排錯提示的中文改為繁中。Windows 原生介面不改。
  - 2026-12-14 本機驗證。先改測試確認失敗，再實作。Swift 101 項、Node 57 項（新增 `tests/i18n.test.mjs` 並加入 CI）通過。`./macos/build.sh --ui-test` 後 smoke、240 步 fuzz 與 viewer 通過，打包網頁不含已移除語系字串。變更的 Swift 檔格式診斷未增加。未驗證 Windows 建置。
  - 2026-12-14 使用者的系統原本就顯示繁中，改版後畫面與之前相同，使用者判定不需再實機檢查。

## 局部效能優化

- [x] **PF-T1** 降低 SCTP 收發封包的 CRC32C 計算成本（無前置任務）
  - [x] 在 [sctp.c](../tailrtc/src/sctp.c) 比較現有查表法與 Apple Silicon 的 CRC32C 指令。初測以 Clang `-Oz` 抽出計算段，略過一次性初始化檢查，1,200 bytes 約 2.96 → 0.135 µs。正式量測涵蓋實際封包校驗路徑，分列 48、128、1,200 bytes，以 1,200 bytes 為十倍目標。
  - [x] 僅在編譯目標保證指令可用的小端序 Apple arm64 啟用，其他目標沿用查表法，不全域提高 CPU 需求。不改公開介面、封包格式或 STUN CRC32。保留初值、反相、空輸入與 NULL 語意，封包第 8–11 位元組（從 0 起算）視為零，不改寫輸入，安全處理未對齊讀取與尾端。
  - [x] 在 [test_sctp.c](../tailrtc/tests/test_sctp.c) 以既有標準向量及獨立參考值核對兩條路徑。透過 [sctp_internal.h](../tailrtc/src/sctp_internal.h) 宣告的內部入口直接測封包校驗，涵蓋長度 12–1,500、位移 0–7 與非零校驗欄位，接收入口拒絕不足 16 bytes 的封包，另驗送出封包的校驗欄位小端序、正常接收與內容遭竄改時拒收。
  - [x] 現有 Ubuntu CI 的 TailRTC 測試只涵蓋查表法。在同一台 Apple arm64 Mac 依[共用引擎驗證](tdd.md#共用引擎與其他主機)分別以預設硬體路徑和查表法跑 Debug（ASan、UBSan）與 Release 的 CTest，斷言實際分支。僅在查表測試建置為 TailRTC 定義 `TAILRTC_FORCE_SOFTWARE_CRC32C`，不帶入 SwiftPM。依 [macOS 驗證](tdd.md#macos)檢查 SwiftPM 橋接。核對 Linux、Windows 建置，未執行的平台列為待驗。
  - 2026-12-15 完成。Apple M2 Max、Apple Clang 21.0.0、`-Oz`，各九輪中位數。48、128、1,200 bytes 分別加速 4.91、14.24、21.39 倍。原版、強制查表與硬體路徑的校驗總和一致。詳見[基準程式與指令](../tailrtc/README.md#sctp-crc32c-on-apple-silicon)。僅量測合成封包校驗，不推估整體連線效能。
  - 四組 CTest 各 8 項、SwiftPM 建置與 102 項測試通過。已核對 Linux、Windows 的 CMake 設定，兩平台原生建置與測試待驗。
