import { readFileSync } from 'node:fs';
import { constants, createPrivateKey, sign } from 'node:crypto';
export function createPushSender(filename, category = 'MARKETING', testMessage = true) {
  if (!filename) return null;
  const account = JSON.parse(readFileSync(filename, 'utf8'));
  if (!/^\d+$/.test(account.project_id) || !account.key_id || !account.sub_account) throw Error('Invalid Push service account');
  const key = createPrivateKey(account.private_key);
  if (key.asymmetricKeyType !== 'rsa') throw Error('Push service account requires RSA');
  return async (token, routing, ttl) => {
    const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
    const now = Math.floor(Date.now() / 1000);
    const input = `${encode({ alg: 'PS256', typ: 'JWT', kid: account.key_id })}.${encode({ iss: account.sub_account,
      aud: 'https://oauth-login.cloud.huawei.com/oauth2/v3/token', iat: now, exp: now + 3600 })}`;
    const jwt = input + '.' + sign('sha256', Buffer.from(input), { key, padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: 32 }).toString('base64url');
    const bodyCategory = routing.category ||
      (routing.code === 'run.failed' ? 'failed' :
        routing.code === 'permission.required' ? 'approval' : 'completed');
    const body = bodyCategory === 'failed' ? '任务执行失败' :
      bodyCategory === 'approval' ? '有任务需要确认' :
      bodyCategory === 'connection' ? '服务连接已变化' : '任务已完成';
    const response = await fetch(`https://push-api.cloud.huawei.com/v3/${account.project_id}/messages:send`, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(15000),
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json', 'push-type': '0' },
      body: JSON.stringify({ payload: { notification: { category, title: routing.title || 'DSH Harmony',
        body,
        clickAction: { actionType: 0, data: routing } } }, target: { token: [token] }, pushOptions: { testMessage, ttl } })
    });
    const result = await response.json();
    if (!response.ok || String(result.code) !== '80000000') throw Error('Push provider rejected delivery');
  };
}

export async function flushJobs(db, send) {
  if (!send) return;
  const now = Date.now();
  db.prepare('DELETE FROM jobs WHERE expires <= ?').run(now);
  // A delivery can yield for several seconds. The remaining rows, including
  // their device preferences, may have changed or been revoked in that time.
  const current = db.prepare(`SELECT j.*,d.token,p.notifications FROM jobs j
    LEFT JOIN devices d ON d.id=j.device LEFT JOIN device_preferences p ON p.device=d.id
    WHERE j.id=? AND j.due<=?`);
  const remove = db.prepare('DELETE FROM jobs WHERE id=? AND device=? AND payload=?');
  for (const { id } of db.prepare('SELECT id FROM jobs WHERE due <= ? ORDER BY id LIMIT 20').all(now)) {
    const job = current.get(id, Date.now());
    if (!job) continue;
    const key = [id, job.device, job.payload];
    if (!job.token || job.expires <= Date.now()) { remove.run(...key); continue; }
    try {
      const { approvalId, ...routing } = JSON.parse(job.payload);
      const category = routing.category ?? (routing.code === 'permission.required' ? 'approval' :
        routing.code === 'run.failed' ? 'failed' : 'completed');
      const level = JSON.parse(job.notifications ?? '{}')[category];
      if (level === 'off' || level === false || (approvalId &&
          !db.prepare('SELECT 1 FROM pending_actions WHERE session=? AND approval=?').get(routing.sessionId, approvalId))) {
        remove.run(...key);
        continue;
      }
      if (['quiet', 'standard', 'prominent'].includes(level)) routing.level = level;
      await send(job.token, routing, Math.max(1, Math.floor((job.expires - Date.now()) / 1000)));
      remove.run(...key);
    } catch {
      const attempts = job.attempts + 1;
      if (attempts >= 8) remove.run(...key);
      else db.prepare('UPDATE jobs SET attempts = ?, due = ? WHERE id=? AND device=? AND payload=?')
        .run(attempts, Date.now() + Math.min(300000, 5000 * 2 ** attempts), ...key);
    }
  }
}
