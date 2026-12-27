import { NativeDesign } from '../services/NativeDesign';
import { NativeHarnessClient } from '../services/NativeHarnessClient';
import {
  NativeJob,
  NativeJobDetailField,
  NativeJobReader,
  NativeJobSnapshot,
  nativeJobDetailFields,
  nativeJobStatus,
  nativeJobTime
} from '../services/NativeJobs';
import { NativeMotion } from '../services/NativeMotion';
import { NativeIconButton } from './NativeIconButton';
import { DSHIcon } from './DSHIcon';

@Component
export struct NativeJobSurface {
  client: NativeHarnessClient = new NativeHarnessClient('');
  @Prop @Watch('sessionChanged') sessionId: string = '';
  @Prop sessionTitle: string = '';
  onClose: () => void = (): void => {};
  @StorageLink('nativeSessionToolsPage') private page: string = 'jobs';
  @StorageLink('nativeDark') private dark: boolean = false;
  @StorageLink('nativeSafeTop') private top: number = 0;
  @StorageLink('nativeSafeBottom') private bottom: number = 0;
  @State private snapshot: NativeJobSnapshot = new NativeJobSnapshot();
  @State private selected: NativeJob = new NativeJob();
  @State private busy: boolean = false;
  @State private error: boolean = false;
  @State private missing: boolean = false;
  private reader: NativeJobReader = new NativeJobReader();
  private refreshGeneration: number = 0;

  aboutToAppear(): void {
    this.refresh();
  }

  aboutToDisappear(): void {
    this.refreshGeneration++;
    this.reader.cancel();
  }

  private sessionChanged(): void {
    this.snapshot = new NativeJobSnapshot();
    this.selected = new NativeJob();
    this.page = 'jobs';
    this.refresh();
  }

  private back(): void {
    if (this.page === 'jobDetail') this.page = 'jobs';
    else this.onClose();
  }

  private async refresh(): Promise<void> {
    const generation = ++this.refreshGeneration;
    this.busy = true;
    this.error = false;
    this.missing = false;
    try {
      const next = await this.reader.load(this.sessionId, (body: string): Promise<string> =>
        this.client.operation(body));
      if (!next || generation !== this.refreshGeneration) return;
      this.snapshot = next;
      if (this.page === 'jobDetail') {
        const job = this.selected.id ? next.jobs.find((row: NativeJob): boolean =>
          row.id === this.selected.id) : next.jobs[0];
        if (job) this.selected = job;
        else {
          this.selected = new NativeJob();
          this.page = 'jobs';
          this.missing = true;
        }
      }
    } catch (_) {
      if (generation === this.refreshGeneration) this.error = true;
    } finally {
      if (generation === this.refreshGeneration) this.busy = false;
    }
  }

  private statusColor(job: NativeJob): ResourceColor {
    if (job.status === 'failed') return NativeDesign.danger(this.dark);
    if (job.status === 'completed') return NativeDesign.success(this.dark);
    if (job.status === 'running') return NativeDesign.accent(this.dark);
    return NativeDesign.textSecondary(this.dark);
  }

  private detailFields(): NativeJobDetailField[] {
    return nativeJobDetailFields(this.selected, this.sessionTitle);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        NativeIconButton({ glyph: 'chevron-left-outline', label: '返回', controlId: 'jobs-back',
          tone: 'primary', onPressed: (): void => { this.back(); } })
        Column({ space: 2 }) {
          Text(this.page === 'jobDetail' ? '任务详情' : '后台任务').fontWeight(FontWeight.Medium)
            .fontSize(NativeDesign.fontCompactTitle).fontColor(NativeDesign.textPrimary(this.dark))
          Text(this.sessionTitle).fontSize(NativeDesign.fontCaption).fontColor(NativeDesign.textSecondary(this.dark))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.busy) {
          LoadingProgress().width(NativeDesign.spinnerInline).height(NativeDesign.spinnerInline)
        }
        NativeIconButton({ glyph: 'refresh-outline', label: '刷新后台任务', controlId: 'jobs-refresh',
          controlEnabled: !this.busy, onPressed: (): void => { this.refresh(); } })
      }.width('100%')
      if (this.error) {
        Row({ space: 8 }) {
          Text('暂时无法加载后台任务').fontSize(NativeDesign.fontCompact).fontColor(NativeDesign.danger(this.dark))
            .layoutWeight(1)
          Button('重试').id('jobs-retry').fontSize(NativeDesign.fontCompact).height(NativeDesign.hitTarget)
            .fontColor(NativeDesign.accent(this.dark)).backgroundColor(Color.Transparent)
            .onClick((): void => { this.refresh(); })
        }.width('100%')
      }
      if (this.missing || this.snapshot.truncated) {
        Text(this.missing ? '该任务已不在当前列表中' : '当前仅显示前 200 项').fontSize(NativeDesign.fontCaption)
          .fontColor(NativeDesign.textSecondary(this.dark))
      }
      if (this.page === 'jobDetail' && this.selected.id) {
        Scroll() {
          Column({ space: 2 }) {
            Text(this.selected.description || this.selected.label || this.selected.id).fontWeight(FontWeight.Medium)
              .fontSize(NativeDesign.fontBody).fontColor(NativeDesign.textPrimary(this.dark))
            Text(nativeJobStatus(this.selected.status)).fontSize(NativeDesign.fontCompact)
              .fontColor(this.statusColor(this.selected)).margin({ top: 5, bottom: 8 })
            Divider().color(NativeDesign.divider(this.dark))
            ForEach(this.detailFields(), (field: NativeJobDetailField) => {
              Row({ space: 12 }) {
                Text(field.label).width(80).fontSize(NativeDesign.fontCaption)
                  .fontColor(NativeDesign.textSecondary(this.dark))
                Text(field.value).layoutWeight(1).fontSize(NativeDesign.fontCompact)
                  .fontColor(NativeDesign.textPrimary(this.dark))
              }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 7, bottom: 7 })
            }, (field: NativeJobDetailField): string => field.label + ':' + field.value)
          }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
            .backgroundColor(NativeDesign.field(this.dark)).borderRadius(NativeDesign.radiusGroup)
        }.width('100%').layoutWeight(1).align(Alignment.Top)
      } else if (!this.snapshot.jobs.length && !this.error && !this.busy) {
        Text('当前会话没有后台任务').fontSize(NativeDesign.fontCompact).fontColor(NativeDesign.textSecondary(this.dark))
          .margin({ top: 32 })
      } else {
        List({ space: 6 }) {
          ForEach(this.snapshot.jobs, (job: NativeJob) => {
            ListItem() {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 10 }) {
                  DSHIcon({ glyph: 'clock-outline', color: this.statusColor(job),
                    glyphSize: NativeDesign.glyphControl })
                  Column({ space: 4 }) {
                    Text(job.description || job.label || job.id).fontSize(NativeDesign.fontCompact)
                      .fontColor(NativeDesign.textPrimary(this.dark)).maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(job.progress || job.detail || nativeJobTime(job.startedAt))
                      .fontSize(NativeDesign.fontCaption).fontColor(NativeDesign.textSecondary(this.dark))
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Text(nativeJobStatus(job.status)).fontSize(NativeDesign.fontCaption)
                    .fontColor(this.statusColor(job))
                  DSHIcon({ glyph: 'chevron-left-outline', color: NativeDesign.textTertiary(this.dark),
                    glyphSize: NativeDesign.glyphInline }).rotate({ angle: 180 })
                }.width('100%')
              }.width('100%').padding(12).backgroundColor(NativeDesign.field(this.dark))
                .borderRadius(NativeDesign.radiusRow).id('job-row-' + job.id)
                .onClick((): void => {
                  this.selected = job;
                  this.missing = false;
                  NativeMotion.disclosure(this.getUIContext(), (): void => { this.page = 'jobDetail'; });
                })
            }
          }, (job: NativeJob): string => JSON.stringify(job))
        }.width('100%').layoutWeight(1)
      }
    }.width('100%').height('100%').padding({ top: this.top + 4, bottom: this.bottom + 8, left: 12, right: 12 })
      .backgroundColor(NativeDesign.base(this.dark))
  }
}
