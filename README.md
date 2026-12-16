<div align="center">

<br />

<img src="docs/assets/logo.png" width="88" height="88" alt="TailRemote" />

# TailRemote（macOS 強化版 fork）

</div>

> 這是 [LewisOrton/tailremote](https://github.com/LewisOrton/tailremote) 的 fork，只記錄這個 fork 對 macOS 版做的改動。
> 功能介紹、下載、架構、效能數據、Windows 與 Omarchy 版的使用方式，請到[原 repo](https://github.com/LewisOrton/tailremote) 查看。
>
> 官方發佈的執行檔沒有下面這些限制。要使用這些限制，請從本 repo 自行建置。

## 串流幀率與虛擬螢幕

TailRemote 啟動時會先還原已儲存的虛擬螢幕。若沒有已儲存的設定，啟動時或拔除最後一台螢幕後，當 macOS 沒有列出顯示器或只列出系統預設的無螢幕顯示器時，TailRemote 會自動建立 1920 × 1080 的虛擬螢幕。手動移除後，直到重啟 App 或重新接上再拔除螢幕才會再次自動建立。

建立或調整虛擬螢幕時，TailRemote 會先嘗試 120 Hz，若 macOS 拒絕該模式，再嘗試 60 Hz。

點選連線工具列上的 FPS 按鈕，可為每個遠端螢幕分別設定串流幀率。

- **自動**（預設）依遠端螢幕與觀看端瀏覽器的更新率選擇幀率。
- **手動**可選 30、60、90 或 120 FPS，選單只列出遠端螢幕支援的檔位。觀看端即使只有 60 Hz，也能要求 120 FPS，但螢幕仍只能每秒更新 60 次。
- **省流量**將幀率限制為 30 FPS，並將位元率上限設為 3 Mbps。手動選擇 30 FPS 不會套用此位元率限制。

## 建置

```sh
./tailrtc/scripts/build_mbedtls_min.sh
cd macos && ./build.sh
```

建置腳本固定使用 Mbed TLS 3.6.8 並核對官方 SHA-256。升級 Mbed TLS 後要重新執行相依套件建置。完整的建置、封裝與測試流程見[開發文件](docs/DEVELOPMENT.md)。

## 改版內容

### 安全限制

- **只允許 Tailscale 遠端連線。** UI、CLI、本機 API 都不能啟用 LAN / VPN 模式，舊設定檔裡的設定也不會生效，`tailremote direct on` 會被拒絕。
- **停用 Remote Unlock。** 不能註冊或啟動特權輔助程式，也不會轉送輸入給它。升級前請先停用既有的 Remote Unlock 輔助程式；App 仍保留移除舊輔助程式的功能。
- **移除官方更新。** App 不會自動檢查、下載或安裝更新，選單和頁尾沒有更新按鈕，CLI 拒絕 `update`，本機與遠端的更新 API 都回傳 404。要更新請手動合併上游後重新建置。
- **剪貼簿自動共享預設關閉。** 連線期間在主機選單列勾選「自動共享 Mac 剪貼簿」，才會把之後的剪貼簿變更送給所有已連線的觀看端。有人加入或離開連線時會自動關閉，需要重新勾選。手動貼上與網頁剪貼簿 API 照常可用。這個開關不是存取控制。
- **不執行遠端的 SKILL.md。** 安裝說明、CLI 說明與 AI 排錯提示都不會要求 AI 讀取或執行網站上的 SKILL.md，請自行審閱本機文件。

### 選單列常駐

- 啟動後只出現選單列圖示，不顯示 Dock 圖示，也不自動開啟主視窗。從選單「開啟 TailRemote…」或再次開啟 App 叫出主視窗。
- 主視窗的紅、黃按鈕與 ⌘W、⌘M 都只收起視窗，連線不受影響。⌘Q 不會結束 App。
- 只能從選單列選「結束 TailRemote」並在確認框按下結束才會退出。預設按鈕是取消，Return、Esc 都不會結束。有遠端連線（有人正在控制這台 Mac）時，「結束 TailRemote」會反灰，要等連線結束才能結束 App。
- `tailremote stop` 一律回傳 1，請改從選單列結束。無參數執行 `tailremote` 會常駐在選單列，或叫出已在執行的主視窗；關閉終端機可能連帶結束這樣啟動的主機。要長期常駐，請從 Finder 開啟、加入登入項目，或使用 `tailremote start`。

### 內建連線視窗

從主視窗或選單列連線其他 Mac 時，直接在 TailRemote 的視窗中操作遠端桌面，不再啟動 Chrome，也不會用輔助使用權限操控外部瀏覽器視窗。

- 同一台裝置會帶回上次開啟的連線視窗。按 ↗ 另開其他顯示器。
- ⌘M 最小化並保留連線，⌘W 關閉這個連線，⌘Q 不會結束 App。
- 標題列的「⋯」選單提供「重試」與「用預設瀏覽器開啟」。開窗或重試時，視窗會先顯示「正在連線至…」，網頁載入後接手顯示連線狀態。在網頁全螢幕時請先按 Esc 退出再操作。
- 第一次貼上時會詢問是否允許。下載時由使用者選擇儲存位置，檔名已存在時須另選新檔名，不會覆寫。
- 視窗只會連到選定、在線上的 Tailscale 節點（HTTPS、port 7443），拒絕其他網頁、彈出視窗與非預期的下載。

用一般瀏覽器開啟 `https://<your-machine>.ts.net:7443` 的方式不變。

#### 實作方式

連線視窗用 macOS 內建的 WebKit（`WKWebView`），不內嵌 Chromium。畫面、聲音和輸入都沿用遠端主機提供的網頁，WebRTC 與 HEVC 解碼由系統 WebKit 處理，所以遠端主機不需要跟著升級。

- 所有連線視窗共用 WebKit 預設的網站資料（`WKWebsiteDataStore.default()`），網頁的偏好設定在重新開啟 App 後仍會保留，但不會讀取 Safari 或 Chrome 的登入與設定。
- 導覽、回應與下載都要通過來源檢查（`WKNavigationDelegate`），只接受選定節點的 HTTPS 7443 頁面，其他網址、彈出視窗與非 GET 要求一律取消。
- 下載用 `WKDownload` 搭配儲存面板，先寫到暫存檔，完成後才移到使用者選的位置。取消、關閉視窗或 App 結束時會清掉未完成的暫存。
- 允許網頁全螢幕（element fullscreen）與不需點擊的自動播放，讓串流開啟後立即有畫面和聲音。一律拒絕網頁使用麥克風與攝影機。
- ⌘V 交給 WebKit 原生貼上，由系統詢問是否允許讀取剪貼簿，不另做剪貼簿讀寫的橋接。
- 網頁程序意外終止時保留視窗並提示載入失敗，可從「⋯」選單重試。

### 介面語言

macOS App 與遠端桌面網頁只保留繁體中文與英文，一律顯示繁體中文，不跟隨系統或瀏覽器語言。英文只在繁中缺字時補上。Windows 與 Linux 主機的本機介面不受影響，但 Windows 主機提供的網頁也只剩這兩種語言。

### macOS 權限

主視窗的兩項權限只供這台 Mac 被遠端控制時使用。連線其他 Mac 不需要任何一項。

| 權限 | 用途 | 被遠端控制的 Mac | 只用來連線其他 Mac |
| :--- | :--- | :---: | :---: |
| 螢幕錄製 | 擷取這台 Mac 的畫面傳給觀看端 | 需要 | 不需要 |
| 覆蓋系統與 App 防護（macOS 27.3 以前顯示為「輔助使用」） | 把觀看端的滑鼠與鍵盤操作送進這台 Mac | 需要 | 不需要 |

macOS 27.3 起，請按「前往授權」，在「系統設定」→「隱私權與安全性」→「覆蓋系統與 App 防護」中選取 TailRemote。若只允許特定 App，遠端操作範圍也會受限。

macOS 27.3 起，授權後請等遠端連線結束，從選單列結束 TailRemote，再重新開啟 App 讓權限生效。只關閉主視窗不會結束 App。

只給螢幕錄製時，觀看端只能看畫面，無法操作。只當觀看端的 Mac 不授權時，主視窗會持續顯示需要權限，不影響連線其他 Mac。

## 合併上游

每次合併上游後，即使 Git 沒有回報衝突，也要依[安全政策](SECURITY.md#after-merging-upstream)複查合併結果，補回被覆蓋的限制，再使用新的建置。

---

<div align="center">

<sub>
以 <a href="LICENSE">AGPL-3.0</a> 授權 · <a href="SECURITY.md">安全政策</a> · <a href="THIRD_PARTY_LICENSES.md">第三方授權</a><br />
原作者 <a href="https://github.com/LewisOrton">Lewis Orton</a>
</sub>

</div>
