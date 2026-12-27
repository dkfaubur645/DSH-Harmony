import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import {
  NativeCompletionAttention,
  NativeSession,
  NativeSessionList,
  NativeWorkspaceItem,
  NativeWorkspaceSnapshot
} from './NativeSessionModel';
import {
  NativeStorageCandidate,
  NativeStorageOwner
} from './NativeStorageBudget';

class NativeCacheEntry {
  savedAt: number = 0;
  sessions: NativeSession[] = [];
  workspaces: NativeWorkspaceSnapshot | null = null;
}
class NativeInteractionEntry {
  id: string = '';
  at: number = 0;
}
class NativeCompletionEntry {
  id: string = '';
  state: string = 'completed';
  at: number = 0;
}

/**
 * Non-sensitive navigation metadata survives a process restart. Message bodies
 * and credentials remain in memory/WebKit storage and are never written here.
 */
export class NativeMetadataCache {
  private static memory: Map<string, NativeCacheEntry> = new Map<string, NativeCacheEntry>();
  static scopeId(origin: string): string {
    let hash = 2166136261;
    for (let index = 0; index < origin.length; index++) {
      hash ^= origin.charCodeAt(index);
      hash = Math.imul(hash, 16777619);
    }
    return (hash >>> 0).toString(16);
  }
  private static key(origin: string): string {
    return 'metadata:' + NativeMetadataCache.scopeId(origin);
  }
  private static routeKey(origin: string): string {
    return NativeMetadataCache.key(origin) + ':last-session';
  }
  private static interactionKey(origin: string): string {
    return NativeMetadataCache.key(origin) + ':interactions';
  }
  private static completionKey(origin: string): string {
    return NativeMetadataCache.key(origin) + ':completions';
  }
  private static store(context: common.UIAbilityContext): preferences.Preferences {
    return preferences.getPreferencesSync(context, { name: 'dsh-native-navigation-cache' });
  }
  static read(context: common.UIAbilityContext, origin: string): NativeCacheEntry {
    const id = NativeMetadataCache.key(origin);
    const cached = NativeMetadataCache.memory.get(id);
    if (cached) return cached;
    const empty = new NativeCacheEntry();
    try {
      const raw = NativeMetadataCache.store(context).getSync(id, '') as string;
      if (!raw) return empty;
      const value = JSON.parse(raw) as NativeCacheEntry;
      if (!Array.isArray(value.sessions) || value.savedAt <= 0) return empty;
      NativeMetadataCache.memory.set(id, value);
      return value;
    } catch (_) { return empty; }
  }
  static save(context: common.UIAbilityContext, origin: string, sessions: NativeSession[],
    workspaces: NativeWorkspaceSnapshot | null): void {
    const id = NativeMetadataCache.key(origin);
    const value = new NativeCacheEntry();
    value.savedAt = Date.now();
    value.sessions = sessions.slice(0, 200);
    if (workspaces && workspaces.available) {
      const snapshot = new NativeWorkspaceSnapshot();
      snapshot.available = workspaces.available;
      snapshot.archivedSessionIds = workspaces.archivedSessionIds.slice();
      snapshot.pinnedSessionIds = workspaces.pinnedSessionIds.slice();
      snapshot.items = workspaces.items.slice(0, 100).map((item: NativeWorkspaceItem): NativeWorkspaceItem => {
        const row = new NativeWorkspaceItem();
        row.workspaceId = item.workspaceId; row.path = item.path; row.title = item.title;
        row.sessionIds = item.sessionIds.slice(0, 500);
        return row;
      });
      value.workspaces = snapshot;
    }
    NativeMetadataCache.memory.set(id, value);
    try {
      const store = NativeMetadataCache.store(context);
      store.putSync(id, JSON.stringify(value));
      store.flush().catch(() => {});
    } catch (_) {}
  }
  static readLastSession(context: common.UIAbilityContext, origin: string): string {
    try {
      const value = NativeMetadataCache.store(context).getSync(NativeMetadataCache.routeKey(origin), '') as string;
      return /^[A-Za-z0-9_-]{1,160}$/.test(value) ? value : '';
    } catch (_) { return ''; }
  }
  static rememberSession(context: common.UIAbilityContext, origin: string, sessionId: string): void {
    if (!/^[A-Za-z0-9_-]{1,160}$/.test(sessionId)) return;
    try {
      const store = NativeMetadataCache.store(context);
      store.putSync(NativeMetadataCache.routeKey(origin), sessionId);
      store.flush().catch(() => {});
    } catch (_) {}
  }
  static interactions(context: common.UIAbilityContext, origin: string): Map<string, number> {
    const values: Map<string, number> = new Map<string, number>();
    try {
      const raw = NativeMetadataCache.store(context)
        .getSync(NativeMetadataCache.interactionKey(origin), '') as string;
      if (!raw) return values;
      const entries = JSON.parse(raw) as NativeInteractionEntry[];
      entries.forEach((entry: NativeInteractionEntry): void => {
        if (entry && /^[A-Za-z0-9_-]{1,160}$/.test(entry.id) &&
          Number.isFinite(entry.at) && entry.at > 0) values.set(entry.id, entry.at);
      });
    } catch (_) {}
    return values;
  }
  static rememberInteraction(context: common.UIAbilityContext, origin: string, sessionId: string,
    at: number = Date.now()): Map<string, number> {
    const values = NativeMetadataCache.interactions(context, origin);
    if (/^[A-Za-z0-9_-]{1,160}$/.test(sessionId) && Number.isFinite(at) && at > 0) values.set(sessionId, at);
    const recent: NativeInteractionEntry[] = [];
    values.forEach((at: number, id: string): void => {
      const entry = new NativeInteractionEntry();
      entry.id = id; entry.at = at; recent.push(entry);
    });
    recent.sort((a: NativeInteractionEntry, b: NativeInteractionEntry): number => b.at - a.at);
    try {
      const store = NativeMetadataCache.store(context);
      store.putSync(NativeMetadataCache.interactionKey(origin), JSON.stringify(recent.slice(0, 500)));
      store.flush().catch(() => {});
    } catch (_) {}
    return values;
  }
  static unviewedCompletions(context: common.UIAbilityContext,
    origin: string): Map<string, NativeCompletionAttention> {
    const values: Map<string, NativeCompletionAttention> = new Map<string, NativeCompletionAttention>();
    try {
      const raw = NativeMetadataCache.store(context)
        .getSync(NativeMetadataCache.completionKey(origin), '') as string;
      if (!raw) return values;
      const entries = JSON.parse(raw) as NativeCompletionEntry[];
      entries.forEach((entry: NativeCompletionEntry): void => {
        if (!entry || !/^[A-Za-z0-9_-]{1,160}$/.test(entry.id) ||
          !Number.isFinite(entry.at) || entry.at <= 0 ||
          (entry.state !== 'completed' && entry.state !== 'failed')) return;
        const value = new NativeCompletionAttention();
        value.id = entry.id;
        value.state = entry.state;
        value.at = entry.at;
        values.set(entry.id, value);
      });
    } catch (_) {}
    return values;
  }
  private static saveUnviewedCompletions(context: common.UIAbilityContext, origin: string,
    values: Map<string, NativeCompletionAttention>): void {
    const entries: NativeCompletionEntry[] = [];
    values.forEach((value: NativeCompletionAttention, id: string): void => {
      if (!/^[A-Za-z0-9_-]{1,160}$/.test(id) || !Number.isFinite(value.at) || value.at <= 0 ||
        (value.state !== 'completed' && value.state !== 'failed')) return;
      const entry = new NativeCompletionEntry();
      entry.id = id;
      entry.state = value.state;
      entry.at = value.at;
      entries.push(entry);
    });
    entries.sort((a: NativeCompletionEntry, b: NativeCompletionEntry): number => b.at - a.at ||
      a.id.localeCompare(b.id));
    try {
      const store = NativeMetadataCache.store(context);
      store.putSync(NativeMetadataCache.completionKey(origin), JSON.stringify(entries.slice(0, 500)));
      store.flush().catch(() => {});
    } catch (_) {}
  }
  static rememberCompletion(context: common.UIAbilityContext, origin: string, sessionId: string,
    state: string, at: number): Map<string, NativeCompletionAttention> {
    const values = NativeMetadataCache.unviewedCompletions(context, origin);
    if (/^[A-Za-z0-9_-]{1,160}$/.test(sessionId) && Number.isFinite(at) && at > 0) {
      const value = new NativeCompletionAttention();
      value.id = sessionId;
      value.state = state === 'failed' ? 'failed' : 'completed';
      value.at = at;
      values.set(sessionId, value);
      NativeMetadataCache.saveUnviewedCompletions(context, origin, values);
    }
    return values;
  }
  static forgetCompletion(context: common.UIAbilityContext, origin: string,
    sessionId: string): Map<string, NativeCompletionAttention> {
    const values = NativeMetadataCache.unviewedCompletions(context, origin);
    if (values.delete(sessionId)) NativeMetadataCache.saveUnviewedCompletions(context, origin, values);
    return values;
  }
  static forgetSession(context: common.UIAbilityContext, origin: string): void {
    try {
      const store = NativeMetadataCache.store(context);
      store.deleteSync(NativeMetadataCache.routeKey(origin));
      store.flush().catch(() => {});
    } catch (_) {}
  }
  /** UTF-16 payload estimate for the active session/workspace metadata. */
  static usage(context: common.UIAbilityContext, origin: string): number {
    try {
      const store = NativeMetadataCache.store(context);
      const payload = store.getSync(NativeMetadataCache.key(origin), '') as string;
      const route = store.getSync(NativeMetadataCache.routeKey(origin), '') as string;
      const interactions = store.getSync(NativeMetadataCache.interactionKey(origin), '') as string;
      const completions = store.getSync(NativeMetadataCache.completionKey(origin), '') as string;
      return Math.max(0, payload.length + route.length + interactions.length + completions.length) * 2;
    } catch (_) {
      return 0;
    }
  }
  static clear(context: common.UIAbilityContext, origin: string): void {
    const id = NativeMetadataCache.key(origin);
    const route = NativeMetadataCache.routeKey(origin);
    const interactions = NativeMetadataCache.interactionKey(origin);
    const completions = NativeMetadataCache.completionKey(origin);
    NativeMetadataCache.memory.delete(id);
    try {
      const store = NativeMetadataCache.store(context);
      store.deleteSync(id);
      store.deleteSync(route);
      store.deleteSync(interactions);
      store.deleteSync(completions);
      store.flush().catch(() => {});
    } catch (_) {}
  }

  /** One compact descriptor per authenticated navigation scope. */
  static storageCandidates(context: common.UIAbilityContext): NativeStorageCandidate[] {
    const values: NativeStorageCandidate[] = [];
    try {
      const all = NativeMetadataCache.store(context).getAllSync() as Record<string, Object>;
      Object.keys(all).forEach((key: string): void => {
        if (!key.startsWith('metadata:') || key.endsWith(':last-session') ||
          key.endsWith(':interactions') || key.endsWith(':completions')) return;
        const payload = all[key];
        const route = all[key + ':last-session'];
        const interactions = all[key + ':interactions'];
        const completions = all[key + ':completions'];
        let payloadText = typeof payload === 'string' ? payload as string : '';
        let routeText = typeof route === 'string' ? route as string : '';
        let interactionsText = typeof interactions === 'string' ? interactions as string : '';
        let completionsText = typeof completions === 'string' ? completions as string : '';
        const bytes = (payloadText.length + routeText.length + interactionsText.length + completionsText.length) * 2;
        if (bytes <= 0) return;
        let savedAt = 0;
        try {
          const parsed = JSON.parse(payloadText) as NativeCacheEntry;
          if (Number.isFinite(parsed.savedAt)) savedAt = parsed.savedAt;
        } catch (_) {}
        values.push(new NativeStorageCandidate(NativeStorageOwner.navigation,
          key.slice('metadata:'.length), '', key, bytes, savedAt));
      });
    } catch (_) {}
    return values;
  }

  static evictStorageCandidate(context: common.UIAbilityContext,
    candidate: NativeStorageCandidate): void {
    if (candidate.owner !== NativeStorageOwner.navigation || !candidate.key) return;
    NativeMetadataCache.memory.delete(candidate.key);
    try {
      const store = NativeMetadataCache.store(context);
      store.deleteSync(candidate.key);
      store.deleteSync(candidate.key + ':last-session');
      store.deleteSync(candidate.key + ':interactions');
      store.deleteSync(candidate.key + ':completions');
      store.flush().catch(() => {});
    } catch (_) {}
  }
}
