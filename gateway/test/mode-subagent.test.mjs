import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import ts from 'typescript';
import {
  normalizePlanProjection,
  normalizeSubagentAddress,
  normalizeSubagentCatalog,
  normalizeSubagentIdentity,
  normalizeSubagentTiming,
  planTargetActive
} from '../src/native-protocol.mjs';

const services = new URL('../../harmony/entry/src/main/ets/services/', import.meta.url);

function loadModeModel() {
  const source = readFileSync(new URL('NativeModeSubagent.ets', services), 'utf8');
  const output = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  });
  const module = { exports: {} };
  vm.runInNewContext(output.outputText, { module, exports: module.exports });
  return module.exports;
}

test('Plan projection uses the host target and rejects malformed values', () => {
  assert.deepEqual(normalizePlanProjection({ active: false, pending: true }), {
    active: false,
    pending: true
  });
  assert.equal(planTargetActive({ active: false, pending: true }), true);
  assert.equal(planTargetActive({ active: true, pending: true }), false);
  assert.equal(planTargetActive({ active: true, pending: false }), true);
  assert.equal(normalizePlanProjection({ active: true }), null);
});

test('subagent projections are bounded, allowlisted and preserve an explicit null identity', () => {
  const catalog = normalizeSubagentCatalog([
    { id: 'child-a', createdAt: 1, mode: 'continuable', label: ' Reviewer ' },
    { id: 'child-a', createdAt: 2, mode: 'one-shot' },
    { id: 'child-b', createdAt: 3, mode: 'external', label: 'External' },
    { id: 'child-c', createdAt: 4, mode: 'unknown' },
    { id: 'bad id', createdAt: 5, mode: 'one-shot' },
    { id: 'child-d', createdAt: 6, mode: 'continuable' },
    { id: 'child-e', createdAt: -1, mode: 'one-shot' }
  ]);
  assert.deepEqual(catalog, [
    { id: 'child-a', createdAt: 1, mode: 'continuable', label: 'Reviewer' },
    { id: 'child-b', createdAt: 3, mode: 'external', label: 'External' },
    { id: 'child-c', createdAt: 4, mode: 'unknown' }
  ]);
  assert.equal(normalizeSubagentIdentity(null), null);
  assert.deepEqual(normalizeSubagentIdentity({
    mode: 'continuable', label: 'Worker', seq: 9
  }), { mode: 'continuable', label: 'Worker', seq: 9 });
  assert.equal(normalizeSubagentIdentity({
    mode: 'continuable', seq: 10
  }), null);
  assert.deepEqual(normalizeSubagentTiming({
    settledMs: 1200,
    active: { since: 20, through: 30 },
    lastTurnCompleted: true
  }), {
    settledMs: 1200,
    active: { since: 20, through: 30 },
    lastTurnCompleted: true
  });
  assert.equal(normalizeSubagentTiming({
    settledMs: 1,
    active: { since: 20, through: 10 }
  }), null);
});

test('DSH 0.4 named subagents remain navigable beyond the first hundred rows', () => {
  const model = loadModeModel();
  const rows = Array.from({ length: 128 }, (_, index) => ({
    id: 'task-' + index, createdAt: index, mode: 'continuable', label: 'Review',
    name: 'reviewer-' + (index + 1)
  }));
  const catalog = normalizeSubagentCatalog([...rows, rows[0]]);
  assert.equal(catalog.length, 128);
  assert.equal(model.nativeSubagentPageSize, 50);
  const target = catalog[100];
  assert.equal(model.nativeSubagentTitle(target), 'reviewer-101 · Review');
  assert.equal(model.nativeSubagentCanOpen(target), true);
  assert.equal(model.nativeSubagentAddress('parent', target.id, target.mode).childSessionId, 'task-100');
  const [external] = normalizeSubagentCatalog([{ ...target, mode: 'external' }]);
  assert.equal(external.name, 'reviewer-101');
  assert.equal(model.nativeSubagentCanOpen(external), false);
  for (const name of ['lead', 'not a name', 'a'.repeat(33), undefined]) {
    const [unnamed] = normalizeSubagentCatalog([{ ...target, name }]);
    assert.equal(unnamed.name, undefined);
    assert.equal(model.nativeSubagentTitle(unnamed), 'Review');
  }
});

test('HTTP snapshots, list hints and websocket frames use per-field session watermarks', async () => {
  const { NativeSessionProjections, NativeSubagentEntry } = loadModeModel();
  const source = readFileSync(new URL('../components/NativeWorkspace.ets', services), 'utf8');
  const methods = source.slice(source.indexOf('private projectionValueFor('), source.indexOf('private currentSubagentReadOnlyReason(')) +
    source.slice(source.indexOf('private async loadSelectedProjections('), source.indexOf('private openSubagent('));
  const output = ts.transpileModule('class Workspace { ' + methods + ' }\nnew Workspace()', {
    compilerOptions: { target: ts.ScriptTarget.ES2022 }
  });
  const workspace = Object.assign(vm.runInNewContext(output.outputText, {
    NativeSessionProjections, NativeSubagentEntry, nativePermissionSelectionFromValue: value => value
  }), { mounted: true, selected: 'a', sessions: [], selectionGeneration: 1,
    projectionValues: new Map(), refreshTaskPlan() {}, client: {} });
  const stale = { plan: { active: false }, subagentCatalog: [{ id: 'stale' }],
    permissions: { currentValue: 'read-only' }, subagentKnown: true, subagent: { label: 'stale' },
    subagentTiming: { settledMs: 10 }, todosRaw: 'old' };
  workspace.mergeSessionProjection({ id: 'a', projectionKind: 'cached', projectionAsOfSeq: 999, projections: stale });
  let resolve;
  workspace.client.projections = () => new Promise(done => { resolve = done; });
  const pending = workspace.loadSelectedProjections();
  for (const frame of [
    { type: 'subagent-catalog', catalog: [{ id: 'live' }] }, { type: 'plan', plan: { active: true } },
    { type: 'subagent-identity', identity: null }, { type: 'subagent-timing', timing: { settledMs: 11 } },
    { type: 'permission', selection: { currentValue: 'workspace-write' } }
  ]) workspace.applyModeProjectionFrame('a', { ...frame, projectionSeq: 11 });
  workspace.applyTodosProjection('a', 'live', 11);
  resolve({ kind: 'sequenced', asOfSeq: 10, values: stale });
  await pending;
  workspace.mergeSessionProjection({ id: 'a', projectionKind: 'sequenced', projectionAsOfSeq: 10, projections: stale });
  workspace.mergeSessionProjection({ id: 'a', projectionKind: 'cached', projectionAsOfSeq: 999, projections: stale });
  const state = workspace.projectionValueFor('a');
  assert.equal(state.plan.active, true);
  assert.equal(state.subagentCatalog[0].id, 'live');
  assert.equal(state.subagent, null);
  assert.equal(state.subagentTiming.settledMs, 11);
  assert.equal(state.permissions.currentValue, 'workspace-write');
  assert.equal(state.todosRaw, 'live');
  const abandoned = workspace.loadSelectedProjections();
  workspace.selected = 'b';
  workspace.selectionGeneration++;
  workspace.applyModeProjectionFrame('b', { type: 'subagent-catalog', catalog: [], projectionSeq: 1 });
  workspace.selected = 'a';
  workspace.selectionGeneration++;
  resolve({ kind: 'sequenced', asOfSeq: 15, values: stale });
  await abandoned;
  assert.equal(state.subagentCatalog[0].id, 'live');
  workspace.mergeSessionProjection({ id: 'a', projectionKind: 'sequenced', projectionAsOfSeq: 14,
    projections: { plan: { active: false } } });
  assert.equal(state.plan.active, false);
  assert.equal(state.subagentCatalog[0].id, 'live');
  state.merge({ subagentCatalog: [] }, 'sequenced', 13, true);
  assert.equal(state.plan.active, false);
  assert.equal(state.subagentCatalog.length, 0);
  assert.equal(state.subagentTiming, null);
});

test('subagent addresses reject external, self and malformed modes', () => {
  assert.deepEqual(normalizeSubagentAddress({
    kind: 'subagent',
    parentSessionId: 'parent',
    childSessionId: 'child',
    mode: 'continuable'
  }), {
    kind: 'subagent',
    parentSessionId: 'parent',
    childSessionId: 'child',
    mode: 'continuable'
  });
  for (const value of [
    null,
    { kind: 'subagent', parentSessionId: 'same', childSessionId: 'same', mode: 'one-shot' },
    { kind: 'subagent', parentSessionId: 'parent', childSessionId: 'child', mode: 'external' },
    { kind: 'session', sessionId: 'child' }
  ]) assert.equal(normalizeSubagentAddress(value), null);
});

test('ArkTS mode model resolves Plan target, read-only rules and reliable address stacks', () => {
  const model = loadModeModel();
  const pending = Object.assign(new model.NativePlanProjection(), { active: false, pending: true });
  assert.equal(model.nativePlanTargetActive(pending), true);

  const continuable = model.nativeSubagentAddress('parent', 'child', 'continuable');
  assert.ok(continuable);
  assert.equal(model.nativeSubagentReadOnlyReason(continuable, null), '');
  assert.equal(model.nativeSubagentReadOnlyReason(continuable, null, true), 'unknown');
  assert.equal(model.nativeSubagentReadOnlyReason(continuable, null, true, true), 'unknown');
  assert.equal(model.nativeSubagentReadOnlyReason(continuable, null, false, undefined, false), '');
  assert.equal(model.nativeSubagentReadOnlyReason(continuable, null, false, false, false),
    '');
  assert.equal(model.nativeSubagentReadOnlyReason(continuable, null, false, false, true), '');
  assert.equal(model.nativeSubagentComposerEnabled(continuable, null, false, false, false), true);
  assert.equal(model.nativeSubagentComposerEnabled(continuable, null, false, false, true), true);
  assert.equal(model.nativeSubagentComposerEnabled(continuable, null, false, true, false), true);
  assert.equal(model.nativeSubagentComposerEnabled(continuable, null, false, undefined, false), true);
  const oneShot = model.nativeSubagentAddress('parent', 'one', 'one-shot');
  assert.equal(model.nativeSubagentReadOnlyReason(oneShot,
    Object.assign(new model.NativeSubagentIdentity(), { mode: 'one-shot' })), 'one-shot');
  const unknown = model.nativeSubagentAddress('parent', 'unknown', 'unknown');
  assert.equal(model.nativeSubagentReadOnlyReason(unknown, null), 'unknown');

  let stack = model.nativeSubagentStackPush([], continuable);
  stack = model.nativeSubagentStackPush(stack, continuable);
  assert.equal(stack.length, 1);
  const nested = model.nativeSubagentAddress('child', 'grandchild', 'continuable');
  stack = model.nativeSubagentStackPush(stack, nested);
  assert.equal(stack.length, 2);
  for (let index = 0; index < 20; index++) {
    stack = model.nativeSubagentStackPush(stack,
      model.nativeSubagentAddress('n' + index, 'n' + (index + 1), 'continuable'));
  }
  assert.equal(stack.length, model.nativeSubagentMaxDepth);
  assert.equal(model.nativeSubagentCanOpen(
    Object.assign(new model.NativeSubagentEntry(), { id: 'external', mode: 'external' })), false);
  assert.equal(model.nativeSubagentModeLabel('external'), '外部');
  assert.equal(model.nativeSubagentDuration(61000, 1000, null), '1分');
});

test('native shell keeps mode UI separate from todo plans and hides child sessions from the root list', () => {
  const workspace = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/components/NativeWorkspace.ets', import.meta.url), 'utf8');
  const lineage = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/components/NativeSubagentLineage.ets', import.meta.url), 'utf8');
  const session = readFileSync(new URL('NativeSessionModel.ets', services), 'utf8');
  const showcase = readFileSync(new URL('StoreShowcaseClient.ets', services), 'utf8');
  assert.match(workspace, /nativePlanTargetActive\(this\.planProjection\)/);
  assert.doesNotMatch(workspace, /Text\('计划'\)/);
  assert.match(workspace,
    /nativeUtilityMenu\([\s\S]{0,160}nativePlanTargetActive\(this\.planProjection\)\)/);
  assert.match(workspace, /this\.client\.planOff\(this\.selected\)/);
  assert.match(workspace,
    /this\.refreshSelectedProjection\(\);[\s\S]{0,120}this\.loadSelectedProjections\(\);/);
  const title = workspace.indexOf('Text(this.title)');
  const titleCount = workspace.indexOf(
    'Text((this.subagentCatalog?.length || 0).toString())', title);
  const more = workspace.indexOf("NativeIconButton({ glyph: 'ellipsis-outline'", title);
  const planRow = workspace.indexOf('if (this.planError)', title);
  assert.ok(title >= 0 && titleCount > title && titleCount < more && more < planRow);
  assert.match(workspace,
    /glyph: 'branch-outline', glyphSize: NativeDesign\.glyphCompact/);
  assert.doesNotMatch(workspace,
    /Text\(\(this\.subagentCatalog\?\.length \|\| 0\)\.toString\(\) \+ ' 个子智能体'\)/);
  assert.match(workspace,
    /\.id\('subagent-title-entry'\)[\s\S]{0,220}\.accessibilityText\(\(this\.subagentCatalog\?\.length \|\| 0\)\.toString\(\) \+[\s\S]{0,80}' 个子智能体'/);
  assert.match(workspace,
    /controlId: 'workspace-subagent-back'/);
  assert.match(workspace,
    /controlId: 'workspace-sidebar'/);
  assert.match(workspace,
    /\.id\('subagent-title-capsule'\)/);
  assert.match(workspace,
    /const fallback = this\.firstAvailableRootSession\(\);\s*if \(fallback\) this\.select\(fallback\.id\);\s*else this\.openDrawer\(false\);/);
  assert.match(workspace,
    /private firstAvailableRootSession\(\): NativeSession \| null/);
  assert.ok(workspace.indexOf('NativeTaskDock') !== workspace.lastIndexOf('NativeTaskDock'));
  assert.match(workspace, /NativeSubagentLineage\(\{/);
  assert.match(workspace, /subagentPath/);
  assert.match(lineage, /constraintSize\(\{ maxHeight: this\.maxHeight \}\)/);
  assert.match(lineage, /constraintSize\(\{ minHeight: NativeDesign\.standardRow \}\)/);
  assert.match(lineage, /nativeSubagentCanOpen\(entry\)/);
  assert.match(lineage, /nativeSubagentCanOpen\(entry\) \? '' : '，不可打开'/);
  assert.match(session, /origin !== 'subagent'/);
  assert.match(showcase,
    /value\.projections = new NativeSubagentProjectionValues\(\);[\s\S]{0,360}value\.projections\.plan = showcasePlanProjection\(planRemoved\)/);
  assert.match(showcase,
    /value\.projections\.subagentCatalog = showcaseNativeSubagentCatalog\(state\)/);
  assert.match(showcase,
    /state === 'plan-subagent-long-count' \? 128 : definitions\.length/);
  assert.match(showcase, /value\.items = showcaseSessions\(this\.fixtureState, this\.planRemoved\)/);
});
