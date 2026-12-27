import { NativeDesign } from '../services/NativeDesign';

/** A compact face only. The enclosing transparent button owns touch and accessibility. */
@Component
export struct NativeActionLabel {
  @Prop label: string = '';
  @Prop tone: string = 'plain';
  @Prop busy: boolean = false;
  @StorageLink('nativeDark') private dark: boolean = false;

  private ink(): string {
    if (this.tone === 'primary' || this.tone === 'risk') return NativeDesign.textInverse(this.dark);
    if (this.tone === 'secondary') return NativeDesign.textSecondary(this.dark);
    if (this.tone === 'danger') return NativeDesign.danger(this.dark);
    return NativeDesign.accent(this.dark);
  }

  private fill(): ResourceColor {
    if (this.tone === 'primary') return NativeDesign.accentStrong(this.dark);
    if (this.tone === 'risk') return NativeDesign.danger(this.dark);
    if (this.tone === 'tint') return NativeDesign.accentSurface(this.dark);
    return Color.Transparent;
  }

  build() {
    Row() {
      if (this.busy) {
        LoadingProgress().width(NativeDesign.spinnerInline).height(NativeDesign.spinnerInline).color(this.ink())
      } else {
        Text(this.label).fontSize(this.tone === 'plain' ? NativeDesign.fontBody : NativeDesign.fontCompact)
          .fontWeight(FontWeight.Medium).fontColor(this.ink()).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.constraintSize({ minHeight: this.tone === 'tint' ? NativeDesign.compactChip : NativeDesign.compactControl })
      .padding({ left: this.tone === 'tint' ? 9 : 12, right: this.tone === 'tint' ? 9 : 12 })
      .justifyContent(FlexAlign.Center).borderRadius(NativeDesign.radiusCompact).backgroundColor(this.fill())
  }
}
