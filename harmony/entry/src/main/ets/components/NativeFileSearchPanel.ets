import { NativeDesign } from '../services/NativeDesign';
import { NativeHarnessClient } from '../services/NativeHarnessClient';
import { NativeFileMatch, NativeFileSearchInput, NativeFileSearchResult, NativeFileSearchRun } from '../services/NativeFileSearch';
import { NativeIconButton } from './NativeIconButton';
import { DSHIcon } from './DSHIcon';

@Component
export struct NativeFileSearchPanel {
  client: NativeHarnessClient = new NativeHarnessClient('');
  sessionId: string = '';
  root: string = '';
  initial: NativeFileSearchInput = new NativeFileSearchInput();
  onChoose: (entry: NativeFileMatch, input: NativeFileSearchInput) => void =
    (_entry: NativeFileMatch, _input: NativeFileSearchInput): void => {};
  @StorageLink('nativeDark') private dark: boolean = false;
  @State private query: string = '';
  @State private hidden: boolean = false;
  @State private ignore: boolean = true;
  @State private exclusions: boolean = true;
  @State private loading: boolean = false;
  @State private failed: boolean = false;
  @State private result: NativeFileSearchResult | null = null;
  private run: NativeFileSearchRun | null = null;
  private editor: TextInputController = new TextInputController();

  aboutToAppear(): void {
    this.query = this.initial.query;
    this.hidden = this.initial.includeHidden;
    this.ignore = this.initial.respectGitignore;
    this.exclusions = this.initial.useDefaultExclusions;
    if (this.query.trim()) this.submit();
  }
  aboutToDisappear(): void {
    this.run?.cancel();
    this.run = null;
  }
  private inputValue(): NativeFileSearchInput {
    const input = new NativeFileSearchInput();
    input.query = this.query.trim();
    input.includeHidden = this.hidden;
    input.respectGitignore = this.ignore;
    input.useDefaultExclusions = this.exclusions;
    return input;
  }
  private edit(value: string): void {
    if (value === this.query) return;
    this.run?.cancel();
    this.run = null;
    this.query = value;
    this.loading = false;
    this.failed = false;
    this.result = null;
  }
  private async submit(): Promise<void> {
    if (!this.query.trim()) return;
    this.editor.stopEditing();
    this.run?.cancel();
    const run = new NativeFileSearchRun();
    this.run = run;
    this.loading = true;
    this.failed = false;
    this.result = null;
    try {
      const result = await this.client.searchFiles(this.sessionId, this.root, this.inputValue(), run);
      if (!run.cancelled) this.result = result;
    } catch (_) {
      if (!run.cancelled) this.failed = true;
    } finally {
      if (!run.cancelled) {
        this.loading = false;
        this.run = null;
      }
    }
  }
  @Builder
  private matchRow(row: NativeFileMatch) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: NativeDesign.controlGap }) {
        DSHIcon({ glyph: row.type === 'directory' ? 'folder-outline' : 'code-outline',
          glyphSize: NativeDesign.glyphControl, color: NativeDesign.textSecondary(this.dark) })
        Text(row.path).fontSize(NativeDesign.fontCompact).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          .fontColor(NativeDesign.textPrimary(this.dark))
      }.width('100%')
    }.width('100%').constraintSize({ minHeight: NativeDesign.hitTarget })
      .padding({ left: NativeDesign.rowInset, right: NativeDesign.rowInset, top: 6, bottom: 6 })
      .borderRadius(NativeDesign.radiusRow).backgroundColor(Color.Transparent)
      .enabled(row.type !== 'other').id('file-search-match-' + row.path)
      .onClick((): void => { this.onChoose(row, this.inputValue()); })
  }
  build() {
    Column({ space: NativeDesign.controlGap }) {
      Row() {
        TextInput({ text: this.query, placeholder: '按文件名或路径搜索', controller: this.editor })
          .layoutWeight(1).fontSize(NativeDesign.fontBody).height(NativeDesign.hitTarget)
          .fontColor(NativeDesign.textPrimary(this.dark)).backgroundColor(Color.Transparent)
          .placeholderColor(NativeDesign.textTertiary(this.dark)).maxLength(500)
          .enterKeyType(EnterKeyType.Search).id('file-search-input')
          .onChange((value: string): void => { this.edit(value); })
          .onSubmit((): void => { this.submit(); })
        if (this.query) {
          NativeIconButton({ glyph: 'close-outline', label: '清除搜索', controlId: 'file-search-clear',
            onPressed: (): void => { this.edit(''); } })
        }
        NativeIconButton({ glyph: 'search-outline', label: '开始搜索', tone: 'accent', controlId: 'file-search-submit',
          controlEnabled: !!this.query.trim() && !this.loading, onPressed: (): void => { this.submit(); } })
      }.width('100%').backgroundColor(NativeDesign.field(this.dark)).borderRadius(NativeDesign.radiusRow)
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        // Keep each state expression inline in build: a value-parameter
        // @Builder does not refresh these chip labels after a toggle.
        Button((this.hidden ? '✓ ' : '') + '包含隐藏文件', { type: ButtonType.Normal })
          .fontSize(NativeDesign.fontSection).height(NativeDesign.compactChip)
          .fontColor(this.hidden ? NativeDesign.accent(this.dark) : NativeDesign.textSecondary(this.dark))
          .backgroundColor(this.hidden ? NativeDesign.accentSurface(this.dark) : NativeDesign.field(this.dark))
          .padding({ left: 10, right: 10 }).borderRadius(NativeDesign.radiusChip)
          .responseRegion({ x: 0, y: -8, width: '100%', height: NativeDesign.hitTarget })
          .accessibilityText('包含隐藏文件' + (this.hidden ? '，已开启' : '，已关闭')).id('file-search-hidden')
          .onClick((): void => { this.hidden = !this.hidden; this.submit(); })
        Button((this.ignore ? '✓ ' : '') + '遵守忽略规则', { type: ButtonType.Normal })
          .fontSize(NativeDesign.fontSection).height(NativeDesign.compactChip)
          .fontColor(this.ignore ? NativeDesign.accent(this.dark) : NativeDesign.textSecondary(this.dark))
          .backgroundColor(this.ignore ? NativeDesign.accentSurface(this.dark) : NativeDesign.field(this.dark))
          .padding({ left: 10, right: 10 }).borderRadius(NativeDesign.radiusChip)
          .responseRegion({ x: 0, y: -8, width: '100%', height: NativeDesign.hitTarget })
          .accessibilityText('遵守忽略规则' + (this.ignore ? '，已开启' : '，已关闭')).id('file-search-ignore')
          .onClick((): void => { this.ignore = !this.ignore; this.submit(); })
        Button((this.exclusions ? '✓ ' : '') + '默认排除规则', { type: ButtonType.Normal })
          .fontSize(NativeDesign.fontSection).height(NativeDesign.compactChip)
          .fontColor(this.exclusions ? NativeDesign.accent(this.dark) : NativeDesign.textSecondary(this.dark))
          .backgroundColor(this.exclusions ? NativeDesign.accentSurface(this.dark) : NativeDesign.field(this.dark))
          .padding({ left: 10, right: 10 }).borderRadius(NativeDesign.radiusChip)
          .responseRegion({ x: 0, y: -8, width: '100%', height: NativeDesign.hitTarget })
          .accessibilityText('默认排除规则' + (this.exclusions ? '，已开启' : '，已关闭')).id('file-search-exclusions')
          .onClick((): void => { this.exclusions = !this.exclusions; this.submit(); })
      }.width('100%').constraintSize({ minHeight: NativeDesign.hitTarget })
      if (this.loading) {
        LoadingProgress().width(NativeDesign.spinnerPage).height(NativeDesign.spinnerPage).color(NativeDesign.accent(this.dark))
      } else if (this.failed) {
        Text('文件搜索失败').fontSize(NativeDesign.fontCompact).fontColor(NativeDesign.danger(this.dark))
        Button('重试').id('file-search-retry').fontSize(NativeDesign.fontCompact)
          .fontColor(NativeDesign.accent(this.dark)).backgroundColor(NativeDesign.accentSurface(this.dark))
          .onClick((): void => { this.submit(); })
      } else if (this.result) {
        Row({ space: NativeDesign.controlGap }) {
          Text(this.result.matches.length + ' 项').fontSize(NativeDesign.fontSection)
            .fontColor(NativeDesign.textSecondary(this.dark))
          if (this.result.truncated) {
            Text('仅显示部分结果').fontSize(NativeDesign.fontSection).fontColor(NativeDesign.warning(this.dark))
          }
          if (this.result.incomplete) {
            Text('部分路径未扫描').fontSize(NativeDesign.fontSection).fontColor(NativeDesign.warning(this.dark))
          }
        }.width('100%')
        if (!this.result.matches.length && !this.result.incomplete && !this.result.truncated) {
          Text('未找到匹配项').fontSize(NativeDesign.fontCompact).fontColor(NativeDesign.textSecondary(this.dark))
        }
        List() {
          ForEach(this.result.matches, (entry: NativeFileMatch) => {
            ListItem() { this.matchRow(entry) }
          }, (entry: NativeFileMatch): string => entry.path)
        }.layoutWeight(1).width('100%').cachedCount(6)
      } else {
        Text('在整个工作区中查找文件和文件夹').fontSize(NativeDesign.fontCompact)
          .fontColor(NativeDesign.textSecondary(this.dark))
      }
    }.width('100%').layoutWeight(1)
  }
}
