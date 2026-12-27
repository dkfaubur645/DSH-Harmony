import { normalizeProjectionTitle, sessionIdValid } from './native-protocol.mjs';

const fields = new Set(['title', 'prompt', 'response', 'thinking', 'tool-call', 'tool-result']);
const scopes = new Set(['exclude', 'include', 'only']);
const inputFields = new Set(['query', 'archived', 'expanded', 'continuation', 'seen']);

export function sessionSearchRequest(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body) ||
      Object.keys(body).some(key => !inputFields.has(key)) ||
      typeof body.query !== 'string') return null;
  const query = body.query.trim();
  if (!query || query.length > 500 || query.includes('\0') ||
      (body.archived !== undefined && !scopes.has(body.archived)) ||
      (body.expanded !== undefined && typeof body.expanded !== 'boolean') ||
      (body.continuation !== undefined && typeof body.continuation !== 'boolean') ||
      (body.seen !== undefined && (!Array.isArray(body.seen) || body.seen.length > 4096 ||
        !body.seen.every(sessionIdValid)))) return null;
  return {
    query, archived: body.archived ?? 'exclude',
    ...(body.expanded ? { expanded: true } : {}),
    ...(body.continuation ? { continuation: true } : {}),
    ...(body.seen?.length ? { seen: [...new Set(body.seen)] } : {})
  };
}

function searchHit(item) {
  if (!sessionIdValid(item?.sessionId) || !fields.has(item.field) ||
      typeof item.snippet !== 'string' || item.snippet.length > 8192 ||
      !Array.isArray(item.highlights) || item.highlights.length > item.snippet.length) {
    throw Error('Invalid search match');
  }
  let previous = 0;
  const highlights = item.highlights.map(({ start, end }) => {
    if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) ||
        start < previous || end <= start || end > item.snippet.length) throw Error('Invalid search highlight');
    previous = end;
    return { start, end };
  });
  return {
    sessionId: item.sessionId, field: item.field, snippet: item.snippet, highlights,
    ...(typeof item.title === 'string' ? { title: normalizeProjectionTitle(item.title) } : {})
  };
}

/** One bounded Host result window. Do not retain transcript excerpts between requests. */
export function sessionSearchWindow(request) {
  const seen = new Set(request.seen);
  const items = [];
  let bytes = 0;
  let truncated = false;
  return frame => {
    if (frame?.type === 'matches' && Array.isArray(frame.items)) {
      for (const raw of frame.items) {
        if (seen.has(raw?.sessionId)) continue;
        if (truncated || items.length >= (request.expanded ? 100 : 20)) { truncated = true; break; }
        const item = searchHit(raw);
        bytes += Buffer.byteLength(JSON.stringify(item));
        if (bytes > 1024 * 1024) { truncated = true; break; }
        items.push(item);
        seen.add(item.sessionId);
      }
      return undefined;
    }
    if (frame?.type !== 'done' || typeof frame.available !== 'boolean' ||
        typeof frame.complete !== 'boolean' || typeof frame.hasMore !== 'boolean') {
      throw Error('Invalid search result');
    }
    const state = frame.progress?.state;
    return {
      items: frame.available ? items : [], available: frame.available, complete: frame.complete,
      hasMore: frame.available && items.length > 0 && (frame.hasMore || truncated),
      ...(['indexing', 'settled', 'failed'].includes(state) ? { progress: { state } } : {})
    };
  };
}
