// 사용: node --test website/channel_test.js
const { test } = require('node:test');
const assert = require('node:assert/strict');
require('./src/channel.js');
const { storeUrl } = globalThis.MBChannel;

const CH = ['cafe', 'blog'];
const APPLE = 'https://apps.apple.com/app/id6847142923';
const PLAY = 'https://play.google.com/store/apps/details?id=com.moneybookplus.app';

test('스토어 링크에 채널을 붙인다', () => {
  assert.equal(storeUrl(APPLE, 'cafe', CH, '123'), APPLE + '?pt=123&ct=cafe&mt=8');
  assert.equal(storeUrl(PLAY, 'cafe', CH, ''), PLAY + '&referrer=utm_source%3Dcafe');
});

test('목록에 없는 값, 제공자 번호가 없는 App Store, 직접 다운로드는 그대로', () => {
  for (const src of ['', null, 'evil&x=1', 'CAFE', '카페']) assert.equal(storeUrl(PLAY, src, CH, '1'), PLAY);
  assert.equal(storeUrl(APPLE, 'cafe', CH, ''), APPLE);
  assert.equal(storeUrl('/download/MoneyBook.dmg', 'cafe', CH, '1'), '/download/MoneyBook.dmg');
});
