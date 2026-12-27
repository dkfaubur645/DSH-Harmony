/** Link classification and workspace-relative path resolution for native text. */

function cleanPath(value: string): string {
  return value.replace(/\\/g, '/');
}

export class NativeResourceAddress {
  sessionId: string = '';
  hostId: string = '';
  path: string = '';
}

/** Split delimiters before decoding, so %23 and %3F remain part of a filename. */
export function nativeResourceAddress(href: string): NativeResourceAddress | null {
  const prefix = 'dsh-resource://file/session/';
  const absolutePrefix = 'dsh-resource://file/absolute/';
  try {
    if (href.startsWith(absolutePrefix)) {
      const suffix = href.slice(absolutePrefix.length).split(/[?#]/)[0];
      const unc = suffix.startsWith('/');
      const raw = unc ? suffix.slice(1) : suffix;
      if (!raw || raw.startsWith('/')) return null;
      const decoded = decodeURIComponent(raw);
      if (!decoded || decoded.includes('\0')) return null;
      const result = new NativeResourceAddress();
      result.path = (unc ? '//' : /^[A-Za-z]:\//.test(decoded) ? '' : '/') + decoded;
      return result;
    }
    if (!href.startsWith(prefix)) return null;
    const suffix = href.slice(prefix.length).split('#')[0];
    const query = suffix.indexOf('?');
    const value = query < 0 ? suffix : suffix.slice(0, query);
    const split = value.indexOf('/');
    if (split < 1 || split === value.length - 1) return null;
    const result = new NativeResourceAddress();
    result.sessionId = decodeURIComponent(value.slice(0, split));
    result.path = cleanPath(decodeURIComponent(value.slice(split + 1)));
    if (query >= 0) {
      const host = suffix.slice(query + 1).split('&').find((part: string): boolean => part.startsWith('host='));
      if (host) result.hostId = decodeURIComponent(host.slice(5));
    }
    if (result.hostId.includes('\0') || result.sessionId.includes('\0') || result.path.includes('\0')) return null;
    return result;
  } catch (_) { return null; }
}

export function nativePathAbsolute(path: string): boolean {
  return path.startsWith('/') || path.startsWith('\\\\') || /^[A-Za-z]:[/\\]/.test(path);
}

/** Join raw filesystem paths without applying URI decoding a second time. */
export function nativeWorkspacePath(root: string, path: string): string {
  const posixRoot = root.startsWith('/') && !root.startsWith('//');
  if (posixRoot) {
    const tail = path.replace(/^(\.\/)+/, '');
    if (tail.startsWith('/')) return tail;
    if (!tail || tail === '.') return root;
    return root.replace(/\/+$/, '') + '/' + tail;
  }
  const clean = cleanPath(path);
  if (nativePathAbsolute(clean)) return clean;
  const base = cleanPath(root);
  if (!nativePathAbsolute(base)) return clean;
  if (!clean || clean === '.') return base;
  return base.replace(/\/+$/, '') + '/' + clean.replace(/^(\.\/)+/, '');
}

export function nativeDirectoryOf(path: string): string {
  const clean = cleanPath(path);
  const slash = clean.lastIndexOf('/');
  if (slash < 0) return '';
  if (slash === 0 || (slash === 2 && /^[A-Za-z]:/.test(clean))) return clean.slice(0, slash + 1);
  return clean.slice(0, slash);
}

function linkTarget(value: string): string {
  let target = value.trim();
  if (target.startsWith('<') && target.endsWith('>')) target = target.slice(1, -1);
  if (target.startsWith('dsh-resource://file/')) {
    return nativeResourceAddress(target)?.path || '';
  }
  if (/^file:\/\//i.test(target)) {
    target = target.slice('file://'.length);
    if (target.startsWith('localhost/')) target = target.slice('localhost'.length);
    if (/^\/[A-Za-z]:\//.test(target)) target = target.slice(1);
  }
  const hash = target.lastIndexOf('#L');
  if (hash >= 0 && /^#L\d+(?:-L?\d+)?$/i.test(target.slice(hash))) target = target.slice(0, hash);
  const line = target.match(/^(.*\.[A-Za-z0-9]{1,16}):\d+(?::\d+)?$/);
  if (line) target = line[1];
  try { return cleanPath(decodeURIComponent(target)); } catch (_) { return cleanPath(target); }
}

export function nativeLinkKind(href: string): string {
  const value = href.trim();
  if (/^https?:/i.test(value)) return 'http';
  if (/^(?:mailto|tel):/i.test(value)) return 'external';
  if (value.startsWith('dsh-resource://file/')) return 'workspace';
  return 'file';
}

export function nativeFileTarget(href: string, cwd: string = ''): string {
  const target = linkTarget(href);
  if (!target) return '';
  if (!cwd || target.startsWith('/') || target.startsWith('//') ||
      /^[A-Za-z]:\//.test(target)) return target;

  const source = cleanPath(cwd).replace(/\/+$/, '');
  const parts = source.split('/');
  const absolute = source.startsWith('/');
  if (absolute) parts.splice(0, 1);
  target.split('/').forEach((part: string): void => {
    if (!part || part === '.') return;
    if (part === '..') {
      if (parts.length > 0) parts.pop();
      return;
    }
    parts.push(part);
  });
  return (absolute ? '/' : '') + parts.join('/');
}

/** A basename-only file reference can be resolved by a bounded workspace lookup. */
export function nativeBareFileName(href: string): string {
  const target = linkTarget(href);
  if (!target || target.includes('/') || target === '.' || target === '..') return '';
  const name = target.slice(target.lastIndexOf('/') + 1);
  return name && !/\s/.test(name) && (name.startsWith('.') || name.includes('.')) ? name : '';
}
