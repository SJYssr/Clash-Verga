import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import {
  RowCornerRadii, RowExpandController, RowExpandProfile, RowExpandRect, cardExpandProfile, rowCornerRadii,
  safeTransitionRowId
} from '../../components/RowExpandTransition';
import { VergaGlyph } from '../../components/VergaGlyph';
import { ProfileCard } from './ProfileCard';
import { ProfileItem, ProfileStore } from './Profiles';

export const PROFILE_SUMMARY_RADIUS = 26;
export const PROFILE_ALTERNATIVE_RADIUS = 24;
export const PROFILE_IMPORT_RADIUS = 20;
export const PROFILE_IMPORT_LINK_ID = 'subscription-import-link';

export const PROFILE_SUMMARY_CORNERS: RowCornerRadii = {
  top: PROFILE_SUMMARY_RADIUS,
  bottom: PROFILE_SUMMARY_RADIUS
};

export const PROFILE_IMPORT_CORNERS: RowCornerRadii = {
  top: PROFILE_IMPORT_RADIUS,
  bottom: PROFILE_IMPORT_RADIUS
};

export const PROFILE_OVERVIEW_EXPAND_PROFILE: RowExpandProfile = cardExpandProfile(15);
export const PROFILE_IMPORT_EXPAND_PROFILE: RowExpandProfile = cardExpandProfile(18);
export const PROFILE_CARD_EXPAND_PROFILE: RowExpandProfile = cardExpandProfile(14);

export type ProfileOriginKind = 'card' | 'importLink';

export interface ProfileRowOrigin {
  kind: ProfileOriginKind;
  profileId: string;
  wasSelected: boolean;
  itemCount: number;
  rowId: string;
  rect: RowExpandRect;
  snapshot?: ProfileItem;
}

export function profileCardRowId(profileId: string): string {
  return safeTransitionRowId('profile_card_row', profileId);
}

/** 按当前列表位置实时算出订阅卡片圆角；若订阅已删除返回 undefined。 */
export function profileCardCorners(store: ProfileStore, profileId: string): RowCornerRadii | undefined {
  if (store.find(profileId) === undefined) {
    return undefined;
  }
  const selectedId = store.selectedId();
  if (selectedId === profileId) {
    return PROFILE_SUMMARY_CORNERS;
  }
  const others = store.items.filter((item: ProfileItem): boolean => item.id !== selectedId);
  const index = others.findIndex((item: ProfileItem): boolean => item.id === profileId);
  if (index < 0) {
    return undefined;
  }
  return rowCornerRadii(index, others.length, PROFILE_ALTERNATIVE_RADIUS);
}

/** 订阅页展开/收回转场影子：复用订阅卡片或快捷导入卡片，并读取实时状态源，确保编辑或更新返回时落位一致。 */
@ComponentV2
export struct ProfileRowGhost {
  @Param @Require origin: ProfileRowOrigin;
  @Param @Require store: ProfileStore;
  @Param @Require controller: RowExpandController;
  @Local private appStyle: AppearanceState = appAppearance;
  @Local private currentTime: number = Date.now();

  private liveItem(): ProfileItem | undefined {
    return this.store.find(this.origin.profileId) ?? this.origin.snapshot;
  }

  private otherIndex(id: string): number {
    const selectedId = this.store.selectedId();
    const others = this.store.items.filter((item: ProfileItem): boolean => item.id !== selectedId);
    return others.findIndex((item: ProfileItem): boolean => item.id === id);
  }

  private otherCount(): number {
    const selectedId = this.store.selectedId();
    return this.store.items.filter((item: ProfileItem): boolean => item.id !== selectedId).length;
  }

  build() {
    if (this.origin.kind === 'importLink') {
      Column({ space: 8 }) {
        VergaGlyph({ source: $r('app.media.sub_quick_link'), edge: 23, ink: this.appStyle.palette.brand })
        Text($r('app.string.profile_detail_link'))
          .fontFamily(this.appStyle.fontFamily).fontSize(14).lineHeight(20).fontWeight(FontWeight.Medium)
          .fontColor(this.appStyle.isDark ? $r('sys.color.font_primary') : '#191B2E')
          .textAlign(TextAlign.Center).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .height(94)
      .padding({ left: 4, right: 4 })
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .opacity(this.controller.accessoryAlpha)
      .hitTestBehavior(HitTestMode.None)
    } else if (this.liveItem() !== undefined) {
      Column() {
        ProfileCard({
          item: this.liveItem()!,
          store: this.store,
          selected: this.store.selectedId() === this.origin.profileId,
          applying: this.store.pending === this.origin.profileId,
          running: this.store.coreReady && this.store.running === this.origin.profileId,
          currentTime: this.currentTime,
          first: this.otherIndex(this.origin.profileId) === 0,
          last: this.otherIndex(this.origin.profileId) === this.otherCount() - 1,
          ghost: true
        })
      }
      .width('100%')
      .opacity(this.controller.accessoryAlpha)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}
