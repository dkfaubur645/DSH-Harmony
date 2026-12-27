export class NativeFileSearchInput {
  query: string = '';
  includeHidden: boolean = false;
  respectGitignore: boolean = true;
  useDefaultExclusions: boolean = true;
}

export class NativeFileMatch {
  path: string;
  type: string;
  constructor(path: string, type: string) {
    this.path = path;
    this.type = type;
  }
}

export class NativeFileSearchResult {
  matches: NativeFileMatch[] = [];
  truncated: boolean = false;
  incomplete: boolean = false;
}

export function nativeFileSearchResult(raw: string): NativeFileSearchResult {
  const result = JSON.parse(raw) as NativeFileSearchResult;
  if (!result || typeof result.truncated !== 'boolean' || typeof result.incomplete !== 'boolean' ||
    !Array.isArray(result.matches) || result.matches.length > 512) throw new Error('Invalid search response');
  for (const row of result.matches) {
    if (!row || typeof row.path !== 'string' || !row.path || row.path.length > 4096 || row.path.includes('\0') ||
      row.path.split('/').some((part: string): boolean =>
        !part || part === '.' || part === '..') || !['file', 'directory', 'other'].includes(row.type)) {
      throw new Error('Invalid search match');
    }
  }
  return result;
}

/** One request per submit. A superseded run can neither publish nor leave a stream reader waiting. */
export class NativeFileSearchRun {
  cancelled: boolean = false;
  private stop: (() => void) | null = null;
  bind(stop: () => void): void {
    if (this.cancelled) stop();
    else this.stop = stop;
  }
  release(): void { this.stop = null; }
  cancel(): void {
    this.cancelled = true;
    const stop = this.stop;
    this.release();
    if (stop) stop();
  }
}
