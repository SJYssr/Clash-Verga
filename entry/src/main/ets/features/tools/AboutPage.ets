import BuildProfile from 'BuildProfile';
import { bundleManager, common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Connection, connection } from '../../client/Connection';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { DestinationTitle } from '../../components/DestinationTitle';
import { ListRow } from '../../components/ListRow';
import { ScrollDestination } from '../../components/ScrollDestination';
import { CARD_RADIUS, PAGE_GUTTER } from '../../components/Theme';
import { VergaLogo } from '../../components/VergaTile';
import { SettingsSection } from './SettingsSection';

const PREF_DEV_MODE = 'developerModeEnabled';

type AboutSheetKind = 'none' | 'disclaimer' | 'developer';

@ComponentV2
export struct AboutPage {
  @Param foreground: boolean = true;
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private conn: Connection = connection;
  @Local private devUnlocked: boolean = false;
  @Local private tapCount: number = 0;
  @Local private sheetOpen: boolean = false;
  @Local private sheetKind: AboutSheetKind = 'none';
  private version: string =
    bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
  private prefs?: preferences.Preferences;
  private shown: boolean = false;

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private toast(message: ResourceStr): void {
    if (this.shown && this.foreground) {
      this.getUIContext().getPromptAction().showToast({ message: message });
    }
  }

  private async load(): Promise<void> {
    const ctx = this.context();
    try {
      this.prefs = await preferences.getPreferences(ctx, { name: 'settings' });
      this.devUnlocked = await this.prefs.get(PREF_DEV_MODE, false) === true;
    } catch (_error) {}
  }

  private async handleHeroTap(): Promise<void> {
    if (this.devUnlocked) {
      return;
    }
    this.tapCount++;
    if (this.tapCount >= 7) {
      this.devUnlocked = true;
      try {
        this.prefs?.putSync(PREF_DEV_MODE, true);
        await this.prefs?.flush();
      } catch (_error) {}
      this.toast($r('app.string.about_dev_unlocked'));
    }
  }

  private async disableDevMode(): Promise<void> {
    this.devUnlocked = false;
    this.tapCount = 0;
    this.sheetOpen = false;
    try {
      this.prefs?.putSync(PREF_DEV_MODE, false);
      await this.prefs?.flush();
    } catch (_error) {}
  }

  private heroTip(): ResourceStr {
    if (this.devUnlocked) {
      return $r('app.string.about_dev_unlocked');
    }
    if (this.tapCount >= 3 && this.tapCount < 7) {
      return $r('app.string.about_dev_countdown', 7 - this.tapCount);
    }
    return '';
  }

  private async openGitHub(url: string): Promise<void> {
    try {
      await this.context().openLink(url);
    } catch (_error) {
      this.toast($r('app.string.about_github_failed'));
    }
  }

  private openSheet(kind: AboutSheetKind): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  @Builder
  HeaderTitle() {
    DestinationTitle({ titleText: $r('app.string.tools_about') })
  }

  @Builder
  Rule() {
    Divider().color(this.appStyle.palette.divider).margin({ left: 16, right: 16 })
  }

  // 点应用图标 7 次进开发者模式。
  @Builder
  HeroSection() {
    Column() {
      Stack() {
        VergaLogo()
      }
      .width(108).height(108).borderRadius(28).clip(true)
      .shadow({ radius: 20, color: '#268051D5', offsetY: 10 })
      .attributeModifier(this.appStyle.buttonLight('inline'))
      .onClick((): void => { this.handleHeroTap(); })
      Text($r('app.string.app_title'))
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(26)
        .lineHeight(32)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.font_primary'))
        .margin({ top: 16 })
      Text(`v${this.version}`)
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(14)
        .lineHeight(20)
        .fontWeight(FontWeight.Medium)
        .fontFeature('"tnum" on')
        .fontColor($r('sys.color.font_tertiary'))
        .margin({ top: 4 })
      if (this.heroTip() !== '') {
        Text(this.heroTip())
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.appStyle.palette.brand)
          .margin({ top: 8 })
      }
    }
    .width('100%')
    .padding({ top: 20, bottom: 6 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  VersionRows() {
    ListRow({ title: $r('app.string.verge_edition'), value: 'HarmonyOS 7', chevron: false })
    this.Rule()
    ListRow({ title: 'Mihomo', value: this.conn.coreVersion || BuildProfile.MIHOMO_VERSION, chevron: false })
  }

  @Builder
  CommunityRows() {
    ListRow({ title: 'Clash Verge Rev', value: $r('app.string.verge_desktop'),
      onTap: (): void => { this.openGitHub('https://github.com/clash-verge-rev/clash-verge-rev'); } })
    this.Rule()
    ListRow({ title: 'MetaCubeX / mihomo', value: $r('app.string.verge_engine'),
      onTap: (): void => { this.openGitHub('https://github.com/MetaCubeX/mihomo'); } })
  }

  @Builder
  GitHubRow() {
    ListRow({
      avatar: $r('app.media.sjyssr_avatar'),
      title: 'SJYssr',
      value: 'GitHub',
      onTap: (): void => { this.openGitHub('https://github.com/SJYssr'); }
    })
  }

  @Builder
  LegalRows() {
    ListRow({
      title: $r('app.string.about_disclaimer'),
      onTap: (): void => this.openSheet('disclaimer')
    })
    if (this.devUnlocked) {
      this.Rule()
      ListRow({
        title: $r('app.string.about_developer'),
        onTap: (): void => this.openSheet('developer')
      })
    }
  }

  @Builder
  SheetBody() {
    Scroll() {
      this.SheetContent()
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  SheetContent() {
    if (this.sheetKind === 'disclaimer') {
      Column({ space: 14 }) {
        Text($r('app.string.about_disclaimer'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(19)
          .fontWeight(600)
          .fontColor($r('sys.color.font_primary'))
          .width('100%')
        Text($r('app.string.about_disclaimer_body'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(14)
          .lineHeight(22)
          .fontColor($r('sys.color.font_secondary'))
          .width('100%')
        Button($r('app.string.action_done'))
          .stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
          .fontFamily(this.appStyle.fontFamily)
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .backgroundColor(this.appStyle.palette.brand)
          .fontColor(this.appStyle.palette.onBrand)
          .onClick((): void => { this.sheetOpen = false; })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 28 })
    } else if (this.sheetKind === 'developer') {
      Column({ space: 12 }) {
        Text($r('app.string.about_developer'))
          .fontFamily(this.appStyle.fontFamily)
          .fontSize(19)
          .fontWeight(600)
          .fontColor($r('sys.color.font_primary'))
          .width('100%')
        Column() {
          ListRow({ title: $r('app.string.about_version'), value: this.version, chevron: false })
          this.Rule()
          ListRow({ title: $r('app.string.about_core'), value: this.conn.coreVersion || $r('app.string.about_core_idle'),
            chevron: false })
          this.Rule()
          ListRow({ title: $r('app.string.about_boot_id'), value: this.conn.bootId || '—', chevron: false })
          this.Rule()
          ListRow({ title: $r('app.string.about_config_revision'), value: `${this.conn.configRevision}`, chevron: false })
        }
        .width('100%')
        .borderRadius(CARD_RADIUS)
        .clip(true)
        .backgroundColor(this.appStyle.palette.surfaceBlock)

        Button($r('app.string.about_dev_disable'))
          .stateEffect(false).attributeModifier(this.appStyle.buttonLight('brand'))
          .fontFamily(this.appStyle.fontFamily)
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .role(ButtonRole.ERROR)
          .onClick((): void => { this.disableDevMode(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 28 })
    }
  }

  build() {
    ScrollDestination({
      heading: (): void => this.HeaderTitle(),
      pageShown: (): void => {
        this.shown = true;
        this.load();
      },
      pageHidden: (): void => {
        this.shown = false;
      }
    }) {
      Scroll() {
        Column({ space: 16 }) {
          this.HeroSection()
          SettingsSection({ rows: (): void => this.VersionRows() })
          SettingsSection({
            heading: $r('app.string.about_section_community'),
            rows: (): void => this.CommunityRows()
          })
          SettingsSection({ rows: (): void => this.GitHubRow() })
          SettingsSection({ rows: (): void => this.LegalRows() })
        }
        .width('100%')
        .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 12, bottom: 28 })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .clipContent(ContentClipMode.SAFE_AREA)
      .scrollBar(BarState.Off)
      .bindSheet($$this.sheetOpen, this.SheetBody, {
        scrollSizeMode: ScrollSizeMode.CONTINUOUS,
        height: SheetSize.FIT_CONTENT,
        preferType: SheetType.BOTTOM,
        showClose: false,
        systemMaterial: this.appStyle.sheetMaterial(),
        backgroundColor: this.appStyle.palette.cardBackground,
        onDisappear: (): void => { this.sheetKind = 'none'; }
      })
    }
  }
}
