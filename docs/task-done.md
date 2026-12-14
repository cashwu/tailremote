# 完成紀錄

從[待辦任務](task.md)移入已驗收的項目，保留原標題、範圍與驗收條件，補上完成日期、關鍵決定及驗證結果。追溯歷史時查閱，現行限制以[安全政策](../SECURITY.md)為準。

## 介面語言精簡

- [x] **LG-T1** 只保留繁中與英文，一律顯示繁中（使用者指示，2026-12-14 完成）
  - macOS App 的 `AppLanguageStrings` 與 `web/i18n.js` 移除簡中、日、韓、德、法、西、葡。`AppLanguage.resolvedCode` 與網頁 `detectBrowserLanguage` 固定回傳 zh-Hant，不再讀系統或瀏覽器語言，英文只作缺字後備。AI 排錯提示的中文改為繁中。Windows 原生介面不改。
  - 2026-12-14 本機驗證。先改測試確認失敗，再實作。Swift 101 項、Node 57 項（新增 `tests/i18n.test.mjs` 並加入 CI）通過。`./macos/build.sh --ui-test` 後 smoke、240 步 fuzz 與 viewer 通過，打包網頁不含已移除語系字串。變更的 Swift 檔格式診斷未增加。未驗證 Windows 建置。
  - 2026-12-14 使用者的系統原本就顯示繁中，改版後畫面與之前相同，使用者判定不需再實機檢查。
