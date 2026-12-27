import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

const services = new URL('../../harmony/entry/src/main/ets/services/', import.meta.url);

function load(name) {
  const source = readFileSync(new URL(name + '.ets', services), 'utf8');
  const output = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS }
  });
  const module = { exports: {} };
  vm.runInNewContext(output.outputText, {
    module,
    exports: module.exports,
    require: id => {
      if (id.startsWith('./') && existsSync(new URL(id.slice(2) + '.ets', services))) {
        return load(id.slice(2));
      }
      throw Error('Unexpected dependency: ' + id);
    }
  });
  return module.exports;
}

test('job detail fields recompute from the selected job across refreshes', () => {
  const { NativeJob, nativeJobDetailFields } = load('NativeJobs');
  const running = new NativeJob();
  Object.assign(running, {
    id: 'bash-check', kind: 'bash', label: '检查构建产物', description: '发布前检查',
    status: 'running', progress: '已检查 3 / 5 项', startedAt: 1798324200000,
    totalBytes: 1024, earliestBytes: 0
  });
  const runningFields = Object.fromEntries(
    nativeJobDetailFields(running, '发布会话').map(field => [field.label, field.value]));
  assert.equal(runningFields['进度'], '已检查 3 / 5 项');
  assert.equal(runningFields['结果'], undefined);
  assert.equal(runningFields['退出码'], undefined);
  assert.equal(runningFields['输出总量'], '1024 字节');

  const completed = new NativeJob();
  Object.assign(completed, {
    ...running, status: 'completed', progress: '', detail: '全部检查通过',
    finishedAt: running.startedAt + 90000, exitCode: 0, totalBytes: 4096
  });
  const completedFields = Object.fromEntries(
    nativeJobDetailFields(completed, '发布会话').map(field => [field.label, field.value]));
  assert.equal(completedFields['进度'], undefined);
  assert.equal(completedFields['结果'], '全部检查通过');
  assert.equal(completedFields['退出码'], '0');
  assert.equal(completedFields['输出总量'], '4096 字节');
});

test('job surface renders reactive selection state instead of value-parameter builders', () => {
  const source = readFileSync(new URL(
    '../../harmony/entry/src/main/ets/components/NativeJobSurface.ets',
    import.meta.url), 'utf8');
  assert.doesNotMatch(source, /@Builder\s+private\s+(?:field|detail|jobRow)\(/);
  assert.doesNotMatch(source, /this\.detail\(this\.selected\)/);
  assert.doesNotMatch(source, /this\.jobRow\(job\)/);
  assert.match(source, /nativeJobDetailFields\(this\.selected, this\.sessionTitle\)/);
  assert.match(source, /Text\(this\.selected\.description \|\| this\.selected\.label \|\| this\.selected\.id\)/);
  assert.match(source, /ForEach\(this\.detailFields\(\)/);
});
