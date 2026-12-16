const BLACK = 0xFF000000;

type HeroColor = number | string;

function numeric(color: HeroColor): number {
  return typeof color === 'number' ? color : parseInt((color as string).substring(1), 16);
}

function channel(color: HeroColor, shift: number): number {
  return Math.floor(numeric(color) / Math.pow(2, shift)) % 256;
}

function pack(alpha: number, red: number, green: number, blue: number): string {
  const part = (value: number): string => Math.max(0, Math.min(255, Math.round(value))).toString(16).padStart(2, '0');
  return `#${part(alpha)}${part(red)}${part(green)}${part(blue)}`.toUpperCase();
}

/** 不透明混色，相当于 CSS 的 color-mix(in srgb, top amount, base)。 */
export function mixColor(base: HeroColor, top: HeroColor, amount: number): string {
  const keep = 1 - amount;
  return pack(255, keep * channel(base, 16) + amount * channel(top, 16),
    keep * channel(base, 8) + amount * channel(top, 8), keep * channel(base, 0) + amount * channel(top, 0));
}

/** 替换透明度，保留色相。 */
export function alphaColor(color: HeroColor, alpha: number): string {
  return pack(alpha * 255, channel(color, 16), channel(color, 8), channel(color, 0));
}

function rgba(red: number, green: number, blue: number, alpha: number): string {
  return pack(alpha * 255, red, green, blue);
}

export type MaskPower = 'off' | 'busy' | 'on';

export interface SkyColors {
  // 未连接：中性灰的脸，连接开关下一层淡灰光
  offTop: string;
  offMid: string;
  offInner: string;
  offInnerEdge: string;
  offOuter: string;
  // 已连接：连接开关下透出主题色的光，左右上角两团暖光像图标的耳朵，右下一点紫
  onTop: string;
  onMid: string;
  onInner: string;
  onInnerEdge: string;
  onOuter: string;
  ear: string;
  earEdge: string;
  accent: string;
}

export function skyColors(brand: number, dark: boolean, page: number): SkyColors {
  const light = mixColor(brand, BLACK, 0.08);
  if (dark) {
    return {
      offTop: '#FF121419', offMid: mixColor(page, 0xFF111318, 0.6),
      offInner: rgba(255, 255, 255, 0.045), offInnerEdge: rgba(255, 255, 255, 0.045), offOuter: rgba(255, 255, 255, 0),
      onTop: mixColor(0xFF0B0D12, light, 0.1), onMid: mixColor(page, mixColor(0xFF0B0D12, light, 0.1), 0.5),
      onInner: alphaColor(light, 0.3), onInnerEdge: alphaColor(light, 0.1), onOuter: alphaColor(light, 0.12),
      ear: rgba(255, 150, 90, 0.07), earEdge: rgba(255, 150, 90, 0.03), accent: alphaColor(0xFF7558F5, 0.06)
    };
  }
  return {
    offTop: '#FFF3F5F9', offMid: '#FFEEF1F5',
    offInner: rgba(120, 138, 180, 0.2), offInnerEdge: rgba(120, 138, 180, 0.08), offOuter: rgba(170, 182, 212, 0.2),
    onTop: mixColor(0xFFF8FAFD, light, 0.05), onMid: mixColor(0xFFF3F5FA, light, 0.08),
    onInner: alphaColor(light, 0.3), onInnerEdge: alphaColor(light, 0.12), onOuter: alphaColor(light, 0.14),
    ear: rgba(255, 163, 102, 0.16), earEdge: rgba(255, 163, 102, 0.06), accent: alphaColor(0xFF7558F5, 0.09)
  };
}

/** 同色相的全透明，渐变向透明过渡时边缘不发灰。 */
export function clearColor(color: HeroColor): string {
  return alphaColor(color, 0);
}
