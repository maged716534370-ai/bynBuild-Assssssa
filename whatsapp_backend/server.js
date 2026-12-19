'use strict';
// © 2026 ASM Arabic Accountant — Developed by: عصام ماجد رشاد حمود المليكي. All Rights Reserved.
// ASM WhatsApp Center backend — Meta WhatsApp Cloud API bridge (zero dependencies, Node >= 22.13).
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');

const cfg = {
  port: Number(process.env.PORT) || 8080,
  apiKey: process.env.API_KEY || '',
  verifyToken: process.env.WEBHOOK_VERIFY_TOKEN || '',
  appSecret: process.env.META_APP_SECRET || '',
  token: process.env.META_ACCESS_TOKEN || '',
  phoneId: process.env.META_PHONE_NUMBER_ID || '',
  wabaId: process.env.META_WABA_ID || '',
  graph: (process.env.GRAPH_BASE || 'https://graph.facebook.com/v20.0').replace(/\/$/, ''),
  dbPath: process.env.DB_PATH || path.join(__dirname, 'data', 'wa.db'),
  maxBody: 25 * 1024 * 1024,
};

fs.mkdirSync(path.dirname(cfg.dbPath), { recursive: true });
const db = new DatabaseSync(cfg.dbPath);
db.exec(`
PRAGMA journal_mode=WAL;
CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE IF NOT EXISTS messages(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  wa_id TEXT UNIQUE,
  client_ref TEXT UNIQUE,
  direction TEXT NOT NULL,
  phone TEXT NOT NULL,
  name TEXT,
  kind TEXT NOT NULL,
  body TEXT,
  media_id TEXT, filename TEXT, mime TEXT,
  status TEXT NOT NULL,
  error TEXT,
  ts INTEGER NOT NULL,
  rev INTEGER NOT NULL DEFAULT 0,
  raw TEXT
);
CREATE INDEX IF NOT EXISTS idx_msg_phone ON messages(phone, id);
CREATE INDEX IF NOT EXISTS idx_msg_rev ON messages(rev);
CREATE TABLE IF NOT EXISTS webhook_events(id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER, kind TEXT, ok INTEGER, note TEXT);
CREATE TABLE IF NOT EXISTS optouts(phone TEXT PRIMARY KEY, ts INTEGER);
`);

const q = {
  kvGet: db.prepare('SELECT v FROM kv WHERE k=?'),
  kvSet: db.prepare('INSERT INTO kv(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v'),
  insMsg: db.prepare('INSERT OR IGNORE INTO messages(wa_id,client_ref,direction,phone,name,kind,body,media_id,filename,mime,status,error,ts,rev,raw) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)'),
  byRef: db.prepare('SELECT * FROM messages WHERE client_ref=?'),
  byId: db.prepare('SELECT * FROM messages WHERE id=?'),
  byWa: db.prepare('SELECT * FROM messages WHERE wa_id=?'),
  setStatus: db.prepare('UPDATE messages SET status=?, error=?, rev=? WHERE id=?'),
  setSent: db.prepare('UPDATE messages SET wa_id=?, status=?, error=?, rev=? WHERE id=?'),
  after: db.prepare('SELECT id,wa_id,client_ref,direction,phone,name,kind,body,media_id,filename,mime,status,error,ts,rev FROM messages WHERE rev>? ORDER BY rev ASC LIMIT ?'),
  ev: db.prepare('INSERT INTO webhook_events(ts,kind,ok,note) VALUES(?,?,?,?)'),
  evCount: db.prepare('SELECT COUNT(*) n, MAX(ts) last FROM webhook_events WHERE ok=1'),
  optIns: db.prepare('INSERT OR IGNORE INTO optouts(phone,ts) VALUES(?,?)'),
  optList: db.prepare('SELECT phone, ts FROM optouts ORDER BY ts DESC'),
};

const now = () => Math.floor(Date.now() / 1000);
function nextRev() {
  const r = q.kvGet.get('rev');
  const n = (r ? Number(r.v) : 0) + 1;
  q.kvSet.run('rev', String(n));
  return n;
}
const ORDER = { received: 0, queued: 0, sent: 1, delivered: 2, read: 3, failed: 9 };

function send(res, code, obj, headers = {}) {
  const body = typeof obj === 'string' ? obj : JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': typeof obj === 'string' ? 'text/plain; charset=utf-8' : 'application/json; charset=utf-8', ...headers });
  res.end(body);
}
function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > cfg.maxBody) { reject(Object.assign(new Error('payload too large'), { code: 413 })); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}
function safeEq(a, b) {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}
const hits = new Map();
function limited(ip) {
  const k = ip + ':' + Math.floor(Date.now() / 60000);
  const n = (hits.get(k) || 0) + 1;
  hits.set(k, n);
  if (hits.size > 5000) for (const key of hits.keys()) if (!key.endsWith(String(Math.floor(Date.now() / 60000)))) hits.delete(key);
  return n > 240;
}
function authed(req) {
  return cfg.apiKey.length >= 16 && safeEq(req.headers['x-api-key'] || '', cfg.apiKey);
}
const configured = () => Boolean(cfg.token && cfg.phoneId);

async function graph(method, p, body, form) {
  const url = cfg.graph + p;
  const headers = { Authorization: 'Bearer ' + cfg.token };
  let payload;
  if (form) payload = form;
  else if (body) { headers['Content-Type'] = 'application/json'; payload = JSON.stringify(body); }
  const r = await fetch(url, { method, headers, body: payload });
  let json = null;
  const text = await r.text();
  try { json = JSON.parse(text); } catch (_) { json = { raw: text }; }
  return { ok: r.ok, status: r.status, json };
}
const errText = (j) => (j && j.error && (j.error.error_user_msg || j.error.message) ? `${j.error.message || ''}${j.error.code ? ' (code ' + j.error.code + ')' : ''}`.trim() : JSON.stringify(j).slice(0, 300));
const cleanPhone = (p) => String(p || '').replace(/[^0-9]/g, '');

function storeOut(ref, phone, kind, body, extra = {}) {
  if (ref) { const ex = q.byRef.get(ref); if (ex) return { row: ex, duplicate: true }; }
  const r = q.insMsg.run(null, ref || null, 'out', phone, null, kind, body || null, extra.media_id || null, extra.filename || null, extra.mime || null, 'queued', null, now(), nextRev(), null);
  return { row: q.byId.get(Number(r.lastInsertRowid)), duplicate: false };
}
async function deliver(row, payload) {
  const r = await graph('POST', `/${cfg.phoneId}/messages`, { messaging_product: 'whatsapp', recipient_type: 'individual', to: row.phone, ...payload });
  if (r.ok && r.json.messages && r.json.messages[0]) {
    q.setSent.run(r.json.messages[0].id, 'sent', null, nextRev(), row.id);
  } else {
    q.setStatus.run('failed', errText(r.json), nextRev(), row.id);
  }
  return q.byId.get(row.id);
}

async function handleWebhookPost(req, res) {
  if (!cfg.appSecret) return send(res, 503, { error: 'META_APP_SECRET not configured' });
  const raw = await readBody(req);
  const sig = String(req.headers['x-hub-signature-256'] || '');
  const exp = 'sha256=' + crypto.createHmac('sha256', cfg.appSecret).update(raw).digest('hex');
  if (!safeEq(sig, exp)) { q.ev.run(now(), 'bad_signature', 0, ''); return send(res, 401, { error: 'bad signature' }); }
  let data;
  try { data = JSON.parse(raw.toString('utf8')); } catch (_) { return send(res, 400, { error: 'bad json' }); }
  let inbound = 0, statuses = 0;
  for (const entry of data.entry || []) {
    for (const ch of entry.changes || []) {
      const v = ch.value || {};
      const names = {};
      for (const c of v.contacts || []) names[c.wa_id] = c.profile && c.profile.name;
      for (const m of v.messages || []) {
        const t = m.type;
        let kind = 'other', body = `[${t}]`, media = null, fn = null, mime = null;
        if (t === 'text') { kind = 'text'; body = m.text.body; }
        else if (['image', 'document', 'audio', 'video', 'sticker'].includes(t)) {
          kind = t === 'sticker' ? 'image' : t; media = m[t].id; body = m[t].caption || ''; fn = m[t].filename || null; mime = m[t].mime_type || null;
        } else if (t === 'button') { kind = 'text'; body = m.button.text; }
        else if (t === 'interactive') { kind = 'text'; const i = m.interactive; body = (i.button_reply && i.button_reply.title) || (i.list_reply && i.list_reply.title) || '[interactive]'; }
        const r = q.insMsg.run(m.id, null, 'in', cleanPhone(m.from), names[m.from] || null, kind, body, media, fn, mime, 'received', null, Number(m.timestamp) || now(), nextRev(), null);
        if (r.changes) {
          inbound++;
          if (kind === 'text' && /^(stop|unsubscribe|الغاء|إلغاء|الغاء الاشتراك|إلغاء الاشتراك)$/i.test(String(body).trim())) q.optIns.run(cleanPhone(m.from), now());
        }
      }
      for (const s of v.statuses || []) {
        const row = q.byWa.get(s.id);
        if (!row) continue;
        const next = s.status;
        if (next === 'failed') { q.setStatus.run('failed', (s.errors && s.errors[0] && (s.errors[0].title || s.errors[0].message)) || 'failed', nextRev(), row.id); statuses++; }
        else if ((ORDER[next] ?? -1) > (ORDER[row.status] ?? 0)) { q.setStatus.run(next, null, nextRev(), row.id); statuses++; }
      }
    }
  }
  q.ev.run(now(), 'webhook', 1, `in=${inbound} status=${statuses}`);
  send(res, 200, { ok: true, inbound, statuses });
}

async function route(req, res) {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;
  const ip = req.socket.remoteAddress || '';

  if (p === '/health' && req.method === 'GET') return send(res, 200, { ok: true, service: 'asm-whatsapp-backend', configured: configured() });

  if (p === '/webhook') {
    if (req.method === 'GET') {
      const ok = url.searchParams.get('hub.mode') === 'subscribe' && cfg.verifyToken && safeEq(url.searchParams.get('hub.verify_token') || '', cfg.verifyToken);
      if (ok) { q.kvSet.run('webhook_verified_at', String(now())); return send(res, 200, url.searchParams.get('hub.challenge') || ''); }
      return send(res, 403, 'forbidden');
    }
    if (req.method === 'POST') return handleWebhookPost(req, res);
    return send(res, 405, { error: 'method' });
  }

  if (limited(ip)) return send(res, 429, { error: 'rate limited' });
  if (!authed(req)) return send(res, 401, { error: 'unauthorized' });

  if (p === '/status' && req.method === 'GET') {
    const ev = q.evCount.get();
    const ver = q.kvGet.get('webhook_verified_at');
    const out = { configured: configured(), connected: false, token_valid: false, phone: null, name: null, quality: null, webhook_verified: Boolean(ver), webhook_verified_at: ver ? Number(ver.v) : null, webhook_events: ev.n, last_webhook_at: ev.last, error: null };
    if (!configured()) { out.error = 'META_ACCESS_TOKEN / META_PHONE_NUMBER_ID not set'; return send(res, 200, out); }
    try {
      const r = await graph('GET', `/${cfg.phoneId}?fields=display_phone_number,verified_name,quality_rating`);
      out.token_valid = r.ok;
      out.connected = r.ok;
      if (r.ok) { out.phone = r.json.display_phone_number; out.name = r.json.verified_name; out.quality = r.json.quality_rating; }
      else out.error = errText(r.json);
    } catch (e) { out.error = 'network: ' + e.message; }
    return send(res, 200, out);
  }

  if (p === '/messages' && req.method === 'GET') {
    const after = Number(url.searchParams.get('after_rev')) || 0;
    const limit = Math.min(Number(url.searchParams.get('limit')) || 200, 500);
    return send(res, 200, { messages: q.after.all(after, limit) });
  }

  if (p === '/optouts' && req.method === 'GET') return send(res, 200, { optouts: q.optList.all() });

  if (p.startsWith('/media/') && req.method === 'GET') {
    if (!configured()) return send(res, 503, { error: 'not configured' });
    const id = p.slice(7).replace(/[^A-Za-z0-9_\-]/g, '');
    const meta = await graph('GET', `/${id}`);
    if (!meta.ok || !meta.json.url) return send(res, 404, { error: errText(meta.json) });
    const f = await fetch(meta.json.url, { headers: { Authorization: 'Bearer ' + cfg.token } });
    if (!f.ok) return send(res, 502, { error: 'media download failed' });
    const buf = Buffer.from(await f.arrayBuffer());
    res.writeHead(200, { 'Content-Type': meta.json.mime_type || 'application/octet-stream', 'Content-Length': buf.length });
    return res.end(buf);
  }

  if (req.method === 'POST' && ['/send', '/send-template', '/send-media'].includes(p)) {
    if (!configured()) return send(res, 503, { error: 'META_ACCESS_TOKEN / META_PHONE_NUMBER_ID not set on the server' });
    let b;
    try { b = JSON.parse((await readBody(req)).toString('utf8') || '{}'); } catch (e) { return send(res, e.code === 413 ? 413 : 400, { error: e.code === 413 ? 'payload too large' : 'bad json' }); }
    const to = cleanPhone(b.to);
    if (to.length < 8 || to.length > 15) return send(res, 400, { error: 'invalid phone number (use international format, digits only)' });
    const ref = b.client_ref ? String(b.client_ref).slice(0, 80) : null;

    if (p === '/send') {
      const text = String(b.text || '');
      if (!text.trim() || text.length > 4096) return send(res, 400, { error: 'text must be 1..4096 chars' });
      const { row, duplicate } = storeOut(ref, to, 'text', text);
      if (duplicate) return send(res, 200, { message: row, duplicate: true });
      return send(res, 200, { message: await deliver(row, { type: 'text', text: { body: text, preview_url: false } }) });
    }
    if (p === '/send-template') {
      if (!b.template) return send(res, 400, { error: 'template required' });
      const { row, duplicate } = storeOut(ref, to, 'template', `[template:${b.template}]`);
      if (duplicate) return send(res, 200, { message: row, duplicate: true });
      const tpl = { name: String(b.template), language: { code: String(b.language || 'ar') } };
      if (Array.isArray(b.components)) tpl.components = b.components;
      return send(res, 200, { message: await deliver(row, { type: 'template', template: tpl }) });
    }
    // /send-media
    const mime = String(b.mime || 'application/octet-stream');
    const filename = String(b.filename || 'file').replace(/[\\/\r\n"]/g, '_').slice(0, 120);
    if (!b.base64) return send(res, 400, { error: 'base64 required' });
    const kind = mime.startsWith('image/') ? 'image' : 'document';
    const { row, duplicate } = storeOut(ref, to, kind, b.caption || '', { filename, mime });
    if (duplicate) return send(res, 200, { message: row, duplicate: true });
    try {
      const form = new FormData();
      form.append('messaging_product', 'whatsapp');
      form.append('type', mime);
      form.append('file', new Blob([Buffer.from(String(b.base64), 'base64')], { type: mime }), filename);
      const up = await graph('POST', `/${cfg.phoneId}/media`, null, form);
      if (!up.ok || !up.json.id) { q.setStatus.run('failed', 'media upload: ' + errText(up.json), nextRev(), row.id); return send(res, 200, { message: q.byId.get(row.id) }); }
      const media = kind === 'image' ? { id: up.json.id, caption: b.caption || undefined } : { id: up.json.id, filename, caption: b.caption || undefined };
      return send(res, 200, { message: await deliver(row, { type: kind, [kind]: media }) });
    } catch (e) {
      q.setStatus.run('failed', 'network: ' + e.message, nextRev(), row.id);
      return send(res, 200, { message: q.byId.get(row.id) });
    }
  }
  return send(res, 404, { error: 'not found' });
}

const server = http.createServer((req, res) => {
  route(req, res).catch((e) => {
    if (!res.headersSent) send(res, e && e.code === 413 ? 413 : 500, { error: e && e.code === 413 ? 'payload too large' : 'internal error' });
    else res.end();
  });
});

if (require.main === module) {
  if (cfg.apiKey.length < 16) console.warn('WARNING: API_KEY must be at least 16 characters; all protected endpoints will reject requests.');
  server.listen(cfg.port, () => console.log(`ASM WhatsApp backend listening on :${cfg.port} (configured=${configured()})`));
}
module.exports = { server, cfg, db };
