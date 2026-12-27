import { NativeJob, NativeJobSnapshot } from './NativeJobs';

export function nativeJobFixture(state: string, read: number): string {
  if (state === 'job-error' && read === 1) throw new Error('Job roster unavailable');
  const snapshot = new NativeJobSnapshot();
  if (state === 'job-empty') return JSON.stringify(snapshot);
  const checked = new NativeJob();
  checked.id = 'bash-check';
  checked.kind = 'bash';
  checked.description = '发布前检查';
  checked.label = '检查构建产物';
  checked.status = read === 1 ? 'running' : 'completed';
  checked.startedAt = 1798324200000;
  checked.totalBytes = read === 1 ? 1024 : 4096;
  if (read === 1) {
    checked.progress = '已检查 3 / 5 项';
  } else {
    checked.finishedAt = checked.startedAt + 90000;
    checked.exitCode = 0;
    checked.detail = '全部检查通过';
  }
  if (read < 3) snapshot.jobs.push(checked);
  const failed = new NativeJob();
  failed.id = 'bash-assets';
  failed.kind = 'bash';
  failed.unowned = true;
  failed.label = '整理预览素材';
  failed.status = 'failed';
  failed.detail = '缺少预览素材';
  failed.exitCode = 2;
  failed.startedAt = checked.startedAt - 30000;
  failed.finishedAt = failed.startedAt + 6800;
  failed.totalBytes = 24576;
  failed.earliestBytes = 4096;
  snapshot.jobs.push(failed);
  return JSON.stringify(snapshot);
}
