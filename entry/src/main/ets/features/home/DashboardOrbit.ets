export interface OrbitTrack {
  radius: number;
  tilt: number;
  axis: number;
  phase: number;
  period: number;
  direction: number;
}

// 每轮反向运行两圈与三圈，共擦肩五次。透视会让各次最近点略有偏移，星光峰值落在这段时间的中间。
export const CYCLE_MS = 15600;
export const PASS_INTERVAL_MS = CYCLE_MS / 5;
export const PASS_PEAK_MS = 1610;
export const ORBIT_CAMERA = 1800;
export const VIOLET_ORBIT: OrbitTrack = {
  radius: 133, tilt: 36, axis: -10, phase: -50, direction: 1, period: CYCLE_MS / 2
};
export const ROSE_ORBIT: OrbitTrack = {
  radius: 104, tilt: 34, axis: 6, phase: 120, direction: -1, period: CYCLE_MS / 3
};

export function orbitAngle(track: OrbitTrack, elapsed: number): number {
  return track.phase + track.direction * 360 * (elapsed % track.period) / track.period;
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
