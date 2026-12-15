# 完成紀錄

從[待辦任務](task.md)移入已驗收的項目，保留原標題、範圍與驗收條件，補上完成日期、關鍵決定及驗證結果。追溯歷史時查閱，現行限制以[安全政策](../SECURITY.md)為準。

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
