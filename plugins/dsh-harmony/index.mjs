import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import http from 'node:http';
import https from 'node:https';
import { AsyncLocalStorage } from 'node:async_hooks';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { resolve } from 'node:path';
import { homedir } from 'node:os';
import { writeFileSync, chmodSync, renameSync } from 'node:fs';
import { createRequire } from 'node:module';
import { createApp } from '../../gateway/src/app.mjs';
import { openStore } from '../../gateway/src/store.mjs';
import { createPushSender, flushJobs } from '../../gateway/src/push.mjs';
import { observeQuestions, routingEvent } from '../pocket-notify/index.mjs';

export const name = 'dsh-harmony';
// Cordis runs connection.admit in the caller's scope, including its verifier.
export const inject = ['webServer', 'connection', 'connection:authentication', 'sessionProjections'];
const pluginVersion = createRequire(import.meta.url)('./package.json').version;

// A Peer is transport-scoped and may change on reconnect. Only use a cookie as
// the durable session key if it independently admits the very same owner Peer.
export function hostIdentity(connection, req, peer) {
  if (peer?.principal?.kind !== 'owner' || peer.signal.aborted) return { rejection: 401 };
  for (const item of (req.headers.cookie || '').split(';').slice(0, 32)) {
    const cookie = item.trim();
    if (!/^dsh-auth-[A-Za-z0-9_-]+=v1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(cookie)) continue;
    const headers = { host: req.headers.host, origin: req.headers.origin, cookie };
    if (connection.admit({ headers, socket: req.socket, method: req.method, url: req.url }).peer !== peer) continue;
    try {
      const value = cookie.slice(cookie.indexOf('=') + 1);
      const payload = JSON.parse(Buffer.from(value.split('.')[1], 'base64url').toString());
      if (Number.isSafeInteger(payload.expiresAt) && payload.expiresAt > Date.now()) return {
        owner: createHash('sha256').update('host:' + cookie).digest('hex'), expires: payload.expiresAt, cookie
      };
    } catch {}
  }
  return { rejection: 401 };
}

function launchUrl(ctx, upstream) {
  const entries = [];
  ctx.emit(ctx.webServer, 'webserver/entry-url', upstream + '/', entries);
  for (const entry of entries) {
    const url = new URL(entry.url);
    if (url.origin === upstream && url.pathname === '/' && url.searchParams.get('token')) return url;
  }
  throw Error('Harness token authentication unavailable');
}

// Always dial the configured listener. Its token provider binds the browser
// credential to the original, already trusted Host, not the loopback address.
function exchangeCookie(target, host, renewal) {
  return new Promise((resolveCookie, reject) => {
    const client = target.protocol === 'https:' ? https : http;
    const headers = renewal ? { host, cookie: renewal } : { host };
    const request = client.get(target, { headers, signal: AbortSignal.timeout(8000) }, response => {
      response.resume();
      const cookie = response.headers['set-cookie']?.find(value => /^dsh-auth-[A-Za-z0-9_-]+=v1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+;/.test(value));
      if (response.statusCode === 401) return resolveCookie(null);
      if (response.statusCode !== 303 || !cookie) return reject(Error('Harness authentication unavailable'));
      resolveCookie(cookie);
    });
    request.on('error', reject);
  });
}

// fetch overrides Host. For a remote phone preserve the admitted authority
// while still sending all traffic to the fixed local listener, with no redirects.
function localFetch(upstream, origin) {
  const host = new URL(origin).host;
  const client = upstream.startsWith('https:') ? https : http;
  return (url, { method, headers, body, signal }) => new Promise((resolveResponse, reject) => {
    if (url.origin !== upstream) throw Error('Invalid Harness target');
    const request = client.request(url, { method, headers: { ...headers, Host: host, Origin: origin }, signal }, response => {
      const status = response.statusCode;
      if (status >= 300 && status < 400) {
        response.resume();
        reject(Error('Unexpected Harness redirect'));
        return;
      }
      const empty = method === 'HEAD' || [204, 205, 304].includes(status);
      if (empty) response.resume();
      try {
        resolveResponse(new Response(empty ? null : Readable.toWeb(response), { status, headers: response.headers }));
      } catch (error) { response.destroy(); reject(error); }
    });
    request.on('error', reject);
    if (body instanceof ReadableStream) pipeline(body, request).catch(reject);
    else request.end(body);
  });
}

export function apply(ctx, options = {}) {
  const upstream = ctx.webServer.getOrigin();
  if (process.env.DSH_HARMONY_LAUNCH_FILE) {
    const path = process.env.DSH_HARMONY_LAUNCH_FILE;
    const temp = path + '.new-' + process.pid;
    writeFileSync(temp, launchUrl(ctx, upstream).href + '\n', { mode: 0o600 });
    chmodSync(temp, 0o640); renameSync(temp, path);
  }
  const send = createPushSender(options.serviceAccount || process.env.HUAWEI_SERVICE_ACCOUNT, process.env.HUAWEI_CATEGORY || 'MARKETING', process.env.HUAWEI_TEST_MESSAGE !== 'false');
  const db = openStore(resolve(options.dataFile || resolve(process.env.DSH_HOME || resolve(homedir(), '.dsh'), 'harmony.sqlite')));
  const apps = new Map();
  // Cordis also disposes a failed activation. Register rollback before the
  // first route so a partial load cannot occupy a path on the next retry.
  let disposeLogin, disposeState, disposeRoute, disposeUpgrade, stopQuestions, timer;
  let flushing = false, disposed = false;
  ctx.effect(() => async () => {
    disposed = true;
    clearInterval(timer);
    disposeLogin?.(); disposeState?.(); disposeRoute?.(); disposeUpgrade?.();
    stopQuestions?.();
    for (const app of apps.values()) app.close();
    while (flushing) await new Promise(resolve => setTimeout(resolve, 25));
    db.close();
  });
  const eventSecret = randomBytes(48).toString('base64url');
  let credential, credentialUntil = 0, exchange;
  const proxyCookie = async () => {
    if (credential && credentialUntil > Date.now() + 60000) return credential;
    if (exchange) return exchange;
    const target = launchUrl(ctx, upstream);
    // DSH binds $events/result to the Peer that opened the live stream.
    // Present the previous session at renewal so Token keeps its login nonce.
    exchange = exchangeCookie(target, target.host, credential).then(cookie => {
      if (!cookie) throw Error('Harness authentication unavailable');
      const next = cookie.split(';')[0];
      const { expiresAt } = JSON.parse(Buffer.from(next.split('.')[1], 'base64url').toString());
      if (!Number.isSafeInteger(expiresAt) || expiresAt <= Date.now()) throw Error('Harness session expired');
      credential = next; credentialUntil = expiresAt;
      return credential;
    }).finally(() => { exchange = null; });
    return exchange;
  };
  const context = new AsyncLocalStorage();
  const hostCookie = () => {
    const value = context.getStore();
    if (!value?.cookie || value.signal.aborted || value.expires <= Date.now()) throw Error('Session expired');
    return value.cookie;
  };
  // Apps are pinned per trust: only requests that already passed the trust fence
  // may create one, and the event-recording owner app is never evicted.
  const pinned = new Set();
  const appFor = (origin, mode) => {
    const key = mode + ':' + origin;
    if (apps.has(key)) {
      const cached = apps.get(key);
      apps.delete(key); apps.set(key, cached);
      return cached;
    }
    if (apps.size >= 32) {
      for (const [oldestKey, oldest] of apps) {
        if (pinned.has(oldestKey)) continue;
        apps.delete(oldestKey); oldest.close(); break;
      }
    }
    const app = createApp({ db, origin, upstream, upstreamCookie: mode === 'proxy' ? proxyCookie : hostCookie, mode, eventSecret,
      upstreamFetch: mode === 'host' && upstream !== origin ? localFetch(upstream, origin) : undefined,
      pushConfigured: !!send, pluginVersion, proxySecret: process.env.DSH_HARMONY_PROXY_SECRET,
      authOrigin: process.env.DSH_HARMONY_AUTH_ORIGIN || '', hostAuthenticate: () => context.getStore() });
    apps.set(key, app);
    return app;
  };
  const loopbackPeer = address => ['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(address);
  const proxySecretValid = req => loopbackPeer(req.socket?.remoteAddress) &&
    process.env.DSH_HARMONY_PROXY_SECRET?.length >= 32 &&
    Buffer.from(String(req.headers['x-dsh-proxy-secret'] || '')).length === Buffer.from(process.env.DSH_HARMONY_PROXY_SECRET).length &&
    timingSafeEqual(Buffer.from(String(req.headers['x-dsh-proxy-secret'] || '')), Buffer.from(process.env.DSH_HARMONY_PROXY_SECRET));
  // Anonymous still enforces the Host's source policy. The proxy also checks
  // its loopback secret and the attested session in the gateway.
  const policy = req => req.headers['x-dsh-proxy-secret'] !== undefined
    ? (proxySecretValid(req) ? 'anonymous' : 'deny') : 'required';
  const originFor = req => {
    const origin = req.headers.origin || `${ctx.webServer.protocol}//${req.headers.host}`;
    const url = new URL(origin);
    if (!['http:', 'https:'].includes(url.protocol) || url.origin !== origin || url.host !== req.headers.host) throw Error('Untrusted origin');
    return origin;
  };
  let loginBucket = 0, loginCount = 0;
  const login = async (req, res) => {
    const bucket = Math.floor(Date.now() / 60000);
    if (bucket !== loginBucket) { loginBucket = bucket; loginCount = 0; }
    if (++loginCount > 30) { res.writeHead(429); res.end(); return; }
    const chunks = []; let size = 0;
    for await (const chunk of req) { size += chunk.length; if (size > 4096) { res.writeHead(413); res.end(); return; } chunks.push(chunk); }
    const { token } = JSON.parse(Buffer.concat(chunks).toString());
    if (typeof token !== 'string' || !/^[A-Za-z0-9_-]{16,2048}$/.test(token)) { res.writeHead(401); res.end(); return; }
    const target = new URL('/', upstream);
    target.searchParams.set('token', token);
    let cookie;
    try { cookie = await exchangeCookie(target, req.headers.host); }
    catch { res.writeHead(503); res.end(); return; }
    if (!cookie) { res.writeHead(401); res.end(); return; }
    res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store', 'set-cookie': cookie });
    res.end(JSON.stringify({ ok: true }));
  };
  disposeLogin = ctx.webServer.register({ kind: 'exact', path: '/pocket/api/auth/native', auth: 'anonymous', handler: async (req, res) => {
    try {
      if (req.method !== 'POST' || !req.headers.origin || req.headers['x-dsh-proxy-secret'] !== undefined) {
        res.writeHead(403); res.end(); return;
      }
      originFor(req);
      await login(req, res);
    } catch { res.writeHead(400); res.end(); }
  } });
  const dispatch = (req, resource, peer, discovery, run) => {
    if (req.headers['x-dsh-proxy-secret'] !== undefined) {
      if (!proxySecretValid(req)) throw Error('Untrusted proxy');
      const origin = process.env.DSH_HARMONY_PUBLIC_ORIGIN;
      if (req.headers['x-dsh-public-origin'] === origin && origin) {
        req.headers.host = new URL(origin).host;
        req.headers.origin = origin;
      }
      return run(appFor(origin, 'proxy'));
    }
    const origin = originFor(req);
    const identity = hostIdentity(ctx.connection, req, peer);
    if (identity.rejection && !discovery) {
      if (resource.writeHead) { resource.writeHead(401); resource.end(); }
      else resource.destroy();
      return;
    }
    if (!identity.rejection) {
      identity.signal = peer.signal;
      const abort = () => resource.destroy();
      peer.signal.addEventListener('abort', abort, { once: true });
      resource.once('close', () => peer.signal.removeEventListener('abort', abort));
    }
    return context.run(identity, () => run(appFor(origin, 'host')));
  };
  const handle = (req, res, peer, discovery = false) => {
    try { dispatch(req, res, peer, discovery, app => app.app(req, res)); }
    catch { if (!res.headersSent) { res.writeHead(400); res.end('Connection unavailable'); } else res.destroy(); }
  };
  disposeState = ctx.webServer.register({ kind: 'exact', path: '/pocket/api/state', auth: 'anonymous', handler: (req, res) => {
    if (req.method !== 'GET') { res.writeHead(405); res.end(); return; }
    const admission = req.headers.cookie && !req.headers['x-dsh-proxy-secret'] ? ctx.connection.admit(req) : undefined;
    if (admission?.rejection && admission.rejection !== 401) { res.writeHead(admission.rejection); res.end(); return; }
    handle(req, res, admission?.peer, true);
  } });
  disposeRoute = ctx.webServer.register({ kind: 'prefix', path: '/pocket', auth: policy, handler: handle });
  disposeUpgrade = ctx.webServer.registerUpgrade({ path: '/pocket/native/live', auth: policy, handler: async (req, socket, head, peer) => {
    try { await dispatch(req, socket, peer, false, app => app.upgrade(req, socket, head)); }
    catch { socket.destroy(); }
  } });
  // State and notifications stay in this plugin process; no relay is required.
  const owner = appFor(upstream, 'host');
  pinned.add('host:' + upstream);
  // A prior plugin instance cannot still own a live answerer waterfall.
  for (const row of db.prepare("SELECT session,approval FROM pending_actions WHERE approval GLOB 'question_*'").all()) {
    owner.recordEvent({ id: row.approval + ':question.closed', sessionId: row.session,
      approvalId: row.approval, code: 'question.closed' });
  }
  const publish = (value, session) => {
    let title = '';
    try { title = ctx.sessionProjections?.getProjections(session, ['title'])?.values.title ?? ''; } catch {}
    try { owner.recordEvent({ ...value, title }); }
    catch { ctx.logger?.warn('Harmony event queue unavailable'); }
  };
  stopQuestions = observeQuestions(ctx, publish);
  ctx.on('session/event', (session, event) => {
    const value = routingEvent(session, event);
    if (value && !(typeof session.inheritedEventCount === 'number' && event.seq < session.inheritedEventCount)) {
      publish(value, session);
    }
  }, { global: true });
  timer = setInterval(async () => {
    if (flushing || disposed) return;
    flushing = true;
    try { owner.cleanup(); await flushJobs(db, send); }
    catch { ctx.logger?.warn('Harmony notification queue unavailable'); }
    finally { flushing = false; }
  }, 5000);
  timer.unref();
}
