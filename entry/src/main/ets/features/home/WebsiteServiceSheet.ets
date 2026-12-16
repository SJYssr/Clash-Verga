import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { NoteCard, PrimaryButton, SecondaryButton, SheetHeader, SHEET_CARD_RADIUS } from '../../components/SheetParts';
import { PAGE_GUTTER } from '../../components/Theme';

@ObservedV2
export class WebsiteServiceDraft {
  @Trace url: string = '';
  @Trace name: string = '';
  @Trace issue: ResourceStr = '';
  @Trace discard: boolean = false;

  dirty(): boolean {
    return this.url.trim() !== '' || this.name.trim() !== '';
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
