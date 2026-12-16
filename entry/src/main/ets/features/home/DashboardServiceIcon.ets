import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { VergaGlyph } from '../../components/VergaGlyph';
import { serviceInfo } from './Services';
import { serviceFavicons, ServiceFaviconStore } from './ServiceIcons';

@ComponentV2
export struct DashboardServiceIcon {
  @Param @Require slotId: string;
  @Param edge: number = 22;
  @Param tileSize: number = 40;
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private icons: ServiceFaviconStore = serviceFavicons;
  @Local private failed: string = '';

  build() {
    Stack() {
      if (serviceInfo(this.slotId) !== undefined) {
        Image(serviceInfo(this.slotId)?.icon)
          .width(this.edge).height(this.edge).objectFit(ImageFit.Contain).draggable(false)
      } else if (this.icons.images[this.slotId] && this.failed !== this.icons.images[this.slotId]) {
        Image(this.icons.images[this.slotId])
          .width(this.edge).height(this.edge).objectFit(ImageFit.Contain).draggable(false)
          .onError((): void => { this.failed = this.icons.images[this.slotId] ?? ''; })
      } else {
        VergaGlyph({ source: $r('app.media.verga_globe_2'), edge: this.edge, ink: this.appStyle.palette.brand })
      }
    }
    .width(this.tileSize)
    .height(this.tileSize)
    .borderRadius(this.tileSize / 3)
    .backgroundColor($r('app.color.service_icon_background'))
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}
