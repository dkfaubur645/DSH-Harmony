import { test } from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { WebSocketServer } from 'ws';
import { readNativeMux } from '../src/native-mux.mjs';

async function fixture(t, onOpen) {
  const server = new WebSocketServer({ port: 0, host: '127.0.0.1' });
  await once(server, 'listening');
  t.after(() => {
    for (const ws of server.clients) ws.terminate();
    server.close();
  });
  const target = new URL('http://127.0.0.1:' + server.address().port);
  server.on('connection', (ws, req) => {
    assert.equal(req.url, '/api/remote.mux');
    assert.equal(req.headers.host, 'app.example');
    assert.equal(req.headers.origin, 'https://app.example');
    ws.once('message', raw => onOpen(ws, JSON.parse(raw)));
  });
  return { target, socketAuthority: new URL('https://app.example'), cookie: '', args: { request: {} } };
}

test('finite mux reads only the requested stream and stops after its result', async t => {
  const done = Promise.withResolvers();
  const options = await fixture(t, (ws, frame) => {
    assert.equal(frame.endpoint, 'session/searchStream');
    assert.deepEqual(frame.payload.args, { request: {} });
    ws.once('close', done.resolve);
    for (const [id, value] of [['foreign', 10], [frame.streamId, 1], [frame.streamId, 2], [frame.streamId, 3]]) {
      ws.send(JSON.stringify({ type: 'item', streamId: id, value }));
    }
  });
  const seen = [];
  const result = await readNativeMux({ ...options, endpoint: 'session/searchStream',
    consume(value) { seen.push(value); if (value === 2) return false; } });
  assert.equal(result, false);
  await done.promise;
  assert.deepEqual(seen, [1, 2]);
});

test('finite mux abort closes an idle subscription and rejects unregistered endpoints', async t => {
  const abort = new AbortController();
  const done = Promise.withResolvers();
  const options = await fixture(t, ws => {
    ws.once('close', done.resolve);
    abort.abort();
  });
  await assert.rejects(readNativeMux({ ...options, endpoint: 'job/list', signal: abort.signal }), /cancelled/);
  await done.promise;
  await assert.rejects(readNativeMux({ ...options, endpoint: 'other' }), /Unsupported/);
});

for (const type of ['error','end','malformed']) {
  test('finite mux rejects ' + type + ' before the first complete snapshot', async t => {
    const options = await fixture(t, (ws, frame) => {
      ws.send(type === 'malformed' ? '{' : JSON.stringify({ type, streamId: frame.streamId }));
    });
    await assert.rejects(readNativeMux({ ...options, endpoint: 'job/list' }), /incomplete|Invalid/);
  });
}
