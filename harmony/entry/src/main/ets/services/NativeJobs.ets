/** Read-only view of the first job/list generation for one session. */
export class NativeJob {
  id: string = '';
  kind: string = '';
  label: string = '';
  description: string = '';
  unowned: boolean = false;
  status: string = '';
  progress: string = '';
  detail: string = '';
  startedAt: number = 0;
  finishedAt?: number;
  exitCode?: number;
  totalBytes: number = 0;
  earliestBytes: number = 0;
}

export class NativeJobSnapshot {
  jobs: NativeJob[] = [];
  truncated: boolean = false;
}

export function nativeJobSnapshot(raw: string): NativeJobSnapshot {
  const value = JSON.parse(raw) as NativeJobSnapshot;
  const statuses = ['running', 'stopping', 'completed', 'killed', 'failed'];
  const natural = (number: number): boolean => Number.isSafeInteger(number) && number >= 0;
  if (!value || typeof value.truncated !== 'boolean' || !Array.isArray(value.jobs) || value.jobs.length > 200) {
    throw new Error('Invalid job snapshot');
  }
  const ids = new Set<string>();
  for (const job of value.jobs) {
    if (!job || typeof job.id !== 'string' || !job.id || job.id.length > 256 || ids.has(job.id) ||
      typeof job.kind !== 'string' || typeof job.label !== 'string' || typeof job.description !== 'string' ||
      typeof job.unowned !== 'boolean' || !statuses.includes(job.status) ||
      typeof job.progress !== 'string' || typeof job.detail !== 'string' ||
      !natural(job.startedAt) || !natural(job.totalBytes) || !natural(job.earliestBytes) ||
      job.earliestBytes > job.totalBytes ||
      (job.finishedAt !== undefined && !natural(job.finishedAt)) ||
      (job.exitCode !== undefined && !Number.isSafeInteger(job.exitCode))) {
      throw new Error('Invalid job row');
    }
    ids.add(job.id);
  }
  return value;
}

export function nativeJobStatus(status: string): string {
  if (status === 'running') return '运行中';
  if (status === 'stopping') return '正在停止';
  if (status === 'completed') return '已完成';
  if (status === 'killed') return '已终止';
  if (status === 'failed') return '执行失败';
  return '未知状态';
}

export function nativeJobTime(ms: number): string {
  const date = new Date(ms);
  if (!Number.isFinite(date.getTime())) return '未记录';
  const pad = (n: number): string => n.toString().padStart(2, '0');
  return date.getFullYear().toString() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) +
    ' ' + pad(date.getHours()) + ':' + pad(date.getMinutes()) + ':' + pad(date.getSeconds());
}

export class NativeJobReader {
  private generation: number = 0;

  cancel(): void {
    this.generation++;
  }

  async load(sessionId: string, operation: (body: string) => Promise<string>): Promise<NativeJobSnapshot | null> {
    const generation = ++this.generation;
    try {
      const raw = await operation(JSON.stringify({ operation: 'jobList', sessionId: sessionId }));
      if (generation !== this.generation) return null;
      return nativeJobSnapshot(raw);
    } catch (_) {
      if (generation !== this.generation) return null;
      throw new Error('暂时无法加载后台任务');
    }
  }
}
