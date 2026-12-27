import { NativeFileMatch, NativeFileSearchInput, NativeFileSearchResult } from './NativeFileSearch';

export function nativeFileSearchFixtureInput(state: string): NativeFileSearchInput | null {
  const input = new NativeFileSearchInput();
  if (state === 'file-search') input.query = 'docs';
  else if (state === 'file-search-empty') input.query = 'missing-report';
  else if (state === 'file-search-partial') input.query = 'report';
  else if (state === 'file-search-error') input.query = 'unavailable';
  else return null;
  return input;
}

export function nativeFileSearchFixture(input: NativeFileSearchInput): NativeFileSearchResult {
  const query = input.query.trim().toLowerCase();
  if (!query || query === 'unavailable') throw new Error('Search unavailable');
  const result = new NativeFileSearchResult();
  const entries = ['config', 'docs', 'README.md', 'config/app.conf', 'docs/BUILDING.md',
    'docs/DEPLOYMENT.md', 'docs/report.tsv', 'docs/users.csv'];
  if (input.includeHidden) entries.push('docs/.draft.md');
  if (!input.respectGitignore) entries.push('docs/generated.md');
  if (!input.useDefaultExclusions) entries.push('docs/dist/bundle.js');
  for (const path of entries) {
    if (!path.toLowerCase().includes(query)) continue;
    result.matches.push(new NativeFileMatch(path, path === 'config' || path === 'docs' ? 'directory' : 'file'));
  }
  result.truncated = query === 'report';
  result.incomplete = query === 'report';
  return result;
}
