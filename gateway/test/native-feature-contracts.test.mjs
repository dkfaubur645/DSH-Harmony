import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';
import { fileSearchRequest, fileSearchResult } from '../src/native-file-search.mjs';
import { sessionSearchRequest, sessionSearchWindow } from '../src/native-session-search.mjs';

const services = new URL('../../harmony/entry/src/main/ets/services/', import.meta.url);

function load(name, kits = {}) {
  const source = readFileSync(new URL(name + '.ets', services), 'utf8');
  const output = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  });
  const module = { exports: {} };
  vm.runInNewContext(output.outputText, {
    module, exports: module.exports, require: id => {
      if (id in kits) return kits[id];
      if (id.startsWith('./') && existsSync(new URL(id.slice(2) + '.ets', services))) {
        return load(id.slice(2), kits);
      }
      throw Error('Unexpected dependency: ' + id);
    }
  });
  return module.exports;
}

test('file search preserves literal POSIX names and rejects traversal without losing valid rows', () => {
  assert.equal(fileSearchRequest(null), null);
  assert.equal(fileSearchRequest([]), null);
  const request = fileSearchRequest({ query: ' docs ' });
  assert.equal(request.query, 'docs');
  assert.ok(request.excludedPaths.includes('dist'));
  assert.deepEqual(fileSearchRequest({ query: 'docs', useDefaultExclusions: false }).excludedPaths, []);
  const root = '/workspace/project';
  const value = fileSearchResult({
    truncated: false, incomplete: false,
    matches: [
      { path: 'docs/a\\b.txt', type: 'file' },
      { path: 'C:notes', type: 'file' },
      { path: 'docs/a\\b.txt', type: 'file' }
    ]
  }, root);
  assert.deepEqual(value.matches, [
    { path: 'docs/a\\b.txt', type: 'file' },
    { path: 'C:notes', type: 'file' }
  ]);
  for (const path of ['../outside', '/absolute', 'docs//name', 'docs/./name', '.', '', 'a\0b']) {
    assert.throws(() => fileSearchResult({ matches: [{ path, type: 'file' }],
      truncated: false, incomplete: false }, root), /Invalid file search match/);
  }
});

test('ArkUI file search validation keeps POSIX names and rejects malformed mixed responses', () => {
  const { nativeFileSearchResult } = load('NativeFileSearch');
  const value = nativeFileSearchResult(JSON.stringify({ truncated: false, incomplete: false,
    matches: [{ path: 'a\\b.txt', type: 'file' }, { path: 'C:notes', type: 'directory' }] }));
  assert.deepEqual(Array.from(value.matches, row => row.path), ['a\\b.txt', 'C:notes']);
  assert.throws(() => nativeFileSearchResult('null'), /Invalid search response/);
  assert.throws(() => nativeFileSearchResult(JSON.stringify({ truncated: false, incomplete: false,
    matches: [{ path: '../outside', type: 'file' }] })), /Invalid search match/);
});

test('file search fixtures keep toggled hidden, ignored and default-excluded rows in the query scope', () => {
  const models = load('NativeFileSearch');
  const fixtures = load('NativeFileSearchFixture', { './NativeFileSearch': models });
  const input = fixtures.nativeFileSearchFixtureInput('file-search');
  const paths = value => Array.from(value.matches, row => row.path);
  assert.doesNotMatch(paths(fixtures.nativeFileSearchFixture(input)).join('\n'), /\.draft|generated|dist\//);
  input.includeHidden = true;
  assert.ok(paths(fixtures.nativeFileSearchFixture(input)).includes('docs/.draft.md'));
  input.respectGitignore = false;
  assert.ok(paths(fixtures.nativeFileSearchFixture(input)).includes('docs/generated.md'));
  input.useDefaultExclusions = false;
  assert.ok(paths(fixtures.nativeFileSearchFixture(input)).includes('docs/dist/bundle.js'));
});

test('file search filter chips render reactive toggle state directly in the component build', () => {
  const source = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/components/NativeFileSearchPanel.ets',
    import.meta.url), 'utf8');
  assert.doesNotMatch(source, /@Builder[\s\S]{0,160}private filterChip\([^)]*boolean/);
  for (const [state, label, id] of [
    ['hidden', '包含隐藏文件', 'file-search-hidden'],
    ['ignore', '遵守忽略规则', 'file-search-ignore'],
    ['exclusions', '默认排除规则', 'file-search-exclusions']
  ]) {
    assert.match(source,
      new RegExp(`Button\\(\\(this\\.${state} \\? '✓ ' : ''\\) \\+ '${label}'`));
    assert.match(source,
      new RegExp(`accessibilityText\\('${label}' \\+ \\(this\\.${state} \\? '，已开启' : '，已关闭'\\)\\)\\.id\\('${id}'\\)`));
    assert.match(source,
      new RegExp(`\\.onClick\\(\\(\\): void => \\{ this\\.${state} = !this\\.${state}; this\\.submit\\(\\); \\}\\)`));
  }
});

test('session search request and stream enforces bounds, deduplicates and reports index status', () => {
  assert.equal(sessionSearchRequest(null), null);
  assert.equal(sessionSearchRequest({ query: 'ok', method: 'write' }), null);
  assert.equal(sessionSearchRequest({ query: ' ' + 'x'.repeat(500) + ' ' }).query, 'x'.repeat(500));
  assert.equal(sessionSearchRequest({ query: ' ' }), null);
  assert.equal(sessionSearchRequest({ query: 'ok', archived: 'all' }), null);
  assert.equal(sessionSearchRequest({ query: 'ok', seen: ['../bad'] }), null);
  const request = sessionSearchRequest({ query: ' file ', archived: 'include', seen: ['s0', 's0'] });
  assert.deepEqual(request, { query: 'file', archived: 'include', seen: ['s0'] });
  const item = id => ({ sessionId: id, title: 'Title', field: 'response', snippet: 'a file',
    highlights: [{ start: 2, end: 6 }] });
  const consume = sessionSearchWindow({ expanded: false, seen: ['s0'] });
  assert.equal(consume({ type: 'matches', items: [item('s0'), item('s1')] }), undefined);
  const page = consume({ type: 'done', available: true, complete: true, hasMore: true });
  assert.deepEqual(page.items.map(row => row.sessionId), ['s1']);
  assert.equal(page.hasMore, true);
  assert.equal(page.complete, true);
  assert.deepEqual(consume({ type: 'done', available: false, complete: false, hasMore: false,
    progress: { state: 'indexing' } }), { items: [], available: false, complete: false, hasMore: false,
    progress: { state: 'indexing' } });
});

test('ArkUI session search sanitizes at the UTF-16 boundary and keeps expanded pages on refresh', () => {
  class Run {
    cancelled = false;
    cancel() { this.cancelled = true; }
  }
  const { NativeSearchWindow, nativeSearchArchiveSignature, nativeSearchQuery, nativeSearchShouldRetry } =
    load('NativeSessionSearch', {
      './NativeFileSearch': { NativeFileSearchRun: Run },
      './NativeSessionModel': { NativeSession: class {}, NativeWorkspaceSnapshot: class {}, nativeRootSession: () => true }
    });
  assert.equal(nativeSearchQuery('a\0b'), 'ab');
  assert.equal(nativeSearchQuery('a\uD83D'), 'a\uD83D');
  const pair = 'x'.repeat(499) + '\uD83D\uDE00';
  assert.equal(nativeSearchQuery(pair), 'x'.repeat(499));
  assert.equal(nativeSearchArchiveSignature(['b', 'a']), nativeSearchArchiveSignature(['a', 'b']));
  assert.equal(nativeSearchShouldRetry({ complete: false, progress: undefined }), true);
  assert.equal(nativeSearchShouldRetry({ complete: false, progress: { state: 'indexing' } }), true);
  assert.equal(nativeSearchShouldRetry({ complete: false, progress: { state: 'failed' } }), false);
  assert.equal(nativeSearchShouldRetry({ complete: false, progress: { state: 'settled' } }), false);
  assert.equal(nativeSearchShouldRetry({ complete: true, progress: undefined }), false);

  const hit = id => ({ sessionId: id, title: '', field: 'response', snippet: id,
    highlights: [{ start: 0, end: id.length }] });
  const page = items => ({ items, available: true, complete: true, hasMore: true });
  const window = new NativeSearchWindow();
  let request = window.begin('needle', 'exclude', false, false);
  assert.equal(request.expanded, false);
  window.accept(window.current, page(Array.from({ length: 20 }, (_, i) => hit('a' + i))));
  request = window.begin('needle', 'exclude', true, false);
  assert.equal(request.expanded, true);
  assert.equal(request.continuation, true);
  assert.equal(request.seen.length, 20);
  window.accept(window.current, page(Array.from({ length: 20 }, (_, i) => hit('b' + i))));
  assert.equal(window.hits.length, 40);
  request = window.begin('needle', 'exclude', false, true);
  assert.equal(request.expanded, true);
  assert.deepEqual(Array.from(request.seen), Array.from(window.hits.slice(0, 20), item => item.sessionId));
  window.accept(window.current, page(Array.from({ length: 20 }, (_, i) => hit('c' + i))));
  assert.deepEqual(Array.from(window.hits, item => item.sessionId),
    Array.from({ length: 20 }, (_, i) => 'a' + i).concat(Array.from({ length: 20 }, (_, i) => 'c' + i)));
  request = window.begin('needle', 'exclude', true, false);
  assert.deepEqual(Array.from(request.seen), Array.from(window.hits, item => item.sessionId));
  window.accept(window.current, page(Array.from({ length: 20 }, (_, i) => hit('d' + i))));
  assert.equal(window.hits.length, 60);
  request = window.begin('needle', 'exclude', false, true);
  assert.deepEqual(Array.from(request.seen), Array.from(window.hits.slice(0, 40), item => item.sessionId));
  window.accept(window.current, page(Array.from({ length: 20 }, (_, i) => hit('e' + i))));
  assert.deepEqual(Array.from(window.hits.slice(-20), item => item.sessionId),
    Array.from({ length: 20 }, (_, i) => 'e' + i));
  const stale = window.current;
  window.begin('other', 'exclude', false, false);
  assert.equal(window.accept(stale, page([hit('stale')])), false);
});

test('session search caps a single response window and rejects invalid UTF-16 spans', () => {
  const matches = Array.from({ length: 25 }, (_, index) => ({
    sessionId: 'session-' + index, title: 'Title', field: 'title', snippet: 'needle',
    highlights: [{ start: 0, end: 6 }]
  }));
  const consume = sessionSearchWindow({ expanded: false, seen: [] });
  consume({ type: 'matches', items: matches });
  const page = consume({ type: 'done', available: true, complete: true, hasMore: false });
  assert.equal(page.items.length, 20);
  assert.equal(page.hasMore, true);
  assert.throws(() => sessionSearchWindow({ expanded: false, seen: [] })({
    type: 'matches', items: [{ ...matches[0], highlights: [{ start: 4, end: 2 }] }]
  }), /Invalid search highlight/);
});

test('ArkUI job snapshot rejects malformed rows consumed by the native viewer', () => {
  const { nativeJobSnapshot } = load('NativeJobs');
  const row = { id: 'bash-1', kind: 'bash', label: 'check', description: '', unowned: false,
    status: 'running', progress: '', detail: '', startedAt: 1, totalBytes: 1, earliestBytes: 0 };
  assert.equal(nativeJobSnapshot(JSON.stringify({ jobs: [row], truncated: false })).jobs.length, 1);
  for (const invalid of [
    { jobs: [row] },
    { jobs: [null], truncated: false },
    { jobs: [{ ...row, status: 'mystery' }], truncated: false },
    { jobs: [{ ...row, totalBytes: -1 }], truncated: false },
    { jobs: [{ ...row, earliestBytes: 2 }], truncated: false },
    { jobs: [row, row], truncated: false }
  ]) {
    assert.throws(() => nativeJobSnapshot(JSON.stringify(invalid)), /Invalid job/);
  }
});
