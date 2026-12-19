# TailRemote TDD 與驗證

## 開發循環

對設定、權限判斷、連線狀態、封包處理和瀏覽器輸入邏輯，先寫一個可重現的案例，確認斷言因預期原因失敗。做最小實作讓測試通過，再整理並重跑。修 bug 要保留回歸案例。純排版以畫面驗收，互動狀態仍要測。

## 測試邊界

| 邊界 | 日常測試 | 需要涵蓋的情境 |
| --- | --- | --- |
| 主機設定與 HTTP | 暫存設定、loopback 假端點 | 缺值、舊設定、拒絕操作後的狀態 |
| 媒體與連線 | 合成封包、可控制的連線事件 | 無效輸入、斷線、重連與資源釋放 |
| 剪貼簿與鍵鼠 | 虛構文字與輸入事件 | 手動與自動操作、加入與離開後的授權 |

測試資料不得包含真實剪貼簿、憑證或個人設定。測試結束要釋放 listener 和暫存資源。遇到額外連線先檢查假端點，保留有效斷言。

## 驗證指令

以下從 repo 根目錄執行，依改動選擇相關檢查。

### macOS

在 Apple Silicon 上依[開發環境](DEVELOPMENT.md#macos)準備 Swift 工具鏈，並安裝 CMake 以建置 Mbed TLS。首次建置與更新相依套件可能需要網路。

```fish
./tailrtc/scripts/build_mbedtls_min.sh
swift build --package-path macos
swift test --package-path macos
```

安全相關修改可先跑以下子集。合併上游仍須逐項執行[安全檢查清單](../SECURITY.md#after-merging-upstream)。

```fish
swift test --package-path macos --filter 'MacPolicyTests|testAITroubleshootPromptFormatAndRedaction'
```

用 `swift format lint --strict --configuration macos/.swift-format` 後接本次修改的 Swift 檔案路徑。需要本機 WebRTC 接收端時參考[測試框架建置方式](DEVELOPMENT.md#slim-webrtc-source-build-macos-benchmark--receiver-harness-only)。

#### 探索快照基準

```fish
env BENCH_PEER_DISCOVERY=1 swift test --package-path macos -c release -Xswiftc -Osize --filter PeerDiscoveryTests
```

固定種子 42 亂序輸入全在線裝置。每組交替執行舊版逐次重排與目前的累積流程，各跑九輪。計入保留所有回呼快照和最終排序，排除網路、節點更新、快取與 UI。計時後逐一核對快照和最終清單。輸出依序為台數、是否提供回呼、兩者中位耗時（µs）與倍數。只比較局部成本，CI 不檢查時間門檻。

#### 真實虛擬螢幕

```fish
env TEST_VIRTUAL_DISPLAY=1 swift test --package-path macos --filter VirtualDisplayIntegrationTests
```

未設定 `TEST_VIRTUAL_DISPLAY=1` 時略過。測試經 loopback HTTP 建立、調整並移除真實的虛擬螢幕，使用暫存設定檔，閒置時間以測試時鐘推進。執行前接上實體螢幕，否則也會略過。桌面排列會短暫改變，視窗可能移位，執行前先取得使用者同意。

### Web

```fish
python3 scripts/minify-web.py --check
node --test tests/*.test.mjs
python3 tests/web_smoke.py
```

最後一項需要 Chromium 或 Chrome，會啟動本機假主機。CI 執行範圍見 [CI Checks](../.github/workflows/ci-checks.yml)。

### 共用引擎與其他主機

修改 C 引擎或 Mbed TLS 時依 [TailRTC 指南](../tailrtc/README.md#building--testing) 執行含 ASan、UBSan 的 Debug 測試與 Release 測試。平台建置另見 [Linux](DEVELOPMENT.md#omarchy--arch-linux) 和 [Windows](../windows/README.md)。

## 實機驗證

| 變更 | 驗收方式 |
| --- | --- |
| 顯示與輸入 | 在可操作的測試桌面依[端對端流程](DEVELOPMENT.md#end-to-end-tests)啟動虛擬顯示器上的 fixture，由另一台機器確認輸入結果。 |
| 剪貼簿 | 使用測試文字，確認預設關閉、授權後可共享、加入或離開後停止廣播，手動貼上仍可用。 |
| macOS 連線與權限 | 準備好 Mbed TLS 後執行 `./macos/build.sh`，使用 `macos/.build/TailRemote.app` 與本次建置的 CLI，依安全清單逐一核對 UI、指令、API 與舊設定。 |

## 完成條件

確認相關測試通過、文件與行為一致，並審查最終差異。純文件修改檢查連結、指令來源與差異即可。記錄已跑的環境、結果和未驗證原因。必要驗收尚未完成時，在[待辦任務](task.md)或當次回報中明列缺口。
