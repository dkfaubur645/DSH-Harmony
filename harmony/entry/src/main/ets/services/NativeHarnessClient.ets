import { http, webSocket } from '@kit.NetworkKit';
import { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { NativeFrame, NativeQueueItem, NativeSession, NativeSessionList, NativeSessionModel, NativeWorkspaceSnapshot } from './NativeSessionModel';
import { NativeHostSettings } from './NativeHostSettings';
import { NativeSearchRequest, NativeSearchPage, NativeSearchCancel } from './NativeSessionSearch';
import { NativeModelDirectory } from './NativeModelDirectory';
import { nativeFileWindowMetadata } from './NativeFileWindow';
import { NativeFileSearchInput, NativeFileSearchResult, NativeFileSearchRun, nativeFileSearchResult } from './NativeFileSearch';
import { nativeWorkspacePath } from './NativeLinkResolver';
import { nativeResolvedWorkspaceTarget, NativeWorkspaceTarget } from './NativeWorkspaceTarget';
import { NativeProjectionSnapshot, NativeSessionAddress, nativeSessionAddress,
  nativeSessionAddressKey } from './NativeModeSubagent';
import { NativePermissionCatalog, nativePermissionCatalogFromJson } from './NativePermissions';

export const nativeHarnessClientRoutes: string[] = [
  '/pocket/api/state',
  '/pocket/api/overview',
  '/pocket/api/logout',
  '/pocket/api/device',
  '/pocket/api/auth/none',
  '/pocket/api/auth/native',
  '/pocket/api/native/sessions',
  '/pocket/api/native/search',
  '/pocket/api/native/workspaces',
  '/pocket/api/native/changes/summary',
  '/pocket/api/native/export',
  '/pocket/api/native/create',
  '/pocket/api/native/page',
  '/pocket/api/native/file',
  '/pocket/api/native/file/stat',
  '/pocket/api/native/file/list',
  '/pocket/api/native/file/search',
  '/pocket/api/native/file/bytes',
  '/pocket/api/native/upload',
  '/pocket/api/native/prompt',
  '/pocket/api/native/answer',
  '/pocket/api/native/operation',
  '/pocket/api/native/cancel'
];

export const nativeHarnessRequestRoutes: string[] = [
  '/pocket/api/state',
  '/pocket/api/overview',
  '/pocket/api/logout',
  '/pocket/api/device',
  '/pocket/api/auth/none',
  '/pocket/api/auth/native',
  '/pocket/api/native/sessions',
  '/pocket/api/native/search',
  '/pocket/api/native/workspaces',
  '/pocket/api/native/changes/summary',
  '/pocket/api/native/create',
  '/pocket/api/native/page',
  '/pocket/api/native/file',
  '/pocket/api/native/file/stat',
  '/pocket/api/native/file/list',
  '/pocket/api/native/file/search',
  '/pocket/api/native/file/bytes',
  '/pocket/api/native/upload',
  '/pocket/api/native/prompt',
  '/pocket/api/native/answer',
  '/pocket/api/native/operation',
  '/pocket/api/native/cancel'
];

function nativeHarnessRequestAllowed(path: string): boolean {
  if (!path || path.indexOf('#') >= 0 || /[\r\n]/.test(path)) return false;
  const query = path.indexOf('?');
  const base = query >= 0 ? path.substring(0, query) : path;
  if (query >= 0 && base !== '/pocket/api/native/changes/summary' && path !== '/pocket/api/overview?monitor=1') return false;
  return nativeHarnessRequestRoutes.includes(base);
}

/** Bounds a streamed response: an upstream that ignores the requested window
 * or reply shape is cut off before the excess is buffered. */
class NativeResponseBudget {
  private readonly parts: Uint8Array[] = [];
  private total: number = 0;
  private exceeded: boolean = false;
  private readonly limit: number;
  constructor(limit: number) { this.limit = limit; }
  offer(data: ArrayBuffer): boolean {
    const part = new Uint8Array(data);
    if (this.total + part.byteLength > this.limit) { this.exceeded = true; return false; }
    this.parts.push(part);
    this.total += part.byteLength;
    return true;
  }
  oversize(): boolean { return this.exceeded; }
  assemble(): Uint8Array {
    const buffer = new Uint8Array(this.total);
    let offset: number = 0;
    this.parts.forEach((part: Uint8Array): void => { buffer.set(part, offset); offset += part.byteLength; });
    return buffer;
  }
}
const nativeJsonResponseLimit: number = 64 * 1024 * 1024;
const nativeUploadReplyLimit: number = 64 * 1024;
const nativeWindowSlack: number = 64 * 1024;
const nativeDirectoryEntryLimit: number = 1000;

export class NativeHttpError extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string = '') { super(status === 401 ? '请先登录工作空间' : '操作未确认，请刷新'); this.status = status; this.code = code; }
}
export class GatewayState {
  mode: string = '';
  authOrigin: string = '';
  authenticated: boolean = false;
  pushConfigured: boolean = false;
  pluginVersion: string = '';
}
export class NativeImageDraft { id: string = ''; name: string = ''; mediaType: string = ''; data: string = ''; }
export class NativeAttachmentDraft {
  id: string = ''; kind: string = ''; name: string = ''; mediaType: string = '';
  uri: string = ''; status: string = 'uploading'; receiptId: string = ''; error: string = '';
  retryable: boolean = true; bytes: number = 0; data: Uint8Array = new Uint8Array();
}
export class NativeUploadResult { receiptId: string = ''; }
export class NativePromptAttachment { type: string = 'file'; receiptId: string = ''; }
export class NativeCreatedSession { id: string = ''; }
export class NativeFilePage {
  absolutePath: string = ''; version: string = ''; text: string = '';
  lines: number = 0; offset: number = 1; eof: boolean = false;
}
export class NativeFileStat {
  absolutePath: string = ''; version: string = ''; bytes: number = -1;
}
export class NativeDirectoryEntry {
  name: string = ''; type: string = 'other'; size: number = -1;
}
export class NativeDirectoryListing {
  path: string = ''; entries: NativeDirectoryEntry[] = []; truncated: boolean = false;
}
export class NativeFileBytes {
  protocol: number = 0;
  absolutePath: string = ''; version: string = ''; bytes: number = -1;
  offset: number = 0; eof: boolean = false; length: number = 0; data: Uint8Array = new Uint8Array();
}
class NativeFileBytesRequest {
  hostId?: string;
  sessionId: string;
  path: string;
  offset: number;
  length: number;
  baseFile?: string;
  constructor(sessionId: string, path: string, offset: number, length: number) {
    this.sessionId = sessionId;
    this.path = path;
    this.offset = offset;
    this.length = length;
  }
}
class NativeDirectorySearch {
  path: string;
  depth: number;
  constructor(path: string, depth: number) {
    this.path = path;
    this.depth = depth;
  }
}
class NativePageRequest {
  sessionId: string;
  beforeSeq: number;
  throughSeq: number;
  parentSessionId?: string;
  parentMode?: string;
  constructor(sessionId: string, beforeSeq: number, throughSeq: number,
    address: NativeSessionAddress) {
    this.sessionId = sessionId;
    this.beforeSeq = beforeSeq;
    this.throughSeq = throughSeq;
    if (address.kind === 'subagent') {
      this.parentSessionId = address.parentSessionId;
      this.parentMode = address.mode;
    }
  }
}
class NativePromptRequest {
  sessionId: string;
  requestId: string;
  text: string;
  mode: string;
  attachments: NativePromptAttachment[];
  parentSessionId?: string;
  parentMode?: string;
  constructor(sessionId: string, requestId: string, text: string, mode: string,
    attachments: NativePromptAttachment[], address: NativeSessionAddress | null) {
    this.sessionId = sessionId;
    this.requestId = requestId;
    this.text = text;
    this.mode = mode;
    this.attachments = attachments;
    if (address?.kind === 'subagent') {
      this.parentSessionId = address.parentSessionId;
      this.parentMode = address.mode;
    }
  }
}
class NativeCancelRequest {
  sessionId: string;
  parentSessionId?: string;
  parentMode?: string;
  constructor(sessionId: string, address: NativeSessionAddress | null) {
    this.sessionId = sessionId;
    if (address?.kind === 'subagent') {
      this.parentSessionId = address.parentSessionId;
      this.parentMode = address.mode;
    }
  }
}

export class NativeHarnessClient {
  readonly modelDirectory: NativeModelDirectory = new NativeModelDirectory((value: string): Promise<string> => this.operation(value), (): void => {
    AppStorage.setOrCreate<number>('nativeModelRevision', (AppStorage.get<number>('nativeModelRevision') || 0) + 1);
  });
  readonly hostSettings: NativeHostSettings = new NativeHostSettings((value: string): Promise<string> => this.operation(value), (): void => {
    AppStorage.setOrCreate<number>('nativeHostSettingsRevision', (AppStorage.get<number>('nativeHostSettingsRevision') || 0) + 1);
  });
  private origin: string;
  private cacheIdentity: string = '';
  private socket: webSocket.WebSocket | null = null;
  private generation: number = 0;
  private stateRead: Promise<GatewayState> | null = null;
  private sessionRead: Promise<NativeSessionList> | null = null;
  private workspaceRead: Promise<NativeWorkspaceSnapshot> | null = null;
  private pageReads: Map<string, Promise<NativeFrame>> = new Map<string, Promise<NativeFrame>>();
  private sessionCwds: Map<string, string> = new Map<string, string>();
  private sessionFileHosts: Map<string, string> = new Map<string, string>();
  private fileProjections: Map<string, NativeProjectionSnapshot> = new Map<string, NativeProjectionSnapshot>();
  private fileHostOverride?: string;
  private browsePaths: Map<string, string> = new Map<string, string>();
  private fileStats: Map<string, Promise<NativeFileStat>> = new Map<string, Promise<NativeFileStat>>();
  private fileLookups: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  readonly images: Map<string, NativeImageDraft[]> = new Map<string, NativeImageDraft[]>();
  readonly attachments: Map<string, NativeAttachmentDraft[]> = new Map<string, NativeAttachmentDraft[]>();
  readonly drafts: Map<string, string> = new Map<string, string>();
  readonly uncertain: Set<string> = new Set<string>();
  // Never persist draft contents or upload receipts. Preserve the original wire
  // request across explicit retries, even if the busy-enter preference changes.
  private unresolvedPrompts: Map<string, NativePromptRequest> = new Map<string, NativePromptRequest>();
  /** In-memory only: retain visible chat history across session switches and settings. */
  readonly models: Map<string, NativeSessionModel> = new Map<string, NativeSessionModel>();
  selectedId: string = '';

  constructor(origin: string) { this.origin = origin; }
  cacheKey(): string { return this.origin + '#' + (this.cacheIdentity || 'pending'); }
  /** Isolate navigation snapshots by the persisted gateway session without exposing it. */
  async prepareCacheKey(): Promise<void> {
    const value = await this.cookie();
    try {
      if (!value) throw new Error('No authenticated cache identity');
      const md = cryptoFramework.createMd('SHA256');
      const encoder = util.TextEncoder.create();
      await md.update({ data: encoder.encodeInto(value) });
      const digest = await md.digest();
      let hash = '';
      for (let index = 0; index < digest.data.length; index++) {
        hash += digest.data[index].toString(16).padStart(2, '0');
      }
      this.cacheIdentity = hash;
    } catch (_) {
      if (!this.cacheIdentity.startsWith('ephemeral-')) {
        this.cacheIdentity = 'ephemeral-' + util.generateRandomUUID();
      }
    }
  }

  private async cookie(): Promise<string> {
    try {
      const cookies = await webview.WebCookieManager.fetchCookie(this.origin + '/');
      // Send only the selected origin's gateway session cookies; never follow redirects.
      return cookies.split(';').map((item: string) => item.trim())
        .filter((item: string) => /^(?:pocket|__Host-hpg_session|dsh-auth-[A-Za-z0-9_-]+)=[A-Za-z0-9_.-]+$/.test(item)).join('; ');
    } catch (_) { return ''; }
  }

  async request(path: string, method: http.RequestMethod = http.RequestMethod.GET, body: string = '',
    search?: NativeFileSearchRun): Promise<string> {
    // Fixed root-owned endpoints only; no credentials in URLs or redirect hops.
    if (!nativeHarnessRequestAllowed(path)) throw new Error('Unsupported endpoint');
    const task = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: method, header: { 'Content-Type': 'application/json', Origin: this.origin, Cookie: await this.cookie() },
        expectDataType: http.HttpDataType.STRING, usingCache: false,
        maxRedirects: 0, connectTimeout: 10000, readTimeout: 25000
      };
      if (body.length > 0) options.extraData = body;
      if (path.startsWith('/pocket/api/native/')) {
        if (search?.cancelled) throw new Error('Search cancelled');
        // Streaming Network Kit API avoids HttpResponse's fixed receive-buffer ceiling.
        const budget = new NativeResponseBudget(nativeJsonResponseLimit);
        let finish: () => void = (): void => {};
        const end = new Promise<void>((resolve: () => void): void => { finish = resolve; });
        search?.bind((): void => { finish(); task.destroy(); });
        task.on('dataEnd', finish);
        task.on('dataReceive', (data: ArrayBuffer): void => {
          if (!budget.offer(data)) { task.destroy(); finish(); }
        });
        let status = 0;
        try { status = await task.requestInStream(this.origin + path, options); }
        catch (error) { if (!budget.oversize()) throw error as Error; }
        await end;
        if (search?.cancelled) throw new Error('Search cancelled');
        if (budget.oversize()) throw new Error('响应超出大小限制');
        const buffer = budget.assemble();
        const text = util.TextDecoder.create('utf-8').decodeToString(buffer);
        if (status < 200 || status >= 300) {
          let code = '';
          try { const value = JSON.parse(text) as Record<string, Object>; if (typeof value.code === 'string') code = value.code; } catch (_) {}
          throw new NativeHttpError(status, code);
        }
        return text;
      }
      const response = await task.request(this.origin + path, options);
      if (response.responseCode < 200 || response.responseCode >= 300) throw new NativeHttpError(response.responseCode);
      // DSH issues an origin-bound, HttpOnly browser session after exchange.
      // Ignore unrelated cookies and never persist the launch token.
      const headers = response.header as Record<string, Object>;
      const value = headers['set-cookie'] || headers['Set-Cookie'];
      const cookies: string[] = typeof value === 'string' ? [value] : Array.isArray(value) ? value as string[] : [];
      let saved = false;
      for (const cookie of cookies) {
        if ((path === '/pocket/api/auth/none' && /^pocket=/.test(cookie)) ||
          (path === '/pocket/api/auth/native' && /^dsh-auth-[A-Za-z0-9_-]+=v1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+;/.test(cookie) &&
            /;\s*HttpOnly(?:;|$)/i.test(cookie) && !/;\s*Domain=/i.test(cookie))) {
          await webview.WebCookieManager.configCookie(this.origin + '/', cookie, false, true);
          await webview.WebCookieManager.saveCookieAsync();
          saved = true;
        }
      }
      if (path === '/pocket/api/auth/native' && !saved) throw new NativeHttpError(401);
      return response.result as string;
    } finally {
      search?.release();
      task.destroy();
    }
  }

  async searchSessions(request: NativeSearchRequest, cancel: NativeSearchCancel): Promise<NativeSearchPage> {
    return JSON.parse(await this.request('/pocket/api/native/search', http.RequestMethod.POST,
      JSON.stringify(request), cancel)) as NativeSearchPage;
  }

  async state(): Promise<GatewayState> {
    if (this.stateRead) return this.stateRead;
    const pending = this.request('/pocket/api/state')
      .then((value: string): GatewayState => JSON.parse(value) as GatewayState)
      .finally((): void => { this.stateRead = null; });
    this.stateRead = pending;
    return pending;
  }
  async loginNative(token: string): Promise<void> {
    await this.request('/pocket/api/auth/native', http.RequestMethod.POST, JSON.stringify({ token: token }));
  }
  async sessions(): Promise<NativeSessionList> {
    if (this.sessionRead) return this.sessionRead;
    const pending = this.request('/pocket/api/native/sessions')
      .then((value: string): NativeSessionList => {
        const parsed = JSON.parse(value) as NativeSessionList;
        this.sessionCwds.clear();
        this.sessionFileHosts.clear();
        parsed.items.forEach((session: NativeSession): void => {
          if (session.fileRoot || session.cwd) this.sessionCwds.set(session.id, session.fileRoot || session.cwd);
          if (session.fileHostId) this.sessionFileHosts.set(session.id, session.fileHostId);
        });
        return parsed;
      })
      .finally((): void => { this.sessionRead = null; });
    this.sessionRead = pending;
    return pending;
  }
  sessionCwd(id: string): string { return this.fileProjections.get(id)?.fileRoot || this.sessionCwds.get(id) || ''; }
  private projectedHost(id: string): string {
    const projection = this.fileProjections.get(id);
    return projection ? projection.fileHostId || '' : this.sessionFileHosts.get(id) || '';
  }
  fileHost(id: string): string {
    return this.fileHostOverride === undefined ? this.projectedHost(id) : this.fileHostOverride;
  }
  sessionFileRoot(id: string, hostId: string): string {
    return hostId === this.projectedHost(id) ? this.sessionCwd(id) : '';
  }
  /** Keep simultaneous previews on different execution hosts independent of the active session. */
  forFileHost(id: string, hostId: string): NativeHarnessClient {
    if (this.fileHostOverride === hostId || (!hostId && !this.fileHost(id))) return this;
    const scoped = new NativeHarnessClient(this.origin);
    scoped.cacheIdentity = this.cacheIdentity;
    scoped.fileHostOverride = hostId;
    scoped.sessionCwds = this.sessionCwds;
    scoped.sessionFileHosts = this.sessionFileHosts;
    scoped.fileProjections = this.fileProjections;
    scoped.browsePaths = this.browsePaths;
    return scoped;
  }
  fileCacheSession(id: string): string {
    const host = this.fileHost(id);
    return host ? JSON.stringify([id, host]) : id;
  }
  private fileRequestPath(id: string, path: string): string {
    return nativeWorkspacePath(this.sessionFileRoot(id, this.fileHost(id)), path);
  }
  workspaceRelativePath(sessionId: string, value: string, workspaceRoot: string = ''): string {
    const posixRoot = (workspaceRoot || this.sessionCwd(sessionId)).startsWith('/') &&
      !(workspaceRoot || this.sessionCwd(sessionId)).startsWith('//');
    const normalize = (input: string): string => {
      const clean = (posixRoot ? input : input.replace(/\\/g, '/')).replace(/^\/+/, '').replace(/^\.\/+/, '')
        .replace(/\/+/g, '/').replace(/\/+$/, '');
      if (!clean || clean === '.') return '';
      const parts: string[] = [];
      clean.split('/').forEach((part: string): void => {
        if (!part || part === '.') return;
        if (part === '..') {
          if (parts.length) parts.pop();
          return;
        }
        parts.push(part);
      });
      return parts.join('/');
    };
    let path = normalize(value);
    const cwd = normalize(workspaceRoot || this.sessionCwd(sessionId));
    if (cwd && path === cwd) return '';
    if (cwd && path.startsWith(cwd + '/')) path = path.slice(cwd.length + 1);
    return normalize(path);
  }
  rememberBrowsePath(sessionId: string, path: string): void {
    if (sessionId) this.browsePaths.set(this.fileCacheSession(sessionId), path);
  }
  lastBrowsePath(sessionId: string): string { return this.browsePaths.get(this.fileCacheSession(sessionId)) || ''; }
  async workspaces(): Promise<NativeWorkspaceSnapshot> {
    if (this.workspaceRead) return this.workspaceRead;
    const pending = this.request('/pocket/api/native/workspaces')
      .then((value: string): NativeWorkspaceSnapshot => JSON.parse(value) as NativeWorkspaceSnapshot)
      .finally((): void => { this.workspaceRead = null; });
    this.workspaceRead = pending;
    return pending;
  }
  async create(cwd: string = '', agentPreset: string = '', workspaceId: string = '', reuseId: string = ''): Promise<string> {
    const result = JSON.parse(await this.request('/pocket/api/native/create', http.RequestMethod.POST,
      JSON.stringify({ requestId: reuseId || util.generateRandomUUID(), workspaceId: workspaceId || undefined,
        cwd: workspaceId ? undefined : cwd || undefined, agentPreset: agentPreset || undefined }))) as NativeCreatedSession;
    return result.id;
  }
  async page(id: string, before: number, throughSeq: number = -1,
    address: NativeSessionAddress | null = null): Promise<NativeFrame> {
    const resolvedAddress = address || nativeSessionAddress(id);
    const key = nativeSessionAddressKey(resolvedAddress) + ':' + before + ':' + throughSeq;
    const existing = this.pageReads.get(key);
    if (existing) return existing;
    const pending = this.request('/pocket/api/native/page', http.RequestMethod.POST,
      JSON.stringify(new NativePageRequest(id, before, throughSeq, resolvedAddress)))
      .then((value: string): NativeFrame => JSON.parse(value) as NativeFrame)
      .finally((): void => { this.pageReads.delete(key); });
    this.pageReads.set(key, pending);
    return pending;
  }
  async projections(id: string): Promise<NativeProjectionSnapshot> {
    const snapshot = JSON.parse(await this.operation(JSON.stringify({
      operation: 'projections', sessionId: id
    }))) as NativeProjectionSnapshot;
    const current = this.fileProjections.get(id);
    if (snapshot.kind === 'sequenced' && snapshot.fileRoot && (!current || current.asOfSeq <= snapshot.asOfSeq)) {
      const location = new NativeProjectionSnapshot();
      location.fileRoot = snapshot.fileRoot;
      location.fileHostId = snapshot.fileHostId;
      location.asOfSeq = snapshot.asOfSeq;
      this.fileProjections.set(id, location);
    }
    return snapshot;
  }
  async planOff(id: string): Promise<void> {
    await this.operation(JSON.stringify({ operation: 'planOff', sessionId: id }));
  }
  async permissionCatalog(): Promise<NativePermissionCatalog> {
    const value = nativePermissionCatalogFromJson(await this.operation(
      JSON.stringify({ operation: 'permissionCatalog' })));
    if (!value) throw new Error('权限目录不可用');
    return value;
  }
  async setPermissionPreset(id: string, preset: string): Promise<void> {
    await this.operation(JSON.stringify({
      operation: 'setPermissionPreset', sessionId: id, preset
    }));
  }
  async file(id: string, path: string, offset: number = 1, limit: number = 240): Promise<NativeFilePage> {
    return JSON.parse(await this.request('/pocket/api/native/file', http.RequestMethod.POST,
      JSON.stringify({ sessionId: id, hostId: this.fileHost(id) || undefined,
        path: this.fileRequestPath(id, path), offset: offset, limit: limit }))) as NativeFilePage;
  }
  async statFile(id: string, path: string): Promise<NativeFileStat> {
    const key = this.fileCacheSession(id) + '\n' + this.fileRequestPath(id, path);
    const existing = this.fileStats.get(key);
    if (existing) return existing;
    const pending = this.request('/pocket/api/native/file/stat', http.RequestMethod.POST,
      JSON.stringify({ sessionId: id, hostId: this.fileHost(id) || undefined, path: this.fileRequestPath(id, path) }))
      .then((value: string): NativeFileStat => JSON.parse(value) as NativeFileStat)
      .finally((): void => { this.fileStats.delete(key); });
    this.fileStats.set(key, pending);
    return pending;
  }
  initialFileSearch(): NativeFileSearchInput | null { return null; }
  async searchFiles(id: string, root: string, input: NativeFileSearchInput,
    run: NativeFileSearchRun): Promise<NativeFileSearchResult> {
    const raw = await this.request('/pocket/api/native/file/search', http.RequestMethod.POST,
      JSON.stringify({ sessionId: id, hostId: this.fileHost(id) || undefined,
        path: this.fileRequestPath(id, root), query: input.query.trim(),
        includeHidden: input.includeHidden, respectGitignore: input.respectGitignore,
        useDefaultExclusions: input.useDefaultExclusions }), run);
    return nativeFileSearchResult(raw);
  }
  async listFiles(id: string, path: string): Promise<NativeDirectoryListing> {
    const value = JSON.parse(await this.request('/pocket/api/native/file/list', http.RequestMethod.POST,
      JSON.stringify({ sessionId: id, hostId: this.fileHost(id) || undefined,
        path: this.fileRequestPath(id, path) }))) as NativeDirectoryListing;
    // A listing is rendered and cached whole, so it is bounded here: malformed
    // entries are dropped and an oversized listing is truncated explicitly.
    const listing = new NativeDirectoryListing();
    listing.path = value && typeof value.path === 'string' ? value.path : '';
    const entries: Object[] = value && Array.isArray(value.entries) ? value.entries : [];
    for (const entry of entries) {
      const record = entry as Record<string, Object>;
      if (!record || typeof record['name'] !== 'string' || !record['name'] ||
          record['name'].length > 255 ||
          !['file', 'directory', 'other'].includes(record['type'] as string) ||
          (record['size'] !== undefined && (typeof record['size'] !== 'number' || record['size'] < 0))) continue;
      if (listing.entries.length >= nativeDirectoryEntryLimit) {
        listing.truncated = true;
        break;
      }
      const bounded = new NativeDirectoryEntry();
      bounded.name = record['name'] as string;
      bounded.type = record['type'] as string;
      if (typeof record['size'] === 'number') bounded.size = record['size'] as number;
      listing.entries.push(bounded);
    }
    if (value && value.truncated === true) listing.truncated = true;
    return listing;
  }
  /**
   * Confirm a chat link before any root preview/browser surface is published.
   * File and directory probes overlap so the common path pays one probe latency.
   */
  async resolveWorkspaceTarget(id: string, path: string, basename: string = ''): Promise<NativeWorkspaceTarget> {
    let hasFile = false;
    let hasDirectory = false;
    const fileProbe: Promise<void> = this.statFile(id, path)
      .then((): void => { hasFile = true; })
      .catch((): void => {});
    const directoryProbe: Promise<void> = this.listFiles(id, path)
      .then((): void => { hasDirectory = true; })
      .catch((): void => {});
    await fileProbe;
    if (!hasFile) await directoryProbe;
    const exact = nativeResolvedWorkspaceTarget(path, hasFile, hasDirectory);
    if (exact.kind || !basename) return exact;
    const fallback = await this.findWorkspaceFile(id, basename);
    return nativeResolvedWorkspaceTarget(path, false, false, fallback);
  }
  /**
   * Resolve a model-emitted basename that was written to a nested directory.
   * Exact paths never reach this method. Directory enumeration remains scoped
   * to the Session and is bounded so a link tap cannot walk an entire project.
   */
  async findWorkspaceFile(id: string, name: string): Promise<string> {
    if (!id || !name) return '';
    const key = this.fileCacheSession(id) + '\n' + name;
    const pending = this.fileLookups.get(key);
    if (pending) return pending;
    const lookup = this.searchWorkspaceFile(id, name)
      .finally((): void => { this.fileLookups.delete(key); });
    this.fileLookups.set(key, lookup);
    return lookup;
  }
  private async searchWorkspaceFile(id: string, name: string): Promise<string> {
    const pending: NativeDirectorySearch[] = [new NativeDirectorySearch(this.sessionCwd(id), 0)];
    const visited: Set<string> = new Set<string>();
    while (pending.length > 0 && visited.size < 64) {
      const directory = pending.shift() as NativeDirectorySearch;
      if (visited.has(directory.path)) continue;
      visited.add(directory.path);
      let listing: NativeDirectoryListing;
      try {
        listing = await this.listFiles(id, directory.path);
      } catch (_) {
        continue;
      }
      const match = listing.entries.find((entry: NativeDirectoryEntry): boolean =>
        entry.type === 'file' && entry.name === name);
      if (match) return this.childPath(directory.path, match.name);
      if (directory.depth >= 4) continue;
      listing.entries.forEach((entry: NativeDirectoryEntry): void => {
        if (entry.type === 'directory') {
          pending.push(new NativeDirectorySearch(this.childPath(directory.path, entry.name), directory.depth + 1));
        }
      });
    }
    return '';
  }
  private childPath(parent: string, name: string): string {
    if (!parent) return name;
    return parent.replace(/\/+$/, '') + '/' + name;
  }
  async readFileBytes(id: string, path: string, baseFile: string = '',
    offset: number = 0, length: number = 262144,
    expectedVersion: string = '', expectedBytes: number = -1): Promise<NativeFileBytes> {
    const task = http.createHttp();
    try {
      let header = '';
      task.on('headersReceive', (headers: Object): void => {
        const values = headers as Record<string, Object>;
        Object.keys(values).forEach((key: string): void => {
          if (key.toLowerCase() !== 'x-dsh-file-window') return;
          const value = values[key];
          if (typeof value === 'string') {
            header = value;
          } else if (Array.isArray(value) && typeof value[0] === 'string') {
            header = value[0] as string;
          }
        });
      });
      // The Host must honour the requested window; anything beyond it (plus a
      // small header slack) is cut off before it is buffered.
      const budget = new NativeResponseBudget(length + nativeWindowSlack);
      let finish: () => void = (): void => {};
      const ended = new Promise<void>((resolve: () => void): void => { finish = resolve; });
      task.on('dataEnd', finish);
      task.on('dataReceive', (data: ArrayBuffer): void => {
        if (!budget.offer(data)) { task.destroy(); finish(); }
      });
      const body = new NativeFileBytesRequest(id, baseFile ? path : this.fileRequestPath(id, path), offset, length);
      if (this.fileHost(id)) body.hostId = this.fileHost(id);
      if (baseFile) body.baseFile = this.fileRequestPath(id, baseFile);
      let status = 0;
      try {
        status = await task.requestInStream(this.origin + '/pocket/api/native/file/bytes', {
          method: http.RequestMethod.POST,
          header: { 'Content-Type': 'application/json', Origin: this.origin, Cookie: await this.cookie() },
          extraData: JSON.stringify(body),
          usingCache: false, maxRedirects: 0, connectTimeout: 10000, readTimeout: 30000
        });
      } catch (error) { if (!budget.oversize()) throw error as Error; }
      await ended;
      if (budget.oversize()) throw new Error('文件窗口超出请求大小');
      if (status < 200 || status >= 300) throw new NativeHttpError(status);
      const bytes = budget.assemble();
      const total = bytes.byteLength;
      let metadata: NativeFileBytes;
      if (header) {
        const encoded = header.replace(/-/g, '+').replace(/_/g, '/');
        const padded = encoded + '='.repeat((4 - encoded.length % 4) % 4);
        const decoded = new util.Base64Helper().decodeSync(padded);
        metadata = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(decoded)) as NativeFileBytes;
        if (metadata.protocol !== 1 || typeof metadata.version !== 'string' ||
            metadata.offset !== offset || typeof metadata.eof !== 'boolean') {
          throw new Error('Invalid file window');
        }
      } else {
        let resolvedVersion = expectedVersion;
        let resolvedBytes = expectedBytes;
        // HarmonyOS can omit custom response headers from streamed requests.
        // Recover the missing window identity from the shared in-flight stat
        // instead of surfacing a false preview error that a manual retry hides.
        if (!resolvedVersion) {
          const stat: NativeFileStat = await this.statFile(id, path);
          resolvedVersion = stat.version;
          resolvedBytes = stat.bytes;
        }
        const fallback = nativeFileWindowMetadata(resolvedVersion, resolvedBytes, offset, total, length);
        if (!fallback.version) throw new Error('Missing file window metadata');
        metadata = new NativeFileBytes();
        metadata.protocol = 1;
        metadata.version = fallback.version;
        metadata.bytes = fallback.bytes;
        metadata.offset = fallback.offset;
        metadata.eof = fallback.eof;
        metadata.length = fallback.length;
      }
      metadata.data = bytes;
      if (typeof metadata.length !== 'number' || metadata.length !== bytes.length) {
        throw new Error('Invalid file window length');
      }
      return metadata;
    } finally { task.destroy(); }
  }
  async uploadAttachment(id: string, name: string, data: Uint8Array, mediaType: string = ''): Promise<NativeUploadResult> {
    if (!/^[A-Za-z0-9_-]{1,160}$/.test(id) || !name || name.length > 512) throw new Error('Invalid upload');
    const query = '?sessionId=' + encodeURIComponent(id) + '&name=' + encodeURIComponent(name) +
      (mediaType ? '&mediaType=' + encodeURIComponent(mediaType) : '');
    const task = http.createHttp();
    try {
      const budget = new NativeResponseBudget(nativeUploadReplyLimit);
      let finish: () => void = (): void => {};
      const ended = new Promise<void>((resolve: () => void): void => { finish = resolve; });
      task.on('dataEnd', finish);
      task.on('dataReceive', (part: ArrayBuffer): void => {
        if (!budget.offer(part)) { task.destroy(); finish(); }
      });
      let status = 0;
      try {
        status = await task.requestInStream(this.origin + '/pocket/api/native/upload' + query, {
          method: http.RequestMethod.POST,
          header: {
            'Content-Type': 'application/octet-stream',
            'Content-Length': data.byteLength.toString(),
            Origin: this.origin,
            Cookie: await this.cookie()
          },
          extraData: data.slice().buffer as ArrayBuffer,
          usingCache: false, maxRedirects: 0, connectTimeout: 10000, readTimeout: 45000
        });
      } catch (error) { if (!budget.oversize()) throw error as Error; }
      await ended;
      if (budget.oversize()) throw new Error('上传响应超出大小限制');
      if (status < 200 || status >= 300) throw new NativeHttpError(status);
      const response = budget.assemble();
      const envelope = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(response)) as Record<string, Object>;
      if (envelope.ok !== true) throw new Error('附件上传失败');
      const value = envelope.value as Record<string, Object> | undefined;
      if (!value || typeof value.receiptId !== 'string' || !value.receiptId) throw new Error('附件上传失败');
      const result = new NativeUploadResult();
      result.receiptId = value.receiptId;
      return result;
    } finally { task.destroy(); }
  }

  promptRequestId(id: string, text: string, attachments: NativeAttachmentDraft[],
    address: NativeSessionAddress | null, candidate: string = ''): string {
    const previous = this.unresolvedPrompts.get(id);
    const parent = address?.kind === 'subagent' ? address.parentSessionId : undefined;
    if (previous && previous.text === text && previous.parentSessionId === parent &&
      previous.attachments.length === attachments.length &&
      previous.attachments.every((file: NativePromptAttachment, index: number): boolean =>
        file.receiptId === attachments[index].receiptId)) return previous.requestId;
    return candidate || util.generateRandomUUID();
  }
  protected rememberPrompt(id: string, text: string, mode: string, requestId: string,
    ready: NativePromptAttachment[], address: NativeSessionAddress | null): string {
    const previous = this.unresolvedPrompts.get(id);
    if (!previous || previous.requestId !== requestId) {
      this.unresolvedPrompts.set(id, new NativePromptRequest(id, requestId, text, mode, ready, address));
    }
    this.uncertain.add(id);
    return JSON.stringify(this.unresolvedPrompts.get(id));
  }
  protected confirmPrompt(id: string, requestId: string): void {
    if (this.unresolvedPrompts.get(id)?.requestId !== requestId) return;
    this.unresolvedPrompts.delete(id);
    this.uncertain.delete(id);
  }
  async prompt(id: string, text: string, mode: string = 'queue',
    attachments: NativeAttachmentDraft[] = [], requestId: string = '',
    address: NativeSessionAddress | null = null): Promise<string> {
    if (address?.kind === 'subagent' && attachments.length) {
      throw new Error('子智能体不支持此附件');
    }
    const resolvedRequestId = this.promptRequestId(id, text, attachments, address, requestId);
    const retry = this.unresolvedPrompts.get(id)?.requestId === resolvedRequestId;
    if (retry && address?.kind === 'subagent') {
      // subagents/prompt records source.rpcId but does not deduplicate it.
      // Only a matching durable message or authoritative inbox is an ACK.
      const model = this.models.get(id);
      if (model && (model.consumedPrompt(resolvedRequestId) ||
        model.queue.some((item: NativeQueueItem): boolean => item.rpcId === resolvedRequestId))) {
        this.confirmPrompt(id, resolvedRequestId);
        return resolvedRequestId;
      }
      this.uncertain.add(id);
      throw new Error('子会话发送结果未确认，已阻止重复发送。请检查会话或修改消息。');
    }
    const ready = attachments.filter((item: NativeAttachmentDraft): boolean =>
      item.status === 'ready' && !!item.receiptId).map((item: NativeAttachmentDraft): NativePromptAttachment => {
      const prompt = new NativePromptAttachment();
      prompt.receiptId = item.receiptId;
      return prompt;
    });
    try {
      await this.request('/pocket/api/native/prompt', http.RequestMethod.POST,
        this.rememberPrompt(id, text, mode, resolvedRequestId, ready, address));
    } catch (error) {
      if (error instanceof NativeHttpError && error.status >= 400 && error.status < 500) {
        // A rejection of a retry cannot disprove acceptance of the original.
        if (!retry) this.confirmPrompt(id, resolvedRequestId);
        else this.uncertain.delete(id);
      }
      throw new Error(error instanceof Error ? error.message : String(error));
    }
    this.confirmPrompt(id, resolvedRequestId);
    return resolvedRequestId;
  }
  async answer(body: string): Promise<void> {
    await this.request('/pocket/api/native/answer', http.RequestMethod.POST, body);
  }
  async operation(body: string): Promise<string> {
    return this.request('/pocket/api/native/operation', http.RequestMethod.POST, body);
  }
  /**
   * Official stopped-turn change summary. DSH keeps the summary in Host
   * memory and serves it by the `workspace/changes` event sequence.
   */
  async turnChangeSummary(id: string, seq: number): Promise<string> {
    if (!/^[A-Za-z0-9_-]{1,160}$/.test(id) || !Number.isSafeInteger(seq) || seq < 0) {
      throw new Error('Invalid turn-change coordinates');
    }
    return this.request('/pocket/api/native/changes/summary?sessionId=' +
      encodeURIComponent(id) + '&seq=' + seq.toString());
  }
  async exportSession(id: string, format: string, receive: (part: ArrayBuffer) => void): Promise<void> {
    if (!/^[A-Za-z0-9_-]{1,160}$/.test(id) || !['markdown', 'zip'].includes(format)) throw new Error('Invalid export');
    const task = http.createHttp();
    try {
      let status = 0;
      let consumerError: Error | null = null;
      const ended = new Promise<void>((resolve: () => void) => { task.on('dataEnd', resolve); });
      task.on('headersReceive', (): void => {});
      task.on('dataReceive', (part: ArrayBuffer): void => {
        try { receive(part); } catch (error) { consumerError = error as Error; }
      });
      status = await task.requestInStream(this.origin + '/pocket/api/native/export?sessionId=' + encodeURIComponent(id) + '&format=' + format + '&includeDescendants=true', {
        method: http.RequestMethod.GET, header: { Origin: this.origin, Cookie: await this.cookie() },
        maxRedirects: 0, usingCache: false, connectTimeout: 10000, readTimeout: 120000
      });
      await ended;
      if (status < 200 || status >= 300) throw new NativeHttpError(status);
      if (consumerError) throw consumerError as Error;
    } finally { task.destroy(); }
  }
  async cancel(id: string, address: NativeSessionAddress | null = null): Promise<void> {
    await this.request('/pocket/api/native/cancel', http.RequestMethod.POST,
      JSON.stringify(new NativeCancelRequest(id, address)));
  }
  pause(): void {
    this.generation++;
    const old = this.socket; this.socket = null;
    if (old) {
      old.off('message'); old.off('close'); old.off('error'); old.off('open');
      old.close().catch(() => {});
    }
  }
  clearLocalState(): void {
    this.modelDirectory.clear();
    this.models.clear(); this.drafts.clear(); this.images.clear(); this.attachments.clear(); this.uncertain.clear();
    this.unresolvedPrompts.clear();
    this.pageReads.clear(); this.sessionCwds.clear(); this.sessionFileHosts.clear(); this.fileProjections.clear();
    this.browsePaths.clear();
    this.fileLookups.clear(); this.selectedId = '';
  }
  async follow(id: string, receive: (frame: NativeFrame) => void, ended: (reason: string) => void,
    background: boolean = false, address: NativeSessionAddress | null = null): Promise<void> {
    if (!/^[A-Za-z0-9_-]{1,160}$/.test(id)) throw new Error('Invalid session');
    this.pause();
    const generation = this.generation;
    const cookie = await this.cookie();
    if (generation !== this.generation) return;
    const socket = webSocket.createWebSocket(); this.socket = socket;
    let finished: boolean = false;
    let opened: boolean = false;
    const openingTimer = setTimeout(() => { finish('open_timeout'); }, background ? 45000 : 20000);
    const finish = (reason: string): void => {
      if (generation !== this.generation || finished) return;
      finished = true; clearTimeout(openingTimer); socket.close().catch(() => {}); ended(reason);
    };
    socket.on('open', (error: BusinessError): void => {
      if (error) { finish('open_error_' + error.code); return; }
      opened = true; clearTimeout(openingTimer);
    });
    socket.on('message', (error: BusinessError, data: string | ArrayBuffer): void => {
      if (error || generation !== this.generation || finished) return;
      if (!opened) { finish('message_before_open'); return; }
      let frame: NativeFrame;
      try {
        const text = typeof data === 'string' ? data : util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(data));
        frame = JSON.parse(text) as NativeFrame;
      } catch (_) { finish('invalid_frame'); return; }
      try { receive(frame); }
      catch (error) {
        const message = (error as Error).message;
        // Snapshot-repairable inconsistencies reconnect from a fresh baseline;
        // only a non-JSON frame or an unexpected handler fault stops outright.
        const repairable = message === 'Stream gap' || message === 'Stream attempt changed' ||
          message === 'Missing opening snapshot' || message === 'Committed event missing' ||
          message === 'Invalid snapshot' || message === 'Invalid stream end' ||
          message === 'Conflicting durable event';
        finish(message === 'Stream gap' ? 'assistant_index_gap' :
          message === 'Stream attempt changed' ? 'assistant_attempt_changed' :
          repairable ? 'protocol_inconsistent' : 'frame_handler_error');
      }
    });
    socket.on('close', (_error: BusinessError, result: webSocket.CloseResult): void => {
      finish('close_' + (result?.code || 0));
    });
    socket.on('error', (error: BusinessError): void => { finish('socket_error_' + error.code); });
    const socketOrigin = this.origin.replace(/^https:/, 'wss:').replace(/^http:/, 'ws:');
    try {
      const profile = background ? '&profile=background' : '';
      const parent = address?.kind === 'subagent' ?
        '&parentSessionId=' + encodeURIComponent(address.parentSessionId) +
          '&parentMode=' + encodeURIComponent(address.mode) : '';
      const created = await socket.connect(socketOrigin + '/pocket/native/live?sessionId=' +
        encodeURIComponent(id) + profile + parent,
        { header: { cookie: cookie }, supportOriginPort: true });
      if (!created) finish('connect_rejected');
    } catch (_) { finish('connect_error'); }
  }
}
