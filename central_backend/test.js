'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { createApp } = require('./server.js');

async function boot(extra = {}) {
  const outbox = [];
  const app = createApp({ adminInitPassword: 'Init-Pass-12345', googleVerifier: async (t) => {
    if (t === 'good') return { sub: 'g1', email: 'G@Example.com', email_verified: true, name: 'جوجل' };
    if (t === 'unverified') return { sub: 'g2', email: 'x@example.com', email_verified: false };
    throw new Error('bad');
  }, mailer: (to, s, b) => outbox.push({ to, s, b }), ...extra });
  await new Promise((r) => app.server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${app.server.address().port}`;
  const call = async (m, p, body, headers = {}) => {
    const r = await fetch(base + p, { method: m, headers: { 'content-type': 'application/json', ...headers }, body: body ? JSON.stringify(body) : undefined });
    const t = await r.text(); let j; try { j = JSON.parse(t); } catch { j = t; }
    return { s: r.status, j };
  };
  return { app, call, outbox, close: () => app.server.close() };
}
const reg = (c, email = 'a@x.com') => c.call('POST', '/v1/auth/register', { email, password: 'password1', name: 'علي', version: '1.0', platform: 'android' });
const adminLogin = async (c) => (await c.call('POST', '/admin/login', { password: 'Init-Pass-12345' })).j.token;

test('register/login/duplicate/weak/bad password', async () => {
  const { call, close } = await boot();
  let r = await reg({ call }); assert.equal(r.s, 201); assert.ok(r.j.token);
  assert.equal((await reg({ call })).s, 409);
  assert.equal((await call('POST', '/v1/auth/register', { email: 'b@x.com', password: '123', name: 'x' })).s, 400);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'password1' })).s, 200);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'wrong' })).s, 401);
  const me = await call('GET', '/v1/me', null, { authorization: 'Bearer ' + r.j.token });
  assert.equal(me.j.user.email, 'a@x.com'); assert.equal(me.j.user.pass_hash, undefined);
  close();
});

test('passwords are never stored in clear and never returned', async () => {
  const { call, app, close } = await boot();
  await reg({ call });
  const row = app.db.prepare('SELECT pass_hash FROM users').get();
  assert.ok(row.pass_hash.startsWith('scrypt$')); assert.ok(!row.pass_hash.includes('password1'));
  close();
});

test('login lockout after repeated failures', async () => {
  const { call, close } = await boot();
  await reg({ call });
  for (let i = 0; i < 5; i++) await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'bad' });
  const r = await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'password1' });
  assert.equal(r.s, 429); close();
});

test('google login: create, relogin without duplicate, reject unverified/bad', async () => {
  const { call, app, close } = await boot();
  const a = await call('POST', '/v1/auth/google', { id_token: 'good' }); assert.equal(a.s, 200);
  const b = await call('POST', '/v1/auth/google', { id_token: 'good' }); assert.equal(b.s, 200);
  assert.equal(app.db.prepare('SELECT COUNT(*) n FROM users').get().n, 1);
  assert.equal((await call('POST', '/v1/auth/google', { id_token: 'unverified' })).s, 401);
  assert.equal((await call('POST', '/v1/auth/google', { id_token: 'nope' })).s, 401);
  close();
});

test('forgot/reset: generic reply, code single-use, sessions revoked', async () => {
  const { call, outbox, close } = await boot();
  const r = await reg({ call });
  const a = await call('POST', '/v1/auth/forgot', { email: 'a@x.com' });
  const b = await call('POST', '/v1/auth/forgot', { email: 'nobody@x.com' });
  assert.deepEqual(a.j, b.j); assert.equal(outbox.length, 1);
  const code = /(\d{8})/.exec(outbox[0].b)[1];
  assert.equal((await call('POST', '/v1/auth/reset', { email: 'a@x.com', code: '00000000', new_password: 'newpassword1' })).s, 400);
  assert.equal((await call('POST', '/v1/auth/reset', { email: 'a@x.com', code, new_password: 'newpassword1' })).s, 200);
  assert.equal((await call('POST', '/v1/auth/reset', { email: 'a@x.com', code, new_password: 'another-pw1' })).s, 400);
  assert.equal((await call('GET', '/v1/me', null, { authorization: 'Bearer ' + r.j.token })).s, 401);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'newpassword1' })).s, 200);
  close();
});

test('admin endpoints require admin token; wrong password rejected and locked', async () => {
  const { call, close } = await boot();
  assert.equal((await call('GET', '/admin/stats')).s, 401);
  assert.equal((await call('GET', '/admin/stats', null, { 'x-admin-token': 'fake' })).s, 401);
  for (let i = 0; i < 5; i++) assert.equal((await call('POST', '/admin/login', { password: 'bad' })).s, 401);
  assert.equal((await call('POST', '/admin/login', { password: 'Init-Pass-12345' })).s, 429);
  close();
});

test('a customer session can never use admin routes', async () => {
  const { call, close } = await boot();
  const r = await reg({ call });
  assert.equal((await call('GET', '/admin/users', null, { authorization: 'Bearer ' + r.j.token, 'x-admin-token': r.j.token })).s, 401);
  close();
});

test('stats, search, suspend/reactivate, audit', async () => {
  const { call, close } = await boot();
  const u = await reg({ call }); await call('POST', '/v1/auth/google', { id_token: 'good' });
  await call('POST', '/v1/telemetry', { install_id: 'abcdef0123456789abcdef', version: '1.0', platform: 'android', consent: true });
  assert.equal((await call('POST', '/v1/telemetry', { install_id: 'abcdef0123456789abcdef', consent: false })).s, 400);
  const tok = await adminLogin({ call }); const H = { 'x-admin-token': tok };
  const st = (await call('GET', '/admin/stats', null, H)).j;
  assert.equal(st.total_accounts, 2); assert.equal(st.google, 1); assert.equal(st.email, 1); assert.equal(st.new_today, 2); assert.equal(st.anonymous_installs_opt_in, 1);
  const found = (await call('GET', '/admin/users?q=a@x', null, H)).j.items; assert.equal(found.length, 1);
  const id = found[0].id;
  assert.equal((await call('POST', `/admin/users/${id}/suspend`, {}, H)).s, 200);
  assert.equal((await call('GET', '/v1/me', null, { authorization: 'Bearer ' + u.j.token })).s, 401);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'password1' })).s, 403);
  assert.equal((await call('POST', `/admin/users/${id}/reactivate`, {}, H)).s, 200);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'a@x.com', password: 'password1' })).s, 200);
  const actions = (await call('GET', '/admin/audit', null, H)).j.items.map((x) => x.action);
  for (const a of ['admin_login', 'user_suspended', 'user_reactivated']) assert.ok(actions.includes(a), a);
  close();
});

test('admin recovery code: password + pin, single use, audited, no secret revealed', async () => {
  const { call, close } = await boot();
  await reg({ call }); const H = { 'x-admin-token': await adminLogin({ call }) };
  const id = (await call('GET', '/admin/users', null, H)).j.items[0].id;
  const pw = (await call('POST', `/admin/users/${id}/recovery-code`, { kind: 'password', verified_by: 'email' }, H)).j;
  assert.match(pw.code, /^\d{8}$/);
  assert.equal((await call('POST', '/v1/auth/reset', { email: 'a@x.com', code: pw.code, new_password: 'brand-new-pw1' })).s, 200);
  const pin = (await call('POST', `/admin/users/${id}/recovery-code`, { kind: 'pin' }, H)).j;
  assert.equal((await call('POST', '/v1/auth/reset', { email: 'a@x.com', code: pin.code, new_password: 'zzzzzzzzzz' })).s, 400); // رمز PIN لا يعيد كلمة المرور
  const ok = await call('POST', '/v1/auth/pin-recovery', { email: 'a@x.com', code: pin.code });
  assert.equal(ok.j.clear_local_pin, true);
  assert.equal((await call('POST', '/v1/auth/pin-recovery', { email: 'a@x.com', code: pin.code })).s, 400);
  const audit = (await call('GET', '/admin/audit', null, H)).j.items;
  assert.ok(audit.some((x) => x.action.startsWith('recovery_code_issued')));
  assert.ok(!JSON.stringify(audit).includes(pw.code));
  close();
});

test('notifications: broadcast + targeted', async () => {
  const { call, close } = await boot();
  const u = await reg({ call }); const v = await reg({ call }, 'b@x.com'); const H = { 'x-admin-token': await adminLogin({ call }) };
  const ids = (await call('GET', '/admin/users', null, H)).j.items; const aId = ids.find((x) => x.email === 'a@x.com').id;
  await call('POST', '/admin/notify', { title: 'للجميع', body: 'x' }, H);
  await call('POST', '/admin/notify', { title: 'لعلي فقط', user_id: aId }, H);
  const a = (await call('GET', '/v1/notifications', null, { authorization: 'Bearer ' + u.j.token })).j.items;
  const b = (await call('GET', '/v1/notifications', null, { authorization: 'Bearer ' + v.j.token })).j.items;
  assert.equal(a.length, 2); assert.equal(b.length, 1);
  assert.equal((await call('POST', '/admin/notify', { title: '' }, H)).s, 400);
  close();
});

test('admin: change password ends sessions; dev site url https only and public', async () => {
  const { call, close } = await boot();
  const H = { 'x-admin-token': await adminLogin({ call }) };
  assert.equal((await call('PUT', '/admin/config', { dev_site_url: 'http://x.com' }, H)).s, 400);
  assert.equal((await call('PUT', '/admin/config', { dev_site_url: 'https://asm.example.com' }, H)).s, 200);
  assert.equal((await call('GET', '/v1/config')).j.dev_site_url, 'https://asm.example.com');
  assert.equal((await call('POST', '/admin/change-password', { old_password: 'Init-Pass-12345', new_password: 'short' }, H)).s, 400);
  assert.equal((await call('POST', '/admin/change-password', { old_password: 'Init-Pass-12345', new_password: 'A-much-longer-pw-9' }, H)).s, 200);
  assert.equal((await call('GET', '/admin/stats', null, H)).s, 401);
  assert.equal((await call('POST', '/admin/login', { password: 'Init-Pass-12345' })).s, 401);
  assert.equal((await call('POST', '/admin/login', { password: 'A-much-longer-pw-9' })).s, 200);
  close();
});

test('admin idle timeout', async () => {
  const { call, app, close } = await boot({ adminIdleSecs: 1 });
  const tok = await adminLogin({ call }); const H = { 'x-admin-token': tok };
  assert.equal((await call('GET', '/admin/stats', null, H)).s, 200);
  app.db.prepare('UPDATE admin_sessions SET last=last-5').run();
  assert.equal((await call('GET', '/admin/stats', null, H)).s, 401);
  close();
});

test('csv export neutralises formula injection; delete account anonymises', async () => {
  const { call, close } = await boot();
  const u = await call('POST', '/v1/auth/register', { email: 'e@x.com', password: 'password1', name: '=HYPERLINK("x")' });
  const H = { 'x-admin-token': await adminLogin({ call }) };
  const csv = (await call('GET', '/admin/export/users.csv', null, H)).j;
  assert.ok(csv.includes(`"'=HYPERLINK(""x"")"`));
  assert.equal((await call('POST', '/v1/account/delete', { password: 'password1' }, { authorization: 'Bearer ' + u.j.token })).s, 200);
  assert.equal((await call('GET', '/admin/stats', null, H)).j.deleted, 1);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'e@x.com', password: 'password1' })).s, 401);
  close();
});
