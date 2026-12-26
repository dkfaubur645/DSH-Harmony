import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { once } from 'node:events';
import WebSocket, { WebSocketServer } from 'ws';
import { PocketBridge } from '../../deploy/oidc-pocket-bridge.mjs';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { apply, inject } from '../../plugins/dsh-harmony/index.mjs';

test('DSH 0.4 routes enforce source and Peer admission, exchange asynchronously and revoke native sessions', { timeout: 20000 }, async t => {
  const temp = await mkdtemp(join(tmpdir(), 'harmony-plugin-'));
  const token = 'native-test-token-'.repeat(3);
  const signed = 'v1.' + Buffer.from(JSON.stringify({ expiresAt: Date.now() + 3600000 })).toString('base64url') + '.testsignature';
  const cookie = 'dsh-auth-test=' + signed;
  let cleanup, upstreamCalls = 0, upgrade;
  const routes = new Map();
  let lifetime = new AbortController();
  const newPeer = () => ({ principal: { kind: 'owner' }, signal: lifetime.signal });
  let peer = newPeer();
  const listeners = new Map();
  const connection = {
    admit(req) {
      assert.ok(inject.includes('connection:authentication'), 'Cordis requires the caller to inject the verifier used by admit');
      if (req.headers.origin && req.headers.origin !== origin && req.headers.origin !== local) return { rejection: 403 };
      return !peer.signal.aborted && req.headers.cookie?.split('; ').includes(cookie) ? { peer } : { rejection: 401 };
    }
  };
  const authorize = (req, route) => {
    const policy = typeof route.auth === 'function' ? route.auth(req) : route.auth;
    if (policy === 'deny' || connection.admit(req).rejection === 403) return { rejection: 403 };
    return policy === 'anonymous' ? {} : connection.admit(req);
  };
  const server = createServer(async (req, res) => {
    if (req.url.startsWith('/pocket')) {
      const route = routes.get(req.url) ?? routes.get('/pocket');
      const admission = authorize(req, route);
      if (admission.rejection) { res.writeHead(admission.rejection); res.end(); return; }
      return route.handler(req, res, admission.peer);
    }
    if (req.url.startsWith('/?token=')) {
      await new Promise(resolve => setImmediate(resolve));
      if (req.method === 'GET' && new URL(req.url, origin).searchParams.get('token') === token) {
        const proxy = req.headers.host === new URL(local).host;
        if (proxy) {
          renewals.push(req.headers.cookie);
          const payload = Buffer.from(JSON.stringify({ expiresAt: Date.now() + 600000 })).toString('base64url');
          proxyCookie = 'dsh-auth-local=v1.' + payload + '.fixture';
        }
        const sessionCookie = proxy ? proxyCookie : cookie;
        res.writeHead(303, { 'set-cookie': sessionCookie + '; Path=/; HttpOnly; SameSite=Strict' }); res.end();
      } else { res.writeHead(401); res.end(); }
      return;
    }
    const remote = req.headers.host === new URL(origin).host;
    if (req.url === '/api/session/list' && req.headers.origin === (remote ? origin : local) &&
        req.headers.cookie === (remote ? cookie : proxyCookie)) {
      upstreamCalls++;
      const chunks = []; for await (const chunk of req) chunks.push(chunk);
      const request = JSON.parse(Buffer.concat(chunks));
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ type: 'server-response', rpcId: request.rpcId, result: { ok: true, value: { items: [{ sessionId: 'real-session', running: false }] } } }));
    } else { res.writeHead(401); res.end(); }
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const local = `http://127.0.0.1:${server.address().port}`;
  const origin = `http://localhost:${server.address().port}`;
  let proxyCookie;
  const renewals = [];
  const mux = new WebSocketServer({ noServer: true });
  const muxReady = Promise.withResolvers();
  server.on('upgrade', (req, socket, head) => {
    if (req.url === '/api/remote.mux') {
      if (req.headers.origin !== origin || req.headers.host !== new URL(origin).host || req.headers.cookie !== cookie) return socket.destroy();
      return mux.handleUpgrade(req, socket, head, ws => muxReady.resolve(ws));
    }
    const admission = authorize(req, upgrade);
    if (admission.rejection) return socket.destroy();
    return upgrade.handler(req, socket, head, admission.peer);
  });
  const ctx = { connection, webServer: { protocol: 'http:', getOrigin: () => local,
    register(value) { routes.set(value.path, value); return () => routes.delete(value.path); },
    registerUpgrade(value) { upgrade = value; return () => { upgrade = null; }; } },
    emit(server, name, base, entries) {
      assert.equal(server, ctx.webServer); assert.equal(name, 'webserver/entry-url');
      entries.push({ label: 'dsh web', url: base + '?token=' + token, open: true });
    },
    on(name, fn) { listeners.set(name, fn); }, effect(factory) { cleanup = factory(); }, logger: { warn() {} } };
  const publicOrigin = 'https://gateway.example';
  const secret = 'fixture'.repeat(6);
  const env = { DSH_HARMONY_PROXY_SECRET: secret, DSH_HARMONY_PUBLIC_ORIGIN: publicOrigin, DSH_HARMONY_LAUNCH_FILE: join(temp, 'launch') };
  const original = Object.fromEntries(Object.keys(env).map(key => [key, process.env[key]]));
  Object.assign(process.env, env);
  t.after(async () => {
    for (const [key, value] of Object.entries(original)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
    await cleanup?.();
    for (const ws of mux.clients) ws.terminate();
    mux.close(); server.closeAllConnections(); await new Promise(resolve => server.close(resolve));
    await rm(temp, { recursive: true });
    assert.equal(routes.size, 0);
  });
  apply(ctx, { dataFile: join(temp, 'state.sqlite') });
  const call = (path, body, headers = {}) => fetch(origin + path, { redirect: 'manual', method: body === undefined ? 'GET' : 'POST',
    headers: { origin, 'content-type': 'application/json', ...headers }, body: body === undefined ? undefined : JSON.stringify(body) });
  const state = await (await call('/pocket/api/state')).json();
  assert.equal(state.mode, 'host'); assert.equal(state.authenticated, false);
  assert.equal((await call('/pocket/api/auth/native', { token: 'wrong-token-with-enough-characters' })).status, 401);
  assert.equal((await call('/pocket/api/auth/native', { token }, { origin: 'http://foreign.example' })).status, 403);
  assert.equal((await call('/pocket/api/native/sessions')).status, 401);
  assert.equal((await call('/pocket/api/native/sessions', undefined, { 'x-dsh-proxy-secret': 'invalid' })).status, 403);
  assert.equal(upgrade.auth({ headers: {} }), 'required');
  const login = await call('/pocket/api/auth/native', { token });
  assert.equal(login.status, 200); assert.match(login.headers.get('set-cookie'), /dsh-auth-test=/);
  peer = { ...peer, principal: { kind: 'guest' } };
  assert.equal((await call('/pocket/api/native/sessions', undefined, { cookie })).status, 401);
  peer = newPeer();
  assert.equal((await (await call('/pocket/api/state', undefined, { cookie })).json()).authenticated, true);
  const sessions = await call('/pocket/api/native/sessions', undefined, { cookie: 'dsh-auth-extra=v1.fake.fake; ' + cookie });
  assert.equal(sessions.status, 200); assert.equal((await sessions.json()).items[0].id, 'real-session'); assert.equal(upstreamCalls, 1);
  listeners.get('session/event')({ id: 'real-session' }, { type: 'turn/start', seq: 1 });
  const overview = await (await call('/pocket/api/overview', undefined, { cookie })).json();
  assert.equal(overview.running, 1);
  const ws = new WebSocket(origin.replace('http:', 'ws:') + '/pocket/native/live?sessionId=real-session', { headers: { origin, cookie } });
  const closed = once(ws, 'close');
  await Promise.all([once(ws, 'open'), muxReady.promise]);
  lifetime.abort();
  await closed;
  assert.equal((await call('/pocket/api/native/sessions', undefined, { cookie })).status, 401);
  lifetime = new AbortController();
  peer = newPeer();
  assert.equal((await call('/pocket/api/overview', undefined, { cookie })).status, 200);
  const bridge = new PocketBridge({ target: local, publicOrigin, secret, hostListener: true, idleAge: 3600000, validSession: () => true });
  t.after(() => bridge.close());
  const headers = await bridge.headers({ headers: { origin: publicOrigin } }, { id: 'fixture-session-'.repeat(2), expires: Date.now() + 3600000, seen: Date.now() });
  assert.equal((await fetch(local + '/pocket/api/native/sessions', { headers })).status, 200);
  const firstCredential = proxyCookie;
  const now = Date.now();
  const clock = t.mock.method(Date, 'now', () => now + 300000);
  assert.equal((await fetch(local + '/pocket/api/native/sessions', { headers })).status, 200);
  assert.deepEqual(renewals, [undefined], 'a long interaction must retain its Peer after four minutes');
  clock.mock.mockImplementation(() => now + 570000);
  assert.equal((await fetch(local + '/pocket/api/native/sessions', { headers })).status, 200);
  assert.equal(renewals.length, 2);
  assert.ok(renewals[1] === firstCredential && proxyCookie !== firstCredential, 'renew before expiry with the admitted session');
  clock.mock.restore();
  const logout = await call('/pocket/api/logout', {}, { cookie });
  assert.equal(logout.status, 200); assert.match(logout.headers.get('set-cookie'), /Max-Age=0/);
  assert.equal((await call('/pocket/api/native/sessions', undefined, { cookie })).status, 401);
  peer = newPeer();
  assert.equal((await call('/pocket/api/native/sessions', undefined, { cookie })).status, 401);
});

test('partial Host registration is reversible before retrying a plugin activation', async () => {
  let cleanup;
  const routes = new Set();
  const ctx = {
    webServer: {
      getOrigin: () => 'http://localhost',
      register({ path }) { routes.add(path); return () => routes.delete(path); },
      registerUpgrade() { throw Error('route already registered'); }
    },
    effect(factory) { cleanup = factory(); }
  };
  const temp = await mkdtemp(join(tmpdir(), 'harmony-retry-'));
  try {
    assert.throws(() => apply(ctx, { dataFile: join(temp, 'test.sqlite') }), /route already registered/);
    assert.equal(routes.size, 3);
    await cleanup();
    assert.equal(routes.size, 0);
  } finally { await rm(temp, { recursive: true }); }
});
