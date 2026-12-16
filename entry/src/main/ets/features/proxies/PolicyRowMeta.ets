import { Connection, connection } from '../../client/Connection';
import { REGION_BADGE_SIZE } from '../../components/LeafBadge';
import {
  RowCornerRadii, RowExpandController, RowExpandProfile, RowExpandRect, cardExpandProfile, safeTransitionRowId
} from '../../components/RowExpandTransition';
import { HEADER_ACTION_SIZE } from '../../components/Theme';
import { PolicyCurrent, PolicyGroupRow } from './PolicyRows';
import { ProxyBrowser } from './Proxies';
import { ProxyGroupView } from './ProxyView';

export const POLICY_CURRENT_ROW_ID = 'policy_current_row';
export const POLICY_CURRENT_RADIUS = 26;
export const POLICY_GROUP_RADIUS = 24;

export const POLICY_CURRENT_CORNERS: RowCornerRadii = {
  top: POLICY_CURRENT_RADIUS,
  bottom: POLICY_CURRENT_RADIUS
};

export const POLICY_CURRENT_EXPAND_PROFILE: RowExpandProfile = cardExpandProfile(12);

// 与 PolicyGroupRow 和 PolicyNodesPage 标题栏对齐：
// PolicyGroupRow 标题左缘 = padding.left(16) + LeafBadge(42) + space(13) = 71，字号 16fp，行内中线 25.5vp；
// PolicyNodesPage 标题左缘 = padding.left(20) + 返回键(40) + space(10) = 70，字号 22fp。
export const POLICY_GROUP_EXPAND_PROFILE: RowExpandProfile = {
  titleGlide: true,
  titleInset: 16 + REGION_BADGE_SIZE + 13,
  titleTargetLeft: 20 + HEADER_ACTION_SIZE + 10,
  titleScale: 22 / 16,
  titleCenterY: 25.5,
  contentTopOffset: 0
};

export type PolicyOriginKind = 'current' | 'group';

export interface PolicyRowOrigin {
  kind: PolicyOriginKind;
  profile: string;
  groupName: string;
  rowId: string;
  rect: RowExpandRect;
  snapshot: ProxyGroupView;
}

export function policyGroupRowId(name: string): string {
  return safeTransitionRowId('policy_group_row', name);
}

export function policyGroupCorners(first: boolean, last: boolean): RowCornerRadii {
  return {
    top: first ? POLICY_GROUP_RADIUS : 0,
    bottom: last ? POLICY_GROUP_RADIUS : 0
  };
}

export function policyPrimaryGroup(groups: ProxyGroupView[], mode: string): ProxyGroupView | undefined {
  if (mode === 'global') {
    return groups.find((group: ProxyGroupView): boolean => group.name === 'GLOBAL') ?? groups[0];
  }
  return groups[0];
}

export function findPolicyGroup(groups: ProxyGroupView[], profile: string, groupName: string):
  ProxyGroupView | undefined {
  return groups.find((group: ProxyGroupView): boolean => group.name === groupName && group.profile === profile);
}

/** 代理页展开/收回转场影子：复用当前节点卡与策略组行，并读取实时状态源，确保选完节点返回时落位一致。 */
@ComponentV2
export struct PolicyRowGhost {
  @Param @Require origin: PolicyRowOrigin;
  @Param @Require browser: ProxyBrowser;
  @Param @Require controller: RowExpandController;
  @Local private link: Connection = connection;

  private livePrimary(): ProxyGroupView | undefined {
    return policyPrimaryGroup(this.browser.groups, this.link.mode);
  }

  private liveGroup(): ProxyGroupView {
    if (this.origin.kind === 'current') {
      return this.livePrimary() ?? this.origin.snapshot;
    }
    return findPolicyGroup(this.browser.groups, this.origin.profile, this.origin.groupName) ?? this.origin.snapshot;
  }

  build() {
    if (this.origin.kind === 'current') {
      Column() {
        PolicyCurrent({
          group: this.liveGroup(),
          ghost: true
        })
      }
      .width('100%')
      .opacity(this.controller.accessoryAlpha)
      .hitTestBehavior(HitTestMode.None)
    } else {
      PolicyGroupRow({
        group: this.liveGroup(),
        primary: this.livePrimary()?.name === this.origin.groupName,
        first: this.liveGroup().first,
        last: this.liveGroup().last,
        ghost: true,
        accessoryOpacity: this.controller.accessoryAlpha,
        titleOpacity: this.controller.titleAlpha,
        titleScale: this.controller.titleScale,
        titleShiftX: this.controller.titleShiftX
      })
        .hitTestBehavior(HitTestMode.None)
    }
  }
}
