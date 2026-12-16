import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { qrScanSupported, scanProfileQr } from '../../client/ProfileQrScanner';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { ProfilePageTitle } from './ProfilePageTitle';
import { InlineExpand } from '../../components/InlineExpand';
import { uiResourceText } from '../../components/ResourceText';
import { ScrollDestination } from '../../components/ScrollDestination';
import { VergaGlyph } from '../../components/VergaGlyph';
import { errorString } from '../../shared/profiles/Errors';
import { installConfigSource } from '../../shared/profiles/InstallConfig';
import { isProxyShareLink } from '../../shared/profiles/ShareProfile';
import { ProfileActionRow } from './ProfileActionRow';
import { ProfileAgeKeyField } from './ProfileAgeKeyField';
import { describeError } from './ProfileErrors';
import { ProfileBatchResult, ProfileItem } from './ProfileModels';
import { ProfileResults } from './ProfileResults';
import { ProfileStore } from './Profiles';

type ProfileImportAction = 'link' | 'scan' | 'file';

@ComponentV2
export struct ProfileImportPage {
  @Param @Require store: ProfileStore;
  @Param initialSource: string = '';
  @Param reduceMotion: boolean = false;
  @Event onClose: () => void = (): void => {};
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private source: string = '';
  @Local private label: string = '';
  @Local private ageSecretKey: string = '';
  @Local private working: ProfileImportAction | undefined = undefined;
  @Local private result: ProfileBatchResult | undefined = undefined;
  @Local private resultShown: boolean = false;
  private readonly canScan: boolean = qrScanSupported();
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.source = this.initialSource;
  }

  aboutToDisappear(): void { this.mounted = false; }

  @Computed
  get batch(): boolean {
    const text = this.source.trim();
    return text.includes('\n') || (!isProxyShareLink(text) && /\s+[a-z][\w+.-]*:\/\//i.test(text));
  }

  @Computed
  get showKey(): boolean {
    const text = this.source.trim();
    return text !== '' && !this.batch && !isProxyShareLink(text);
  }

  @Computed
  get hintInk(): ResourceColor { return this.appStyle.isDark ? this.appStyle.palette.controlMuted : '#82869B'; }

  private notify(message: ResourceStr): void {
    if (this.mounted) {
      const ui = this.getUIContext();
      ui.getPromptAction().showToast({ message: uiResourceText(ui, message) });
    }
  }

  private setSource(value: string): void {
    if (value.trim() !== this.source.trim()) { this.ageSecretKey = ''; }
    this.source = value;
  }

  private async paste(result: PasteButtonOnClickResult): Promise<void> {
    if (result !== PasteButtonOnClickResult.SUCCESS) {
      this.notify($r('app.string.profile_import_clipboard_denied'));
      return;
    }
    const previous = this.source;
    try {
      const data = await pasteboard.getSystemPasteboard().getData();
      if (!this.mounted || this.working !== undefined || previous !== this.source) { return; }
      const text = data.getPrimaryText().trim();
      if (text === '') {
        this.notify($r('app.string.profile_import_clipboard_empty'));
        return;
      }
      this.setSource(installConfigSource(text) ?? text);
    } catch (_error) {
      this.notify($r('app.string.profile_import_clipboard_denied'));
    }
  }

  private async run(action: ProfileImportAction): Promise<void> {
    if (this.working !== undefined) { return; }
    this.working = action;
    try {
      if (action === 'scan') {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const source = await scanProfileQr(context);
        if (this.mounted && source !== undefined) { this.setSource(source); }
        return;
      }
      if (action === 'link' && this.batch) {
        const result = await this.store.importLinks(this.source);
        if (this.mounted) {
          this.result = result;
          this.resultShown = true;
        }
        return;
      }
      const previous = action === 'file' ?
        new Set<string>(this.store.items.map((item: ProfileItem): string => item.id)) : undefined;
      const failure = action === 'file' ? await this.store.importLocal() :
        await this.store.importLink(installConfigSource(this.source.trim()) ?? this.source, this.label, this.ageSecretKey);
      if (!this.mounted) { return; }
      if (failure !== undefined) {
        this.notify(describeError(failure));
        return;
      }
      // 系统文件选择器取消也会返回 undefined，只有真正新增了配置才离开本页。
      if (previous === undefined || this.store.items.some((item: ProfileItem): boolean => !previous.has(item.id))) {
        this.onClose();
      }
    } catch (error) {
      this.notify(describeError(errorString(error as Object)));
    } finally {
      this.working = undefined;
    }
  }

  @Builder
  Heading() {
    ProfilePageTitle({ onBack: (): void => { if (this.working === undefined) { this.onClose(); } },
      titleText: $r('app.string.add_subscription_title') })
  }

  @Builder
  Rule() {
    Divider().strokeWidth(1).color(this.appStyle.isDark ? this.appStyle.palette.divider : '#ECEEF5')
  }

  @Builder
  KeyField() {
    this.Rule()
    ProfileAgeKeyField({ secretKey: this.ageSecretKey,
      onKeyChange: (value: string): void => { this.ageSecretKey = value; } })
      .enabled(this.showKey)
  }

  @Builder
  Form() {
    Column() {
      Row() {
        Text(this.batch ? $r('app.string.profile_batch_links') : $r('app.string.profile_detail_link'))
          .fontFamily(this.appStyle.fontFamily).fontColor($r('sys.color.font_primary'))
          .fontSize(16).lineHeight(24).fontWeight(FontWeight.Medium)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Row() {
          VergaGlyph({ source: $r('app.media.sub_paste'), edge: 16, ink: this.appStyle.palette.brand })
          PasteButton({ text: PasteDescription.PASTE, buttonType: ButtonType.Normal })
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.appStyle.palette.brand)
            .padding({ left: 5, right: 0, top: 2, bottom: 2 })
            .backgroundColor(this.appStyle.palette.cardBackground)
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult): void => { this.paste(result); })
        }.borderRadius(12).attributeModifier(this.appStyle.buttonLight('inline'))
      }
      .width('100%').constraintSize({ minHeight: 24 })
      TextArea({ text: this.source, placeholder: 'https://' })
        .fontFamily(this.appStyle.fontFamily).fontSize(14).lineHeight(20)
        .fontColor($r('sys.color.font_primary')).placeholderColor(this.hintInk)
        .caretColor(this.appStyle.palette.brand)
        .padding(14).height(91).width('100%')
        .margin({ top: 8, bottom: 21 })
        .backgroundColor(this.appStyle.palette.pageBackground).borderRadius(16)
        .accessibilityText($r('app.string.profile_detail_link'))
        .onChange((value: string): void => { this.setSource(value); })
      this.Rule()
      Row({ space: 14 }) {
        if (this.batch) {
          Text($r('app.string.profile_batch_hint')).fontFamily(this.appStyle.fontFamily)
            .fontSize(13).lineHeight(19).fontColor(this.appStyle.palette.controlMuted)
        } else {
          Text($r('app.string.field_name')).fontFamily(this.appStyle.fontFamily)
            .fontSize(16).lineHeight(24).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
          TextInput({ text: this.label, placeholder: $r('app.string.profile_import_optional_name') })
            .maxLength(64).fontFamily(this.appStyle.fontFamily).fontSize(14)
            .placeholderFont({ size: 13 }).placeholderColor(this.hintInk)
            .padding(0).height(45).layoutWeight(1)
            .fontColor($r('sys.color.font_primary')).backgroundColor(Color.Transparent)
            .caretColor(this.appStyle.palette.brand).enterKeyType(EnterKeyType.Go)
            .accessibilityText($r('app.string.field_name'))
            .onChange((value: string): void => { this.label = value; })
            .onSubmit((): void => { this.run('link'); })
        }
      }
      .width('100%').constraintSize({ minHeight: 45 }).margin({ top: 8 })
      InlineExpand({ expanded: this.showKey, reduceMotion: this.reduceMotion,
        content: (): void => this.KeyField() })
    }
    .width('100%').padding({ top: 18, left: 20, right: 20, bottom: 18 })
    .backgroundColor(this.appStyle.palette.cardBackground).borderRadius(24)
  }

  @Builder
  BatchResults() {
    Column() {
      if (this.result !== undefined) { ProfileResults({ result: this.result }) }
    }
    .width('100%').padding({ left: 20, right: 20, top: 8, bottom: 24 })
  }

  build() {
    ScrollDestination({
      customBack: true, heading: (): void => this.Heading(),
      handleBack: (): boolean => this.working !== undefined
    }) {
      Scroll() {
        Column() {
          this.Form()
          Button({ type: ButtonType.Capsule }) {
            if (this.working === 'link') {
              LoadingProgress().width(20).height(20).color(this.appStyle.palette.onBrand)
            } else {
              Text(this.batch ? $r('app.string.profile_import_batch') : $r('app.string.action_save_download'))
                .fontFamily(this.appStyle.fontFamily).fontSize(16).lineHeight(24)
                .fontWeight(FontWeight.Medium).fontColor(this.appStyle.palette.onBrand)
            }
          }
          .stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
          .width('100%').height(50).margin({ top: 20, bottom: 26 })
          .backgroundColor(this.appStyle.palette.brand)
          .onClick((): void => { this.run('link'); })
          Text($r('app.string.profile_import_other_methods'))
            .width('100%').height(36).padding({ left: 3 })
            .fontFamily(this.appStyle.fontFamily).fontSize(14).lineHeight(20)
            .fontWeight(FontWeight.Medium).fontColor(this.appStyle.palette.controlMuted)
          Column() {
            if (this.canScan) {
              ProfileActionRow({ glyph: 'scan', source: $r('app.media.sub_scan'),
                label: $r('app.string.profile_import_scan_code'), busy: this.working === 'scan',
                onTap: (): void => { this.run('scan'); } })
              Row() { this.Rule() }.width('100%').padding({ left: 19, right: 19 })
            }
            ProfileActionRow({ glyph: 'folder', source: $r('app.media.sub_folder'),
              label: $r('app.string.profile_import_from_file'), value: 'YAML', busy: this.working === 'file',
              onTap: (): void => { this.run('file'); } })
          }
          .width('100%').backgroundColor(this.appStyle.palette.cardBackground).borderRadius(24).clip(true)
        }
        .width('100%').padding({ top: 18, left: 20, right: 20, bottom: 28 })
        .enabled(this.working === undefined)
      }
      .width('100%').height('100%').align(Alignment.TopStart)
      .clipContent(ContentClipMode.SAFE_AREA).scrollBar(BarState.Off)
      .bindSheet($$this.resultShown, this.BatchResults(), {
        title: { title: $r('app.string.profile_import_batch') }, scrollSizeMode: ScrollSizeMode.CONTINUOUS,
        preferType: SheetType.BOTTOM, height: SheetSize.FIT_CONTENT, systemMaterial: this.appStyle.sheetMaterial(),
        onDisappear: (): void => {
          if (this.mounted && this.result !== undefined && this.result.failures.length === 0 &&
            this.result.succeeded > 0) { this.onClose(); }
        }
      })
    }
  }
}
