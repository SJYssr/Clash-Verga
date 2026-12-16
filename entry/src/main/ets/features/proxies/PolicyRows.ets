import { VergaSurface } from '../../components/VergaSurface';
import { uiResourceText } from '../../components/ResourceText';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { LeafBadge } from '../../components/LeafBadge';
import { PulseDots } from '../../components/PulseDots';
import { VergaGlyph } from '../../components/VergaGlyph';
import { policyCode, policyName } from './PolicyLabels';
import { proxyDelayText, proxyDelayTone, ProxyDelayTone, proxyNodeProtocol, proxyNodeRestriction,
  proxyTypeLabel } from './ProxyLabels';
import { ProxyGroupView, ProxyNodeView } from './ProxyView';

const ROW_HEIGHT = 72;
const MARK_SIZE = 21;
const NODE_GAP = 12;
const READING_WIDTH = 64;

@ComponentV2
struct PolicyTitle {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require heading: string;
  @Param @Require caption: ResourceStr;
  @Param large: boolean = false;
  @Param match: string = '';
  @Param titleOpacity: number = 1;
  @Param titleScale: number = 1;
  @Param titleShiftX: number = 0;
  @Param captionOpacity: number = 1;

  @Computed
  get hit(): number {
    return this.match === '' ? -1 : this.heading.indexOf(this.match);
  }

  build() {
    Column({ space: 2 }) {
      Text() {
        if (this.hit < 0) {
          Span(this.heading)
        } else {
          Span(this.heading.slice(0, this.hit))
          Span(this.match).fontColor(this.ui.palette.brand)
          Span(this.heading.slice(this.hit + this.match.length))
        }
      }
      .width('100%').fontFamily(this.ui.fontFamily).fontSize(this.large ? 18 : 16)
      .fontWeight(FontWeight.Medium).lineHeight(this.large ? 26 : 24).maxFontScale(1.3)
      .fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      .translate({ x: this.titleShiftX })
      .scale({ x: this.titleScale, y: this.titleScale, centerX: 0, centerY: '50%' })
      .opacity(this.titleOpacity)
      Text(this.caption)
        .width('100%').fontFamily(this.ui.fontFamily).fontSize(13).lineHeight(19).maxFontScale(1.3)
        .fontColor(this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .opacity(this.captionOpacity)
    }
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
struct PolicyReading {
  @Param motion: boolean = false;
  @Local private ui: AppearanceState = appAppearance;
  @Param delayValue: number = 0;
  @Param testing: boolean = false;
  @Param chip: boolean = false;

  private tone(): ProxyDelayTone {
    return this.testing ? 'none' : this.delayValue >= 250 ? 'bad' : proxyDelayTone(this.delayValue);
  }

  private ink(): ResourceColor {
    switch (this.tone()) {
      case 'good': return this.ui.isDark ? '#67D9B0' : '#008765';
      case 'warn': return this.ui.isDark ? '#FFBB75' : '#BF6512';
      case 'bad': return this.ui.isDark ? '#FF9CA0' : '#CC505C';
      default: return this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81';
    }
  }

  private surface(): ResourceColor {
    switch (this.tone()) {
      case 'good': return this.ui.isDark ? '#203C39' : '#DAF7EA';
      case 'warn': return this.ui.isDark ? '#4C341F' : '#FFF0DE';
      case 'bad': return this.ui.isDark ? '#4D2A42' : '#FFE8F4';
      default: return this.ui.palette.track;
    }
  }

  build() {
    Row() {
      if (this.testing) {
        PulseDots({ motionEnabled: this.motion })
      } else {
        Text(proxyDelayText(this.delayValue))
          .fontFamily(this.ui.fontFamily).fontSize(this.chip ? 12 : 13).lineHeight(18)
          .fontWeight(FontWeight.Medium).fontFeature('"tnum" on').fontColor(this.ink())
          .maxFontScale(1.15).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .height(24).constraintSize({ minWidth: this.chip ? 52 : READING_WIDTH })
    .padding({ left: this.chip ? 9 : 0, right: this.chip ? 9 : 0 })
    .justifyContent(this.chip ? FlexAlign.Center : FlexAlign.End)
    .borderRadius(12).backgroundColor(this.chip ? this.surface() : Color.Transparent)
  }
}

@ComponentV2
export struct PolicyCurrent {
  @Event onSearch: () => void = (): void => {};
  @Param motion: boolean = false;
  @Param ghost: boolean = false;
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require group: ProxyGroupView;
  @Event onOpen: () => void = (): void => {};

  @Builder
  private CardBody() {
    Stack() {
      VergaSurface({ heightVp: 102 })
      Row({ space: 13 }) {
        LeafBadge({ code: policyCode(this.group.currentName),
          glyph: this.group.currentNested || this.group.currentName === '' ? 'bolt' : '' })
        PolicyTitle({
          heading: policyName(this.group.currentName || this.group.name),
          caption: this.group.currentName !== '' ? $r('app.string.policy_current_group', policyName(this.group.name)) :
            proxyTypeLabel(this.group.type),
          large: true
        }).layoutWeight(1)
        PolicyReading({ delayValue: this.group.delay, testing: this.group.phase !== 'idle',
          motion: this.motion && this.group.phase === 'running', chip: true })
      }
      .width('100%').padding({ left: 18, right: 18 })
    }.width('100%').height(102)
  }

  build() {
    if (this.ghost) {
      Column() {
        this.CardBody()
      }
      .width('100%').height(102).backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    } else {
      Button({ type: ButtonType.Normal }) {
        this.CardBody()
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
      .id('policy-current').width('100%').height(102).padding(0).borderRadius(26).clip(true)
      .backgroundColor(this.ui.palette.cardBackground)
      .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
      .onClick((): void => this.onOpen())
      .gesture(LongPressGesture().onAction((): void => this.onSearch()))
    }
  }
}

@ComponentV2
@ReusableV2
export struct PolicyGroupRow {
  @Param motion: boolean = false;
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require group: ProxyGroupView;
  @Param primary: boolean = false;
  @Param first: boolean = false;
  @Param last: boolean = false;
  // 转场影子专用参数：默认保持完整可见，确保与真实行共用同一份排版。
  @Param ghost: boolean = false;
  @Param accessoryOpacity: number = 1;
  @Param titleOpacity: number = 1;
  @Param titleScale: number = 1;
  @Param titleShiftX: number = 0;
  @Event onOpen: () => void = (): void => {};

  private summary(): ResourceStr {
    if (this.group.actualRetired) { return $r('app.string.proxy_actual_retired'); }
    if (this.group.follows) { return $r('app.string.policy_follow_group', policyName(this.group.now)); }
    return policyName(this.group.currentName) || '—';
  }

  private mode(): ResourceStr {
    if (this.group.pinned !== '') { return $r('app.string.proxy_pinned'); }
    return this.group.type === 'URLTest' ? $r('app.string.policy_fastest') : proxyTypeLabel(this.group.type);
  }

  @Builder
  private RowBody() {
    Row({ space: 13 }) {
      LeafBadge({ code: policyCode(this.group.currentName),
        glyph: this.primary || this.group.follows || this.group.currentName === '' ? 'bolt' : '' })
        .opacity(this.accessoryOpacity)
      PolicyTitle({
        heading: policyName(this.group.name),
        caption: this.summary(),
        titleOpacity: this.titleOpacity,
        titleScale: this.titleScale,
        titleShiftX: this.titleShiftX,
        captionOpacity: this.accessoryOpacity
      }).layoutWeight(1)
      Text(this.mode()).fontFamily(this.ui.fontFamily).fontSize(13).lineHeight(19)
        .fontColor(this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81')
        .maxFontScale(1.2).constraintSize({ maxWidth: '34%' }).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .opacity(this.accessoryOpacity)
      if (this.group.testing) {
        LoadingProgress().width(16).height(16).color(this.ui.palette.brand).opacity(this.accessoryOpacity)
      } else {
        VergaGlyph({ source: $r('app.media.sub_forward'), edge: 16,
          ink: this.ui.isDark ? $r('sys.color.icon_secondary') : '#82869B' })
          .opacity(this.accessoryOpacity)
      }
    }
    .width('100%').padding({ left: 16, right: 16 })
  }

  build() {
    if (this.ghost) {
      Column() {
        Row() {
          this.RowBody()
        }
        .width('100%').height(ROW_HEIGHT)
        if (!this.last) {
          Divider().strokeWidth(1).margin({ left: 19, right: 19 })
            .color(this.ui.isDark ? this.ui.palette.divider : '#ECEEF5')
            .opacity(this.accessoryOpacity)
        }
      }
      .width('100%').backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    } else {
      Column() {
        Button({ type: ButtonType.Normal }) {
          this.RowBody()
        }
        .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
        .id('policy-group').width('100%').height(ROW_HEIGHT).padding(0)
        .backgroundColor(Color.Transparent).borderRadius(0)
        .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
        .onClick((): void => this.onOpen())
        if (!this.last) {
          Divider().strokeWidth(1).margin({ left: 19, right: 19 })
            .color(this.ui.isDark ? this.ui.palette.divider : '#ECEEF5')
        }
      }
      .width('100%').backgroundColor(this.ui.palette.cardBackground)
      .borderRadius({ topLeft: this.first ? 24 : 0, topRight: this.first ? 24 : 0,
        bottomLeft: this.last ? 24 : 0, bottomRight: this.last ? 24 : 0 }).clip(true)
    }
  }
}

@ComponentV2
@ReusableV2
export struct PolicyNodeRow {
  @Param motion: boolean = false;
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require node: ProxyNodeView;
  @Param first: boolean = false;
  @Param last: boolean = false;
  @Event onSelect: () => void = (): void => {};
  @Event onActions: () => void = (): void => {};
  @Event onTest: () => void = (): void => {};

  private protocol(): ResourceStr {
    const restriction = proxyNodeRestriction(this.node);
    if (restriction !== '') { return restriction; }
    if (this.node.pinned) { return $r('app.string.proxy_pinned'); }
    return this.node.type === 'URLTest' ? 'URL-Test' : proxyNodeProtocol(this.node);
  }

  private delayStatus(): ResourceStr {
    if (this.node.phase === 'queued') { return $r('app.string.proxy_test_queued'); }
    return this.node.phase === 'running' ? $r('app.string.proxy_test_running') : proxyDelayText(this.node.delay);
  }

  @Builder
  Mark() {
    if (this.node.pending) {
      LoadingProgress().width(MARK_SIZE).height(MARK_SIZE).color(this.ui.palette.brand)
        .accessibilityText($r('app.string.proxy_selection_pending'))
    } else if (this.node.selected) {
      VergaGlyph({ source: $r('app.media.px_check'), edge: MARK_SIZE,
        ink: this.node.automatic ? $r('sys.color.icon_secondary') : this.ui.palette.brand })
    } else {
      VergaGlyph({ source: $r('app.media.px_ring'), edge: MARK_SIZE,
        ink: this.ui.isDark ? $r('sys.color.icon_secondary') : '#82869B' })
    }
  }

  @Builder
  DelayButton() {
    Button({ type: ButtonType.Normal }) {
      PolicyReading({ delayValue: this.node.delay, testing: this.node.phase !== 'idle',
        motion: this.motion && this.node.phase === 'running' })
    }
    .attributeModifier(this.ui.buttonLight('inline'))
    .id('policy-delay').width(READING_WIDTH).height(48).padding(0).borderRadius(12)
    .margin({ right: 16 + MARK_SIZE + NODE_GAP }).backgroundColor(Color.Transparent)
    .accessibilityText($r('app.string.proxy_test_node')).accessibilityDescription(uiResourceText(this.getUIContext(), this.delayStatus()))
    .clickEffect(this.motion && this.node.testable && this.node.phase === 'idle' ?
      { level: ClickEffectLevel.LIGHT, scale: 0.94 } : null)
    .stateEffect(this.node.testable && this.node.phase === 'idle')
    .onClick((): void => {
      if (this.node.testable && this.node.phase === 'idle') { this.onTest(); }
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.End }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: NODE_GAP }) {
            LeafBadge({ code: policyCode(this.node.name), glyph: this.node.nested ? 'bolt' : '' })
            PolicyTitle({
              heading: policyName(this.node.name), caption: this.protocol(),
              match: this.node.hitStart < 0 ? '' : this.node.name.slice(this.node.hitStart,
                this.node.hitStart + this.node.hitLength)
            }).layoutWeight(1)
            Stack({ alignContent: Alignment.End }) {
              this.Mark()
            }.width(READING_WIDTH + NODE_GAP + MARK_SIZE)
          }
          .width('100%').padding({ left: 16, right: 16 })
        }
        .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
        .id(this.node.selected ? 'policy-selected' : 'policy-select')
        .width('100%').height(ROW_HEIGHT).padding(0).borderRadius(0).backgroundColor(Color.Transparent)
        .accessibilityText(this.node.name).accessibilityDescription(uiResourceText(this.getUIContext(), this.protocol()))
        .accessibilitySelected(this.node.selected).enabled(this.node.selectable && !this.node.pending)
        .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
        .onClick((): void => this.onSelect())
        // 测速与整行选择是同级按钮，让测速区域独立接收点击，避免同时切换节点。
        if (this.node.testable || this.node.phase !== 'idle' || this.node.delay !== 0) {
          this.DelayButton()
        }
      }
      .width('100%')
      .priorityGesture(LongPressGesture({ duration: 450 }).onAction((): void => this.onActions()))
      if (!this.last) {
        Divider().strokeWidth(1).margin({ left: 19, right: 19 })
          .color(this.ui.isDark ? this.ui.palette.divider : '#ECEEF5')
      }
    }
    .width('100%').backgroundColor(this.ui.palette.cardBackground)
    .borderRadius({ topLeft: this.first ? 24 : 0, topRight: this.first ? 24 : 0,
      bottomLeft: this.last ? 24 : 0, bottomRight: this.last ? 24 : 0 }).clip(true)
  }
}
