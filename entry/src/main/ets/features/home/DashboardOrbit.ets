export interface OrbitTrack {
  radius: number;
  tilt: number;
  axis: number;
  phase: number;
  period: number;
}

// 同一轮内紫珠转两圈，粉珠转三圈。起点与两条轨道的交点错开，追上时仍然能看清两颗珠子。
export const CYCLE_MS = 19200;
export const ORBIT_CAMERA = 813;
export const VIOLET_ORBIT: OrbitTrack = { radius: 114, tilt: 42, axis: -30, phase: -13, period: CYCLE_MS / 2 };
export const ROSE_ORBIT: OrbitTrack = { radius: 103, tilt: -38, axis: 38, phase: 87, period: CYCLE_MS / 3 };

export function orbitAngle(track: OrbitTrack, elapsed: number): number {
  return track.phase + 360 * (elapsed % track.period) / track.period;
}

// 仅在启停时采样一次。两条轨道共享可见时长，切页和熄屏期间不推进相位。
export class OrbitClock {
  private started: number = -1;
  private elapsed: number = 0;

  sync(running: boolean, now: number): number {
    if (running && this.started < 0) {
      this.started = now;
    } else if (!running && this.started >= 0) {
      this.elapsed = (this.elapsed + Math.max(0, now - this.started)) % CYCLE_MS;
      this.started = -1;
    }
    return this.elapsed;
  }
}
