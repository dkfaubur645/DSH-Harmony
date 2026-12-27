import { NativeDesign } from '../services/NativeDesign';
import { NativeHarnessClient } from '../services/NativeHarnessClient';
import { NativeSession, NativeWorkspaceSnapshot } from '../services/NativeSessionModel';
import { NativeSearchCancel, NativeSearchRequest, NativeSearchRow, NativeSearchRun, NativeSearchWindow,
  nativeSearchArchiveSignature, nativeSearchDebounceMs, nativeSearchRetryMaxMs, nativeSearchRetryMs,
  nativeSearchRows, nativeSearchShouldRetry, nativeSearchStatus } from '../services/NativeSessionSearch';

@Component
export struct NativeSessionSearchPane {
  client: NativeHarnessClient = new NativeHarnessClient('');
  @Prop @Watch('restart') query: string = '';
  @Prop @Watch('project') sessions: NativeSession[] = [];
  @Prop @Watch('project') snapshot: NativeWorkspaceSnapshot = new NativeWorkspaceSnapshot();
  @StorageLink('nativeDark') private dark: boolean = false;
  onSelect: (id: string) => void = (): void => {};
  restore: (id: string) => Promise<void> = async (): Promise<void> => {};
  @State private scope: string = 'exclude';
  @State private rows: NativeSearchRow[] = [];
  @State private status: string = '';
  @State private busy: boolean = false;
  @State private restoring: string = '';
  @State private more: boolean = false;
  @State private failed: boolean = false;
  private pending: NativeSearchWindow = new NativeSearchWindow();
  private timer: number = -1;
  private mounted: boolean = false;
  private retryDelay: number = nativeSearchRetryMs;
  private archiveSignature: string = '';
  private operationEpoch: number = 0;
  private requestMore: boolean = false;
  private requestRefresh: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.archiveSignature = nativeSearchArchiveSignature(this.snapshot.archivedSessionIds);
    this.restart();
  }
  aboutToDisappear(): void {
    this.mounted = false;
    this.operationEpoch++;
    clearTimeout(this.timer);
    this.pending.current.cancel();
  }
  private project(): void {
    if (!this.mounted) return;
    const signature = nativeSearchArchiveSignature(this.snapshot.archivedSessionIds);
    if (signature !== this.archiveSignature) {
      this.archiveSignature = signature;
      if (this.scope !== 'include' && this.query.trim()) {
        this.search(false, false);
        return;
      }
    }
    this.rows = nativeSearchRows(this.sessions, this.snapshot, this.query, this.scope, this.pending.hits);
  }
  private restart(): void {
    this.restoring = '';
    this.operationEpoch++;
    this.retryDelay = nativeSearchRetryMs;
    this.archiveSignature = nativeSearchArchiveSignature(this.snapshot.archivedSessionIds);
    this.search(false, false);
  }
  private search(more: boolean, refresh: boolean): void {
    if (!this.mounted) return;
    clearTimeout(this.timer);
    this.requestMore = more;
    this.requestRefresh = refresh;
    if (!more && !refresh) this.retryDelay = nativeSearchRetryMs;
    const request = this.pending.begin(this.query, this.scope, more, refresh);
    const cancel = this.pending.current;
    this.busy = true;
    this.failed = false;
    this.status = '';
    if (!more) this.more = false;
    this.project();
    this.timer = setTimeout((): void => {
      this.readPage(request, cancel);
    }, more || refresh ? 0 : nativeSearchDebounceMs);
  }
  private async readPage(request: NativeSearchRequest, cancel: NativeSearchCancel): Promise<void> {
    try {
      const page = await this.client.searchSessions(request, cancel);
      if (!this.pending.accept(cancel, page)) return;
      const retry = nativeSearchShouldRetry(page);
      this.status = nativeSearchStatus(page);
      this.more = page.hasMore && this.pending.hits.length > request.seen.length &&
        this.pending.hits.length <= 4096;
      if (page.hasMore && this.pending.hits.length > 4096) this.status = '结果过多，请缩小搜索范围';
      this.project();
      if (retry) this.scheduleRetry();
      else this.retryDelay = nativeSearchRetryMs;
    } catch (_) {
      if (cancel.cancelled) return;
      this.retryDelay = nativeSearchRetryMs;
      this.status = '正文搜索失败';
      this.failed = true;
    } finally {
      if (!cancel.cancelled) this.busy = false;
    }
  }
  private scheduleRetry(): void {
    const delay = this.retryDelay;
    this.retryDelay = Math.min(this.retryDelay * 2, nativeSearchRetryMaxMs);
    this.timer = setTimeout((): void => {
      this.search(false, true);
    }, delay);
  }
  private async restoreAndOpen(id: string): Promise<void> {
    if (this.restoring) return;
    this.restoring = id;
    const epoch = this.operationEpoch;
    try {
      await this.restore(id);
      if (this.mounted && epoch === this.operationEpoch) this.onSelect(id);
    } catch (_) {
      if (this.mounted && epoch === this.operationEpoch) {
        this.getUIContext().getPromptAction().showToast({ message: '恢复失败，请重试' });
      }
    } finally {
      if (this.mounted && epoch === this.operationEpoch) this.restoring = '';
    }
  }

  @Builder
  private scopeButton(scope: string, label: string) {
    Button(label, { type: ButtonType.Normal })
      .id('session-search-' + scope)
      .layoutWeight(1).height(NativeDesign.hitTarget).padding(0)
      .fontSize(NativeDesign.fontSection).borderRadius(NativeDesign.radiusControl)
      .backgroundColor(this.scope === scope ? NativeDesign.selection(this.dark) : Color.Transparent)
      .fontColor(this.scope === scope ? NativeDesign.accent(this.dark) : NativeDesign.textSecondary(this.dark))
      .onClick((): void => {
        if (this.scope === scope) return;
        this.scope = scope;
        this.restart();
      })
  }

  @Builder
  private result(row: NativeSearchRow) {
    Column({ space: 3 }) {
      Row({ space: 5 }) {
        Text(row.title).fontSize(NativeDesign.fontBody).fontColor(NativeDesign.textPrimary(this.dark))
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (row.archived) {
          Text('已归档').fontSize(NativeDesign.fontMicro).fontColor(NativeDesign.textSecondary(this.dark))
        }
      }.width('100%')
      Text() {
        Span(row.field + (row.runs.length ? ' · ' : '')).fontColor(NativeDesign.textTertiary(this.dark))
        ForEach(row.runs, (run: NativeSearchRun) => {
          Span(run.text).fontColor(run.marked ? NativeDesign.accent(this.dark) : NativeDesign.textSecondary(this.dark))
            .fontWeight(run.marked ? FontWeight.Medium : FontWeight.Regular)
        })
      }.fontSize(NativeDesign.fontCompact).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      if (row.archived) {
        Button(this.restoring === row.id ? '正在恢复…' : '恢复并打开', { type: ButtonType.Normal })
          .id('session-search-restore-' + row.id)
          .enabled(!this.restoring).height(NativeDesign.hitTarget).fontSize(NativeDesign.fontCompact)
          .backgroundColor(Color.Transparent).fontColor(NativeDesign.accent(this.dark))
          .onClick((): void => { this.restoreAndOpen(row.id); })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 8, right: 8, top: 8, bottom: 8 })
      .constraintSize({ minHeight: NativeDesign.standardRow })
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: 3 }) {
        this.scopeButton('exclude', '未归档')
        this.scopeButton('include', '全部')
        this.scopeButton('only', '仅归档')
      }.width('100%')
      Row({ space: 5 }) {
        Text(this.busy ? '正在搜索…' : this.status || (this.rows.length ? '匹配会话' : '未找到匹配会话'))
          .layoutWeight(1).fontSize(NativeDesign.fontSection).fontColor(NativeDesign.textSecondary(this.dark))
        if (this.status && !this.busy) {
          Button(this.failed ? '重试' : '刷新', { type: ButtonType.Normal })
            .id('session-search-retry').height(NativeDesign.hitTarget).fontSize(NativeDesign.fontCompact)
            .backgroundColor(Color.Transparent).fontColor(NativeDesign.accent(this.dark))
            .enabled(!this.restoring)
            .onClick((): void => {
              if (!this.failed) this.retryDelay = nativeSearchRetryMs;
              this.search(this.failed ? this.requestMore : false, this.failed ? this.requestRefresh : true);
            })
        }
      }.width('100%').padding({ left: 8 })
      List({ space: 2 }) {
        ForEach(this.rows, (row: NativeSearchRow) => {
          ListItem() {
            if (row.archived) {
              this.result(row)
            } else {
              Button({ type: ButtonType.Normal }) {
                this.result(row)
              }.width('100%').padding(0).backgroundColor(Color.Transparent)
                .id('session-search-hit-' + row.id)
                .onClick((): void => { this.onSelect(row.id); })
            }
          }
        }, (row: NativeSearchRow): string => JSON.stringify(row))
        if (this.more && !this.busy && !this.failed) {
          ListItem() {
            Button('显示更多', { type: ButtonType.Normal }).width('100%').height(NativeDesign.hitTarget)
              .id('session-search-more').fontColor(NativeDesign.accent(this.dark)).fontSize(NativeDesign.fontCompact)
              .backgroundColor(Color.Transparent).enabled(!this.restoring)
              .onClick((): void => { this.search(true, false); })
          }
        }
      }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
    }.width('100%').layoutWeight(1)
  }
}
