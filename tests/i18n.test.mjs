import test from 'node:test';
import assert from 'node:assert/strict';
import { getLanguage, initLanguage, supportedLanguages, t } from '../web/i18n.js';

// Node reports an English navigator.language, so this fails if the viewer follows the browser again.
test('viewer always shows Traditional Chinese and keeps only zh-Hant and en', () => {
  assert.ok(String(globalThis.navigator?.language ?? 'en').toLowerCase().startsWith('en'));
  assert.deepEqual(supportedLanguages(), ['en', 'zh-Hant']);
  initLanguage();
  assert.equal(getLanguage(), 'zh-Hant');
  assert.equal(t('conn.connect'), '連線');
  assert.equal(t('update.failed'), '主機更新失敗。');
});
