import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

// Run the component methods directly with deterministic lifecycle and network callbacks.
function component(file, names, globals) {
  const source = readFileSync(new URL('../../harmony/entry/src/main/ets/' + file + '.ets', import.meta.url), 'utf8');
  const methods = names.map(name => {
    const start = source.search(new RegExp('^  private (async )?' + name + '\\(', 'm'));
    const end = source.indexOf('\n  }', start);
    assert.ok(start >= 0 && end > start, name);
    return source.slice(start, end + 4);
  });
  const code = ts.transpileModule('class Subject {\n' + methods.join('\n') + '\n}\nnew Subject()', {
    compilerOptions: { target: ts.ScriptTarget.ES2022 },
  }).outputText;
  return vm.runInNewContext(code, globals);
}

test('late launch callbacks cannot hide login or a newer launch, including reduced motion', () => {
  for (const motion of [true, false]) {
    const timers = [];
    const cleared = [];
    const page = component('pages/Index', ['cancelLaunchFinish', 'finishLaunch', 'loginSurface'], {
      NativeLaunchPhase: { entering: 'entering', login: 'login', hidden: 'hidden' },
      NativeMotion: { enabled: () => motion, duration: () => 100, animate: (_, __, run) => run() },
      AppStorage: { setOrCreate() {} },
      setTimeout: (run, delay) => timers.push({ run, delay }),
      clearTimeout: id => cleared.push(id),
    });
    Object.assign(page, {
      launchGeneration: 0, getUIContext() {}, applyNativeTheme() {}, async invokeNative() {}, async setOnboardingSeen() {},
    });
    page.finishLaunch();
    assert.equal(timers[0].delay > 0, motion);
    page.loginSurface();
    assert.ok(cleared.includes(1));
    timers[0].run();
    assert.equal(page.launchPhase, 'login');
    assert.equal(page.launchOpacity, 1);
    page.finishLaunch();
    timers[0].run();
    assert.equal(page.launchPhase, 'entering');
    timers[1].run();
    assert.equal(page.launchPhase, 'hidden');
  }
});

test('duplicate native authentication callbacks cannot reopen a completed launch', async () => {
  const phases = { entering: 'entering', hidden: 'hidden', restoring: 'restoring' };
  const page = component('pages/Index', ['authenticated', 'checkAuthentication'], {
    NativeLaunchPhase: phases,
    AppStorage: { setOrCreate() {} },
  });
  let notifications = 0;
  let themes = 0;
  let probes = 0;
  let authenticatedCalls = 0;
  Object.assign(page, {
    uiMode: 'native', authSurface: true, launchPhase: 'entering', launchOpacity: 1,
    openNotification() { notifications++; },
    applyNativeTheme() { themes++; },
    proxyAuth: true, ready: true,
    nativeClient: { async state() { probes++; return { authenticated: true }; } },
    async invokeNative() { authenticatedCalls++; },
  });

  page.authenticated();
  assert.equal(page.authSurface, false);
  assert.equal(page.launchPhase, 'restoring');
  assert.equal(page.launchOpacity, 1);
  assert.equal(notifications, 1);
  assert.equal(themes, 1);

  // The workspace has now painted and completed the launch transition.
  page.launchPhase = 'hidden';
  page.launchOpacity = 0;
  page.authenticated();
  assert.equal(page.launchPhase, 'hidden');
  assert.equal(page.launchOpacity, 0);
  assert.equal(notifications, 1);
  assert.equal(themes, 1);

  await page.checkAuthentication();
  assert.equal(probes, 0);
  assert.equal(authenticatedCalls, 0);

  page.authSurface = true;
  await page.checkAuthentication();
  assert.equal(probes, 1);
  assert.equal(authenticatedCalls, 1);
});

test('only current 401s return to login, even after cached startup', async () => {
  class NativeHttpError extends Error { status = 401; }
  for (const cached of [false, true]) {
    for (const failing of ['sessions', 'workspaces', 'both']) {
      for (const status of ['current', 'unmounted', 'replaced']) {
        const timers = [];
        const workspace = component('components/NativeWorkspace', ['reload', 'notifyWorkspaceReady'], {
          NativeHttpError,
          NativeMetadataCache: { interactions() {}, unviewedCompletions: () => new Map(),
            read: () => ({ sessions: cached ? [{ id: 'one' }] : [] }), readLastSession() {} },
          NativeTranscriptCache: { async loadRoute() {} },
          setTimeout: run => timers.push(run),
        });
        let logins = 0;
        const fail = async () => { throw new NativeHttpError(); };
        Object.assign(workspace, {
          generation: 0, mounted: true, sessions: [], selected: '', onLogin() { logins++; },
          hydrateModeProjections() {}, sessionsChanged() {}, openDrawer() {},
          async refreshPermissionCatalog() {
            if (status === 'unmounted') workspace.mounted = false;
            if (status === 'replaced') workspace.generation++;
          },
          client: {
            async prepareCacheKey() {}, cacheKey: () => 'scope', state: async () => ({ authenticated: true }),
            sessions: failing === 'workspaces' ? async () => ({ protocol: 2, items: [] }) : fail,
            workspaces: failing === 'sessions' ? async () => ({ available: false }) : fail,
          },
        });
        await workspace.reload();
        for (const run of timers) run();
        assert.equal(logins, status === 'current' ? 1 : 0, [cached, failing, status].join('/'));
        assert.ok(!workspace.workspaceReadyNotified);
      }
    }
  }
});

test('native notification waits for authentication and closes settings before dispatching once', () => {
  const routes = [];
  const page = component('pages/Index', ['openNotification', 'hideSettingsImmediately'], {
    clearTimeout() {}, AppStorage: { setOrCreate() {} },
  });
  Object.assign(page, {
    ready: false, uiMode: 'native', authSurface: true, requestedSession: 'other',
    nativeSettings: true, settingsLayer: true, connectionManager: true, applyNativeTheme() {},
  });
  Object.defineProperty(page, 'nativeRequestedSession', {
    set(id) {
      assert.equal(page.nativeSettings || page.settingsLayer || page.connectionManager, false);
      routes.push(id);
    },
  });
  page.openNotification();
  page.ready = true;
  page.openNotification();
  assert.deepEqual(routes, []);
  page.authSurface = false;
  page.openNotification();
  page.openNotification();
  assert.deepEqual(routes, ['other']);
  assert.equal(page.requestedSession, '');
});

test('delayed disk reads cannot replace live snapshots or reopen a foreground connection', async () => {
  for (const scenario of ['initial', 'switched', 'offline', 'state', 'empty snapshot', 'live', 'failed read']) {
    const read = Promise.withResolvers();
    const workspace = component('components/NativeWorkspace', ['restoreAndFollow'], {
      NativeTranscriptCache: { loadSession: () => read.promise },
    });
    const source = readFileSync(new URL('../../harmony/entry/src/main/ets/services/NativeStreamRecovery.ets', import.meta.url), 'utf8');
    const recovery = vm.runInNewContext(ts.transpileModule(source.replaceAll('export ', '') +
      '\nnew NativeStreamRecovery()', { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText);
    const calls = [];
    Object.assign(workspace, {
      mounted: true, selectionGeneration: 1, selected: 'A', client: { cacheKey() {} },
      recovery,
      model: {
        hasOpeningSnapshot: () => ['empty snapshot', 'live'].includes(scenario),
        journal: new Map(), restore: () => calls.push('restore'),
      },
      presentation: { reset() {} }, resetLiveProcess() {}, rememberTurnChangeReferences() {},
      paint: () => calls.push('paint'), follow: () => calls.push('follow'),
    });
    const pending = workspace.restoreAndFollow('A', 1);
    if (scenario === 'switched') workspace.selectionGeneration++;
    if (scenario !== 'initial') recovery.begin(1);
    if (scenario === 'state') workspace.followStateKnown = true;
    if (scenario === 'failed read') read.reject(new Error('disk unavailable'));
    else read.resolve({ messages: [{ text: 'older' }] });
    await pending;
    assert.deepEqual(calls, scenario === 'initial' ? ['restore', 'paint', 'follow'] :
      scenario === 'offline' ? ['restore', 'paint'] : [], scenario);
  }
});

test('an older notification cannot displace a later notification or a manual selection', async () => {
  for (const scenario of ['manual', 'known', 'both pending', 'missing']) {
    const requests = [];
    const selected = [];
    const workspace = component('components/NativeWorkspace', ['openRequestedSession'], {
      nativeRootSession: () => true,
    });
    Object.assign(workspace, {
      mounted: true, selectionGeneration: 0, notificationGeneration: 0,
      sessions: scenario === 'known' ? [{ id: 'B' }] : [], workspaces: { archivedSessionIds: [] },
      refreshSessionList() {
        const request = Promise.withResolvers();
        requests.push(request);
        return request.promise;
      },
      select(id) { this.selectionGeneration++; selected.push(id); },
      firstAvailableRootSession: () => ({ id: 'fallback' }), navigationChanged() {},
    });
    const first = workspace.openRequestedSession('A');
    if (scenario === 'manual') workspace.select('B');
    const second = scenario === 'manual' ? null : workspace.openRequestedSession('B');
    if (scenario !== 'missing') workspace.sessions.push({ id: 'A' });
    requests[0].resolve();
    await first;
    if (requests[1]) {
      assert.deepEqual(selected, []);
      workspace.sessions.push({ id: 'B' });
      requests[1].resolve();
    }
    await second;
    assert.deepEqual(selected, ['B'], scenario);
  }
});

test('workspace search releases the keyboard once on Back or drawer dismissal', () => {
  for (const exit of ['back', 'drawer']) {
    const events = [];
    const workspace = component('components/NativeWorkspace', [
      'focusSessionSearch', 'closeSessionSearch', 'setDrawerState', 'backToSessions'
    ], {});
    Object.assign(workspace, {
      showSessions: true, searchOpen: true, query: '文件', mobileDrawerWidth: () => 320,
      searchEditor: { stopEditing: () => events.push('blur') },
      getUIContext: () => ({ getFocusController: () => ({ requestFocus: id => events.push(id) }) })
    });
    workspace.focusSessionSearch();
    if (exit === 'back') workspace.backToSessions();
    else workspace.setDrawerState(false);
    assert.equal(workspace.showSessions, exit === 'back');
    assert.equal(workspace.query, '');
    assert.equal(workspace.searchOpen, false);
    workspace.closeSessionSearch();
    assert.deepEqual(events, ['session-search-query', 'blur']);
  }
});
