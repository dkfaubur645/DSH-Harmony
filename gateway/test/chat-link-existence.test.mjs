import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import ts from 'typescript';

const services = new URL('../../harmony/entry/src/main/ets/services/', import.meta.url);

function load(name, kits = {}) {
  const source = readFileSync(new URL(name + '.ets', services), 'utf8');
  const output = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  });
  const module = { exports: {} };
  vm.runInNewContext(output.outputText, {
    module,
    exports: module.exports,
    require: id => {
      if (!(id in kits) && id.startsWith('./') && existsSync(new URL(id.slice(2) + '.ets', services))) {
        return load(id.slice(2), kits);
      }
      if (!(id in kits)) throw Error('Unexpected dependency: ' + id);
      return kits[id];
    }
  });
  return module.exports;
}

test('DSH file links preserve target session, execution host and once-decoded absolute paths', () => {
  const { nativeResourceAddress, nativeWorkspacePath, nativeDirectoryOf } = load('NativeLinkResolver');
  assert.deepEqual({ ...nativeResourceAddress(
    'dsh-resource://file/session/s%2D2//docs/a%3F%23%2520.md?view=1&host=build%20agent#L3') },
    { sessionId: 's-2', path: '/docs/a?#%20.md', hostId: 'build agent' });
  assert.deepEqual({ ...nativeResourceAddress('dsh-resource://file/session/s/C:/docs/a.md#notes?host=b') },
    { sessionId: 's', path: 'C:/docs/a.md', hostId: '' });
  for (const invalid of ['s//x?host=%xx', 's/%xx', 's', '/x', 's//x?host=%00']) {
    assert.equal(nativeResourceAddress('dsh-resource://file/session/' + invalid), null);
  }
  assert.equal(nativeWorkspacePath('C:\\root', 'src/nested'), 'C:/root/src/nested');
  assert.equal(nativeWorkspacePath('/root', '/other/root/file'), '/other/root/file');
  assert.equal(nativeWorkspacePath('/root', './a%20b'), '/root/a%20b');
  assert.equal(nativeWorkspacePath('/root', 'docs/a\\b.txt'), '/root/docs/a\\b.txt');
  assert.equal(nativeWorkspacePath('/root', 'C:notes'), '/root/C:notes');
  assert.equal(nativeWorkspacePath('/', 'x'), '/x');
  assert.equal(nativeWorkspacePath('//server/share', '.'), '//server/share');
  assert.equal(nativeDirectoryOf('C:/readme.txt'), 'C:/');
  assert.equal(nativeDirectoryOf('/readme.txt'), '/');
  assert.equal(nativeDirectoryOf('/project/nested/readme.txt'), '/project/nested');
  const absolute = 'dsh-resource://file/absolute/';
  assert.equal(nativeResourceAddress(absolute + 'docs/a%3F.md?foo=1').path, '/docs/a?.md');
  assert.equal(nativeResourceAddress(absolute + 'C:/a%20b.md').path, 'C:/a b.md');
  assert.equal(nativeResourceAddress(absolute + '/server/share/doc').path, '//server/share/doc');
  assert.equal(nativeResourceAddress(absolute), null);
  assert.equal(nativeWorkspacePath('/root',
    nativeResourceAddress('dsh-resource://file/session/s/docs/view.ts').path), '/root/docs/view.ts');
  const { nativeHtmlResolveReference } = load('NativeHtmlDocument');
  assert.equal(nativeHtmlResolveReference('/root/docs/index.html', '../img/a.png'), '/root/img/a.png');
  assert.equal(nativeHtmlResolveReference('/index.html', 'img/a.png'), '/img/a.png');
  assert.equal(nativeHtmlResolveReference('C:\\docs\\index.html', 'img/a.png'), 'C:/docs/img/a.png');
  assert.equal(nativeHtmlResolveReference('//server/share/index.html', 'img/a.png'), '//server/share/img/a.png');
});

test('native ArkUI file requests separate hosts and preserve absolute nested browsing addresses', async () => {
  const { NativeHarnessClient } = load('NativeHarnessClient', {
    '@kit.NetworkKit': { http: { RequestMethod: { POST: 'POST' } } }, '@kit.ArkWeb': {},
    '@kit.ArkTS': {}, '@kit.BasicServicesKit': {}, '@kit.CryptoArchitectureKit': {}, './NativeSessionModel': {}
  });
  const client = new NativeHarnessClient('');
  const calls = [];
  client.request = async (_endpoint, _method, raw) => {
    if (!raw) return JSON.stringify({ items: [{ id: 's', cwd: 'D:/local' }] });
    calls.push(JSON.parse(raw));
    return JSON.stringify({ path: 'nested', entries: [], truncated: false });
  };
  await client.sessions();
  client.operation = async () => JSON.stringify({ kind: 'sequenced', asOfSeq: 4, fileHostId: 'build', fileRoot: '/root' });
  await client.projections('s');
  await client.sessions();
  client.operation = async () => JSON.stringify({ kind: 'sequenced', asOfSeq: 2, fileRoot: 'C:/older' });
  await client.projections('s');
  assert.equal(client.sessionFileRoot('s', 'build'), '/root');
  assert.equal(client.sessionFileRoot('s', 'other'), '');
  await client.listFiles('s', '');
  await client.listFiles('s', 'nested');
  await client.file('s', '/root/nested/a.md');
  assert.deepEqual(calls, [
    { sessionId: 's', hostId: 'build', path: '/root' },
    { sessionId: 's', hostId: 'build', path: '/root/nested' },
    { sessionId: 's', hostId: 'build', path: '/root/nested/a.md', offset: 1, limit: 240 }
  ]);
  const local = client.forFileHost('s', '');
  local.request = client.request;
  client.rememberBrowsePath('s', '/root/nested');
  assert.equal(local.lastBrowsePath('s'), '');
  assert.notEqual(local.fileCacheSession('s'), client.fileCacheSession('s'));
  await Promise.all([client.statFile('s', '/root/a'), local.statFile('s', '/root/a')]);
  assert.deepEqual(calls.slice(-2), [
    { sessionId: 's', hostId: 'build', path: '/root/a' }, { sessionId: 's', path: '/root/a' }
  ]);
  local.request = async () => { throw new Error('workspace-file/host-not-authorized'); };
  assert.equal((await local.resolveWorkspaceTarget('s', '/root/a')).kind, '');
});

test('chat workspace targets require confirmed file or directory existence', () => {
  const { nativeResolvedWorkspaceTarget } = load('NativeWorkspaceTarget');
  assert.deepEqual({ ...nativeResolvedWorkspaceTarget('/workspace/project/README.md', true, false) },
    { kind: 'file', path: '/workspace/project/README.md' });
  assert.deepEqual({ ...nativeResolvedWorkspaceTarget('/workspace/project/docs', false, true) },
    { kind: 'browser', path: '/workspace/project/docs' });
  assert.deepEqual({ ...nativeResolvedWorkspaceTarget('/workspace/project/missing.md', false, false) },
    { kind: '', path: '' });
  assert.deepEqual(
    { ...nativeResolvedWorkspaceTarget('/workspace/project/README.md', false, false, 'docs/README.md') },
    { kind: 'file', path: 'docs/README.md' });
});

test('chat inline links publish a surface only after target confirmation', () => {
  const inline = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/components/NativeInlineText.ets', import.meta.url), 'utf8');
  const openBody = inline.slice(inline.indexOf('private async openFile('),
    inline.indexOf('@Builder', inline.indexOf('private async openFile(')));
  assert.match(openBody, /client\.resolveWorkspaceTarget\(/);
  assert.match(openBody, /if \(!target\.kind \|\| !target\.path\)/);
  assert.match(inline, /request\.previewOnly = kind === 'file'/);
  assert.match(inline, /message: '文件或文件夹不可用'/);
  assert.doesNotMatch(openBody, /this\.openFileView\('file', path, requestId\);/);
  assert.ok(openBody.indexOf('resolveWorkspaceTarget') < openBody.indexOf('openFileView'));

  const browser = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/components/NativeFileBrowser.ets', import.meta.url), 'utf8');
  const pushBody = browser.slice(browser.indexOf('private browserPushChanged()'),
    browser.indexOf('private child(', browser.indexOf('private browserPushChanged()')));
  assert.ok(pushBody.indexOf("this.history.push(this.currentEntry().kind, this.currentEntry().path)")
    < pushBody.indexOf('this.previewPath = next'));

  const client = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/services/NativeHarnessClient.ets', import.meta.url), 'utf8');
  const resolveBody = client.slice(client.indexOf('async resolveWorkspaceTarget('),
    client.indexOf('/**\n   * Resolve a model-emitted basename'));
  assert.match(resolveBody, /this\.statFile\(id, path\)/);
  assert.match(resolveBody, /this\.listFiles\(id, path\)/);
  assert.ok(resolveBody.indexOf('this.statFile(id, path)') <
    resolveBody.indexOf('await fileProbe'));
});
