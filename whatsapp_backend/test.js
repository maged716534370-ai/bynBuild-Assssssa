'use strict';
// اختبار آلي للخادم الخلفي مع خادم Graph وهمي (لا يتصل بـ Meta الحقيقي).
const http = require('node:http');
const crypto = require('node:crypto');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'asmwa-'));
let n = 0;
const graphCalls = [];
const mock = http.createServer((req, res) => {
  const chunks = [];
  req.on('data', (c) => chunks.push(c));
  req.on('end', () => {
    const body = Buffer.concat(chunks);
    graphCalls.push(`${req.method} ${req.url}`);
    const j = (o, c = 200) => { res.writeHead(c, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(o)); };
    if (req.headers.authorization !== 'Bearer TESTTOKEN') return j({ error: { message: 'Invalid OAuth access token', code: 190 } }, 401);
    if (req.method === 'GET' && req.url.startsWith('/v20.0/PHONEID?')) return j({ display_phone_number: '+967 711 000 000', verified_name: 'ASM Test', quality_rating: 'GREEN' });
    if (req.method === 'POST' && req.url === '/v20.0/PHONEID/messages') {
      const b = JSON.parse(body.toString());
      if (b.to === '99999999') return j({ error: { message: 'Recipient not in allowed list', code: 131030 } }, 400);
      return j({ messages: [{ id: 'wamid.OUT' + (++n) }] });
    }
    if (req.method === 'POST' && req.url === '/v20.0/PHONEID/media') { assert.ok(body.length > 100, 'multipart body'); return j({ id: 'MEDIA1' }); }
    if (req.method === 'GET' && req.url === '/v20.0/INMEDIA') return j({ url: 'http://127.0.0.1:9101/file', mime_type: 'image/jpeg' });
    if (req.method === 'GET' && req.url === '/file') { res.writeHead(200, { 'Content-Type': 'image/jpeg' }); return res.end(Buffer.from('JPEGDATA')); }
    j({ error: { message: 'unknown ' + req.url } }, 404);
  });
});

(async () => {
  await new Promise((r) => mock.listen(9101, r));
  process.env.GRAPH_BASE = 'http://127.0.0.1:9101/v20.0';
  process.env.API_KEY = 'k'.repeat(32);
  process.env.WEBHOOK_VERIFY_TOKEN = 'verify-me';
  process.env.META_APP_SECRET = 'appsecret';
  process.env.META_ACCESS_TOKEN = 'TESTTOKEN';
  process.env.META_PHONE_NUMBER_ID = 'PHONEID';
  process.env.DB_PATH = path.join(tmp, 'test.db');
  const { server } = require('./server.js');
  await new Promise((r) => server.listen(9100, r));
  const base = 'http://127.0.0.1:9100';
  const H = { 'x-api-key': 'k'.repeat(32), 'Content-Type': 'application/json' };
  const call = async (p, o = {}) => { const r = await fetch(base + p, o); const t = await r.text(); let j; try { j = JSON.parse(t); } catch (_) { j = t; } return { s: r.status, j }; };
  const sign = (b) => 'sha256=' + crypto.createHmac('sha256', 'appsecret').update(b).digest('hex');
  let ok = 0; const pass = (m) => { ok++; console.log('PASS', m); };

  let r = await call('/health'); assert.equal(r.s, 200); assert.equal(r.j.configured, true); pass('health');
  r = await call('/status'); assert.equal(r.s, 401); pass('status requires api key');
  r = await call('/status', { headers: { 'x-api-key': 'wrong'.repeat(8) } }); assert.equal(r.s, 401); pass('wrong api key rejected');
  r = await call('/status', { headers: H }); assert.equal(r.j.connected, true); assert.equal(r.j.phone, '+967 711 000 000'); assert.equal(r.j.webhook_verified, false); pass('status connected via real graph call');

  r = await call('/webhook?hub.mode=subscribe&hub.verify_token=bad&hub.challenge=123'); assert.equal(r.s, 403); pass('webhook verify rejects bad token');
  r = await call('/webhook?hub.mode=subscribe&hub.verify_token=verify-me&hub.challenge=987654'); assert.equal(r.s, 200); assert.equal(r.j, '987654'); pass('webhook verify ok');
  r = await call('/status', { headers: H }); assert.equal(r.j.webhook_verified, true); pass('status shows webhook verified');

  const inbound = JSON.stringify({ entry: [{ changes: [{ value: { contacts: [{ wa_id: '967711111111', profile: { name: 'Essam' } }], messages: [{ id: 'wamid.IN1', from: '967711111111', timestamp: '1700000000', type: 'text', text: { body: 'كم سعر المنتج؟' } }, { id: 'wamid.IN2', from: '967711111111', timestamp: '1700000050', type: 'image', image: { id: 'INMEDIA', mime_type: 'image/jpeg', caption: 'صورة' } }] } }] }] });
  r = await call('/webhook', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: inbound }); assert.equal(r.s, 401); pass('unsigned webhook rejected');
  r = await call('/webhook', { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-hub-signature-256': sign(inbound) }, body: inbound }); assert.equal(r.s, 200); assert.equal(r.j.inbound, 2); pass('signed inbound stored');
  r = await call('/webhook', { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-hub-signature-256': sign(inbound) }, body: inbound }); assert.equal(r.j.inbound, 0); pass('duplicate webhook delivery deduped');

  r = await call('/send', { method: 'POST', headers: H, body: JSON.stringify({ to: '+967 711 111 111', text: 'مرحبا', client_ref: 'ref-1' }) });
  assert.equal(r.s, 200); assert.equal(r.j.message.status, 'sent'); assert.equal(r.j.message.phone, '967711111111'); assert.ok(r.j.message.wa_id.startsWith('wamid.OUT')); pass('send text');
  const callsBefore = graphCalls.length;
  r = await call('/send', { method: 'POST', headers: H, body: JSON.stringify({ to: '967711111111', text: 'مرحبا', client_ref: 'ref-1' }) });
  assert.equal(r.j.duplicate, true); assert.equal(graphCalls.length, callsBefore); pass('idempotent client_ref (no second graph call)');
  r = await call('/send', { method: 'POST', headers: H, body: JSON.stringify({ to: '99999999', text: 'x', client_ref: 'ref-2' }) });
  assert.equal(r.j.message.status, 'failed'); assert.match(r.j.message.error, /131030/); pass('graph error surfaced as failed with real message');
  r = await call('/send', { method: 'POST', headers: H, body: JSON.stringify({ to: '12', text: 'x' }) }); assert.equal(r.s, 400); pass('invalid phone rejected');
  r = await call('/send', { method: 'POST', headers: H, body: JSON.stringify({ to: '967711111111', text: '' }) }); assert.equal(r.s, 400); pass('empty text rejected');

  r = await call('/send-media', { method: 'POST', headers: H, body: JSON.stringify({ to: '967711111111', filename: 'invoice.pdf', mime: 'application/pdf', base64: Buffer.from('%PDF-1.4 ' + 'x'.repeat(300)).toString('base64'), caption: 'فاتورة', client_ref: 'ref-3' }) });
  assert.equal(r.j.message.status, 'sent'); assert.equal(r.j.message.kind, 'document'); pass('send document (upload + send)');
  r = await call('/send-template', { method: 'POST', headers: H, body: JSON.stringify({ to: '967711111111', template: 'hello_world', language: 'en_US', client_ref: 'ref-4' }) });
  assert.equal(r.j.message.status, 'sent'); assert.equal(r.j.message.kind, 'template'); pass('send official template');

  const ob = JSON.stringify({ entry: [{ changes: [{ value: { statuses: [{ id: 'wamid.OUT1', status: 'delivered' }, { id: 'wamid.OUT1', status: 'read' }, { id: 'wamid.OUT1', status: 'delivered' }] } }] }] });
  r = await call('/webhook', { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-hub-signature-256': sign(ob) }, body: ob }); assert.equal(r.j.statuses, 2); pass('status updates advance only forward');

  r = await call('/messages?after_rev=0', { headers: H });
  const msgs = r.j.messages; assert.ok(msgs.length >= 6);
  const out1 = msgs.find((m) => m.wa_id === 'wamid.OUT1'); assert.equal(out1.status, 'read'); pass('messages pull shows latest status (read)');
  const maxRev = Math.max(...msgs.map((m) => m.rev));
  r = await call('/messages?after_rev=' + maxRev, { headers: H }); assert.equal(r.j.messages.length, 0); pass('incremental pull returns nothing new');

  const stop = JSON.stringify({ entry: [{ changes: [{ value: { messages: [{ id: 'wamid.IN3', from: '967722222222', timestamp: '1700000100', type: 'text', text: { body: 'إلغاء الاشتراك' } }] } }] }] });
  await call('/webhook', { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-hub-signature-256': sign(stop) }, body: stop });
  r = await call('/optouts', { headers: H }); assert.ok(r.j.optouts.some((o) => o.phone === '967722222222')); pass('opt-out keyword recorded');

  const f = await fetch(base + '/media/INMEDIA', { headers: H }); assert.equal(f.status, 200); assert.equal(Buffer.from(await f.arrayBuffer()).toString(), 'JPEGDATA'); pass('media proxy downloads via graph');
  r = await call('/nope', { headers: H }); assert.equal(r.s, 404); pass('404');

  console.log(`\nALL ${ok} TESTS PASSED`);
  server.close(); mock.close(); process.exit(0);
})().catch((e) => { console.error('FAIL', e); process.exit(1); });
