import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { VergaGlyph } from '../../components/VergaGlyph';
import { qrScanSupported, readProfileQrPhoto, scanProfileQr } from '../../client/ProfileQrScanner';
import { ListSource } from '../../components/ListSource';
import { uiResourceText } from '../../components/ResourceText';
import { measureRowRect, rowCornerRadii } from '../../components/RowExpandTransition';
import {
  PrimaryButton, SecondaryButton, SETTLE_SPRING, SheetOptionCard, SheetOptionItem, SheetTitleBar
} from '../../components/SheetParts';
import { TabPage } from '../../components/TabPage';
import { HEADER_ACTION, PAGE_GUTTER, TAB_HEADER_HEIGHT } from '../../components/Theme';
import { errorString } from '../../shared/profiles/Errors';
import { confirmCustomDismiss, CustomProfileDraft } from './CustomProfileDraft';
import { CustomProfileEditor } from './CustomProfileEditor';
import { ProfileCard } from './ProfileCard';
import {
  PROFILE_ALTERNATIVE_RADIUS, PROFILE_IMPORT_CORNERS, PROFILE_IMPORT_LINK_ID, PROFILE_SUMMARY_CORNERS,
  ProfileRowOrigin, profileCardRowId
} from './ProfileRowMeta';
import { ProfileDetails } from './ProfileDetails';
import { ProfileDraft } from './ProfileDraft';
import { confirmProfileEditorDismiss, ProfileEditor } from './ProfileEditor';
import { describeError } from './ProfileErrors';
import { ProfileQrShare } from './ProfileQrShare';
import { ProfileBatchResult, ProfileItem, ProfileStore } from './Profiles';
import { ProfileResults } from './ProfileResults';
import { ProfileSortSheet } from './ProfileSortSheet';

type ProfileAddChoice = 'file' | 'link' | 'custom' | 'camera' | 'photo';

@ComponentV2
export struct ProfilesPage {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require store: ProfileStore;
  @Param @Require scroller: Scroller;
  @Param transitionHostId: string = '';
  @Event onImport: (source: string, origin?: ProfileRowOrigin) => void =
    (_source: string, _origin?: ProfileRowOrigin): void => {};
  @Event onOverview: (id: string, origin?: ProfileRowOrigin) => void =
    (_id: string, _origin?: ProfileRowOrigin): void => {};
  @Event onExtension: (profile: string, origin?: ProfileRowOrigin) => void =
    (_profile: string, _origin?: ProfileRowOrigin): void => {};
  @Event onRuntimePreview: (profile: string, name: string, origin?: ProfileRowOrigin) => void =
    (_profile: string, _name: string, _origin?: ProfileRowOrigin): void => {};
  @Event onScrollDirection: (down: boolean) => void = (): void => {};
  @Param topInset: number = 0;
  @Param visible: boolean = true;
  @Param reduceMotion: boolean = false;
  @Local detailShown: boolean = false;
  @Local private firstOtherId: string = '';
  @Local private lastOtherId: string = '';
  private afterDetailSheet?: () => void;
  @Local detailItem: ProfileItem | undefined = undefined;
  @Local addMenuShown: boolean = false;
  @Local private scanningQr: boolean = false;
  @Local private qrShareShown: boolean = false;
  @Local private qrShareSource: string = '';
  @Local editShown: boolean = false;
  @Local draft: ProfileDraft | undefined = undefined;
  @Local customDraft: CustomProfileDraft | undefined = undefined;
  @Local sortShown: boolean = false;
  @Local private sortDirty: boolean = false;
  @Local private sortSaving: boolean = false;
  @Local private sortDiscardRequested: boolean = false;
  @Local resultShown: boolean = false;
  @Local result: ProfileBatchResult | undefined = undefined;
  @Local removeShown: boolean = false;
  @Local removeItem: ProfileItem | undefined = undefined;
  @Local removing: boolean = false;
  @Local currentTime: number = Date.now();
  @Local private demotedId: string = '';
  @Local private switchSerial: number = 0;
  private previousSelectedId: string = '';
  private rows: ListSource<ProfileItem> = new ListSource<ProfileItem>();
  private clockTimer: number = -1;
  private clockInView: boolean = false;
  private activeActions: number = 0;
  private reportedApplyError: string = '';
  private pendingResult: boolean = false;
  private pendingResultError: string = '';
  private addChoice: ProfileAddChoice | undefined = undefined;
  private pendingQr: string = '';
  private pendingQrError: string = '';
  private mounted: boolean = false;
  private readonly canScanQr: boolean = qrScanSupported();

  private clockVisible(visible: boolean): void {
    this.clockInView = visible;
    if (this.clockTimer !== -1) { clearInterval(this.clockTimer); this.clockTimer = -1; }
    if (visible && this.visible) {
      this.currentTime = Date.now();
      this.clockTimer = setInterval((): void => { this.currentTime = Date.now(); }, 60000);
      this.showQrResult();
    }
    this.consumeApplyError();
  }

  aboutToDisappear(): void { this.mounted = false; this.clockVisible(false); }

  @Monitor('visible')
  onVisibilityChange(): void { this.clockVisible(this.clockInView); }

  aboutToAppear(): void {
    this.mounted = true;
    this.onItemsChanged();
  }

  @Computed
  get currentItem(): ProfileItem | undefined {
    return this.store.find(this.store.selectedId());
  }

  @Monitor('store.items', 'store.current')
  onItemsChanged(): void {
    const selectedId = this.store.selectedId();
    const switched = this.previousSelectedId !== '' && selectedId !== '' &&
      this.previousSelectedId !== selectedId;
    if (switched) {
      this.demotedId = this.previousSelectedId;
      this.switchSerial++;
    } else if (selectedId === '' || this.store.find(this.demotedId) === undefined) {
      this.demotedId = '';
    }
    this.previousSelectedId = selectedId;
    const nextRows = this.store.items.filter((item: ProfileItem): boolean => item.id !== selectedId);
    this.firstOtherId = nextRows.length > 0 ? nextRows[0].id : '';
    this.lastOtherId = nextRows.length > 0 ? nextRows[nextRows.length - 1].id : '';
    if (switched && !this.reduceMotion && this.visible && this.clockInView) {
      this.getUIContext().animateTo({ curve: SETTLE_SPRING }, (): void => {
        this.rows.replace(nextRows);
      });
    } else {
      this.rows.replace(nextRows);
    }
  }

  private otherRowIndex(id: string): number {
    const count = this.rows.totalCount();
    for (let i = 0; i < count; i++) {
      if (this.rows.getData(i).id === id) {
        return i;
      }
    }
    return 0;
  }

  @Monitor('store.applyError')
  onApplyErrorChanged(): void {
    if (this.store.applyError === '') { this.reportedApplyError = ''; }
    this.consumeApplyError();
  }

  private consumeApplyError(): void {
    if (this.consumeBatchResult()) { return; }
    if (this.draft?.saving === true || (this.editShown && this.draft?.error === this.store.applyError)) {
      this.reportedApplyError = this.store.applyError;
      return;
    }
    if (this.activeActions === 0) { this.reportResult(undefined); }
  }

  private consumeBatchResult(): boolean {
    const result = this.result;
    if (!this.pendingResult || result === undefined) { return false; }
    if (!this.visible || !this.clockInView) { return true; }
    this.pendingResult = false;
    this.reportedApplyError = this.pendingResultError;
    if (result.failures.length === 1) {
      const failure = result.failures[0];
      this.toast($r('app.string.profile_update_failed', failure.name,
        uiResourceText(this.getUIContext(), describeError(failure.error))));
    } else {
      this.resultShown = true;
    }
    return true;
  }

  private reportResult(failure: string | undefined, success?: ResourceStr, errorMessage?: ResourceStr): void {
    if (!this.visible || !this.clockInView) { return; }
    const applyError = this.store.applyError;
    const error = failure ?? (applyError !== '' && applyError !== this.reportedApplyError ? applyError : undefined);
    if (error !== undefined) {
      // 手动结果与状态监听共用消费记录，避免同次失败弹出两次提示。
      this.reportedApplyError = applyError;
      this.toast(failure !== undefined && errorMessage !== undefined ? errorMessage : describeError(error));
    } else if (success !== undefined) {
      this.toast(success);
    }
  }

  private toast(message: ResourceStr): void {
    if (this.visible && this.clockInView) {
      const ui = this.getUIContext();
      ui.getPromptAction().showToast({ message: uiResourceText(ui, message) });
    }
  }
  private openAdd(source: string = '', origin?: ProfileRowOrigin): void {
    if (!this.scanningQr) { this.onImport(source, origin); }
  }

  private measureCardOrigin(item: ProfileItem, selected: boolean, index: number): ProfileRowOrigin | undefined {
    if (this.reduceMotion || this.transitionHostId === '') {
      return undefined;
    }
    const rowId = profileCardRowId(item.id);
    const corners = selected ? PROFILE_SUMMARY_CORNERS :
      rowCornerRadii(index, this.rows.totalCount(), PROFILE_ALTERNATIVE_RADIUS);
    const rect = measureRowRect(this.getUIContext(), rowId, this.transitionHostId, corners);
    if (rect === undefined) {
      return undefined;
    }
    return {
      kind: 'card',
      profileId: item.id,
      wasSelected: selected,
      itemCount: this.store.items.length,
      rowId: rowId,
      rect: rect,
      snapshot: item
    };
  }

  private measureImportLinkOrigin(): ProfileRowOrigin | undefined {
    if (this.reduceMotion || this.transitionHostId === '') {
      return undefined;
    }
    const rect = measureRowRect(this.getUIContext(), PROFILE_IMPORT_LINK_ID, this.transitionHostId,
      PROFILE_IMPORT_CORNERS);
    if (rect === undefined) {
      return undefined;
    }
    return {
      kind: 'importLink',
      profileId: '',
      wasSelected: false,
      itemCount: this.store.items.length,
      rowId: PROFILE_IMPORT_LINK_ID,
      rect: rect
    };
  }
  private openEdit(item: ProfileItem): void {
    if (item.type === 'custom') { this.customDraft = new CustomProfileDraft(item); }
    else { this.draft = new ProfileDraft(item); }
    this.editShown = true;
  }

  private openSort(): void {
    this.sortDirty = false;
    this.sortSaving = false;
    this.sortDiscardRequested = false;
    this.sortShown = true;
  }

  private showAddMenu(): void {
    this.addChoice = undefined;
    this.addMenuShown = true;
  }

  private finishAddMenu(): void {
    const choice = this.addChoice;
    this.addChoice = undefined;
    if (!this.visible) { return; }
    if (choice === 'file') { this.importLocal(); }
    else if (choice === 'link') { this.openAdd(); }
    else if (choice === 'custom') { this.customDraft = new CustomProfileDraft(); this.editShown = true; }
    else if (choice === 'camera' || choice === 'photo') { this.importQr(choice === 'camera'); }
  }

  private async importQr(camera: boolean): Promise<void> {
    if (this.scanningQr) { return; }
    this.scanningQr = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const source = camera ? await scanProfileQr(context) : await readProfileQrPhoto();
      if (this.mounted) { this.pendingQr = source ?? ''; }
    } catch (error) {
      if (this.mounted) { this.pendingQrError = errorString(error as Object); }
    } finally {
      this.scanningQr = false;
      this.showQrResult();
    }
  }

  private showQrResult(): void {
    if (!this.mounted || !this.visible || !this.clockInView) { return; }
    const source = this.pendingQr;
    const failure = this.pendingQrError;
    this.pendingQr = '';
    this.pendingQrError = '';
    if (source !== '') { this.openAdd(source); }
    if (failure !== '') { this.toast(describeError(failure)); }
  }

  private async importLocal(): Promise<void> {
    this.activeActions++;
    try {
      const failure = await this.store.importLocal();
      this.reportResult(failure, undefined,
        failure === undefined ? undefined :
          $r('app.string.import_failed', uiResourceText(this.getUIContext(), describeError(failure))));
    } finally { this.activeActions--; this.consumeApplyError(); }
  }
  private async select(item: ProfileItem): Promise<void> {
    this.activeActions++;
    try {
      const failure = await this.store.select(item.id);
      this.reportResult(failure, undefined,
        failure === undefined ? undefined :
          $r('app.string.profile_switch_failed', uiResourceText(this.getUIContext(), describeError(failure))));
    } finally { this.activeActions--; this.consumeApplyError(); }
  }
  private async update(item: ProfileItem): Promise<void> {
    this.activeActions++;
    try {
      const failure = await this.store.update(item.id);
      this.reportResult(failure, $r('app.string.profile_updated_toast'),
        failure === undefined ? undefined :
          $r('app.string.download_failed', uiResourceText(this.getUIContext(), describeError(failure))));
    } finally { this.activeActions--; this.consumeApplyError(); }
  }
  private async updateAll(): Promise<void> {
    this.activeActions++;
    try {
      const result: ProfileBatchResult = await this.store.updateAll();
      this.result = result;
      this.pendingResult = result.failures.length > 0;
      this.pendingResultError = this.store.applyError;
    } finally { this.activeActions--; this.consumeApplyError(); }
  }
  private async export(item: ProfileItem): Promise<void> {
    const failure = await this.store.export(item.id);
    if (failure !== undefined) { this.toast(describeError(failure)); }
  }
  private async copyLink(source: string): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, source);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast($r('app.string.copied'));
    } catch (e) { this.toast(describeError('io')); }
  }
  private confirmRemove(item: ProfileItem): void {
    if (this.removing) { return; }
    this.removeItem = item;
    this.removeShown = true;
  }

  private async remove(): Promise<void> {
    const item = this.removeItem;
    if (item === undefined || this.removing) { return; }
    this.removing = true;
    this.activeActions++;
    try {
      const failure = await this.store.remove(item.id);
      this.reportResult(failure);
      this.removeShown = false;
    } finally {
      this.removing = false;
      this.activeActions--;
      this.consumeApplyError();
    }
  }

  @Builder
  RemoveSheet() {
    if (this.removeItem !== undefined) {
      Column({ space: 14 }) {
        SheetTitleBar({
          heading: $r('app.string.delete_confirm_title', this.removeItem.name),
          subheading: $r('app.string.delete_confirm_message'),
          closable: !this.removing,
          onClose: (): void => { this.removeShown = false; }
        })
        Row({ space: 10 }) {
          SecondaryButton({
            label: $r('app.string.action_cancel'),
            available: !this.removing,
            onPress: (): void => { this.removeShown = false; }
          }).layoutWeight(1)
          PrimaryButton({
            label: $r('app.string.action_delete'),
            busyLabel: $r('app.string.action_delete'),
            danger: true,
            busy: this.removing,
            available: this.store.canRemove(this.removeItem.id),
            onPress: (): void => { this.remove(); }
          }).layoutWeight(1)
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 24 })
    }
  }

  @Builder
  Header() {
    Row({ space: 10 }) {
      Text($r('app.string.tab_profiles')).fontFamily(this.appStyle.fontFamily).fontSize(27)
        .lineHeight(38).letterSpacing(-0.3).fontWeight(FontWeight.Bold)
        .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.store.items.some((item: ProfileItem): boolean => item.isSubscription)) {
        Button({ type: ButtonType.Circle }) {
          if (this.store.updatingAll) {
            LoadingProgress().width(21).height(21).color(this.appStyle.palette.brand)
          } else {
            VergaGlyph({ source: $r('app.media.sub_reload'), edge: 21,
              ink: this.appStyle.isDark ? $r('sys.color.icon_primary') : '#191B2E' })
          }
        }
        .stateEffect(false).attributeModifier(this.appStyle.buttonLight())
        .attributeModifier(HEADER_ACTION).backgroundColor(this.appStyle.palette.cardBackground)
        .id('subscriptions-refresh').accessibilityText($r('app.string.action_update_all'))
        .enabled(!this.store.updatingAll).onClick((): void => { this.updateAll(); })
      }
      Button({ type: ButtonType.Circle }) {
        VergaGlyph({ source: $r('app.media.sub_add'), edge: 21, ink: this.appStyle.palette.onBrand })
      }
      .stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
      .attributeModifier(HEADER_ACTION).backgroundColor(this.appStyle.palette.brand)
      .id('subscriptions-add').accessibilityText($r('app.string.action_add_subscription'))
      .enabled(this.store.loaded && this.store.loadError === '' && !this.scanningQr)
      .onClick((): void => this.openAdd())
      .gesture(LongPressGesture().onAction((): void => this.showAddMenu()))
    }
    .width('100%').height(TAB_HEADER_HEIGHT).padding({ left: 20, right: 20 })
  }

  @Builder
  Content() {
    TabPage({ title: $r('app.string.tab_profiles'), topInset: this.topInset, scroller: this.scroller,
      noProfile: this.store.loaded && this.store.loadError === '' && this.store.items.length === 0,
      customTitle: true, titleContent: (): void => this.Header(), gutter: 20,
      motion: !this.reduceMotion, visible: this.visible, onEmptyAction: (): void => this.openAdd(),
      listMode: true, listSpacing: 0, onScrollDirection: (down: boolean): void => this.onScrollDirection(down),
      content: (): void => this.ProfileList() })
  }

  @Builder
  GroupHeading(label: Resource, spaced: boolean) {
    Text(label).fontFamily(this.appStyle.fontFamily).fontSize(14).lineHeight(20).fontWeight(FontWeight.Medium)
      .fontColor(this.appStyle.isDark ? $r('sys.color.font_secondary') : '#656A81')
      .width('100%').height(36).padding({ left: 3 }).margin({ top: spaced ? 18 : 0 })
  }

  @Builder
  ImportButton(label: Resource, icon: Resource, method: ProfileAddChoice) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 8 }) {
        VergaGlyph({ source: icon, edge: 23, ink: this.appStyle.palette.brand })
        Text(label).fontFamily(this.appStyle.fontFamily).fontSize(14).lineHeight(20).fontWeight(FontWeight.Medium)
          .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
          .textAlign(TextAlign.Center).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .stateEffect(false).attributeModifier(this.appStyle.buttonLight('inline'))
    .layoutWeight(1).height(94).padding({ left: 4, right: 4 }).borderRadius(20)
    .backgroundColor(this.appStyle.palette.cardBackground).id('subscription-import-' + method)
    .clickEffect(this.reduceMotion ? null : { level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .enabled(!this.scanningQr)
    .onClick((): void => {
      if (method === 'file') { this.importLocal(); }
      else if (method === 'camera') { this.importQr(true); }
      else { this.openAdd('', this.measureImportLinkOrigin()); }
    })
  }

  @Builder
  QuickImport() {
    Column() {
      this.GroupHeading($r('app.string.sub_quick'), true)
      Row({ space: 10 }) {
        this.ImportButton($r('app.string.profile_detail_link'), $r('app.media.sub_quick_link'), 'link')
        if (this.canScanQr) {
          this.ImportButton($r('app.string.sub_scan'), $r('app.media.sub_quick_scan'), 'camera')
        }
        this.ImportButton($r('app.string.sub_local'), $r('app.media.sub_quick_folder'), 'file')
      }
      .width('100%').height(100)
    }
    .width('100%')
  }

  private currentCardTransition(): TransitionEffect {
    if (this.reduceMotion || this.switchSerial === 0) {
      return TransitionEffect.IDENTITY;
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 68 }))
        .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }))
        .animation({ curve: curves.responsiveSpringMotion(0.48, 0.74) }),
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 40 }))
        .combine(TransitionEffect.scale({ x: 0.91, y: 0.91 }))
        .animation({ duration: 240, curve: Curve.EaseIn })
    );
  }

  @Builder
  ProfileList() {
    if (!this.store.loaded) {
      ListItem() { LoadingProgress().width(32).height(32).color(this.appStyle.palette.brand) }
    } else if (this.store.loadError !== '') {
      ListItem() {
        Column({ space: 12 }) {
          Text($r('app.string.profile_load_error', uiResourceText(this.getUIContext(), describeError(this.store.loadError))))
            .fontFamily(this.appStyle.fontFamily).fontColor($r('app.color.status_error'))
          Button($r('app.string.action_update')).stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
              .fontFamily(this.appStyle.fontFamily)
            .onClick((): void => this.store.retryLoad())
        }.width('100%').padding(16)
      }
    } else {
      if (this.currentItem !== undefined) {
        ListItem() {
          Column() {
            this.GroupHeading($r('app.string.sub_heading_current'), false)
            // 按 item.id 重建当前订阅卡片而非按值传入多参 @Builder，确保切换订阅时名称、图标与用量实时更新并完整播放升入/淡出转场。
            Stack({ alignContent: Alignment.Top }) {
              ForEach(this.currentItem !== undefined ? [this.currentItem] : [], (item: ProfileItem) => {
                Column() {
                  ProfileCard({
                    item: item, store: this.store, motion: !this.reduceMotion, selected: true,
                    promoted: this.switchSerial > 0,
                    currentTime: this.currentTime,
                    first: true, last: true,
                    onOverview: (): void => this.onOverview(item.id, this.measureCardOrigin(item, true, 0)),
                    onSort: (): void => this.openSort(),
                    applying: this.store.pending === item.id,
                    running: this.store.coreReady && this.store.running === item.id,
                    removable: this.store.canRemove(item.id),
                    onSelect: (): void => { this.select(item); },
                    onEdit: (): void => this.openEdit(item),
                    onRemove: (): void => this.confirmRemove(item),
                    onCopy: (): void => { this.copyLink(item.url); },
                    onExport: (): void => { this.export(item); },
                    onShare: (): void => { this.qrShareSource = item.url; this.qrShareShown = true; },
                    onUpdate: (): void => { this.update(item); },
                    extensionAvailable: item.type !== 'custom',
                    onExtension: (): void => this.onExtension(item.id, this.measureCardOrigin(item, true, 0)),
                    runtimePreviewAvailable: true,
                    onRuntimePreview: (): void =>
                      this.onRuntimePreview(item.id, item.name, this.measureCardOrigin(item, true, 0)),
                    onDetails: (): void => { this.detailItem = item; this.detailShown = true; }
                  })
                }
                .width('100%')
                .id(item.id === this.store.selectedId() ? profileCardRowId(item.id) : '')
                .transition(this.currentCardTransition())
              }, (item: ProfileItem): string => item.id)
            }
            .width('100%')
          }.width('100%')
        }
      }
      if (this.store.items.length > (this.currentItem === undefined ? 0 : 1)) {
        ListItem() { this.GroupHeading($r('app.string.sub_heading_other'), this.currentItem !== undefined) }
        LazyForEach(this.rows, (item: ProfileItem) => {
          ListItem() {
            Column() {
              ProfileCard({
                item: item, store: this.store, motion: !this.reduceMotion, selected: false,
                currentTime: this.currentTime,
                first: item.id === this.firstOtherId, last: item.id === this.lastOtherId,
                arrived: item.id === this.demotedId,
                arriveSerial: this.switchSerial,
                onOverview: (): void => this.onOverview(item.id, this.measureCardOrigin(item, false, this.otherRowIndex(item.id))),
                onSort: (): void => this.openSort(),
                applying: this.store.pending === item.id,
                running: this.store.coreReady && this.store.running === item.id,
                removable: this.store.canRemove(item.id),
                onSelect: (): void => { this.select(item); },
                onEdit: (): void => this.openEdit(item),
                onRemove: (): void => this.confirmRemove(item),
                onCopy: (): void => { this.copyLink(item.url); },
                onExport: (): void => { this.export(item); },
                onShare: (): void => { this.qrShareSource = item.url; this.qrShareShown = true; },
                onUpdate: (): void => { this.update(item); },
                extensionAvailable: item.type !== 'custom',
                onExtension: (): void => this.onExtension(item.id, this.measureCardOrigin(item, false, this.otherRowIndex(item.id))),
                runtimePreviewAvailable: true,
                onRuntimePreview: (): void =>
                  this.onRuntimePreview(item.id, item.name, this.measureCardOrigin(item, false, this.otherRowIndex(item.id))),
                onDetails: (): void => { this.detailItem = item; this.detailShown = true; }
              })
            }
            .width('100%')
            .id(profileCardRowId(item.id))
          }
        }, (item: ProfileItem): string => item.id)
      }
      ListItem() { this.QuickImport() }
    }
  }

  @Builder
  EditSheet() {
    if (this.customDraft !== undefined) {
      CustomProfileEditor({ store: this.store, draft: this.customDraft,
        onClose: (): void => { this.editShown = false; } })
    } else if (this.draft !== undefined) {
      ProfileEditor({ store: this.store, draft: this.draft, visible: this.visible && this.editShown, onSaved: (): void => {
        if (this.draft !== undefined) { this.draft.saving = false; }
        this.editShown = false;
      }, onClose: (): void => confirmProfileEditorDismiss(this.getUIContext(), this.draft,
        (): void => { this.editShown = false; }) })
    }
  }

  private addOptions(): SheetOptionItem[] {
    const items: SheetOptionItem[] = [
      { key: 'file', title: $r('app.string.profile_import_file'), icon: $r('sys.symbol.doc_text') },
      { key: 'link', title: $r('app.string.profile_import_link'), icon: $r('sys.symbol.link') }
    ];
    if (this.canScanQr) {
      items.push(
        { key: 'camera', title: $r('app.string.profile_qr_scan'), icon: $r('sys.symbol.qrcode') },
        { key: 'photo', title: $r('app.string.profile_qr_photo'), icon: $r('sys.symbol.picture') }
      );
    }
    items.push({ key: 'custom', title: $r('app.string.custom_create'), icon: $r('sys.symbol.plus') });
    return items;
  }

  @Builder
  AddMenu() {
    Column({ space: 14 }) {
      SheetTitleBar({
        heading: $r('app.string.action_add'),
        onClose: (): void => { this.addMenuShown = false; }
      })
      SheetOptionCard({
        options: this.addOptions(),
        onSelect: (key: string): void => {
          this.addChoice = key as ProfileAddChoice;
          this.addMenuShown = false;
        }
      })
    }
    .width('100%')
    .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 24 })
  }

  private settleSort(apply: () => void): void {
    if (!this.reduceMotion) {
      this.getUIContext().animateTo({ curve: SETTLE_SPRING }, apply);
    } else {
      apply();
    }
  }

  private requestSortDismiss(dismiss: () => void): void {
    if (this.sortSaving) {
      return;
    }
    if (this.sortDirty) {
      if (!this.sortDiscardRequested) {
        this.settleSort((): void => { this.sortDiscardRequested = true; });
      }
      return;
    }
    dismiss();
  }

  @Builder
  SortSheet() {
    ProfileSortSheet({
      store: this.store,
      motion: !this.reduceMotion,
      compact: this.store.items.length <= 6,
      discardRequested: this.sortDiscardRequested,
      onDirtyChange: (dirty: boolean): void => { this.sortDirty = dirty; },
      onSavingChange: (saving: boolean): void => { this.sortSaving = saving; },
      onResume: (): void => {
        if (this.sortDiscardRequested) {
          this.settleSort((): void => { this.sortDiscardRequested = false; });
        }
      },
      onDiscard: (): void => {
        this.sortDirty = false;
        this.sortDiscardRequested = false;
        this.sortShown = false;
      },
      onSaved: (): void => {
        this.sortDirty = false;
        this.sortSaving = false;
        this.sortDiscardRequested = false;
        this.sortShown = false;
      },
      onCancel: (): void => this.requestSortDismiss((): void => { this.sortShown = false; })
    })
  }
  @Builder
  ResultSheet() {
    Column() { if (this.result !== undefined) { ProfileResults({ result: this.result }) } }
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 8, bottom: 24 })
  }

  @Builder
  DetailSheet() {
    if (this.detailItem !== undefined) {
      ProfileDetails({ store: this.store, item: this.detailItem,
        runtimePreviewAvailable: true,
        onRuntimePreview: (): void => {
          const item = this.detailItem;
          this.afterDetailSheet = item !== undefined ?
            (): void => { this.onRuntimePreview(item.id, item.name); } : undefined;
          this.detailShown = false;
        },
        onEdit: (): void => {
          const item = this.detailItem;
          this.afterDetailSheet = item !== undefined ?
            (): void => { this.openEdit(item); } : undefined;
          this.detailShown = false;
        } })
    }
  }

  @Builder
  ShareSheet() {
    ProfileQrShare({ source: this.qrShareSource, onCopy: (): void => { this.copyLink(this.qrShareSource); } })
  }

  @Builder
  PageSheets() {
    Column() {
      Column() {
        Column() {
          Column() {
          Column() { this.Content() }
            .width('100%').height('100%')
            .bindSheet($$this.editShown, this.EditSheet(), {
              scrollSizeMode: ScrollSizeMode.CONTINUOUS,
              height: SheetSize.LARGE, systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
              keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
              onWillDismiss: (action: DismissSheetAction): void => {
                if (this.customDraft !== undefined) {
                  confirmCustomDismiss(this.getUIContext(), this.customDraft, (): void => action.dismiss());
                } else { confirmProfileEditorDismiss(this.getUIContext(), this.draft, (): void => action.dismiss()); }
              },
              onDisappear: (): void => { this.draft = undefined; this.customDraft = undefined; } })
          }
          .width('100%').height('100%')
          .bindSheet($$this.detailShown, this.DetailSheet(), { scrollSizeMode: ScrollSizeMode.CONTINUOUS, title: { title: $r('app.string.profile_details_title') },
            height: SheetSize.LARGE, systemMaterial: this.appStyle.sheetMaterial(), showClose: true,
            onDisappear: (): void => {
              const next = this.afterDetailSheet;
              this.afterDetailSheet = undefined;
              next?.();
            } })
        }
        .width('100%').height('100%')
        .bindSheet($$this.sortShown, this.SortSheet(), {
          scrollSizeMode: ScrollSizeMode.CONTINUOUS,
          height: this.store.items.length <= 6 ? SheetSize.FIT_CONTENT : SheetSize.LARGE,
          preferType: SheetType.BOTTOM,
          systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
          onWillDismiss: (action: DismissSheetAction): void => this.requestSortDismiss((): void => action.dismiss()),
          onDisappear: (): void => {
            this.sortDirty = false;
            this.sortSaving = false;
            this.sortDiscardRequested = false;
          }
        })
      }
      .width('100%').height('100%')
      .bindSheet($$this.resultShown, this.ResultSheet(), { scrollSizeMode: ScrollSizeMode.CONTINUOUS, title: { title: $r('app.string.action_update_all') },
        height: SheetSize.FIT_CONTENT, systemMaterial: this.appStyle.sheetMaterial(), showClose: true })
    }
    .width('100%').height('100%')
    .onVisibleAreaChange([0.0, 1.0], (visible: boolean, ratio: number): void => this.clockVisible(visible && ratio > 0))
  }

  build() {
    Column() {
      Column() {
        Column() { this.PageSheets() }
          .width('100%').height('100%')
          .bindSheet($$this.qrShareShown, this.ShareSheet(), {
            scrollSizeMode: ScrollSizeMode.CONTINUOUS,
            title: { title: $r('app.string.profile_qr_share') }, height: SheetSize.FIT_CONTENT,
            systemMaterial: this.appStyle.sheetMaterial(), showClose: true,
            onDisappear: (): void => { this.qrShareSource = ''; }
          })
      }
      .width('100%').height('100%')
      .bindSheet($$this.addMenuShown, this.AddMenu(), {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS,
        height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM,
        systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
        onDisappear: (): void => this.finishAddMenu()
      })
    }
    .width('100%').height('100%')
    .bindSheet($$this.removeShown, this.RemoveSheet(), {
      scrollSizeMode: ScrollSizeMode.CONTINUOUS,
      height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM,
      systemMaterial: this.appStyle.sheetMaterial(), showClose: false, enableOutsideInteractive: false,
      onWillDismiss: (action: DismissSheetAction): void => { if (!this.removing) { action.dismiss(); } },
      onDisappear: (): void => { if (!this.removeShown) { this.removeItem = undefined; } }
    })
  }
}
