import { NativeSession, NativeWorkspaceSnapshot, nativeRootSession } from './NativeSessionModel';
import { NativeFileSearchRun } from './NativeFileSearch';

export const nativeSearchDebounceMs: number = 150;
export const nativeSearchRetryMs: number = 2000;
export const nativeSearchRetryMaxMs: number = 30000;

export class NativeSearchCancel extends NativeFileSearchRun {}

export class NativeSearchSpan {
  start: number = 0;
  end: number = 0;
}

export class NativeSearchHit {
  sessionId: string = '';
  title: string = '';
  field: string = '';
  snippet: string = '';
  highlights: NativeSearchSpan[] = [];
}

export class NativeSearchProgress {
  state: string = '';
}

export class NativeSearchPage {
  items: NativeSearchHit[] = [];
  hasMore: boolean = false;
  complete: boolean = true;
  available: boolean = true;
  progress?: NativeSearchProgress;
}

export class NativeSearchRequest {
  query: string = '';
  archived: string = 'exclude';
  expanded: boolean = false;
  continuation: boolean = false;
  seen: string[] = [];
}

export class NativeSearchRun {
  text: string;
  marked: boolean;
  constructor(text: string, marked: boolean) { this.text = text; this.marked = marked; }
}

export class NativeSearchRow {
  id: string = '';
  title: string = '';
  archived: boolean = false;
  field: string = '';
  runs: NativeSearchRun[] = [];
}

export function nativeSearchQuery(value: string): string {
  const withoutNul = value.split('\0').join('');
  if (withoutNul.length <= 500) return withoutNul;
  let end = 500;
  const last = withoutNul.charCodeAt(end - 1);
  const next = withoutNul.charCodeAt(end);
  if (last >= 0xD800 && last <= 0xDBFF && next >= 0xDC00 && next <= 0xDFFF) end--;
  return withoutNul.slice(0, end);
}

/** A missing progress object means discovery is still in flight; only a settled state stops retries. */
export function nativeSearchShouldRetry(page: NativeSearchPage): boolean {
  return !page.complete && (page.progress === undefined || page.progress.state === 'indexing');
}

export function nativeSearchArchiveSignature(ids: string[]): string {
  return ids.slice().sort().join(',');
}

export function nativeSearchRuns(hit: NativeSearchHit): NativeSearchRun[] {
  const runs: NativeSearchRun[] = [];
  let offset = 0;
  for (const span of hit.highlights) {
    if (!Number.isSafeInteger(span.start) || !Number.isSafeInteger(span.end) ||
      span.start < offset || span.end > hit.snippet.length || span.end <= span.start) continue;
    if (offset < span.start) runs.push(new NativeSearchRun(hit.snippet.slice(offset, span.start), false));
    runs.push(new NativeSearchRun(hit.snippet.slice(span.start, span.end), true));
    offset = span.end;
  }
  if (offset < hit.snippet.length) runs.push(new NativeSearchRun(hit.snippet.slice(offset), false));
  return runs;
}

function fieldLabel(field: string): string {
  if (field === 'prompt') return '提问';
  if (field === 'response') return '回复';
  if (field === 'thinking') return '思考';
  if (field === 'tool-call') return '工具调用';
  if (field === 'tool-result') return '工具结果';
  return '标题';
}

/** Respect the current list and archive inventory, including for stale index hits. */
export function nativeSearchRows(sessions: NativeSession[], snapshot: NativeWorkspaceSnapshot,
  query: string, scope: string, hits: NativeSearchHit[]): NativeSearchRow[] {
  const needle = query.trim().toLowerCase();
  const archived = new Set<string>(snapshot.archivedSessionIds);
  const names = new Map<string, string>();
  snapshot.items.forEach(item => item.sessionIds.forEach((id: string) => { names.set(id, item.title); }));
  const candidates = new Map<string, NativeSession>();
  for (const session of sessions) {
    if (!nativeRootSession(session) || session.blank === true) continue;
    if ((scope === 'exclude' && archived.has(session.id)) || (scope === 'only' && !archived.has(session.id))) continue;
    candidates.set(session.id, session);
  }
  const rows: NativeSearchRow[] = [];
  for (const hit of hits) {
    const session = candidates.get(hit.sessionId);
    if (!session) continue;
    const row = new NativeSearchRow();
    row.id = session.id;
    row.title = (session.titleKnown ? session.title : hit.title || session.title) || '未命名会话';
    row.archived = archived.has(session.id);
    row.field = fieldLabel(hit.field);
    row.runs = nativeSearchRuns(hit);
    rows.push(row);
    candidates.delete(session.id);
  }
  candidates.forEach((session: NativeSession): void => {
    const workspace = names.get(session.id) || '';
    if (!(session.title + ' ' + session.id + ' ' + workspace + ' ' + (session.cwd || '')).toLowerCase().includes(needle)) return;
    const row = new NativeSearchRow();
    row.id = session.id;
    row.title = session.title || '未命名会话';
    row.archived = archived.has(session.id);
    row.field = workspace || '本地匹配';
    rows.push(row);
  });
  return rows;
}

export function nativeSearchStatus(page: NativeSearchPage): string {
  if (!page.available) return '正文索引不可用';
  if (page.complete) return '';
  if (page.progress?.state === 'indexing') return '索引构建中';
  if (page.progress?.state === 'failed') return '索引构建失败';
  return '部分会话尚未收录';
}

export class NativeSearchWindow {
  hits: NativeSearchHit[] = [];
  current: NativeSearchCancel = new NativeSearchCancel();
  private before: NativeSearchHit[] = [];
  private acceptedBefore: NativeSearchHit[] = [];
  private expanded: boolean = false;
  begin(query: string, scope: string, more: boolean, refresh: boolean): NativeSearchRequest {
    this.current.cancel();
    this.current = new NativeSearchCancel();
    const request = new NativeSearchRequest();
    request.query = nativeSearchQuery(query).trim();
    request.archived = scope;
    if (!more && !refresh) {
      this.hits = [];
      this.before = [];
      this.expanded = false;
    }
    if (more) {
      // Everything already shown becomes the confirmed prefix for the next window.
      this.before = this.hits.slice();
      this.expanded = true;
    }
    request.expanded = this.expanded;
    request.continuation = more || refresh;
    if (this.expanded) {
      request.seen = this.before.map((item: NativeSearchHit) => item.sessionId);
    }
    this.acceptedBefore = this.before.slice();
    return request;
  }
  accept(cancel: NativeSearchCancel, page: NativeSearchPage): boolean {
    if (cancel.cancelled || this.current !== cancel) return false;
    const merged = new Map<string, NativeSearchHit>();
    if (this.expanded) {
      this.acceptedBefore.forEach((item: NativeSearchHit) => { merged.set(item.sessionId, item); });
    }
    if (page.available) page.items.forEach((item: NativeSearchHit) => { merged.set(item.sessionId, item); });
    this.hits = Array.from(merged.values());
    return true;
  }
}
