import Foundation

extension AppLanguage {
    // Newline-delimited UTF-8 localization tables (one key list and one value block per language).
    static let strings: [String: [String: String]] = {
        let keys = rawKeys.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var result: [String: [String: String]] = [:]
        result.reserveCapacity(rawTables.count)
        for (code, block) in rawTables {
            let values = block.split(separator: "\n", omittingEmptySubsequences: false)
            var table: [String: String] = [:]
            table.reserveCapacity(keys.count + (code == "en" ? englishOnlyStrings.count : 0))
            for (key, value) in zip(keys, values) {
                table[key] = String(value)
            }
            if code == "en" {
                for (key, value) in englishOnlyStrings {
                    table[key] = value
                }
            }
            result[code] = table
        }
        return result
    }()

    // English-only technical/backend errors (AppLanguage.t falls back to "en" automatically).
    private static let englishOnlyStrings: [String: String] = [
        "direct.noInterface": "No active IPv4 interface",
        "devices.errorTitle": "Could not load devices",
        "update.checkFailedTitle": "Update check failed",
        "alert.openFailed": "Could not open {name}",
        "alert.checkTailscale": "Check that both devices are connected to Tailscale.",
        "ai.directFailed": "Direct network couldn’t start on this port.",
        "ai.tailscaleFailed": "Tailscale connection hit an unexpected issue.",
        "ai.updateFailed": "Couldn’t complete the update.",
    ]

    private static let rawKeys = """
        viewer.connecting
        viewer.retry
        viewer.openBrowser
        viewer.loadFailed
        viewer.sourceChanged
        viewer.downloadFailed
        viewer.fileExists
        menu.local
        menu.connected
        menu.looking
        menu.noPeers
        menu.controlling
        menu.unavailable
        menu.open
        menu.autoClipboard
        menu.connectTailscale
        menu.checkUpdates
        menu.updateAvailable
        menu.quit
        alert.quitTitle
        alert.quitMessage
        menu.quitBlocked
        alert.cancel
        alert.noPhysicalDisplay
        alert.noPhysicalDisplayHelp
        alert.needsUpdate
        alert.needsUpdateHelp
        status.connected
        status.ready
        status.setupNeeded
        status.offline
        perm.title
        perm.screenName
        perm.screenDesc
        perm.accessibilityName
        perm.accessibilityDesc
        perm.grant
        perm.granted
        share.title
        share.scanOrCopy
        share.connecting
        share.copied
        share.copyLink
        tailscale.httpsRequired
        tailscale.openConsole
        virtual.size
        virtual.remove
        virtual.removeTitle
        virtual.removeDisconnects
        virtual.removeNoDisplay
        virtual.removeFailed
        direct.title
        direct.active
        direct.inactive
        direct.rotateHelp
        direct.portTooltip
        direct.portTitle
        direct.portApply
        direct.portHint
        direct.portInvalid
        devices.title
        devices.looking
        devices.emptyTitle
        devices.emptySub
        devices.controlling
        devices.online
        devices.offline
        devices.connect
        devices.connectOptions
        devices.connectOriginal
        devices.connectVirtual
        devices.connected
        devices.show
        footer.remoteUnlock
        footer.remoteUnlockHelp
        footer.launchAtLogin
        update.downloading
        update.verifying
        update.installing
        update.upToDateTitle
        update.upToDateBody
        update.ok
        ai.copy
        ai.copied
        devices.wake
        devices.wakeSentVia
        devices.wakeNoRelay
        devices.wakeFailed
        time.justNow
        time.minAgo
        time.hourAgo
        time.dayAgo
        """

    private static let rawTables: [(String, String)] = [
        (
            "en",
            """
            Connecting to {name}…
            Retry
            Open in Default Browser
            Could not open the remote desktop.
            Address changed. Close this window and reconnect.
            Download failed.
            Choose a new filename.
            TailRemote · Local
            TailRemote · {count} connected
            Looking for desktops…
            No other TailRemote desktops online
            {name} · Controlling this Mac
            {name} · Unavailable
            Open TailRemote…
            Automatically Share Mac Clipboard
            Connect to Tailscale
            Check for Updates…
            Update Available (v{version})…
            Quit TailRemote
            Quit TailRemote?
            Quitting will disconnect all remote sessions.
            Can’t quit while a remote session is connected.
            Cancel
            {name} has no physical display
            Connect with the virtual display instead.
            Update TailRemote on {name} first
            Its version cannot create a virtual display for a single connection.
            {count} connected
            Ready
            Setup needed
            Offline
            macOS permissions needed
            Screen Recording
            View this Mac’s screen
            \(PlatformPermissions.usesPostEventAccess ? "System & App Protection Override" : "Accessibility")
            \(PlatformPermissions.usesPostEventAccess ? "Restart TailRemote after granting access" : "Control mouse and keyboard")
            Grant
            Granted
            Share This Mac
            Scan with your phone, or copy the link
            Connecting to Tailscale…
            Copied
            Copy Link
            Enable HTTPS Certificates in Tailscale Admin
            Open Console
            Virtual display · {width} × {height}
            Remove
            Remove the virtual display?
            Remote sessions viewing the virtual display will disconnect. After reconnecting, they will use another display.
            No physical display is connected, so remote devices will have no screen to view. A virtual display won’t be created automatically until you reopen TailRemote, or connect a display and unplug it again.
            Could not remove the virtual display
            Direct Network
            All interfaces active · choose an address to share
            Also allow Wi-Fi, EasyTier, NetBird, or WireGuard
            Reset access token and sign out existing browsers
            Click to change port
            Direct Network Port
            Apply
            1024-65535 (excluding 7443 and 17581)
            Enter a port between 1024 and 65535 (not 7443 or 17581).
            My Devices
            Looking for your other Macs…
            No other devices yet
            Open TailRemote on another Mac to connect in one click, or scan the QR code above from your phone.
            Controlling this Mac
            Online
            Offline
            Connect
            Choose a display
            Connect with the original display
            Connect with a virtual display
            Connected
            Show
            Remote unlock
            Allow typing your password remotely on the macOS Lock Screen
            Launch at login
            Downloading v{version}… {pct}%
            Verifying update…
            Installing & restarting…
            You’re up to date
            TailRemote {version} is currently the newest version available.
            OK
            Copy for AI
            Copied · Paste to AI
            Wake
            Wake packet sent via {host}
            No LAN relay
            Wake failed
            just now
            {n}m ago
            {n}h ago
            {n}d ago
            """
        ),
        (
            "zh-Hant",
            """
            正在連線至 {name}…
            重試
            用預設瀏覽器開啟
            無法開啟遠端桌面。
            位址已變更。請關閉視窗後重新連線。
            下載失敗。
            請選擇新的檔名。
            TailRemote · 僅本機
            TailRemote · {count} 個已連線
            正在搜尋裝置…
            目前無其他線上 TailRemote 裝置
            {name} · 正在控制此 Mac
            {name} · 無法使用
            開啟 TailRemote…
            自動共享 Mac 剪貼簿
            連線至 Tailscale
            檢查更新…
            有新版本可用 (v{version})…
            結束 TailRemote
            結束 TailRemote？
            結束將中斷所有遠端連線。
            遠端連線中無法結束。
            取消
            {name} 沒有實體螢幕
            可以改用虛擬螢幕連線。
            請先更新 {name} 的 TailRemote
            它的版本還不能為單次連線建立虛擬螢幕。
            {count} 個已連線
            就緒
            待授權
            離線
            需要 macOS 權限
            螢幕錄製
            檢視此 Mac 的螢幕畫面
            \(PlatformPermissions.usesPostEventAccess ? "覆蓋系統與 App 防護" : "輔助使用")
            \(PlatformPermissions.usesPostEventAccess ? "控制鍵鼠，授權後請重新啟動 TailRemote" : "遠端控制滑鼠與鍵盤")
            前往授權
            已授權
            分享此 Mac
            用手機掃碼，或複製連結
            正在連線至 Tailscale…
            已複製
            複製連結
            請在 Tailscale 控制台開啟 HTTPS 憑證
            開啟控制台
            虛擬螢幕 · {width} × {height}
            移除
            移除虛擬螢幕？
            正在看虛擬螢幕的連線會中斷，重新連線後改用其他螢幕。
            目前沒有實體螢幕，移除後遠端看不到畫面。重開 TailRemote，或重新接上再拔除螢幕前，不會自動建立虛擬螢幕。
            無法移除虛擬螢幕
            直連網路
            所有介面已啟用 · 選擇要分享的位址
            同時支援 Wi-Fi、EasyTier、NetBird 或 WireGuard
            重設存取權杖並登出現有瀏覽器
            點擊變更連接埠
            直連網路連接埠
            套用
            1024-65535（不含 7443 與 17581）
            請輸入 1024 至 65535 之間的連接埠（不可為 7443 或 17581）。
            我的裝置
            正在搜尋其他裝置…
            尚無其他裝置
            在另一台電腦開啟 TailRemote 即可一鍵連線，或用手機掃描上方 QR 碼。
            正在控制此 Mac
            線上
            離線
            連線
            選擇螢幕
            用原本的螢幕連線
            用虛擬螢幕連線
            已連線
            切換
            遠端解鎖
            允許在 macOS 鎖定畫面遠端輸入密碼
            登入時啟動
            正在下載 v{version}… {pct}%
            正在驗證更新…
            正在安裝並重新啟動…
            已是最新版本
            TailRemote {version} 已是目前最新版本。
            好
            複製給 AI 排錯
            已複製 · 貼給 AI
            喚醒
            已透過 {host} 傳送喚醒封包
            無同網段中繼
            喚醒失敗
            剛剛
            {n} 分鐘前
            {n} 小時前
            {n} 天前
            """
        ),
    ]
}
