import { VergaGlyph } from '../../components/VergaGlyph';
import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { NoteCard, PrimaryButton, SecondaryButton, SheetHeader, SHEET_CARD_RADIUS } from '../../components/SheetParts';
import { PAGE_GUTTER } from '../../components/Theme';
import { CUSTOM_SERVICE_ICONS } from './Services';
import { serviceIconResource } from './ServiceIcons';

const ICON_NAMES: Record<string, Resource> = {
  'globe': $r('app.string.dash_service_globe'), 'cloud': $r('app.string.dash_service_cloud'),
  'video': $r('app.string.dash_service_video'), 'music': $r('app.string.dash_service_music'),
  'code': $r('app.string.dash_service_code'), 'chat': $r('app.string.dash_service_chat'),
  'game': $r('app.string.dash_service_game'), 'star': $r('app.string.dash_service_star')
};

@ObservedV2
export class WebsiteServiceDraft {
  @Trace url: string = '';
  @Trace name: string = '';
  @Trace icon: string = 'globe';
  @Trace issue: ResourceStr = '';
  @Trace discard: boolean = false;

  dirty(): boolean {
    return this.url.trim() !== '' || this.name.trim() !== '' || this.icon !== 'globe';
  }
}

@ComponentV2
export struct WebsiteServiceSheet {
  @Local private appStyle: AppearanceState = appAppearance;
  @Param @Require draft: WebsiteServiceDraft;
  @Param busy: boolean = false;
  @Event onSave: () => void = (): void => {};
  @Event onClose: () => void = (): void => {};
  @Event onDiscard: () => void = (): void => {};

  @Builder
  Field(url: boolean) {
    Column({ space: 2 }) {
      Text(url ? $r('app.string.dash_service_url') : $r('app.string.dash_service_name'))
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(13)
        .lineHeight(18)
        .fontColor($r('sys.color.font_secondary'))
      TextInput({
        text: url ? this.draft.url : this.draft.name,
        placeholder: url ? 'https://example.com' : $r('app.string.dash_service_domain')
      })
        .id(url ? 'verga-service-url' : 'verga-service-name')
        .type(url ? InputType.URL : InputType.Normal)
        .enterKeyType(url ? EnterKeyType.Next : EnterKeyType.Done)
        .fontFamily(this.appStyle.fontFamily)
        .fontSize(16)
        .fontColor($r('sys.color.font_primary'))
        .placeholderColor($r('sys.color.font_tertiary'))
        .backgroundColor(Color.Transparent)
        .caretColor(this.appStyle.palette.brand)
        .padding(0)
        .borderRadius(0)
        .height(30)
        .maxLength(url ? 2048 : 40)
        .onChange((text: string): void => {
          if (url) {
            this.draft.url = text;
            this.draft.issue = '';
          } else {
            this.draft.name = text;
          }
        })
        .onSubmit((): void => {
          if (url) {
            this.getUIContext().getFocusController().requestFocus('verga-service-name');
          } else if (this.draft.url.trim() !== '' && !this.busy) {
            this.onSave();
          }
        })
    }
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .width('100%')
    .onClick((): void => {
      this.getUIContext().getFocusController().requestFocus(url ? 'verga-service-url' : 'verga-service-name');
    })
  }

  @Builder
  IconLine(keys: string[]) {
    Row({ space: 8 }) {
      ForEach(keys, (key: string): void => {
        Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          VergaGlyph({ source: serviceIconResource(key), edge: 23,
            ink: this.draft.icon === key ? this.appStyle.palette.onBrand : this.appStyle.palette.brand })
        }
        .id('verga-service-' + key)
        .height(44)
        .layoutWeight(1)
        .padding(0)
        .borderRadius(14)
        .backgroundColor(this.draft.icon === key ? this.appStyle.palette.brand : this.appStyle.palette.brandSoft)
        .accessibilityText(ICON_NAMES[key])
        .accessibilitySelected(this.draft.icon === key)
        .onClick((): void => { this.draft.icon = key; })
      }, (key: string): string => key)
    }
    .width('100%')
  }

  @Builder
  Actions() {
    if (this.draft.discard) {
      NoteCard({ icon: $r('sys.symbol.exclamationmark_circle'), text: $r('app.string.added_rules_unsaved') })
      Row({ space: 10 }) {
        SecondaryButton({ label: $r('app.string.added_rules_resume'),
          onPress: (): void => { this.draft.discard = false; } }).layoutWeight(1)
        SecondaryButton({ label: $r('app.string.geo_discard'), danger: true,
          onPress: (): void => this.onDiscard() }).layoutWeight(1)
      }
      .width('100%')
    } else {
      PrimaryButton({ label: $r('app.string.dash_service_add'), busy: this.busy,
        available: this.draft.url.trim() !== '', onPress: (): void => this.onSave() })
        .id('verga-service-save')
    }
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        SheetHeader({ icon: $r('sys.symbol.link'), heading: $r('app.string.dash_service_add'),
          subheading: $r('app.string.dash_service_new_hint'), closable: !this.busy, onClose: (): void => this.onClose() })
          .margin({ bottom: 6 })
        Column() {
          this.Field(true)
          Divider().color(this.appStyle.palette.divider).margin({ left: 16, right: 16 })
          this.Field(false)
        }
        .backgroundColor(this.appStyle.palette.cardBackground)
        .borderRadius(SHEET_CARD_RADIUS)
        .enabled(!this.busy && !this.draft.discard)
        if (this.draft.issue !== '' && !this.draft.discard) {
          NoteCard({ icon: $r('sys.symbol.exclamationmark_triangle'), text: this.draft.issue, error: true })
        }
        Column({ space: 8 }) {
          Text($r('app.string.dash_service_icon'))
            .fontFamily(this.appStyle.fontFamily)
            .fontSize(13)
            .lineHeight(18)
            .fontColor($r('sys.color.font_secondary'))
          this.IconLine(CUSTOM_SERVICE_ICONS.slice(0, 4))
          this.IconLine(CUSTOM_SERVICE_ICONS.slice(4))
        }
        .padding(16)
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(this.appStyle.palette.cardBackground)
        .borderRadius(SHEET_CARD_RADIUS)
        .enabled(!this.busy && !this.draft.discard)
        this.Actions()
      }
      .width('100%')
      .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 24 })
    }
    .width('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .nestedScroll({ scrollForward: NestedScrollMode.PARENT_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
  }
}
