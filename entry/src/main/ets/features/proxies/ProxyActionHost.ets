import { AppearanceState, appAppearance } from '../../components/AppearanceState';
import { common } from '@kit.AbilityKit';
import { Connection, connection } from '../../client/Connection';
import { SheetOptionCard, SheetOptionItem, SheetTitleBar } from '../../components/SheetParts';
import { PAGE_GUTTER } from '../../components/Theme';
import { ProxyBrowser } from './Proxies';
import { ProxyNodeActions } from './ProxyNodeActions';
import {
  prepareSaveRuntimeProxy, proxySaveErrorText, resolveSaveProxyConflict, SaveProxyConflict
} from './ProxySaveToLibrary';
import { ProxyGroupView, ProxyNodeView } from './ProxyView';

@ObservedV2
export class ProxyActionRequest {
  @Trace sequence: number = 0;
  group: string = '';
  node: string = '';

  open(group: string, node: string): void {
    this.group = group;
    this.node = node;
    this.sequence++;
  }
}

@ComponentV2
export struct ProxyActionHost {
  @Param @Require request: ProxyActionRequest;
  @Param @Require browser: ProxyBrowser;
  @Param visible: boolean = false;
  @BuilderParam content: () => void = emptyContent;
  @Local private appStyle: AppearanceState = appAppearance;
  @Local link: Connection = connection;
  @Local saveConflictShown: boolean = false;
  @Local saveConflict: SaveProxyConflict | undefined = undefined;
  @Local actionsShown: boolean = false;
  @Local actionGroup: ProxyGroupView | undefined = undefined;
  @Local actionNode: ProxyNodeView | undefined = undefined;
  // 保存和登录会另起抽屉或跳出应用，等动作表收完再做。
  private afterActions: (() => void) | undefined = undefined;
  private saveConflictChoice: '' | 'overwrite' | 'rename' = '';
  private saveConflictGeneration: number = 0;
  private savingToLibrary: boolean = false;
  private saveConflictOpen: boolean = false;
  private saveGeneration: number = 0;

  aboutToDisappear(): void { this.saveGeneration++; }

  @Monitor('request.sequence')
  requested(): void {
    this.presentActions(this.request.group, this.request.node);
  }

  private toast(message: Resource): void {
    if (!this.visible) {
      return;
    }
    const ui = this.getUIContext();
    const context = ui.getHostContext();
    if (context !== undefined) {
      ui.getPromptAction().showToast({ message: context.resourceManager.getStringSync(message.id) });
    }
  }

  private toastMessage(message: ResourceStr): void {
    if (!this.visible) {
      return;
    }
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private async saveNodeToLibrary(groupName: string, nodeId: string): Promise<void> {
    if (!this.visible || !this.link.coreReady || this.savingToLibrary || this.saveConflictOpen ||
      this.link.bootId === '' || this.link.configRevision <= 0) {
      return;
    }
    const generation = ++this.saveGeneration;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const bootId = this.link.bootId;
    const configRevision = this.link.configRevision;
    this.savingToLibrary = true;
    try {
      const result = await prepareSaveRuntimeProxy(context, bootId, configRevision, nodeId, groupName);
      if (!this.visible || generation !== this.saveGeneration) {
        return;
      }
      if (result.status === 'saved') {
        this.toastMessage($r('app.string.proxy_saved_to_library', result.savedName));
      } else if (result.conflict !== undefined) {
        this.presentSaveConflict(result.conflict, generation);
      }
    } catch (error) {
      if (this.visible && generation === this.saveGeneration) {
        this.toast(proxySaveErrorText((error as Error).message));
      }
    } finally {
      this.savingToLibrary = false;
    }
  }

  private presentSaveConflict(conflict: SaveProxyConflict, generation: number): void {
    if (!this.visible || this.saveConflictOpen || this.saveConflictShown) {
      return;
    }
    this.saveConflictOpen = true;
    this.saveConflict = conflict;
    this.saveConflictChoice = '';
    this.saveConflictGeneration = generation;
    this.saveConflictShown = true;
  }

  private handleSaveConflictDisappear(): void {
    this.saveConflictOpen = false;
    const conflict = this.saveConflict;
    const choice = this.saveConflictChoice;
    const generation = this.saveConflictGeneration;
    this.saveConflict = undefined;
    this.saveConflictChoice = '';
    if (!this.visible || conflict === undefined || choice === '' || generation !== this.saveGeneration) {
      return;
    }
    this.finishSaveConflict(conflict, choice, generation);
  }

  private saveConflictOptions(conflict: SaveProxyConflict): SheetOptionItem[] {
    return [
      {
        key: 'overwrite',
        title: $r('app.string.proxy_save_conflict_overwrite'),
        icon: $r('sys.symbol.arrow_clockwise')
      },
      {
        key: 'rename',
        title: $r('app.string.proxy_save_conflict_rename', conflict.suggestedName),
        icon: $r('sys.symbol.plus_circle')
      }
    ];
  }

  @Builder
  private SaveConflictSheet() {
    Column({ space: 14 }) {
      SheetTitleBar({
        heading: $r('app.string.proxy_save_conflict_title'),
        subheading: this.saveConflict !== undefined ?
          $r('app.string.proxy_save_conflict_message', this.saveConflict.existingName) : '',
        onClose: (): void => {
          this.saveConflictChoice = '';
          this.saveConflictShown = false;
        }
      })
      if (this.saveConflict !== undefined) {
        SheetOptionCard({
          options: this.saveConflictOptions(this.saveConflict),
          onSelect: (key: string): void => {
            this.saveConflictChoice = key === 'rename' ? 'rename' : 'overwrite';
            this.saveConflictShown = false;
          }
        })
      }
    }
    .width('100%')
    .padding({ left: PAGE_GUTTER, right: PAGE_GUTTER, top: 20, bottom: 24 })
  }

  private async finishSaveConflict(conflict: SaveProxyConflict, mode: 'overwrite' | 'rename',
    generation: number): Promise<void> {
    if (this.savingToLibrary) {
      return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.savingToLibrary = true;
    try {
      const savedName = await resolveSaveProxyConflict(context, conflict, mode);
      if (this.visible && generation === this.saveGeneration) {
        this.toastMessage(mode === 'overwrite' ?
          $r('app.string.proxy_saved_overwritten', savedName) :
          $r('app.string.proxy_saved_to_library', savedName));
      }
    } catch (error) {
      if (this.visible && generation === this.saveGeneration) {
        this.toast(proxySaveErrorText((error as Error).message));
      }
    } finally {
      this.savingToLibrary = false;
    }
  }

  private presentActions(groupName: string, nodeId: string): void {
    const group = this.browser.groups.find((candidate: ProxyGroupView): boolean => candidate.name === groupName);
    const node = group?.nodes.find((candidate: ProxyNodeView): boolean => candidate.id === nodeId);
    if (!this.visible || this.actionsShown || group === undefined || node === undefined) {
      return;
    }
    this.afterActions = undefined;
    this.actionGroup = group;
    this.actionNode = node;
    this.actionsShown = true;
  }

  // 刷新后节点不在了，或页面已经离开，动作表跟着收起。
  @Monitor('browser.groups', 'visible')
  dismissStaleActions(): void {
    const group = this.actionGroup;
    const node = this.actionNode;
    if (this.actionsShown && (!this.visible || group === undefined || node === undefined ||
      !this.browser.groups.includes(group) || !group.nodes.includes(node))) {
      this.afterActions = undefined;
      this.actionsShown = false;
    }
  }

  private closeActions(then?: () => void): void {
    this.afterActions = then;
    this.actionsShown = false;
  }

  private handleActionsDisappear(): void {
    const then = this.afterActions;
    this.afterActions = undefined;
    this.actionsShown = false;
    this.actionGroup = undefined;
    this.actionNode = undefined;
    then?.();
  }

  @Builder
  private NodeActionSheet() {
    Column() {
      if (this.actionGroup !== undefined && this.actionNode !== undefined) {
        ProxyNodeActions({
          node: this.actionNode, groupType: this.actionGroup.type, active: this.visible,
          onTest: (): void => {
            const group = this.actionGroup?.name ?? '';
            const node = this.actionNode?.id ?? '';
            this.closeActions();
            if (group !== '' && node !== '') { this.browser.test(group, node); }
          },
          onChoose: (): void => {
            const group = this.actionGroup?.name ?? '';
            const node = this.actionNode?.id ?? '';
            this.closeActions();
            this.browser.choose(group, node);
          },
          onLogin: (): void => {
            const group = this.actionGroup?.name ?? '';
            const node = this.actionNode?.id ?? '';
            this.closeActions((): void => { this.browser.loginTailscale(group, node); });
          },
          onSave: (): void => {
            const group = this.actionGroup?.name ?? '';
            const node = this.actionNode?.id ?? '';
            this.closeActions((): void => { this.saveNodeToLibrary(group, node); });
          }
        })
      }
    }
    .width('100%')
  }

  build() {
    Stack() {
      Stack() { this.content() }
        .width('100%').height('100%')
        // 一个节点只能挂一个 bindSheet，动作表挂在内容列上，和根节点的保存冲突抽屉分开。
        .bindSheet($$this.actionsShown, this.NodeActionSheet, {
          scrollSizeMode: ScrollSizeMode.CONTINUOUS,
          height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM, showClose: false,
          systemMaterial: this.appStyle.sheetMaterial(),
          onDisappear: (): void => { this.handleActionsDisappear(); }
        })
    }
    .width('100%').height('100%')
    .backgroundColor(this.appStyle.palette.pageBackground)
    .bindSheet($$this.saveConflictShown, this.SaveConflictSheet, {
      scrollSizeMode: ScrollSizeMode.CONTINUOUS,
      height: SheetSize.FIT_CONTENT, preferType: SheetType.BOTTOM,
      systemMaterial: this.appStyle.sheetMaterial(), showClose: false,
      onDisappear: (): void => { this.handleSaveConflictDisappear(); }
    })
  }
}

@Builder
function emptyContent() {}
