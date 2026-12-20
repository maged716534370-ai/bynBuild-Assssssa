// © 2026 عصام ماجد رشاد حمود المليكي – ASM Arabic Accountant. جميع الحقوق محفوظة.
// الخادم المركزي: حسابات العملاء + لوحة المطوّر. بلا اعتماديات خارجية (node:sqlite, node:http, node:crypto).
// لا يخزّن كلمات مرور مكشوفة أبدًا (scrypt بملح)، ولا يوجد أي مسار لعرض كلمة مرور — إعادة تعيين فقط.
'use strict';
const http = require('node:http');
const crypto = require('node:crypto');
const { DatabaseSync } = require('node:sqlite');

const now = () => Math.floor(Date.now() / 1000);
const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');
const rnd = (n = 32) => crypto.randomBytes(n).toString('base64url');

function hashPw(pw) {
  const salt = crypto.randomBytes(16);
  const h = crypto.scryptSync(pw, salt, 32, { N: 16384, r: 8, p: 1 });
  return `scrypt$16384$${salt.toString('hex')}$${h.toString('hex')}`;
}
function checkPw(pw, stored) {
  try {
    const [alg, n, salt, h] = stored.split('$');
    if (alg !== 'scrypt') return false;
    const calc = crypto.scryptSync(pw, Buffer.from(salt, 'hex'), 32, { N: +n, r: 8, p: 1 });
    return crypto.timingSafeEqual(calc, Buffer.from(h, 'hex'));
  } catch { return false; }
}
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,255}\.[^\s@]{2,}$/;
const strongPw = (p) => typeof p === 'string' && p.length >= 8 && p.length <= 128;

const SCHEMA = `
CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY AUTOINCREMENT, email TEXT UNIQUE, name TEXT, phone TEXT, provider TEXT NOT NULL,
  pass_hash TEXT, google_sub TEXT UNIQUE, status TEXT NOT NULL DEFAULT 'active', created_at INTEGER, last_login INTEGER, last_seen INTEGER,
  app_version TEXT, platform TEXT, company TEXT);
CREATE TABLE IF NOT EXISTS sessions(th TEXT PRIMARY KEY, user_id INTEGER, exp INTEGER, device TEXT);
CREATE TABLE IF NOT EXISTS admin(id INTEGER PRIMARY KEY CHECK(id=1), pass_hash TEXT, must_change INTEGER DEFAULT 1);
CREATE TABLE IF NOT EXISTS admin_sessions(th TEXT PRIMARY KEY, last INTEGER, ip TEXT);
CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER, actor TEXT, action TEXT, target TEXT, detail TEXT, ip TEXT);
CREATE TABLE IF NOT EXISTS notifications(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER, user_id INTEGER, title TEXT, body TEXT);
CREATE TABLE IF NOT EXISTS reset_tokens(th TEXT PRIMARY KEY, user_id INTEGER, kind TEXT, exp INTEGER, used INTEGER DEFAULT 0, by_admin INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS attempts(k TEXT PRIMARY KEY, n INTEGER, until INTEGER);
CREATE TABLE IF NOT EXISTS installs(install_id TEXT PRIMARY KEY, first_seen INTEGER, last_seen INTEGER, version TEXT, platform TEXT);
CREATE TABLE IF NOT EXISTS config(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE IF NOT EXISTS outbox(id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER, to_addr TEXT, subject TEXT, body TEXT);
`;

function createApp(opts = {}) {
  const db = new DatabaseSync(opts.db || ':memory:');
  db.exec(SCHEMA);
  const q = (sql, ...a) => db.prepare(sql).all(...a);
  const one = (sql, ...a) => db.prepare(sql).get(...a);
  const run = (sql, ...a) => db.prepare(sql).run(...a);
  const adminIdleSecs = opts.adminIdleSecs || 900;
  const googleVerifier = opts.googleVerifier || defaultGoogleVerifier;
  const mailer = opts.mailer || ((to, subject, body) => run('INSERT INTO outbox(at,to_addr,subject,body) VALUES(?,?,?,?)', now(), to, subject, body));

  let bootstrapPassword = null;
  if (!one('SELECT 1 x FROM admin')) {
    bootstrapPassword = opts.adminInitPassword || process.env.ASM_ADMIN_INIT_PASSWORD || rnd(12);
    run('INSERT INTO admin(id,pass_hash,must_change) VALUES(1,?,1)', hashPw(bootstrapPassword));
  }
  if (!one("SELECT 1 x FROM config WHERE k='dev_site_url'")) run("INSERT INTO config VALUES('dev_site_url','')");

  const audit = (actor, action, target, detail, ip) => run('INSERT INTO audit(at,actor,action,target,detail,ip) VALUES(?,?,?,?,?,?)', now(), actor, action, `${target ?? ''}`, `${detail ?? ''}`, ip || '');

  // ── تحديد المعدل/القفل ──
  function locked(k) { const r = one('SELECT * FROM attempts WHERE k=?', k); return r && r.until > now() ? r.until - now() : 0; }
  function fail(k) {
    const r = one('SELECT n,until FROM attempts WHERE k=?', k); const n = (r && r.until + 3600 > now() ? r.n : 0) + 1; // يتلاشى العدّاد بعد ساعة هدوء
    const wait = n < 5 ? 0 : Math.min(3600, 30 * 2 ** (n - 5));
    run('INSERT INTO attempts(k,n,until) VALUES(?,?,?) ON CONFLICT(k) DO UPDATE SET n=?,until=?', k, n, now() + wait, n, now() + wait);
  }
  const clear = (k) => run('DELETE FROM attempts WHERE k=?', k);

  function newSession(uid, device) {
    const tok = rnd(32);
    run('INSERT INTO sessions(th,user_id,exp,device) VALUES(?,?,?,?)', sha(tok), uid, now() + 30 * 86400, device || '');
    return tok;
  }
  const publicUser = (u) => ({ id: u.id, email: u.email, name: u.name, phone: u.phone, provider: u.provider, status: u.status, created_at: u.created_at, last_login: u.last_login });

  function userFrom(req) {
    const a = req.headers.authorization || '';
    if (!a.startsWith('Bearer ')) return null;
    const s = one('SELECT * FROM sessions WHERE th=? AND exp>?', sha(a.slice(7)), now());
    if (!s) return null;
    const u = one('SELECT * FROM users WHERE id=?', s.user_id);
    if (!u || u.status !== 'active') return null;
    run('UPDATE users SET last_seen=? WHERE id=?', now(), u.id);
    return u;
  }
  function adminFrom(req) {
    const a = req.headers['x-admin-token'];
    if (!a) return null;
    const s = one('SELECT * FROM admin_sessions WHERE th=?', sha(a));
    if (!s) return null;
    if (now() - s.last > adminIdleSecs) { run('DELETE FROM admin_sessions WHERE th=?', s.th); return null; }
    run('UPDATE admin_sessions SET last=? WHERE th=?', now(), s.th);
    return s;
  }

  const routes = [];
  const add = (m, p, h, auth = 'none') => routes.push({ m, p, h, auth });

  // ═══ العملاء ═══
  add('POST', '/v1/auth/register', async ({ body, ip }) => {
    const { email, password, name, phone, device, version, platform, company } = body;
    if (!EMAIL.test(email || '') || !strongPw(password) || !(name || '').trim()) return [400, { error: 'invalid_input' }];
    const em = email.toLowerCase();
    if (one('SELECT 1 x FROM users WHERE email=?', em)) return [409, { error: 'exists' }];
    const r = run('INSERT INTO users(email,name,phone,provider,pass_hash,created_at,last_login,app_version,platform,company) VALUES(?,?,?,?,?,?,?,?,?,?)',
      em, name.trim(), phone || '', 'email', hashPw(password), now(), now(), version || '', platform || '', company || '');
    return [201, { token: newSession(Number(r.lastInsertRowid), device), user: publicUser(one('SELECT * FROM users WHERE id=?', r.lastInsertRowid)) }];
  });
  add('POST', '/v1/auth/login', async ({ body, ip }) => {
    const em = `${body.email || ''}`.toLowerCase(); const k = `u:${em}|${ip}`;
    const w = locked(k); if (w) return [429, { error: 'locked', retry_after: w }];
    const u = one('SELECT * FROM users WHERE email=?', em);
    if (!u || !u.pass_hash || !checkPw(`${body.password || ''}`, u.pass_hash)) { fail(k); return [401, { error: 'bad_credentials' }]; }
    if (u.status !== 'active') return [403, { error: 'account_' + u.status }];
    clear(k);
    run('UPDATE users SET last_login=?,last_seen=?,app_version=COALESCE(?,app_version),platform=COALESCE(?,platform) WHERE id=?', now(), now(), body.version || null, body.platform || null, u.id);
    return [200, { token: newSession(u.id, body.device), user: publicUser(u) }];
  });
  add('POST', '/v1/auth/google', async ({ body, ip }) => {
    let info;
    try { info = await googleVerifier(`${body.id_token || ''}`); } catch { return [401, { error: 'bad_google_token' }]; }
    if (!info || !info.sub || !info.email_verified) return [401, { error: 'bad_google_token' }];
    let u = one('SELECT * FROM users WHERE google_sub=?', info.sub) || one('SELECT * FROM users WHERE email=?', `${info.email}`.toLowerCase());
    if (u && u.status !== 'active') return [403, { error: 'account_' + u.status }];
    if (!u) {
      const r = run('INSERT INTO users(email,name,provider,google_sub,created_at,last_login,app_version,platform) VALUES(?,?,?,?,?,?,?,?)',
        `${info.email}`.toLowerCase(), info.name || '', 'google', info.sub, now(), now(), body.version || '', body.platform || '');
      u = one('SELECT * FROM users WHERE id=?', r.lastInsertRowid);
    } else {
      run('UPDATE users SET google_sub=COALESCE(google_sub,?),last_login=?,last_seen=? WHERE id=?', info.sub, now(), now(), u.id);
    }
    return [200, { token: newSession(u.id, body.device), user: publicUser(u) }];
  });
  add('POST', '/v1/auth/logout', async ({ req }) => { const a = (req.headers.authorization || '').slice(7); run('DELETE FROM sessions WHERE th=?', sha(a)); return [200, { ok: true }]; });
  add('POST', '/v1/auth/forgot', async ({ body, ip }) => {
    const k = `f:${ip}`; if (locked(k)) return [429, { error: 'locked' }];
    fail(k); // كل طلب يُحتسب لمنع الإغراق؛ يُصفَّر بالمهلة
    const u = one("SELECT * FROM users WHERE email=? AND status='active'", `${body.email || ''}`.toLowerCase());
    if (u && u.provider === 'email') {
      const code = String(crypto.randomInt(0, 1e8)).padStart(8, '0');
      run('INSERT INTO reset_tokens(th,user_id,kind,exp) VALUES(?,?,?,?)', sha(code), u.id, 'password', now() + 900);
      mailer(u.email, 'ASM — رمز إعادة تعيين كلمة المرور', `رمزك المؤقت: ${code} (صالح 15 دقيقة). إن لم تطلبه تجاهل الرسالة.`);
    }
    return [200, { ok: true }]; // نفس الرد دائمًا: لا نكشف وجود الحساب
  });
  add('POST', '/v1/auth/reset', async ({ body, ip }) => {
    const k = `r:${ip}`; const w = locked(k); if (w) return [429, { error: 'locked' }];
    const t = one('SELECT * FROM reset_tokens WHERE th=? AND used=0 AND exp>? AND kind=?', sha(`${body.code || ''}`), now(), 'password');
    const u = t && one('SELECT * FROM users WHERE id=? AND email=?', t.user_id, `${body.email || ''}`.toLowerCase());
    if (!t || !u) { fail(k); return [400, { error: 'bad_code' }]; }
    if (!strongPw(body.new_password)) return [400, { error: 'weak_password' }];
    run('UPDATE users SET pass_hash=? WHERE id=?', hashPw(body.new_password), u.id);
    run('UPDATE reset_tokens SET used=1 WHERE th=?', t.th);
    run('DELETE FROM sessions WHERE user_id=?', u.id); // إنهاء كل الجلسات
    clear(k);
    audit(t.by_admin ? 'admin-issued' : 'user', 'password_reset_done', u.id, '', ip);
    return [200, { ok: true }];
  });
  // رمز استعادة PIN المحلي الذي يصدره المدير: يُستهلك مرة واحدة ثم يمسح التطبيق PIN محليًا
  add('POST', '/v1/auth/pin-recovery', async ({ body, ip }) => {
    const k = `p:${ip}`; const w = locked(k); if (w) return [429, { error: 'locked' }];
    const t = one('SELECT * FROM reset_tokens WHERE th=? AND used=0 AND exp>? AND kind=?', sha(`${body.code || ''}`), now(), 'pin');
    const u = t && one('SELECT * FROM users WHERE id=? AND email=?', t.user_id, `${body.email || ''}`.toLowerCase());
    if (!t || !u) { fail(k); return [400, { error: 'bad_code' }]; }
    run('UPDATE reset_tokens SET used=1 WHERE th=?', t.th); clear(k);
    audit('user', 'pin_recovery_done', u.id, '', ip);
    return [200, { ok: true, clear_local_pin: true }];
  });
  add('POST', '/v1/account/delete', async ({ user, body }) => {
    if (!checkPw(`${body.password || ''}`, user.pass_hash || '') && user.provider === 'email') return [401, { error: 'bad_credentials' }];
    run("UPDATE users SET status='deleted',email=?,name='',phone='',pass_hash=NULL,google_sub=NULL WHERE id=?", `deleted-${user.id}@invalid`, user.id);
    run('DELETE FROM sessions WHERE user_id=?', user.id);
    return [200, { ok: true }];
  }, 'user');
  add('GET', '/v1/me', async ({ user }) => [200, { user: publicUser(user) }], 'user');
  // إحصاءات مجهولة — لا تُرسَل من التطبيق إلا بموافقة المستخدم
  add('POST', '/v1/telemetry', async ({ body }) => {
    if (body.consent !== true || !/^[0-9a-f-]{16,64}$/i.test(`${body.install_id || ''}`)) return [400, { error: 'invalid_input' }];
    run('INSERT INTO installs(install_id,first_seen,last_seen,version,platform) VALUES(?,?,?,?,?) ON CONFLICT(install_id) DO UPDATE SET last_seen=?,version=?,platform=?',
      body.install_id, now(), now(), `${body.version || ''}`, `${body.platform || ''}`, now(), `${body.version || ''}`, `${body.platform || ''}`);
    return [200, { ok: true }];
  });
  add('GET', '/v1/config', async () => [200, { dev_site_url: one("SELECT v FROM config WHERE k='dev_site_url'").v }]);
  add('GET', '/v1/notifications', async ({ user, url }) => {
    const since = +url.searchParams.get('since') || 0;
    const rows = q('SELECT id,at,title,body FROM notifications WHERE id>? AND (user_id IS NULL OR user_id=?) ORDER BY id LIMIT 50', since, user ? user.id : -1);
    return [200, { items: rows }];
  });

  // ═══ المدير ═══
  add('POST', '/admin/login', async ({ body, ip }) => {
    const k = `a:${ip}`; const w = locked(k);
    if (w) { audit('unknown', 'admin_login_locked', '', '', ip); return [429, { error: 'locked', retry_after: w }]; }
    const a = one('SELECT * FROM admin WHERE id=1');
    if (!checkPw(`${body.password || ''}`, a.pass_hash)) { fail(k); audit('unknown', 'admin_login_failed', '', '', ip); return [401, { error: 'bad_credentials' }]; }
    clear(k);
    const tok = rnd(32);
    run('INSERT INTO admin_sessions(th,last,ip) VALUES(?,?,?)', sha(tok), now(), ip);
    audit('admin', 'admin_login', '', '', ip);
    return [200, { token: tok, must_change: !!a.must_change, idle_secs: adminIdleSecs }];
  });
  add('POST', '/admin/logout', async ({ req, ip }) => { run('DELETE FROM admin_sessions WHERE th=?', sha(req.headers['x-admin-token'])); audit('admin', 'admin_logout', '', '', ip); return [200, { ok: true }]; }, 'admin');
  add('POST', '/admin/change-password', async ({ body, ip }) => {
    const a = one('SELECT * FROM admin WHERE id=1');
    if (!checkPw(`${body.old_password || ''}`, a.pass_hash)) return [401, { error: 'bad_credentials' }];
    if (!strongPw(body.new_password) || body.new_password.length < 10) return [400, { error: 'weak_password' }];
    run('UPDATE admin SET pass_hash=?,must_change=0 WHERE id=1', hashPw(body.new_password));
    run('DELETE FROM admin_sessions'); // يُنهي كل جلسات الإدارة
    audit('admin', 'admin_password_changed', '', '', ip);
    return [200, { ok: true }];
  }, 'admin');
  add('GET', '/admin/stats', async () => {
    const day = 86400, t = now();
    const c = (w, ...a) => one(`SELECT COUNT(*) n FROM users WHERE ${w}`, ...a).n;
    return [200, {
      total_accounts: c("status!='deleted'"), active_30d: c("status='active' AND last_login>?", t - 30 * day),
      new_today: c('created_at>?', t - day), new_week: c('created_at>?', t - 7 * day), new_month: c('created_at>?', t - 30 * day),
      google: c("provider='google' AND status!='deleted'"), email: c("provider='email' AND status!='deleted'"),
      suspended: c("status='suspended'"), deleted: c("status='deleted'"),
      anonymous_installs_opt_in: one('SELECT COUNT(*) n FROM installs').n,
      versions: q("SELECT app_version v, COUNT(*) n FROM users WHERE status!='deleted' GROUP BY app_version ORDER BY n DESC"),
      note: 'المستخدمون المحليون بلا حساب لا يظهرون هنا إلا عبر إحصاءات مجهولة أرسلوها بموافقتهم (anonymous_installs_opt_in).',
    }];
  }, 'admin');
  add('GET', '/admin/users', async ({ url }) => {
    const s = `%${(url.searchParams.get('q') || '').replace(/[%_]/g, '')}%`;
    const rows = q("SELECT id,email,name,phone,provider,status,created_at,last_login,app_version FROM users WHERE (email LIKE ? OR name LIKE ? OR CAST(id AS TEXT)=?) ORDER BY id DESC LIMIT 200", s, s, (url.searchParams.get('q') || '').trim());
    return [200, { items: rows }];
  }, 'admin');
  const setStatus = (status, action) => async ({ params, ip }) => {
    const u = one('SELECT * FROM users WHERE id=?', +params.id);
    if (!u || u.status === 'deleted') return [404, { error: 'not_found' }];
    run('UPDATE users SET status=? WHERE id=?', status, u.id);
    if (status === 'suspended') run('DELETE FROM sessions WHERE user_id=?', u.id);
    audit('admin', action, u.id, '', ip);
    return [200, { ok: true }];
  };
  add('POST', '/admin/users/:id/suspend', setStatus('suspended', 'user_suspended'), 'admin');
  add('POST', '/admin/users/:id/reactivate', setStatus('active', 'user_reactivated'), 'admin');
  // رمز مؤقت يصدره المدير: لا يُعرَض أي سر قديم؛ الرمز الجديد يُعرض مرة واحدة ويُسلَّم للعميل بعد التحقق من هويته
  add('POST', '/admin/users/:id/recovery-code', async ({ params, body, ip }) => {
    const u = one("SELECT * FROM users WHERE id=? AND status='active'", +params.id);
    if (!u) return [404, { error: 'not_found' }];
    const kind = body.kind === 'pin' ? 'pin' : 'password';
    const code = String(crypto.randomInt(0, 1e8)).padStart(8, '0');
    run('INSERT INTO reset_tokens(th,user_id,kind,exp,by_admin) VALUES(?,?,?,?,1)', sha(code), u.id, kind, now() + 900);
    audit('admin', `recovery_code_issued:${kind}`, u.id, `verified_by=${`${body.verified_by || ''}`.slice(0, 100)}`, ip);
    return [200, { code, kind, expires_in: 900 }];
  }, 'admin');
  add('POST', '/admin/notify', async ({ body, ip }) => {
    if (!`${body.title || ''}`.trim()) return [400, { error: 'invalid_input' }];
    const uid = body.user_id == null ? null : +body.user_id;
    if (uid != null && !one('SELECT 1 x FROM users WHERE id=?', uid)) return [404, { error: 'not_found' }];
    run('INSERT INTO notifications(at,user_id,title,body) VALUES(?,?,?,?)', now(), uid, `${body.title}`.slice(0, 120), `${body.body || ''}`.slice(0, 1000));
    audit('admin', 'notify', uid ?? 'all', body.title, ip);
    return [200, { ok: true }];
  }, 'admin');
  add('GET', '/admin/audit', async () => [200, { items: q('SELECT * FROM audit ORDER BY id DESC LIMIT 300') }], 'admin');
  add('GET', '/admin/config', async () => [200, Object.fromEntries(q('SELECT k,v FROM config').map((r) => [r.k, r.v]))], 'admin');
  add('PUT', '/admin/config', async ({ body, ip }) => {
    if (body.dev_site_url != null) {
      const v = `${body.dev_site_url}`.trim();
      if (v && !/^https:\/\/[^\s]+$/.test(v)) return [400, { error: 'https_only' }];
      run("INSERT INTO config VALUES('dev_site_url',?) ON CONFLICT(k) DO UPDATE SET v=?", v, v);
      audit('admin', 'config_dev_site_url', '', v, ip);
    }
    return [200, { ok: true }];
  }, 'admin');
  add('GET', '/admin/export/users.csv', async ({ ip }) => {
    const esc = (v) => { v = `${v ?? ''}`; if (/^[=+\-@]/.test(v)) v = "'" + v; return `"${v.replace(/"/g, '""')}"`; }; // حماية من حقن الصيغ في Excel
    const rows = q("SELECT id,email,name,phone,provider,status,created_at,last_login,app_version FROM users WHERE status!='deleted' ORDER BY id");
    audit('admin', 'export_users_csv', '', rows.length, ip);
    return [200, '\ufeff' + 'id,email,name,phone,provider,status,created_at,last_login,app_version\n' + rows.map((r) => Object.values(r).map(esc).join(',')).join('\n'), 'text/csv; charset=utf-8'];
  }, 'admin');

  function match(m, path) {
    for (const r of routes) {
      if (r.m !== m) continue;
      const a = r.p.split('/'), b = path.split('/');
      if (a.length !== b.length) continue;
      const params = {}; let ok = true;
      for (let i = 0; i < a.length; i++) { if (a[i].startsWith(':')) params[a[i].slice(1)] = b[i]; else if (a[i] !== b[i]) { ok = false; break; } }
      if (ok) return { r, params };
    }
    return null;
  }

  const server = http.createServer(async (req, res) => {
    const send = (code, data, ct = 'application/json; charset=utf-8') => {
      res.writeHead(code, { 'content-type': ct, 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' });
      res.end(typeof data === 'string' ? data : JSON.stringify(data));
    };
    try {
      const url = new URL(req.url, 'http://x');
      const ip = (opts.trustProxy && req.headers['x-forwarded-for'] || req.socket.remoteAddress || '').split(',')[0].trim();
      const m = match(req.method, url.pathname);
      if (!m) return send(404, { error: 'not_found' });
      let body = {};
      if (req.method === 'POST' || req.method === 'PUT') {
        const chunks = []; let size = 0;
        for await (const c of req) { size += c.length; if (size > 64 * 1024) return send(413, { error: 'too_large' }); chunks.push(c); }
        const txt = Buffer.concat(chunks).toString('utf8');
        if (txt) { try { body = JSON.parse(txt); } catch { return send(400, { error: 'bad_json' }); } }
      }
      let user = null;
      if (m.r.auth === 'user') { user = userFrom(req); if (!user) return send(401, { error: 'unauthorized' }); }
      else if (m.r.auth === 'admin') { if (!adminFrom(req)) return send(401, { error: 'unauthorized' }); }
      else user = userFrom(req); // اختياري
      const [code, data, ct] = await m.r.h({ req, body, url, ip, params: m.params, user });
      send(code, data, ct);
    } catch (e) {
      console.error('internal', e.message); // لا نطبع أسرارًا ولا أجسام الطلبات
      send(500, { error: 'internal' });
    }
  });
  return { server, db, bootstrapPassword };
}

async function defaultGoogleVerifier(idToken) {
  const ids = (process.env.ASM_GOOGLE_CLIENT_IDS || '').split(',').map((s) => s.trim()).filter(Boolean);
  if (!ids.length) throw new Error('google_not_configured');
  const r = await fetch('https://oauth2.googleapis.com/tokeninfo?id_token=' + encodeURIComponent(idToken));
  if (!r.ok) throw new Error('invalid');
  const j = await r.json();
  if (!ids.includes(j.aud) || !['accounts.google.com', 'https://accounts.google.com'].includes(j.iss) || +j.exp < now()) throw new Error('invalid');
  return { sub: j.sub, email: j.email, email_verified: j.email_verified === 'true' || j.email_verified === true, name: j.name };
}

if (require.main === module) {
  const { server, bootstrapPassword } = createApp({ db: process.env.ASM_DB || 'asm_central.db', trustProxy: process.env.ASM_TRUST_PROXY === '1' });
  const port = +process.env.PORT || 8787;
  server.listen(port, () => {
    console.log('ASM central backend on :' + port);
    if (bootstrapPassword && !process.env.ASM_ADMIN_INIT_PASSWORD) console.log('Initial admin password (shown once, change it now):', bootstrapPassword);
  });
}
module.exports = { createApp, hashPw, checkPw };
