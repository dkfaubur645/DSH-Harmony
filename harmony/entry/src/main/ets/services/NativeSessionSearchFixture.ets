import { NativeSearchHit, NativeSearchPage, NativeSearchProgress, NativeSearchRequest, NativeSearchSpan }
  from './NativeSessionSearch';

export function nativeSessionSearchFixture(state: string, request: NativeSearchRequest,
  restored: boolean, first: boolean): NativeSearchPage {
  if (state === 'session-search-error' && first) throw new Error('Search unavailable');
  const page = new NativeSearchPage();
  if (state === 'session-search-unavailable') {
    page.available = false;
    return page;
  }
  if (state === 'session-search-indexing') {
    page.complete = false;
    const progress = new NativeSearchProgress();
    progress.state = 'indexing';
    page.progress = progress;
  }
  const samples: string[][] = [
    ['showcase-release', 'response', '已检查 📁 文件预览和下载，准备发布。'],
    ['showcase-notify', 'prompt', '文件下载完成后需要通知吗？'],
    ['showcase-settings', 'thinking', '考虑大文件在移动网络下的缓存策略。'],
    ['showcase-cards', 'tool-result', '文件校验完成，未发现缺失项。']
  ];
  for (const sample of samples) {
    const archived = sample[0] === 'showcase-notify' && !restored;
    const position = sample[2].indexOf(request.query);
    if (position < 0 || request.seen.includes(sample[0]) ||
      (request.archived === 'exclude' && archived) || (request.archived === 'only' && !archived)) continue;
    if (!request.expanded && page.items.length >= 2) { page.hasMore = true; break; }
    const hit = new NativeSearchHit();
    hit.sessionId = sample[0];
    hit.field = sample[1];
    hit.snippet = sample[2];
    const span = new NativeSearchSpan();
    span.start = position;
    span.end = position + request.query.length;
    hit.highlights.push(span);
    page.items.push(hit);
  }
  return page;
}
