// Default directory rules from ui-sidebar-files/search-rules. The Host applies
// each literal relative to the authorized search root, including on exec hosts.
const excludedPaths = [
  '.git', '.hg', '.next', '.pnpm-store', '.svn', '.turbo', '.yarn', 'build', 'coverage', 'dist', 'node_modules',
  '.DS_Store', '.Spotlight-V100', '.Trashes', '.fseventsd', 'Thumbs.db', 'desktop.ini', '$RECYCLE.BIN', 'System Volume Information'
];
const inputFields = new Set(['sessionId', 'path', 'hostId', 'query', 'includeHidden', 'respectGitignore',
  'useDefaultExclusions']);
const matchLimit = 512;

export function fileSearchRequest(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return null;
  const { query, includeHidden = false, respectGitignore = true, useDefaultExclusions = true } = body || {};
  if (typeof query !== 'string' || query.length > 500 || !query.trim() || query.includes('\0') ||
      typeof includeHidden !== 'boolean' || typeof respectGitignore !== 'boolean' ||
      typeof useDefaultExclusions !== 'boolean' ||
      Object.keys(body).some(key => !inputFields.has(key))) return null;
  return { query: query.trim(), excludedPaths: useDefaultExclusions ? excludedPaths : [],
    includeHidden, respectGitignore };
}

export function fileSearchResult(value, root) {
  if (!Array.isArray(value?.matches) || typeof value.truncated !== 'boolean' ||
      typeof value.incomplete !== 'boolean') throw Error('Invalid file search result');
  const matches = [];
  const seen = new Set();
  let incomplete = value.incomplete;
  for (const row of value.matches) {
    if (matches.length >= matchLimit) break;
    const path = row?.path;
    if (typeof path !== 'string' || !path || path.length > 4096 || path.includes('\0') ||
        path.split('/').some(part => !part || part === '.' || part === '..') ||
        !['directory', 'file', 'other'].includes(row.type)) throw Error('Invalid file search match');
    if (root.length + (root.endsWith('/') ? 0 : 1) + path.length > 4096) {
      incomplete = true;
      continue;
    }
    if (!seen.has(path)) matches.push({ path, type: row.type });
    seen.add(path);
  }
  return { matches, truncated: value.truncated || value.matches.length > matchLimit, incomplete };
}
