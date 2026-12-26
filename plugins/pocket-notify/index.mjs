import { randomUUID } from 'node:crypto';

/** DeepSeek Harness Cordis plugin. No conversation content leaves the host. */
export const name = 'dsh-pocket-notify';
export const inject = ['sessionProjections'];

// Observe the Host waterfall without claiming answers. Only a blocking request
// needs attention. A continued question remains answerable in the transcript.
export function observeQuestions(ctx, publish) {
  const active = new Map();
  const emit = (session, approvalId, code) => {
    try { publish({ id: approvalId + ':' + code, sessionId: session.id, approvalId, code }, session); }
    catch { ctx.logger?.warn('Question notification unavailable'); }
  };
  const stop = ctx.sessionProjections?.onEventChanged((session, changes) => {
    const view = changes.find(change => change.key === 'userQuestions')?.val;
    if (!Array.isArray(view?.active)) return;
    for (const item of active.values()) {
      if (item.sessionId === session.id && item.timed &&
          !view.active.some(q => q.callId === item.callId && q.state === 'open')) item.close();
    }
  });
  ctx.on('user-questions/request', async (request, next) => {
    const session = request.agent?.session;
    if (!session || !/^[A-Za-z0-9_-]{1,160}$/.test(session.id) || request.signal?.aborted) return next();
    const callId = request.wait?.callId;
    const approvalId = 'question_' + randomUUID();
    const key = session.id + ':' + (callId ?? request.timeout?.id ?? approvalId);
    if (active.has(key)) return next();
    const close = () => {
      if (active.get(key)?.close !== close) return;
      active.delete(key);
      request.signal?.removeEventListener('abort', close);
      emit(session, approvalId, 'question.closed');
    };
    active.set(key, { sessionId: session.id, callId, timed: request.wait?.timed === true, close });
    request.signal?.addEventListener('abort', close, { once: true });
    emit(session, approvalId, 'question.open');
    let awaitingHost = false;
    try { return await next(); }
    catch (error) {
      // askTimed keeps its foreground wait alive after the waterfall runs
      // out of answerers. Its signal or projection ends that wait.
      awaitingHost = request.wait?.timed === true && error?.code === 'NO_PROVIDER';
      throw error;
    } finally {
      if (!awaitingHost) close();
    }
  }, { global: true, prepend: true });
  return () => {
    if (typeof stop === 'function') stop();
    for (const item of active.values()) item.close();
  };
}
export function routingEvent(session, event) {
  if (!/^[A-Za-z0-9_-]{1,160}$/.test(session.id)) return null;
  if (!Number.isSafeInteger(event.seq) || event.seq < 0) return null;
  let code;
  if (event.type === 'turn/start') code = 'run.started';
  else if (event.type === 'turn/end') {
    if (event.data.reason.kind === 'completed') code = 'run.completed';
    else if (event.data.reason.kind === 'error') code = 'run.failed';
    else code = 'run.stopped'; // Update state without sending a completion push.
  } else if (event.type === 'approval/asked') code = 'permission.required';
  else if (event.type === 'approval/decided') code = 'permission.resolved';
  else return null;
  const approvalId = code.startsWith('permission.') ? event.data.id : undefined;
  if (code.startsWith('permission.') && (typeof approvalId !== 'string' || !/^[A-Za-z0-9_-]{1,160}$/.test(approvalId))) return null;
  return { id: `${session.id}:${event.seq}:${code}`, sessionId: session.id, code, seq: event.seq,
    ...(approvalId === undefined ? {} : { approvalId }) };
}

export function apply(ctx, config = {}) {
  const endpoint = config.endpoint || process.env.POCKET_EVENT_ENDPOINT;
  const secret = process.env.POCKET_EVENT_SECRET;
  if (!endpoint || !secret || secret.length < 32) throw Error('Pocket notifier needs endpoint and POCKET_EVENT_SECRET');
  const url = new URL(endpoint);
  if (url.protocol !== 'https:') throw Error('Pocket notifier requires HTTPS');
  let disposed = false;
  const queue = new Map();
  const active = new Set();
  let draining = false;
  const drain = async () => {
    if (disposed || draining) return;
    draining = true;
    try {
      const blockedSessions = new Set();
      for (const [id, item] of queue) {
        if (disposed) break;
        if (blockedSessions.has(item.event.sessionId)) continue;
        if (item.expires <= Date.now()) { queue.delete(id); continue; }
        if (item.due > Date.now()) { blockedSessions.add(item.event.sessionId); continue; }
        const controller = new AbortController();
        const timeout = setTimeout(() => controller.abort(), 10000);
        active.add(controller);
        try {
          const response = await fetch(url, { method: 'POST', redirect: 'error', signal: controller.signal,
            headers: { Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' }, body: JSON.stringify(item.event) });
          if (!response.ok) throw Error('Event rejected');
          await response.body?.cancel();
          queue.delete(id);
        } catch {
          blockedSessions.add(item.event.sessionId);
          item.attempts++;
          item.due = Date.now() + Math.min(60000, 1000 * 2 ** item.attempts);
        } finally { clearTimeout(timeout); active.delete(controller); }
      }
    } finally { draining = false; }
  };
  const enqueue = value => {
    if (!value || disposed || queue.has(value.id)) return;
    if (queue.size >= 1000) { ctx.logger?.warn('Pocket notification queue full'); return; }
    queue.set(value.id, { event: value, due: Date.now(), expires: Date.now() + 3600000, attempts: 0 });
    // Never wait for the notification service on the agent event path.
    void drain();
  };
  const stopQuestions = observeQuestions(ctx, enqueue);
  ctx.on('session/event', (session, event) => {
    if (typeof session.inheritedEventCount === 'number' && event.seq < session.inheritedEventCount) return;
    enqueue(routingEvent(session, event));
  }, { global: true });
  const timer = setInterval(() => { void drain(); }, 1000);
  timer.unref();
  ctx.on('dispose', () => {
    disposed = true; clearInterval(timer);
    stopQuestions();
    for (const controller of active) controller.abort();
    queue.clear();
  });
}
