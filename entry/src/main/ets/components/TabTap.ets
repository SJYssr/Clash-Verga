// HDS 即使停用正文滑动，也会在横拖底栏后按松手位置选页。只屏蔽本次拖动派发的选择事件。
export class TabTap {
  private x: number = 0;
  private y: number = 0;
  private tracking: boolean = false;
  private dragged: boolean = false;
  private suppressUntil: number = 0;

  start(x: number, y: number): void {
    this.x = x;
    this.y = y;
    this.tracking = true;
    this.dragged = false;
    this.suppressUntil = 0;
  }

  move(x: number, y: number): void {
    if (this.tracking && (Math.abs(x - this.x) > 8 || Math.abs(y - this.y) > 8)) {
      this.dragged = true;
    }
  }

  end(cancelled: boolean): void {
    if (!this.tracking) { return; }
    this.tracking = false;
    // 系统可能在抬手之后才下发切换。下次按下立即清除，键盘及程序跳转也不会被长期阻断。
    if (this.dragged || cancelled) { this.suppressUntil = Date.now() + 160; }
    this.dragged = false;
  }

  allowsChange(): boolean {
    return !this.dragged && Date.now() >= this.suppressUntil;
  }
}
