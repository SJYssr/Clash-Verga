import { pasteboard } from '@kit.BasicServicesKit';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { ProfilePageTitle } from './ProfilePageTitle';
import { formatUpdatedAgo } from '../../components/Format';
import { uiResourceText } from '../../components/ResourceText';
import { ScrollDestination } from '../../components/ScrollDestination';
import { PrimaryButton, SecondaryButton, SheetOptionCard, SheetOptionItem, SheetTitleBar } from '../../components/SheetParts';
import { VergaGlyph } from '../../components/VergaGlyph';
import { VergaTile, VERGA_TILE_GAP } from '../../components/VergaTile';
import { confirmCustomDismiss, CustomProfileDraft } from './CustomProfileDraft';
import { CustomProfileEditor } from './CustomProfileEditor';
import { ProfileActionRow } from './ProfileActionRow';
import { ProfileDraft } from './ProfileDraft';
import { confirmProfileEditorDismiss, ProfileEditor } from './ProfileEditor';
import { describeError } from './ProfileErrors';
import { ProfileSummaryCard } from './ProfileSummaryCard';
import { ProfileItem, ProfileStore } from './Profiles';

@ComponentV2
export struct ProfileOverviewPage {
  @Local private ui: AppearanceState = appAppearance;
  @Param @Require store: ProfileStore;
  @Param @Require profileId: string;
  @Event onClose: () => void = (): void => {};
  @Local private visible: boolean = false;
  @Local private now: number = Date.now();
  @Local private selecting: boolean = false;
  @Local private pendingAuto: boolean | undefined = undefined;
  @Local private editShown: boolean = false;
  @Local private draft: ProfileDraft | undefined = undefined;
  @Local private customDraft: CustomProfileDraft | undefined = undefined;
  @Local private removeShown: boolean = false;
  @Local private removing: boolean = false;
  @Local private linkShown: boolean = false;
  private pendingLinkAction: 'copy' | 'edit' | '' = '';
  private removed: boolean = false;
  private clock: number = -1;

  @Computed
  get item(): ProfileItem | undefined {
    return this.store.find(this.profileId);
  }

  @Computed
  get busy(): boolean {
    return this.selecting || this.removing || this.pendingAuto !== undefined ||
      this.store.pending !== '' || this.item?.updating === true;
  }

  private showPage(shown: boolean): void {
    this.visible = shown;
    if (this.clock !== -1) { clearInterval(this.clock); this.clock = -1; }
    if (shown && this.item?.isSubscription) {
      this.now = Date.now();
      this.clock = setInterval((): void => { this.now = Date.now(); }, 60000);
    }
  }

  aboutToDisappear(): void { this.showPage(false); }

  private updated(): ResourceStr {
    const stamp = this.item?.state.updatedAt ?? 0;
    if (stamp <= 0) { return ''; }
    return $r('app.string.sub_updated', uiResourceText(this.getUIContext(), formatUpdatedAgo(stamp, this.now)));
  }

  private toast(message: ResourceStr): void {
    if (this.visible) {
      const ui = this.getUIContext();
      ui.getPromptAction().showToast({ message: uiResourceText(ui, message) });
    }
  }

  private async select(): Promise<void> {
    if (this.busy) { return; }
    this.selecting = true;
    try {
      const failure = await this.store.select(this.profileId);
      if (failure !== undefined) {
        this.toast($r('app.string.profile_switch_failed', uiResourceText(this.getUIContext(), describeError(failure))));
      } else if (this.visible) { this.onClose(); }
    } finally { this.selecting = false; }
  }

  private async update(): Promise<void> {
    if (this.busy) { return; }
    const failure = await this.store.update(this.profileId);
    if (failure !== undefined) {
      this.toast($r('app.string.download_failed', uiResourceText(this.getUIContext(), describeError(failure))));
    } else if (this.visible) {
      this.toast($r('app.string.profile_updated_toast'));
      this.onClose();
    }
  }

  private async setAuto(isOn: boolean): Promise<void> {
    const item = this.item;
    if (this.busy || !item?.isSubscription || isOn === item.autoUpdate) { return; }
    this.pendingAuto = isOn;
    try {
      const failure = await this.store.edit(item.id, {
        name: item.name, url: item.url, autoUpdate: isOn, intervalMinutes: item.intervalMinutes,
        baseName: item.name, baseUrl: item.url, baseAgeSecretKey: item.ageSecretKey
      });
      if (failure !== undefined) { this.toast(describeError(failure)); }
    } finally { this.pendingAuto = undefined; }
  }

  private async copyLink(): Promise<void> {
    const item = this.item;
    if (!item?.isSubscription || item.url === '') { return; }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.url);
      await pasteboard.getSystemPasteboard().setData(data);
      this.toast($r('app.string.copied'));
    } catch (_error) { this.toast(describeError('io')); }
  }

  private linkOptions(): void {
    if (this.busy) { return; }
    this.pendingLinkAction = '';
    this.linkShown = true;
  }

  private linkSheetOptions(): SheetOptionItem[] {
    return [
      {
        key: 'copy',
        title: $r('app.string.action_copy_link'),
        icon: $r('sys.symbol.rectangle_on_rectangle')
      },
      {
        key: 'edit',
        title: $r('app.string.action_edit_link'),
        icon: $r('sys.symbol.pencil_line')
      }
    ];
  }

  private finishLinkAction(): void {
    const action = this.pendingLinkAction;
    this.pendingLinkAction = '';
    if (!this.visible || action === '') { return; }
    if (action === 'copy') {
      this.copyLink();
    } else if (action === 'edit') {
      this.openEditor();
    }
  }

  private openEditor(): void {
    const item = this.item;
    if (this.busy || item === undefined) { return; }
    if (item.type === 'custom') { this.customDraft = new CustomProfileDraft(item); }
    else { this.draft = new ProfileDraft(item); }
    this.editShown = true;
  }

  private dismissEditor(dismiss: () => void): void {
    if (this.customDraft !== undefined) { confirmCustomDismiss(this.getUIContext(), this.customDraft, dismiss); }
    else { confirmProfileEditorDismiss(this.getUIContext(), this.draft, dismiss); }
  }

  private async remove(): Promise<void> {
    if (this.busy || !this.store.canRemove(this.profileId)) { return; }
    this.removing = true;
    try {
      const failure = await this.store.remove(this.profileId);
      this.removed = failure === undefined;
      if (failure !== undefined) { this.toast(describeError(failure)); }
      this.removeShown = false;
    } finally { this.removing = false; }
  }

  @Builder
  Header() {
    ProfilePageTitle({ onBack: (): void => this.onClose(),
      titleText: this.item?.isSubscription ? $r('app.string.profile_overview_title') :
      $r('app.string.profile_details_title') })
  }

  @Builder
  Editor() {
    if (this.customDraft !== undefined) {
      CustomProfileEditor({ store: this.store, draft: this.customDraft,
        onClose: (): void => { this.editShown = false; } })
    } else if (this.draft !== undefined) {
      ProfileEditor({ store: this.store, draft: this.draft, visible: this.visible && this.editShown,
        onSaved: (): void => { this.editShown = false; },
        onClose: (): void => this.dismissEditor((): void => { this.editShown = false; }) })
    }
  }

  @Builder
  LinkSheet() {
    Column({ space: 14 }) {
      SheetTitleBar({
        heading: $r('app.string.profile_detail_link'),
        subheading: $r('app.string.profile_overview_hidden'),
        onClose: (): void => {
          this.pendingLinkAction = '';
          this.linkShown = false;
        }
      })
      SheetOptionCard({
        options: this.linkSheetOptions(),
        interactive: !this.busy,
        onSelect: (key: string): void => {
          this.pendingLinkAction = key === 'edit' ? 'edit' : 'copy';
          this.linkShown = false;
        }
      })
    }
    .width('100%').padding({ left: 20, right: 20, top: 20, bottom: 24 })
  }

  @Builder
  RemoveSheet() {
    Column({ space: 14 }) {
      SheetTitleBar({
        heading: $r('app.string.delete_confirm_title', this.item?.name ?? ''),
        subheading: $r('app.string.delete_confirm_message'),
        closable: !this.removing,
        onClose: (): void => { this.removeShown = false; }
      })
      Row({ space: 10 }) {
        SecondaryButton({ label: $r('app.string.action_cancel'), available: !this.removing,
          onPress: (): void => { this.removeShown = false; } }).layoutWeight(1)
        PrimaryButton({ label: $r('app.string.action_delete'), busyLabel: $r('app.string.action_delete'),
          danger: true, busy: this.removing, available: !this.busy && this.store.canRemove(this.profileId),
          onPress: (): void => { this.remove(); } }).layoutWeight(1)
      }
      .width('100%').margin({ top: 4 })
    }
    .width('100%').padding({ left: 20, right: 20, top: 20, bottom: 24 })
  }

  @Builder
  Rule() {
    Divider().strokeWidth(1).margin({ left: 19, right: 19 })
      .color(this.ui.isDark ? this.ui.palette.divider : '#ECEEF5')
  }

  @Builder
  Options() {
    Column() {
      if (this.selecting || this.store.selectedId() !== this.profileId ||
        (this.store.coreReady && this.store.running !== this.profileId && this.store.applyError !== '')) {
        ProfileActionRow({ glyph: 'selected', label: $r('app.string.profile_overview_use'),
          busy: this.selecting, onTap: (): void => { this.select(); } })
        this.Rule()
      }
      if (this.item?.isSubscription) {
        ProfileActionRow({ glyph: 'refresh', source: $r('app.media.sub_refresh'),
          label: $r('app.string.profile_overview_update'), value: this.updated(), busy: this.item.updating,
          onTap: (): void => { this.update(); } })
        this.Rule()
      }
      ProfileActionRow({ glyph: 'script', source: $r('app.media.sub_script'),
        label: $r('app.string.edit_profile_title'), value: 'YAML', onTap: (): void => this.openEditor() })
      if (this.item?.isSubscription) {
        this.Rule()
        ProfileActionRow({ glyph: 'link', source: $r('app.media.sub_link'),
          label: $r('app.string.profile_detail_link'), value: $r('app.string.profile_overview_hidden'),
          onTap: (): void => this.linkOptions() })
        this.Rule()
        Row({ space: VERGA_TILE_GAP }) {
          VergaTile({ name: 'expiry', source: $r('app.media.sub_expiry') })
          Text($r('app.string.field_auto_update'))
            .fontFamily(this.ui.fontFamily).fontSize(16).fontWeight(FontWeight.Medium).lineHeight(24)
            .fontColor(this.ui.isDark ? $r('sys.color.font_primary') : '#191B2E').layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.pendingAuto ?? this.item.autoUpdate })
            .width(44).height(26)
            .accessibilityText(uiResourceText(this.getUIContext(), $r('app.string.field_auto_update')))
            .selectedColor(this.ui.palette.brand)
            .enabled(!this.busy)
            .onChange((isOn: boolean): void => { this.setAuto(isOn); })
        }
        .width('100%').constraintSize({ minHeight: 62 }).padding({ left: 16, right: 16 })
      }
    }
    .width('100%').borderRadius(24).clip(true).backgroundColor(this.ui.palette.cardBackground)
    .margin({ top: 20 })
  }

  @Builder
  DeleteButton() {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.NORMAL }) {
      Row({ space: 8 }) {
        VergaGlyph({ source: $r('app.media.sub_trash'), edge: 19, ink: $r('app.color.status_error') })
        Text(this.item?.isSubscription ? $r('app.string.profile_overview_delete') :
          $r('app.string.profile_overview_delete_local'))
          .fontFamily(this.ui.fontFamily).fontSize(14).fontWeight(FontWeight.Medium).lineHeight(20)
          .fontColor(this.ui.isDark ? $r('app.color.status_error') : '#CC505C')
      }
    }
    .stateEffect(false).attributeModifier(this.ui.buttonLight('inline'))
    .width('100%').height(58).borderRadius(24).margin({ top: 18 }).backgroundColor(this.ui.palette.cardBackground)
    .enabled(!this.busy && this.store.canRemove(this.profileId))
    .onClick((): void => { this.removeShown = true; })
  }

  build() {
    ScrollDestination({
      customBack: true, heading: (): void => this.Header(),
      pageShown: (): void => this.showPage(true),
      pageHidden: (): void => this.showPage(false)
    }) {
      Column() {
        Scroll() {
          Column() {
            if (this.item !== undefined) {
              ProfileSummaryCard({ store: this.store, item: this.item, compact: true })
              this.Options()
              this.DeleteButton()
            } else if (!this.removing && !this.removed) {
              Text($r('app.string.err_not_found')).fontColor($r('sys.color.font_secondary'))
            }
          }
          .width('100%').padding({ left: 20, right: 20, top: 15, bottom: 28 })
          .bindSheet($$this.editShown, this.Editor(), {
            scrollSizeMode: ScrollSizeMode.CONTINUOUS, height: SheetSize.LARGE, showClose: false,
            systemMaterial: this.ui.sheetMaterial(), keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
            onWillDismiss: (action: DismissSheetAction): void => this.dismissEditor((): void => action.dismiss()),
            onDisappear: (): void => { this.draft = undefined; this.customDraft = undefined; }
          })
        }
        .width('100%').height('100%').align(Alignment.Top).clipContent(ContentClipMode.SAFE_AREA).scrollBar(BarState.Off)
        .bindSheet($$this.removeShown, this.RemoveSheet(), {
          scrollSizeMode: ScrollSizeMode.CONTINUOUS, height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM,
          systemMaterial: this.ui.sheetMaterial(), showClose: false, enableOutsideInteractive: false,
          onWillDismiss: (action: DismissSheetAction): void => { if (!this.removing) { action.dismiss(); } },
          onDisappear: (): void => { if (this.removed && this.visible) { this.onClose(); } }
        })
      }
      .width('100%').height('100%')
      .bindSheet($$this.linkShown, this.LinkSheet(), {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS, height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM,
        systemMaterial: this.ui.sheetMaterial(), showClose: false,
        onDisappear: (): void => this.finishLinkAction()
      })
    }
  }
}
