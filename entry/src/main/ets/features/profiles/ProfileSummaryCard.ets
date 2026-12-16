import { curves } from '@kit.ArkUI';
import { VergaSurface } from '../../components/VergaSurface';
import { appAppearance, AppearanceState } from '../../components/AppearanceState';
import { formatBytes, formatDate, formatUpdatedAgo } from '../../components/Format';
import { VergaGlyph } from '../../components/VergaGlyph';
import { uiResourceText } from '../../components/ResourceText';
import { ProfileSummary } from '../../shared/profiles/Summary';
import { ProfileEmblem, resolveProfileEmblem } from './ProfileEmblem';
import { describeError } from './ProfileErrors';
import { ProfileItem, ProfileStore } from './Profiles';

@ComponentV2
export struct ProfileCaption {
  @Param @Require item: ProfileItem;
  @Param @Require store: ProfileStore;
  @Param small: boolean = false;
  @Local private ui: AppearanceState = appAppearance;
  @Local private nodes: number = -1;
  @Local private groups: number = 0;
  private request: number = 0;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.refresh();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.request++;
  }

  private counts(summary: ProfileSummary): void {
    this.nodes = summary.proxies;
    this.groups = summary.groups.length;
  }

  @Monitor('store.summary')
  syncSummary(): void {
    if (!this.mounted) { return; }
    const cached = this.store.cachedSummary(this.item.id);
    if (cached !== undefined) {
      this.request++;
      this.counts(cached);
    }
  }

  @Monitor('item.id', 'item.contentRevision')
  refresh(): void {
    if (!this.mounted) { return; }
    const id = this.item.id;
    const seq = ++this.request;
    const cached = this.store.cachedSummary(id);
    if (cached !== undefined) {
      this.counts(cached);
      return;
    }
    // 只在卡片进入懒加载范围后读取。切换配置期间，迟到的旧摘要不能更新新卡片。
    this.nodes = -1;
    this.store.profileSummary(id).then((summary: ProfileSummary | undefined): void => {
      if (this.mounted && seq === this.request && id === this.item.id && summary !== undefined) {
        this.counts(summary);
      }
    }).catch((): void => {});
  }

  private caption(): ResourceStr {
    if (this.item.state.error !== undefined) { return describeError(this.item.state.error); }
    const source = this.item.isSubscription ? $r('app.string.sub_remote') : $r('app.string.sub_local');
    if (this.nodes < 0) { return source; }
    if (!this.small) { return $r('app.string.sub_counts', this.nodes, this.groups); }
    return $r('app.string.sub_source_count', uiResourceText(this.getUIContext(), source), this.nodes);
  }

  build() {
    Column({ space: this.small ? 1 : 2 }) {
      Text(this.item.name || $r('app.string.tab_profiles'))
        .width('100%').fontFamily(this.ui.fontFamily).fontSize(this.small ? 16 : 18)
        .fontWeight(FontWeight.Medium).lineHeight(this.small ? 24 : 26)
        .fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E')
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.caption())
        .width('100%').fontFamily(this.ui.fontFamily).fontSize(13).lineHeight(19)
        .fontColor(this.item.state.error !== undefined ? $r('app.color.status_error') :
          (this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct ProfileSummaryCard {
  @Param @Require item: ProfileItem;
  @Param @Require store: ProfileStore;
  @Param motion: boolean = false;
  @Param compact: boolean = false;
  @Param ghost: boolean = false;
  @Param promoted: boolean = false;
  @Param currentTime: number = 0;
  @Local private ui: AppearanceState = appAppearance;
  @Event onOverview: () => void = (): void => {};
  @Event onEdit: () => void = (): void => {};
  @Event onUpdate: () => void = (): void => {};
  @Local private switchOffsetY: number = 0;
  @Local private switchScale: number = 1;
  @Local private switchOpacity: number = 1;
  @Local private glowAlpha: number = 0;
  private mounted: boolean = false;
  private lastItemId: string = '';
  private switchTimer: number = -1;
  private glowTimer: number = -1;
  private switchEpoch: number = 0;

  aboutToAppear(): void {
    this.mounted = true;
    this.lastItemId = this.item.id;
    if (this.promoted && !this.compact && !this.ghost && this.motion) {
      this.playGlowFlash();
    }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    ++this.switchEpoch;
    if (this.switchTimer >= 0) {
      clearTimeout(this.switchTimer);
      this.switchTimer = -1;
    }
    if (this.glowTimer >= 0) {
      clearTimeout(this.glowTimer);
      this.glowTimer = -1;
    }
  }

  private playGlowFlash(): void {
    if (this.glowTimer >= 0) {
      clearTimeout(this.glowTimer);
      this.glowTimer = -1;
    }
    const epoch = ++this.switchEpoch;
    this.glowAlpha = 0.78;
    this.glowTimer = setTimeout((): void => {
      this.glowTimer = -1;
      if (!this.mounted || epoch !== this.switchEpoch) {
        return;
      }
      this.getUIContext().animateTo({ duration: 760, curve: Curve.EaseOut }, (): void => {
        this.glowAlpha = 0;
      });
    }, 16);
  }

  private emblemInk(): ResourceColor {
    return resolveProfileEmblem(
      this.item.id,
      this.item.isSubscription,
      this.store.items,
      this.ui.isDark,
      this.ui.config.style === 'monochrome',
      this.ui.palette.brand,
      this.ui.palette.brandSoft
    ).ink;
  }

  @Monitor('item', 'item.id')
  onActiveProfileChanged(): void {
    const nextId = this.item.id;
    if (!this.mounted || nextId === this.lastItemId) {
      return;
    }
    const hadPrevious = this.lastItemId !== '';
    this.lastItemId = nextId;
    if (!hadPrevious || this.compact || this.ghost || !this.motion) {
      return;
    }
    if (this.switchTimer >= 0) {
      clearTimeout(this.switchTimer);
      this.switchTimer = -1;
    }
    const epoch = ++this.switchEpoch;
    this.switchOffsetY = 36;
    this.switchScale = 0.92;
    this.switchOpacity = 0.4;
    this.glowAlpha = 0.78;
    this.switchTimer = setTimeout((): void => {
      this.switchTimer = -1;
      if (!this.mounted || epoch !== this.switchEpoch) {
        return;
      }
      const ui = this.getUIContext();
      ui.animateTo({ curve: curves.responsiveSpringMotion(0.46, 0.74) }, (): void => {
        this.switchOffsetY = 0;
        this.switchScale = 1;
        this.switchOpacity = 1;
      });
      ui.animateTo({ duration: 760, curve: Curve.EaseOut }, (): void => {
        this.glowAlpha = 0;
      });
    }, 16);
  }

  private muted(): ResourceColor { return this.ui.isDark ? $r('sys.color.font_secondary') : '#656A81'; }
  private rule(): ResourceColor { return this.ui.isDark ? this.ui.palette.divider : '#ECEEF5'; }
  private label(bytes: number): string { return formatBytes(bytes).replace(/\.0+ /, ' '); }
  private used(): number {
    return (this.item.state.usage?.upload ?? 0) + (this.item.state.usage?.download ?? 0);
  }
  private total(): number { return this.item.state.usage?.total ?? 0; }
  private expiry(): number { return (this.item.state.usage?.expire ?? 0) * 1000; }
  private updated(): ResourceStr {
    const time = this.item.isSubscription ? this.item.state.updatedAt : this.item.updatedAt;
    if (time <= 0) { return ''; }
    return $r('app.string.sub_updated', uiResourceText(this.getUIContext(), formatUpdatedAgo(time, this.currentTime)));
  }

  @Builder
  Identity() {
    Row({ space: this.compact ? 14 : 12 }) {
      ProfileEmblem({
        item: this.item,
        store: this.store,
        active: !this.compact || this.store.selectedId() === this.item.id,
        edge: this.compact ? 42 : 44,
        radius: 14,
        motion: this.motion && !this.compact && !this.ghost,
        celebrate: this.promoted && !this.compact && !this.ghost
      })
      ProfileCaption({ item: this.item, store: this.store }).layoutWeight(1)
      if (this.store.pending === this.item.id || (this.compact && this.item.updating)) {
        LoadingProgress().width(24).height(24).color(this.ui.palette.brand)
      } else if (this.compact && this.store.selectedId() === this.item.id) {
        Text($r('app.string.sub_active_badge'))
          .fontFamily(this.ui.fontFamily).fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.ui.isDark ? '#67D9B0' : '#008765')
          .backgroundColor(this.ui.isDark ? '#203C39' : '#DAF7EA')
          .height(24).padding({ left: 9, right: 9 }).borderRadius(12)
      }
    }
    .width('100%').constraintSize({ minHeight: this.compact ? 55 : 52 })
  }

  @Builder
  Usage() {
    Row() {
      Text($r('app.string.sub_used', this.label(this.used())))
        .fontFamily(this.ui.fontFamily).fontColor(this.muted()).fontSize(13)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      if (this.total() > 0) {
        Text(this.label(this.total())).fontFamily(this.ui.fontFamily)
          .fontColor(this.muted()).fontWeight(FontWeight.Medium).fontSize(13)
      }
    }
    .width('100%').constraintSize({ minHeight: 22 })
    if (this.total() > 0) {
      Stack({ alignContent: Alignment.Start }) {
        Row().height(7).width(Math.min(100, Math.max(0, this.used() / this.total() * 100)) + '%')
          .linearGradient({ direction: GradientDirection.Right, colors: [['#8B65F3', 0], ['#DF79CC', 1]] })
          .borderRadius(4)
          .animation(this.motion && !this.ghost ? { duration: 360, curve: Curve.EaseOut } : { duration: 0 })
      }
      .width('100%').height(7).borderRadius(4).clip(true)
      .backgroundColor(this.ui.isDark ? this.ui.palette.track : '#EAECF4')
      .accessibilityLevel('no-hide-descendants')
    }
  }

  @Builder
  Validity() {
    Row({ space: 8 }) {
      Text(this.expiry() > 0 ? $r('app.string.usage_expire', formatDate(this.expiry()).replace(/-/g, '/')) :
        (this.item.isSubscription ? $r('app.string.sub_remote') : $r('app.string.sub_local')))
        .fontSize(13).fontFamily(this.ui.fontFamily)
        .fontColor(this.expiry() > 0 && this.expiry() <= this.currentTime ? $r('app.color.status_error') : this.muted())
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.updated()).fontFamily(this.ui.fontFamily).fontSize(13).fontColor(this.muted()).maxLines(1)
    }
    .width('100%').constraintSize({ minHeight: 23 })
  }

  @Builder
  ActionContent(label: Resource, icon: Resource, update: boolean) {
    Row({ space: 7 }) {
      if (update && this.item.updating) {
        LoadingProgress().height(17).width(17).color(this.ui.palette.brand)
      } else {
        VergaGlyph({ source: icon, edge: 17, ink: this.ui.palette.brand })
      }
      Text(update && this.item.updating ? $r('app.string.profile_detail_updating') : label)
        .fontFamily(this.ui.fontFamily).fontSize(14).fontWeight(FontWeight.Medium)
        .fontColor(this.ui.palette.brand).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
  }

  @Builder
  Action(label: Resource, icon: Resource, update: boolean) {
    if (this.ghost) {
      Row() {
        this.ActionContent(label, icon, update)
      }
      .height(40).layoutWeight(1).justifyContent(FlexAlign.Center)
    } else {
      Button({ type: ButtonType.Capsule }) {
        this.ActionContent(label, icon, update)
      }
      .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
      .padding(0).height(40).layoutWeight(1).backgroundColor(Color.Transparent)
      .enabled(!this.item.updating && this.store.pending === '')
      .clickEffect(this.motion ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
      .id(update ? 'subscription-update' : 'subscription-edit')
      .onClick((): void => { if (update) { this.onUpdate(); } else { this.onEdit(); } })
    }
  }

  @Builder
  private CardBody() {
    Stack({ alignContent: Alignment.TopStart }) {
      VergaSurface({ heightVp: 104, fadeBottom: true }).position({ x: 0, y: 0 })
      Column() {
        Column({ space: this.compact ? 10 : 12 }) {
          this.Identity()
          if (this.item.isSubscription && this.item.state.usage !== undefined &&
            (this.total() > 0 || this.used() > 0)) {
            this.Usage()
          }
          if (!this.compact) { this.Validity() }
        }
        .width('100%')
        if (!this.compact) {
          Divider().color(this.rule()).strokeWidth(1).margin({ top: 12, bottom: 7 })
          Row() {
            if (this.item.isSubscription) {
              this.Action($r('app.string.action_update'), $r('app.media.sub_update'), true)
              Divider().vertical(true).height(17).color(this.rule()).strokeWidth(1)
            }
            this.Action($r('app.string.edit_profile_title'), $r('app.media.sub_edit'), false)
          }.width('100%')
        }
      }
      .width('100%')
      .padding({ left: 21, right: 21, top: this.compact ? 15 : 7.5, bottom: this.compact ? 15 : 2.5 })
    }
    .width('100%')
  }

  @Builder
  private SwitchGlow() {
    if (this.glowAlpha > 0) {
      Column()
        .width('100%')
        .height('100%')
        .borderRadius(26)
        .border({ width: 2, color: this.emblemInk() })
        .opacity(this.glowAlpha)
        .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    if (!this.compact && !this.ghost) {
      Column() {
        this.CardBody()
      }
      .width('100%')
      .borderRadius(26)
      .clip(true)
      .backgroundColor(this.ui.palette.cardBackground)
      .overlay(this.SwitchGlow())
      .attributeModifier(this.ui.buttonLight('inline'))
      .clickEffect(this.motion && !this.item.updating && this.store.pending === '' ?
        { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
      .accessibilityDescription($r('app.string.profile_details_title'))
      .id('subscription-overview')
      .translate({ y: this.switchOffsetY })
      .scale({ x: this.switchScale, y: this.switchScale })
      .opacity(this.switchOpacity)
      .onClick((): void => {
        if (!this.item.updating && this.store.pending === '') {
          this.onOverview();
        }
      })
    } else {
      Column() {
        this.CardBody()
      }
      .width('100%')
      .borderRadius(this.ghost ? 0 : 26)
      .clip(!this.ghost)
      .backgroundColor(this.ghost ? Color.Transparent : this.ui.palette.cardBackground)
      .hitTestBehavior(this.ghost ? HitTestMode.None : HitTestMode.Default)
    }
  }
}
