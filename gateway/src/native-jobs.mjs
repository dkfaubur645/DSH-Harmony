// job/list is a whole-set stream. The phone opens it for one snapshot per
// refresh. Never relay output contents, spill paths or another session's rows.
const statuses = new Set(['running', 'stopping', 'completed', 'killed', 'failed']);
const active = job => job.status === 'running' || job.status === 'stopping';
const limit = 200;
const natural = value => Number.isSafeInteger(value) && value >= 0;
const text = (value, length) => typeof value === 'string'
  ? value.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, length) : '';

export function jobSnapshot(value, sessionId) {
  if (value?.type !== 'rows' || !Array.isArray(value.jobs)) throw Error('Expected job rows');
  const jobs = [];
  const seen = new Set();
  for (const row of value.jobs) {
    if (!row || row.attached || (row.owner !== undefined && row.owner !== sessionId)) continue;
    const id = text(row.id, 256);
    if (!id || id !== row.id || seen.has(id) || !statuses.has(row.status) ||
        !natural(row.startedAt) || !natural(row.output?.total) ||
        !natural(row.output.earliest) || row.output.earliest > row.output.total) {
      throw Error('Invalid job row');
    }
    seen.add(id);
    jobs.push(row);
  }
  jobs.sort((left, right) => Number(active(right)) - Number(active(left)) ||
    right.startedAt - left.startedAt || left.id.localeCompare(right.id));
  const visible = jobs.slice(0, limit).map(row => ({
      id: row.id, kind: text(row.kind, 120), label: text(row.label, 512),
      description: text(row.description, 512), unowned: row.owner === undefined,
      status: row.status, progress: text(row.progress, 1024), detail: text(row.detail, 2048),
      startedAt: row.startedAt,
      ...(natural(row.finishedAt) ? { finishedAt: row.finishedAt } : {}),
      ...(Number.isSafeInteger(row.exitCode) ? { exitCode: row.exitCode } : {}),
      totalBytes: row.output.total, earliestBytes: row.output.earliest
  }));
  return { jobs: visible, truncated: jobs.length > limit };
}
