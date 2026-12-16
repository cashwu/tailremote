const DICT = {
  en: {
    'stage.aria': 'Remote desktop',
    'hud.connecting': 'Connecting…',
    'hud.waiting': 'Waiting…',
    'hud.loss': '{pct}% loss',
    'toast.dismiss': 'Dismiss',
    'drop.downloads.title': 'Downloads',
    'drop.desktop.title': 'Desktop',
    'drop.clipboard.title': 'Clipboard',
    'drop.default': 'Default',
    'drop.copyToDesktop': 'Copy to Desktop',
    'drop.copyToFolder': 'Copy to {name}',
    'drop.copyToDownloads': 'Copy to Downloads',
    'drop.pasteInto': 'Drop to paste into {name}',
    'mouse.controls': 'Mouse controls',
    'mouse.left.aria': 'Left click or hold to drag',
    'mouse.mid.aria': 'Middle click or hold to drag',
    'mouse.right.aria': 'Right click or hold to drag',
    'keys.special': 'Special keys',
    'keys.hide': 'Hide keyboard',
    'conn.connecting': 'Connecting to your desktop…',
    'conn.connectingTo': 'Connecting to {name}…',
    'conn.authPrompt': 'Enter access token to connect',
    'conn.authPlaceholder': 'Access token',
    'conn.connect': 'Connect',
    'conn.badToken': 'Incorrect passcode.',
    'conn.switchDirection': 'Disconnect and switch',
    'conn.cancel': 'Cancel',
    'conn.reconnect': 'Reconnect',
    'conn.failed': 'Couldn’t connect to the remote desktop.',
    'ai.copy': 'Copy for AI',
    'ai.copied': 'Copied · Paste to AI',
    'conn.tryH264': 'Try H.264 (Low Bitrate)',
    'conn.diagIce': 'ICE {state} · waiting for peer connection…',
    'conn.diagNoVideo': 'ICE connected · waiting for first video frame…',
    'conn.diagDecode': 'ICE connected · {pkts} pkts received, {decoded} decoded',
    'conn.addVirtual': 'Add virtual display',
    'conn.sameDevice': 'This is your own desktop. Choose another desktop from the TailRemote menu.',
    'conn.displayGone': 'This display is no longer connected.',
    'conn.needScreenPerm': 'Enable Screen Recording on the host to view its desktop.',
    'conn.noDisplay': 'No display connected on this device.',
    'conn.activeOtherTab': 'This display is active in another tab.',
    'conn.noWebRTC': 'This browser does not support WebRTC.',
    'conn.directionSwitched': 'Control switched to the other desktop.',
    'conn.lost': 'Connection lost.',
    'conn.reverseControl': '{name} is controlling this device. Switching will disconnect its remote desktop sessions with this device.',
    'conn.kept': 'Existing connection kept.',
    'toolbar.aria': 'Desktop controls',
    'toolbar.pin': 'Pin toolbar',
    'toolbar.pinTitle': 'Pin toolbar (keep visible)',
    'toolbar.unpinTitle': 'Unpin toolbar (auto-hide)',
    'toolbar.display': 'Display',
    'toolbar.displayTitle': 'Display & resolution',
    'toolbar.stream': 'Stream',
    'toolbar.streamTitle': 'Stream bitrate, frame rate & diagnostics',
    'toolbar.sound': 'Sound',
    'toolbar.mute': 'Mute remote sound',
    'toolbar.unmute': 'Unmute remote sound',
    'toolbar.mouse': 'Mouse',
    'toolbar.mouseAria': 'Toggle mouse buttons',
    'toolbar.keys': 'Keys',
    'toolbar.fullscreen': 'Full screen',
    'toolbar.exitFullscreen': 'Exit full screen',
    'toolbar.fullscreenAria': 'Toggle full screen',
    'toolbar.showControls': 'Show controls',
    'toolbar.remoteInput': 'Remote text input',
    'panel.displays': 'Displays',
    'panel.scale': 'Scale',
    'panel.fit': 'Fit',
    'panel.actual': '1:1',
    'panel.openNewTab': 'Open in new tab',
    'panel.openNamedNewTab': 'Open {name} in new tab',
    'panel.removeVirtual': 'Remove virtual display',
    'panel.addVirtualRow': '+ Add virtual display',
    'panel.addingVirtualDriver': 'Setting up virtual display… approve any Windows driver prompt if shown',
    'panel.addVirtualTitle': 'Create a virtual display matched 1:1 to this screen',
    'panel.streamMode': 'Frame rate',
    'panel.dataSaver': 'Data Saver',
    'panel.streamModeDesc': 'Automatic follows both displays. Manual rates are limited by the host display. Data Saver caps the stream at 30 FPS and 3 Mbps.',
    'panel.statsHud': 'Stats HUD',
    'panel.off': 'Off',
    'panel.on': 'On',
    'panel.advanced': 'Advanced & diagnostics',
    'panel.codec': 'Codec',
    'panel.automatic': 'Automatic',
    'panel.automaticCodec': 'Automatic ({codec})',
    'panel.relayFixAction': 'Copy AI fix prompt',
    'panel.relayFixCopied': 'Copied',
    'wol.section': 'Offline devices on this LAN',
    'wol.offline': 'Offline',
    'wol.wake': 'Wake',
    'time.justNow': 'just now',
    'time.minAgo': '{n}m ago',
    'time.hourAgo': '{n}h ago',
    'time.dayAgo': '{n}d ago',
    'wol.sentVia': 'Wake packet sent via {host}',
    'wol.failed': 'Could not wake device',
    'panel.relayFixPrompt': 'Diagnose why TailRemote on {host} is relayed via {path}{detail}, then help me switch to a direct P2P connection.',
    'mode.retina': 'Retina',
    'mode.retinaAria': 'Retina scaling',
    'mode.retinaNote': 'macOS uses 1× or 2× scaling.',
    'mode.match': 'Match my screen',
    'mode.matchSize': 'Match my screen ({size})',
    'mode.matchedSize': 'Matched ({size})',
    'mode.matchVirtualTitle': 'Apply this resolution to the virtual display',
    'mode.matchPhysicalTitle': 'Change the resolution on the host Mac’s monitor',
    'mode.restore': 'Restore',
    'mode.useVirtual': 'Use a virtual display',
    'mode.hostResolution': 'Host resolution',
    'transfer.uploadFailed': 'Upload failed.',
    'transfer.networkError': 'Network error during upload.',
    'transfer.copiedOn': 'Copied on {name}',
    'transfer.copy': 'Copy',
    'transfer.downloadLabel': 'Download "{name}" ({size})',
    'transfer.download': 'Download',
    'transfer.fileCount': '{count} files',
    'transfer.queueAria': 'File transfers',
    'transfer.queueTitle': 'Transfers ({active} active)',
    'transfer.queueDone': 'Transfers',
    'transfer.collapse': 'Collapse',
    'transfer.expand': 'Expand',
    'transfer.cancel': 'Cancel',
    'transfer.cancelled': 'Cancelled',
    'transfer.emptyFolder': 'No files found in dropped folder.',
    'transfer.savedToDownloads': 'Saved to Downloads',
    'transfer.savedToDesktop': 'Saved to Desktop',
    'transfer.copiedToClipboard': 'Copied to remote clipboard',
    'transfer.toastSavedDownloads': 'Saved to Downloads · {summary}',
    'transfer.toastSavedDesktop': 'Saved to Desktop · {summary}',
    'transfer.toastCopiedClipboard': 'Copied to remote clipboard · {summary}',
    'transfer.savedToFolder': 'Saved to {name}',
    'transfer.toastSavedFolder': 'Saved to {name} · {summary}',
    'transfer.toastPastedInto': 'Pasted into {name} · {summary}',
    'transfer.toastPasteManual': 'Copied to remote clipboard — press {shortcut}',
    'transfer.etaSeconds': '{s}s left',
    'transfer.etaMinutes': '{m}m {s}s left',
    'transfer.folderProgress': '{name}/ ({done}/{total} files)',
    'transfer.multiProgress': '{count} items ({done}/{total} files)',
  },
  'zh-Hant': {
    'stage.aria': '遠端桌面',
    'hud.connecting': '連線中…',
    'hud.waiting': '等待中…',
    'hud.loss': '{pct}% 掉包',
    'toast.dismiss': '關閉',
    'drop.downloads.title': '下載項目',
    'drop.desktop.title': '桌面',
    'drop.clipboard.title': '剪貼簿',
    'drop.default': '預設',
    'drop.copyToDesktop': '複製到桌面',
    'drop.copyToFolder': '複製到 {name}',
    'drop.copyToDownloads': '複製到下載項目',
    'drop.pasteInto': '放開以貼上至 {name}',
    'mouse.controls': '滑鼠控制',
    'mouse.left.aria': '左鍵點擊或長按拖曳',
    'mouse.mid.aria': '中鍵點擊或長按拖曳',
    'mouse.right.aria': '右鍵點擊或長按拖曳',
    'keys.special': '快速鍵',
    'keys.hide': '隱藏鍵盤',
    'conn.connecting': '正在連線至桌面…',
    'conn.connectingTo': '正在連線至 {name}…',
    'conn.authPrompt': '請輸入存取權杖以連線',
    'conn.authPlaceholder': '存取權杖',
    'conn.connect': '連線',
    'conn.badToken': '存取權杖不正確。',
    'conn.switchDirection': '中斷並切換控制',
    'conn.cancel': '取消',
    'conn.reconnect': '重新連線',
    'conn.failed': '無法連線到遠端桌面。',
    'ai.copy': '複製給 AI 排錯',
    'ai.copied': '已複製 · 貼給 AI',
    'conn.tryH264': '改用 H.264 低碼率重試',
    'conn.addVirtual': '新增虛擬顯示器',
    'conn.sameDevice': '這是你目前的本機桌面，請從 TailRemote 選單選擇其他裝置。',
    'conn.displayGone': '此顯示器已中斷連線。',
    'conn.needScreenPerm': '請在主機開啟「螢幕錄製」權限以檢視桌面。',
    'conn.noDisplay': '此裝置未連接任何顯示器。',
    'conn.activeOtherTab': '此顯示器已在另一個分頁中開啟。',
    'conn.directionSwitched': '控制權已切換至對方桌面。',
    'conn.lost': '連線已中斷。',
    'conn.reverseControl': '{name} 正在控制此裝置。切換將中斷其與本機的遠端桌面工作階段。',
    'conn.kept': '已保留現有連線。',
    'toolbar.aria': '桌面控制列',
    'toolbar.pin': '釘選工具列',
    'toolbar.pinTitle': '釘選工具列（保持顯示）',
    'toolbar.unpinTitle': '取消釘選（自動隱藏）',
    'toolbar.display': '顯示器',
    'toolbar.displayTitle': '顯示器與解析度',
    'toolbar.stream': '串流',
    'toolbar.streamTitle': '位元率、影格率與診斷',
    'toolbar.sound': '聲音',
    'toolbar.mute': '靜音遠端聲音',
    'toolbar.unmute': '開啟遠端聲音',
    'toolbar.mouse': '滑鼠',
    'toolbar.mouseAria': '切換滑鼠按鍵列',
    'toolbar.keys': '鍵盤',
    'toolbar.fullscreen': '全螢幕',
    'toolbar.exitFullscreen': '結束全螢幕',
    'toolbar.fullscreenAria': '切換全螢幕',
    'toolbar.showControls': '顯示控制列',
    'toolbar.remoteInput': '遠端文字輸入',
    'panel.displays': '顯示器',
    'panel.scale': '縮放',
    'panel.fit': '符合視窗',
    'panel.actual': '1:1',
    'panel.openNewTab': '在新分頁開啟',
    'panel.openNamedNewTab': '在新分頁開啟 {name}',
    'panel.removeVirtual': '移除虛擬顯示器',
    'panel.addVirtualRow': '+ 新增虛擬顯示器',
    'panel.addingVirtualDriver': '正在設定虛擬顯示器… 若彈出 Windows 驅動安裝視窗請點擊安裝',
    'panel.addVirtualTitle': '建立與目前螢幕 1:1 匹配的虛擬顯示器',
    'panel.streamMode': '串流幀率',
    'panel.dataSaver': '省流量',
    'panel.streamModeDesc': '自動依兩端的螢幕更新率調整。手動選擇時，最高幀率由遠端螢幕決定。省流量模式上限為 30 FPS、3 Mbps。',
    'panel.statsHud': '效能資訊',
    'panel.off': '關',
    'panel.on': '開',
    'panel.advanced': '進階與診斷',
    'panel.codec': '編碼器',
    'panel.automatic': '自動',
    'panel.automaticCodec': '自動 ({codec})',
    'panel.relayFixAction': '複製 AI 排錯指令',
    'panel.relayFixCopied': '已複製',
    'wol.section': '同區域網路離線裝置',
    'wol.offline': '離線',
    'wol.wake': '喚醒',
    'time.justNow': '剛剛',
    'time.minAgo': '{n} 分鐘前',
    'time.hourAgo': '{n} 小時前',
    'time.dayAgo': '{n} 天前',
    'wol.sentVia': '已透過 {host} 傳送喚醒封包',
    'mode.retina': 'Retina',
    'mode.retinaAria': 'Retina 縮放',
    'mode.retinaNote': 'macOS 僅支援 1× 或 2× 縮放。',
    'mode.match': '符合本機螢幕',
    'mode.matchSize': '符合本機螢幕 ({size})',
    'mode.matchedSize': '已符合 ({size})',
    'mode.matchVirtualTitle': '將此解析度套用至虛擬顯示器',
    'mode.matchPhysicalTitle': '變更主機 Mac 顯示器的解析度',
    'mode.restore': '恢復預設',
    'mode.useVirtual': '改用虛擬顯示器',
    'mode.hostResolution': '主機解析度',
    'transfer.uploadFailed': '上傳失敗。',
    'transfer.copiedOn': '已在 {name} 上複製',
    'transfer.copy': '複製',
    'transfer.downloadLabel': '下載「{name}」({size})',
    'transfer.download': '下載',
    'transfer.fileCount': '{count} 個檔案',
    'transfer.queueAria': '檔案傳輸',
    'transfer.queueTitle': '傳輸中（{active} 項）',
    'transfer.queueDone': '檔案傳輸',
    'transfer.collapse': '收合',
    'transfer.expand': '展開',
    'transfer.cancel': '取消',
    'transfer.cancelled': '已取消',
    'transfer.emptyFolder': '拖放的資料夾中沒有檔案。',
    'transfer.savedToDownloads': '已儲存至下載資料夾',
    'transfer.savedToDesktop': '已儲存至桌面',
    'transfer.copiedToClipboard': '已複製至遠端剪貼簿',
    'transfer.toastSavedDownloads': '已儲存至下載資料夾 · {summary}',
    'transfer.toastSavedDesktop': '已儲存至桌面 · {summary}',
    'transfer.toastCopiedClipboard': '已複製至遠端剪貼簿 · {summary}',
    'transfer.savedToFolder': '已儲存至 {name}',
    'transfer.toastSavedFolder': '已儲存至 {name} · {summary}',
    'transfer.toastPastedInto': '已貼上至 {name} · {summary}',
    'transfer.toastPasteManual': '已複製至遠端剪貼簿 — 按 {shortcut} 貼上',
    'transfer.etaSeconds': '剩餘 {s} 秒',
    'transfer.etaMinutes': '剩餘 {m} 分 {s} 秒',
    'transfer.folderProgress': '{name}/（{done}/{total} 個檔案）',
    'transfer.multiProgress': '{count} 項（{done}/{total} 個檔案）',
  },
};

let currentLang = 'en';
const listeners = new Set();

const UPDATE_DICT = {
  en: {
    'update.buttonAria': 'Update host',
    'update.buttonTitle': 'Update host to v{version}',
    'update.panelTitle': 'New Version',
    'update.action': 'Update Host',
    'update.downloading': 'Downloading v{version}… {pct}%',
    'update.verifying': 'Verifying update…',
    'update.installing': 'Installing & restarting…',
    'update.reconnectingTitle': 'Updating host to v{version}…',
    'update.reconnectingSub': 'Reconnecting automatically once the host restarts.',
    'update.completedToast': 'Host updated to v{version}',
    'update.failed': 'Host update failed.',
  },
  'zh-Hant': {
    'update.buttonAria': '更新主機',
    'update.buttonTitle': '將主機更新至 v{version}',
    'update.panelTitle': '發現新版本',
    'update.action': '更新主機',
    'update.downloading': '正在下載 v{version}… {pct}%',
    'update.verifying': '正在驗證更新…',
    'update.installing': '正在安裝並重新啟動…',
    'update.reconnectingTitle': '正在將主機更新至 v{version}…',
    'update.reconnectingSub': '主機重新啟動完成後將自動重新連線。',
    'update.completedToast': '主機已更新至 v{version}',
    'update.failed': '主機更新失敗。',
  },
};

for (const [lang, entries] of Object.entries(UPDATE_DICT)) {
  if (DICT[lang]) Object.assign(DICT[lang], entries);
}

// The fork ships only zh-Hant and en and always shows zh-Hant; en fills missing keys.
const DEFAULT_LANGUAGE = 'zh-Hant';

export function supportedLanguages() {
  return Object.keys(DICT);
}

export function detectBrowserLanguage() {
  return DEFAULT_LANGUAGE;
}

currentLang = detectBrowserLanguage();

export function t(key, vars) {
  const table = DICT[currentLang] || DICT.en;
  let text = table[key] ?? DICT.en[key] ?? key;
  if (vars) {
    for (const [k, v] of Object.entries(vars)) {
      text = text.replaceAll('{' + k + '}', String(v));
    }
  }
  return text;
}

export function applyDomI18n(root = document) {
  for (const el of root.querySelectorAll('[data-i18n]')) {
    el.textContent = t(el.dataset.i18n);
  }
  for (const el of root.querySelectorAll('[data-i18n-title]')) {
    el.title = t(el.dataset.i18nTitle);
  }
  for (const el of root.querySelectorAll('[data-i18n-placeholder]')) {
    el.placeholder = t(el.dataset.i18nPlaceholder);
  }
  for (const el of root.querySelectorAll('[data-i18n-aria]')) {
    el.setAttribute('aria-label', t(el.dataset.i18nAria));
  }
}

export function getLanguage() {
  return currentLang;
}

export function onLanguageChange(fn) {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

export function initLanguage() {
  const apply = () => {
    const next = detectBrowserLanguage();
    const changed = next !== currentLang;
    currentLang = next;
    if (typeof document !== 'undefined') {
      document.documentElement.lang = next;
      applyDomI18n(document);
    }
    if (changed) {
      for (const fn of listeners) {
        try { fn(next); } catch {}
      }
    }
  };
  apply();
}

export function localizeError(raw, code, status) {
  if (code === 'vdd-not-installed') {
    return 'Virtual Display Driver is not installed. Click Add Virtual Display in the TailRemote panel on Windows to install it in one click.';
  }
  if (code === 'reverse-control') {
    return 'Another device is already controlling this host.';
  }
  const msg = typeof raw === 'string' ? raw.trim() : '';
  if (!msg) return status ? `Request failed (${status}).` : 'File upload failed.';
  return msg;
}

export function localizeUnexpectedResponse(status) {
  return `Host returned an unexpected response (${status}).`;
}
