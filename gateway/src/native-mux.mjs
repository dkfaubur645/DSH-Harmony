import WebSocket from 'ws';

const streams = new Map([
  ['workspace/follow', 'workspaces'],
  ['session/searchStream', 'search'],
  ['job/list', 'jobs']
]);

// Each finite read owns its socket. Long-lived subscriptions use the live bridge.
// A consumer returns undefined until the snapshot or final batch is complete.
export async function readNativeMux({ target, socketAuthority, cookie, endpoint, args, signal, consume }) {
  signal?.throwIfAborted();
  const streamId = streams.get(endpoint);
  if (!streamId) throw Error('Unsupported native stream');
  const url = new URL('/api/remote.mux', target);
  url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
  const opening = JSON.stringify({ type: 'open', streamId, endpoint, payload: { args } });
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url, {
      headers: { Cookie: cookie, Host: socketAuthority.host, Origin: socketAuthority.origin },
      handshakeTimeout: 10000, maxPayload: 16 * 1024 * 1024, followRedirects: false
    });
    let done = false;
    const finish = (error, result) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      signal?.removeEventListener('abort', abort);
      if (error) ws.terminate();
      else ws.close();
      if (error) reject(error);
      else resolve(result);
    };
    const abort = () => finish(Error('Native stream cancelled'));
    const timer = setTimeout(() => finish(Error('Native stream timeout')), 15000);
    ws.on('error', () => finish(Error('Native stream unavailable')));
    ws.once('close', () => finish(Error('Native stream ended before result')));
    signal?.addEventListener('abort', abort, { once: true });
    if (signal?.aborted) return abort();
    ws.once('open', () => { if (!done) ws.send(opening); });
    ws.on('message', raw => {
      if (done) return;
      try {
        const frame = JSON.parse(raw.toString());
        if (frame.streamId !== undefined && frame.streamId !== streamId) return;
        if (frame.type === 'error' || frame.type === 'end') return finish(Error('Native stream incomplete'));
        if (frame.type !== 'item' || frame.streamId !== streamId) return;
        const result = consume(frame.value);
        if (result !== undefined) finish(null, result);
      } catch {
        finish(Error('Invalid native stream response'));
      }
    });
  });
}
