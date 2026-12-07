import test from 'node:test';
import assert from 'node:assert/strict';
import { handle, parseSuggestion, cleanList, takeQuota } from './worker.js';

function fakeDb() {
  const rows = new Map();
  return {
    prepare(sql) {
      let args = [];
      return {
        bind(...a) { args = a; return this; },
        async run() { const k = args[0] + '|' + args[1]; rows.set(k, (rows.get(k) || 0) + 1); },
        async first() { const k = args[0] + '|' + args[1]; return rows.has(k) ? { n: rows.get(k) } : null; },
      };
    },
  };
}
const png = Buffer.alloc(400, 1).toString('base64');
const mk = (path, body, headers = {}) =>
  new Request('https://x' + path, {
    method: 'POST',
    headers: { 'x-app-key': 'K', 'x-install': 'install-1234', ...headers },
    body: JSON.stringify(body),
  });
const env = (over = {}) => ({
  APP_KEY: 'K', DB: fakeDb(), LIMIT_INSTALL: 2, LIMIT_GLOBAL: 3,
  AI: { run: async () => ({ image: 'A'.repeat(200) }) }, ...over,
});

test('رفض بلا مفتاح التطبيق', async () => {
  const r = await handle(mk('/v1/studio', {}, { 'x-app-key': 'bad' }), env());
  assert.equal(r.status, 401);
});
test('رفض معرّف تثبيت غير صالح', async () => {
  const r = await handle(mk('/v1/studio', {}, { 'x-install': 'x' }), env());
  assert.equal(r.status, 400);
});
test('الأوامر ثابتة: وضع غير معروف مرفوض', async () => {
  const r = await handle(mk('/v1/studio', { mode: 'free text', image: png }), env());
  assert.equal(r.status, 400);
});
test('نجاح studio يرجع الصورة', async () => {
  const r = await handle(mk('/v1/studio', { mode: 'studio', image: png }), env());
  assert.equal(r.status, 200);
  assert.equal((await r.json()).image.length, 200);
});
test('حد التثبيت اليومي ثم 429', async () => {
  const e = env();
  for (let i = 0; i < 2; i++) assert.equal((await handle(mk('/v1/studio', { mode: 'scene', image: png }), e)).status, 200);
  const r = await handle(mk('/v1/studio', { mode: 'scene', image: png }), e);
  assert.equal(r.status, 429);
  assert.equal((await r.json()).error, 'quota_install');
});
test('الحد العام عبر تثبيتات مختلفة', async () => {
  const e = env({ LIMIT_INSTALL: 10, LIMIT_GLOBAL: 2 });
  await handle(mk('/v1/studio', { mode: 'scene', image: png }, { 'x-install': 'aaaaaaaa1' }), e);
  await handle(mk('/v1/studio', { mode: 'scene', image: png }, { 'x-install': 'bbbbbbbb2' }), e);
  const r = await handle(mk('/v1/studio', { mode: 'scene', image: png }, { 'x-install': 'cccccccc3' }), e);
  assert.equal((await r.json()).error, 'quota_global');
});
test('خطأ النموذج يرجع 502 لا انهيار', async () => {
  const r = await handle(mk('/v1/studio', { mode: 'scene', image: png }), env({ AI: { run: async () => { throw new Error('boom'); } } }));
  assert.equal(r.status, 502);
});
test('suggest يحلل JSON محاطاً بنص', async () => {
  const txt = 'هاك:\n```json\n{"tagline":"جودة تدوم","highlights":["أ","ب","ج","د"],"features":["1","2","3","4","5"]}\n```';
  const r = await handle(mk('/v1/suggest', { name: 'ترمس' }), env({ AI: { run: async () => ({ response: txt }) } }));
  const j = await r.json();
  assert.equal(j.tagline, 'جودة تدوم');
  assert.equal(j.highlights.length, 3);
  assert.equal(j.features.length, 4);
});
test('suggest: رد غير مفهوم = 502', async () => {
  const r = await handle(mk('/v1/suggest', { name: 'x' }), env({ AI: { run: async () => ({ response: 'لا json' }) } }));
  assert.equal(r.status, 502);
});
test('suggest يتطلب اسماً', async () => {
  assert.equal((await handle(mk('/v1/suggest', {}), env())).status, 400);
});
test('أدوات التنظيف', () => {
  assert.deepEqual(cleanList(['  a  b ', 5, ''], 3, 10), ['a b']);
  assert.equal(parseSuggestion('{"tagline":""}'), null);
  assert.equal(parseSuggestion('{broken'), null);
});
test('takeQuota ذري على نفس المفتاح', async () => {
  const db = fakeDb();
  assert.equal(await takeQuota(db, 'd', 'w', 1), true);
  assert.equal(await takeQuota(db, 'd', 'w', 1), false);
});

test('parseSuggestion accepts a ready object', () => {
  const s = parseSuggestion({ tagline: 'x', highlights: ['a'], features: ['b'] });
  assert.equal(s.tagline, 'x');
});

import { parseDescribe } from './worker.js';
test('parseDescribe parses object and text, rejects empty name', () => {
  assert.equal(parseDescribe('x {"name":"حذاء رياضي","category":"أحذية","description":"د"} y').category, 'أحذية');
  assert.equal(parseDescribe({ name: ' قدر ', category: 'c', description: 'd' }).name, 'قدر');
  assert.equal(parseDescribe('{"name":""}'), null);
  assert.equal(parseDescribe('no json'), null);
});

import { parseChat } from './worker.js';
test('parseChat extracts fields, cleans price, rejects empty reply', () => {
  const r = parseChat('{"reply":"كم سعره؟","fields":{"price":"25.5 ريال","unit":"حبة"},"done":false}');
  assert.equal(r.reply, 'كم سعره؟');
  assert.equal(r.fields.price, 25.5);
  assert.equal(r.fields.unit, 'حبة');
  assert.equal(r.done, false);
  assert.equal(parseChat('{"reply":"","fields":{}}'), null);
  assert.equal(parseChat('{"reply":"x","fields":{"price":-3}}').fields.price, null);
  assert.equal(parseChat('plain'), null);
});
test('chat endpoint rejects bad messages', async () => {
  const env = { APP_KEY: 'k', DB: fakeDb(), AI: { run: async () => ({ response: '{"reply":"ok","fields":{}}' }) } };
  const mk = (b) => new Request('http://x/v1/chat', { method: 'POST', headers: { 'x-app-key': 'k', 'x-install': 'abcdefgh12' }, body: JSON.stringify(b) });
  assert.equal((await handle(mk({ messages: [] }), env)).status, 400);
  const ok = await handle(mk({ messages: [{ role: 'user', content: 'سعره 20' }] }), env);
  assert.equal(ok.status, 200);
  assert.equal((await ok.json()).reply, 'ok');
});

import { parseScan } from './worker.js';
test('parseScan normalizes type, date, numbers and drops junk items', () => {
  const r = parseScan('{"doc_type":"invoice","title":"فاتورة","text":"abc","fields":{"vendor":"النور","date":"2026-12-01","total":"115.5 SAR","vat":15,"currency":"SAR"},"items":[{"name":"سكر","qty":2,"price":"5"},{"name":""}]}');
  assert.equal(r.doc_type, 'invoice');
  assert.equal(r.fields.total, 115.5);
  assert.equal(r.fields.date, '2026-12-01');
  assert.equal(r.items.length, 1);
  assert.equal(r.items[0].price, 5);
});
test('parseScan: bad type becomes other, bad date dropped, empty is null', () => {
  const r = parseScan('{"doc_type":"weird","text":"hello","fields":{"date":"1/2/2026"}}');
  assert.equal(r.doc_type, 'other');
  assert.equal(r.fields.date, '');
  assert.equal(parseScan('{"doc_type":"invoice"}'), null);
  assert.equal(parseScan('nonsense'), null);
});
test('scan endpoint requires auth', async () => {
  const res = await handle(new Request('https://x/v1/scan', { method: 'POST', body: '{}' }), { APP_KEY: 'k', DB: fakeDb() });
  assert.equal(res.status, 401);
});
