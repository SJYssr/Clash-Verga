import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';

const require = createRequire(import.meta.url);
const ts = require(process.env.ARKCLASH_TYPESCRIPT);
function loadComponent(file, imports = {}) {
  const source = readFileSync(new URL(`../../entry/src/main/ets/components/${file}.ets`, import.meta.url), 'utf8');
  const code = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, experimentalDecorators: true }
  }).outputText;
  const exports = {};
  new Function('exports', 'require', 'ObservedV2', 'Trace', '$r', code)(exports, name => {
    assert.ok(name in imports, `unexpected import ${name}`);
    return imports[name];
  }, type => type, () => {}, name => ({ name }));
  return exports;
}

const palette = loadComponent('AppearancePalette');
const { appearanceHex, appearancePalette, parseAppearanceHex } = palette;

async function appearanceFixture(flush, system = { dark: false }) {
  const prefs = {
    cached: '', stored: '', writes: 0,
    async get() { return this.cached; },
    async put(_key, value) { this.cached = value; },
    async flush() { await flush(++this.writes); this.stored = this.cached; }
  };
  const { AppearanceState } = loadComponent('AppearanceState', {
    './AppearancePalette': palette,
    '@kit.AbilityKit': { ConfigurationConstant: { ColorMode: {
      COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1, COLOR_MODE_NOT_SET: -1
    } } },
    '@kit.ArkData': { preferences: { getPreferences: async () => prefs } },
    '@kit.ArkUI': {
      uiAppearance: { getFontScale: () => 1, getDarkMode: () => system.dark ? 0 : 1, DarkMode: { ALWAYS_DARK: 0 } },
      uiMaterial: {
        ImmersiveMaterial: class { constructor(options) { this.options = options; } },
        ImmersiveStyle: { ULTRA_THIN: 0, THIN: 1, REGULAR: 2, THICK: 3 }
      }
    },
    '@kit.LocalizationKit': {
      resourceManager: { getSysResourceManager: () => ({ getColorByNameSync: () => palette.DEFAULT_APPEARANCE_SEED }) }
    },
    '@kit.PerformanceAnalysisKit': { hilog: { warn() {}, error() {} } }
  });
  const state = new AppearanceState();
  await state.load({ config: {}, setColorMode() {} });
  return { prefs, state };
}

test('rapid theme selections merge in tap order and repeating the current value skips the write', async () => {
  let release;
  let entered;
  const gate = new Promise(resolve => { release = resolve; });
  const started = new Promise(resolve => { entered = resolve; });
  const { state, prefs } = await appearanceFixture(async write => {
    if (write === 1) { entered(); await gate; }
  });
  const first = state.save(next => { next.motion = 'fade'; });
  await started;
  const dock = state.save(next => { next.floating = false; });
  const reverse = state.save(next => { next.motion = 'slide'; });
  const repeat = state.save(next => { next.motion = 'slide'; });
  assert.equal(state.motion, 'slide');
  assert.equal(prefs.writes, 1);
  release();
  await Promise.all([first, dock, reverse, repeat]);
  assert.equal(state.floating, false);
  assert.equal(state.motion, 'slide');
  assert.deepEqual(JSON.parse(prefs.stored), { ...state.config });
  assert.equal(prefs.writes, 3);
});

test('a failed theme save rolls back the swatches and the following selection still persists', async () => {
  const { state, prefs } = await appearanceFixture(async write => {
    if (write === 1) { throw new Error('flush failed'); }
  });
  const swatches = state.config.swatches.slice();
  const failed = state.save(next => { next.swatches.pop(); next.glass = 'ultra'; });
  const following = state.save(next => { next.motion = 'fade'; });
  await assert.rejects(failed, /flush failed/);
  await following;
  assert.deepEqual(state.config.swatches, swatches);
  assert.equal(state.glass, 'standard');
  assert.equal(state.motion, 'fade');
  assert.deepEqual(JSON.parse(prefs.stored), { ...state.config });
});

test('only effective light/dark changes transition, including a return to the current system appearance', async () => {
  const system = { dark: false };
  const { state } = await appearanceFixture(async () => {}, system);
  const transitions = [];
  state.colorModeTransition = apply => {
    const before = state.isDark;
    apply();
    transitions.push([before, state.isDark]);
  };
  const choose = mode => state.save(next => { next.mode = mode; });
  await choose('light');
  await choose('dark');
  state.updateSystem({ colorMode: 0 });
  await choose('system');
  assert.equal(state.isDark, false);
  system.dark = true;
  state.updateSystem({ colorMode: 0 });
  state.updateSystem({ colorMode: 0 });
  await choose('dark');
  system.dark = false;
  await choose('system');
  await state.save(next => { next.pureBlack = true; });
  assert.deepEqual(transitions, [[false, true], [true, false], [false, true], [true, false]]);
});

test('system mode follows config.colorMode even when uiAppearance.getDarkMode lags during sleep-mode toggles', async () => {
  const system = { dark: false };
  const { state } = await appearanceFixture(async () => {}, system);
  const lightBg = state.palette.pageBackground;

  // 模拟开启睡眠模式：onConfigurationUpdate 已推送深色(0)，但 uiAppearance.getDarkMode 仍滞后返回浅色(1)。
  state.updateSystem({ colorMode: 0 });
  assert.equal(state.isDark, true);
  assert.notEqual(state.palette.pageBackground, lightBg);
  const darkBg = state.palette.pageBackground;

  // COLOR_MODE_NOT_SET(-1) 或未携带 colorMode 的无关配置变更不得把深色误判为浅色。
  state.updateSystem({ colorMode: -1 });
  state.updateSystem({});
  assert.equal(state.isDark, true);
  assert.equal(state.palette.pageBackground, darkBg);

  // 模拟关闭睡眠模式：getDarkMode 刚追上变成深色(0)，而新 config.colorMode 已切回浅色(1)。
  system.dark = true;
  state.updateSystem({ colorMode: 1 });
  assert.equal(state.isDark, false);
  assert.equal(state.palette.pageBackground, lightBg);
});

test('forced mode ignores overridden Ability colorMode and tracks system callback before returning to system', async () => {
  const system = { dark: false };
  const { state } = await appearanceFixture(async () => {}, system);

  await state.save(next => { next.mode = 'dark'; });
  state.updateSystem({ colorMode: 0 });
  assert.equal(state.dark, false);

  // 强制深色期间系统开启睡眠模式（推送深色 0），但 getDarkMode 仍滞后为浅色。
  state.updateSystemColorMode(0);
  assert.equal(state.dark, true);
  assert.equal(state.isDark, true);

  await state.save(next => { next.mode = 'system'; });
  assert.equal(state.isDark, true);
});

test('configEpoch only advances when the effective dark mode or language changes after a configuration update', async () => {
  const system = { dark: false };
  const { state } = await appearanceFixture(async () => {}, system);
  const start = state.configEpoch;

  // 跟随系统：睡眠模式切到深色，自建节点需要刷新一次；重复或无关配置变更不再通知。
  state.updateSystem({ colorMode: 0 });
  assert.equal(state.configEpoch, start + 1);
  state.updateSystem({ colorMode: 0 });
  state.updateSystem({ colorMode: -1 });
  state.updateSystem({});
  assert.equal(state.configEpoch, start + 1);

  // 强制浅色：设置变化后等配置回调再通知；之后系统睡眠模式切换不改变有效深浅色。
  await state.save(next => { next.mode = 'light'; });
  assert.equal(state.configEpoch, start + 1);
  state.updateSystem({ colorMode: 1 });
  assert.equal(state.configEpoch, start + 2);
  state.updateSystemColorMode(1);
  state.updateSystem({ colorMode: 1 });
  assert.equal(state.configEpoch, start + 2);

  // 系统语言变化同样推进 configEpoch；重复同语言不重复通知。
  state.updateSystem({ language: 'en-US' });
  assert.equal(state.configEpoch, start + 3);
  state.updateSystem({ language: 'en-US' });
  assert.equal(state.configEpoch, start + 3);
});

function lum(argb) {
  const channel = (shift) => {
    const s = ((argb >>> shift) & 255) / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0);
}

function contrast(a, b) {
  const x = lum(a) + 0.05;
  const y = lum(b) + 0.05;
  return Math.max(x, y) / Math.min(x, y);
}

function blend(bg, fg) {
  const alpha = (fg >>> 24) / 255;
  const channel = (shift) => Math.round(((bg >>> shift) & 255) * (1 - alpha) + ((fg >>> shift) & 255) * alpha);
  return 0xFF000000 + (channel(16) << 16) + (channel(8) << 8) + channel(0);
}

const styles = ['vivid', 'tinted', 'soft', 'monochrome'];
const seeds = ['#7150E4', '#000000', '#FFFFFF', '#FFFF00', '#0000FF', '#00FF00', '#FF0033', '#CB30E0', '#007AFF'];

test('悬浮导航的紫色光效在浅色和深色模式下分别为 100% 和 20% 不透明度，沉浸材质等级随系统调节', () => {
  const hdsMaterial = {
    MaterialType: { NONE: 0, ADAPTIVE: 100, IMMERSIVE: 101 },
    MaterialLevel: { EXQUISITE: 0, ADAPTIVE: 10 }
  };
  const { TAB_BAR_MATERIAL } = loadComponent('Theme', { '@kit.UIDesignKit': { hdsMaterial } });
  assert.equal(TAB_BAR_MATERIAL.materialType, hdsMaterial.MaterialType.IMMERSIVE);
  assert.equal(TAB_BAR_MATERIAL.materialLevel, hdsMaterial.MaterialLevel.ADAPTIVE);
  const seed = palette.DEFAULT_APPEARANCE_SEED;
  assert.equal(appearancePalette(seed, false, false, 'vivid').tabLight, 0xFF7150E4);
  assert.equal(appearancePalette(seed, true, false, 'vivid').tabLight, 0x337150E4);
  assert.equal(appearancePalette(seed, true, true, 'vivid').tabLight, 0x337150E4);
});

test('按钮复用导航光色，深色切换与减弱动态生效，松手后不会残留补光', async () => {
  const { state } = await appearanceFixture(async () => {});
  const target = {
    systemMaterial(material) { this.material = material; },
    radialGradient(gradient) { this.gradient = gradient; }
  };
  state.reduceButtonMotion = false;
  const normal = state.buttonLight();
  assert.equal(normal, state.buttonLight());
  normal.applyNormalAttribute(target);
  assert.equal(target.material.options.interactive, true);
  assert.equal(target.material.options.applyShadow, false);
  assert.equal(target.material.options.lightEffect.color, 0xFF7150E4);
  normal.applyPressedAttribute(target);
  assert.equal(target.gradient.colors.at(-1)[0], '#007150E4', '渐变终点必须显式携带透明通道');
  normal.applyNormalAttribute(target);
  assert.equal(target.gradient, undefined);
  await state.save(next => { next.mode = 'dark'; });
  state.reduceButtonMotion = true;
  for (const type of ['normal', 'inline', 'brand', 'native']) {
    const effect = state.buttonLight(type);
    effect.applyNormalAttribute(target);
    assert.equal(target.material.options.interactive, false);
    assert.equal(target.material.options.lightEffect.color, 0x337150E4);
    effect.applyPressedAttribute(target);
    assert.equal(target.gradient === undefined, type === 'native', '现有触点光层不重复补光');
    effect.applyNormalAttribute(target);
  }
  const disabled = state.buttonLight('inline', false);
  disabled.applyNormalAttribute(target);
  disabled.applyPressedAttribute(target);
  assert.equal(target.material, undefined);
  assert.equal(target.gradient, undefined);
});

test('底栏横拖、折返和取消不切页，紧接的点按不受影响', () => {
  const { TabTap } = loadComponent('TabTap');
  const tap = new TabTap();
  assert.equal(tap.allowsChange(), true);
  tap.start(60, 20);
  tap.move(66, 22);
  tap.end(false);
  assert.equal(tap.allowsChange(), true);
  tap.start(60, 20);
  tap.move(240, 20);
  assert.equal(tap.allowsChange(), false);
  tap.move(60, 20);
  tap.end(false);
  assert.equal(tap.allowsChange(), false);
  tap.start(220, 20);
  tap.end(false);
  assert.equal(tap.allowsChange(), true);
  tap.start(60, 20);
  tap.end(true);
  assert.equal(tap.allowsChange(), false);
  tap.start(60, 20);
  tap.move(60, 45);
  assert.equal(tap.allowsChange(), false);
});

test('底栏滑块只跟随页签选择，首页模式控制仍可横向拖动', () => {
  const source = file => readFileSync(new URL('../../entry/src/main/ets/' + file, import.meta.url), 'utf8');
  const cell = source('components/VergaTab.ets');
  const shell = source('pages/Index.ets');
  assert.doesNotMatch(cell, /PanGesture|onTouch\(|offsetX|onActionUpdate/);
  assert.match(cell, /this\.indicatorIndex - this\.index/);
  assert.match(shell, /\.onSelected\(.*this\.tabIndicator = index/);
  assert.match(shell, /\.scrollable\(false\)/);
  assert.match(source('features/home/DashboardModeCard.ets'), /PanGesture/);
});

test('Verga provides complementary action, tab and rail colors in both schemes', () => {
  const seed = palette.DEFAULT_APPEARANCE_SEED;
  for (const [dark, expected] of [
    [false, ['#7150E4', '#EEE9FF', '#656A81', '#EAECF4', '#FFFFFF', '#F5F6FB']],
    [true, ['#B6A0FF', '#3B3158', '#BABBD1', '#25283B', '#1F2133', '#121320']]
  ]) {
    const p = appearancePalette(seed, dark, false, 'vivid');
    assert.deepEqual([p.brand, p.brandSoft, p.controlMuted, p.controlRail, p.cardBackground, p.pageBackground]
      .map(appearanceHex), expected);
    assert.ok(contrast(p.controlMuted, p.controlRail) >= 4.5);
  }
});

test('custom hex accepts only six color digits and canonicalizes the displayed swatch', () => {
  assert.equal(appearanceHex(parseAppearanceHex('  01a2F3  ')), '#01A2F3');
  assert.equal(parseAppearanceHex('#000000'), 0xFF000000);
  for (const bad of ['', '##012345', '#123', '#00ffffff', '123456x', '1234 56', 'gggggg']) {
    assert.equal(parseAppearanceHex(bad), undefined, bad);
  }
});

test('even extreme seeds keep selection labels and filled buttons legible', () => {
  for (const seed of seeds) {
    for (const style of styles) {
      for (const [dark, black] of [[false, false], [true, false], [true, true]]) {
        const palette = appearancePalette(parseAppearanceHex(seed), dark, black, style);
        const where = `${seed} ${style} dark=${dark} black=${black}`;
        assert.ok(contrast(palette.brand, palette.onBrand) >= 4.5, where);
        assert.ok(contrast(palette.brand, palette.pageBackground) >= 4.5, where);
        assert.ok(contrast(palette.brand, blend(palette.cardBackground, palette.profileExpiryTonal)) >= 4.5, where);
      }
    }
  }
});

test('pure black changes only dark surfaces without flattening the cards', () => {
  for (const style of styles) {
    const seed = parseAppearanceHex('#FF0033');
    const light = appearancePalette(seed, false, false, style);
    const black = appearancePalette(seed, true, true, style);
    const dark = appearancePalette(seed, true, false, style);
    assert.deepEqual(appearancePalette(seed, false, true, style), light);
    assert.equal(black.pageBackground, 0xFF000000);
    assert.ok(lum(black.cardBackground) > lum(black.pageBackground));
    assert.ok(lum(black.cardBackground) < lum(dark.cardBackground));
    assert.ok(lum(black.tileBackground) > lum(black.cardBackground));
  }
});

test('tinted changes surface hue, soft changes accent, and monochrome removes hue', () => {
  const seed = parseAppearanceHex('#00FF00');
  const palette = (style) => appearancePalette(seed, false, false, style);
  assert.notEqual(palette('vivid').pageBackground, palette('tinted').pageBackground);
  assert.notEqual(palette('vivid').brand, palette('soft').brand);
  for (const color of [palette('monochrome').brand, palette('monochrome').cardBackground]) {
    assert.equal((color >>> 16) & 255, color & 255);
    assert.equal((color >>> 8) & 255, color & 255);
  }
});

test('runButton defaults to false and preserves explicit true when decoding saved appearance', async () => {
  const { state } = await appearanceFixture(async () => {});
  assert.equal(state.runButton, false);
  assert.equal(state.config.runButton, false);

  const loadWith = async (storedJson, global = false) => {
    const prefs = {
      cached: storedJson, stored: storedJson,
      async get() { return this.cached; },
      async put(_key, value) { this.cached = value; },
      async flush() { this.stored = this.cached; }
    };
    const { AppearanceState, appAppearance } = loadComponent('AppearanceState', {
      './AppearancePalette': palette,
      '@kit.AbilityKit': { ConfigurationConstant: { ColorMode: {
        COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1, COLOR_MODE_NOT_SET: -1
      } } },
      '@kit.ArkData': { preferences: { getPreferences: async () => prefs } },
      '@kit.ArkUI': {
        uiAppearance: { getFontScale: () => 1, getDarkMode: () => 1, DarkMode: { ALWAYS_DARK: 0 } },
        ThemeControl: { setDefaultTheme() {} },
        uiMaterial: { ImmersiveMaterial: class {}, ImmersiveStyle: {} }
      },
      '@kit.LocalizationKit': {
        resourceManager: { getSysResourceManager: () => ({ getColorByNameSync: () => palette.DEFAULT_APPEARANCE_SEED }) }
      },
      '@kit.PerformanceAnalysisKit': { hilog: { warn() {}, error() {} } }
    });
    const next = global ? appAppearance : new AppearanceState();
    await next.load({ config: {}, setColorMode() {} });
    return next;
  };

  const preset = await loadWith(JSON.stringify({ seed: 0xFF007DFF, iconSet: 'line', mode: 'dark', style: 'soft',
    glass: 'none', floating: false, runButton: true, customScale: true, scale: 1.2 }), true);
  assert.equal(preset.seed, 0xFF7150E4);
  assert.equal(preset.config.iconSet, 'verga');
  assert.equal(preset.config.mode, 'system');
  assert.equal(preset.config.style, 'vivid');
  assert.equal(preset.config.customScale, false);
  assert.equal(preset.glass, 'standard');
  assert.equal(preset.floating, true);
  assert.equal(preset.runButton, false);
  preset.updateSystem({ colorMode: 0 });
  assert.equal(preset.isDark, true);
  preset.updateSystem({ colorMode: 1 });
  assert.equal(preset.isDark, false);

  for (const style of ['verga', 'line', 'bold', 'solid', 'flow', 'glass', 'sticker']) {
    assert.equal((await loadWith(JSON.stringify({ iconSet: style }))).config.iconSet, style);
  }
  assert.equal((await loadWith('{"iconSet":"missing"}')).config.iconSet, 'verga');
  assert.equal((await loadWith(JSON.stringify({ floating: true }))).runButton, false);
  assert.equal((await loadWith(JSON.stringify({ floating: true, runButton: true }))).runButton, true);
  assert.equal((await loadWith(JSON.stringify({ floating: true, runButton: false }))).runButton, false);
});

function loadMenuIcon(state) {
  const boldData = loadComponent('BoldIconData');
  const styles = {
    line: { base: 1.5, fillStroke: 1.5, ring: 2.1, cut: 1.5, gradient: undefined, filled: false },
    solid: { base: 2, fillStroke: 1.6, ring: 2.3, cut: 1.8, gradient: undefined, filled: true },
    bold: { base: 2.2, fillStroke: 2.2, ring: 2.7, cut: 2, gradient: undefined, filled: false },
    flow: { base: 1.6, fillStroke: 1.6, ring: 2.1, cut: 1.6, gradient: ['#18C8F0', '#0A4FE6'], filled: false },
    glass: { base: 1.7, fillStroke: 1.7, ring: 2.3, cut: 1.6, gradient: ['#7CC8FF', '#3784FF', '#0A52E8'], filled: true },
    sticker: { base: 2, fillStroke: 1.9, ring: 2.2, cut: 1.9, gradient: undefined, filled: true }
  };
  const symbols = new Map([
    [1, { key: 'edit', solid: false }],
    [2, { key: 'refresh', solid: false }],
    [3, { key: 'more', solid: false }],
    [4, { key: 'delete', solid: false }],
    [5, { key: 'close', solid: false }]
  ]);
  const mod = loadComponent('MenuIcon', {
    '@kit.ArkUI': { SymbolGlyphModifier: class {} },
    '@kit.ArkTS': {
      util: {
        TextEncoder: class { encodeInto(text) { return Buffer.from(text, 'utf8'); } },
        Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } }
      }
    },
    './AppearanceState': { appAppearance: state },
    './AppIcon': {
      iconStyleOf: (set) => styles[set] ?? styles.bold,
      STICKER_INK: '#1F2633',
      STICKER_EDGE: '#DCE1E8'
    },
    './VergaIcons': loadComponent('VergaIcons'),
    './BoldIconData': boldData,
    './SymbolIcon': { symbolIconRule: (symbol) => symbols.get(symbol.id) }
  });
  return { mod, boldData };
}

function decodeMenuSvg(uri) {
  const prefix = 'data:image/svg+xml;base64,';
  assert.ok(uri.startsWith(prefix), `expected svg data uri, got ${uri.slice(0, 40)}`);
  return Buffer.from(uri.slice(prefix.length), 'base64').toString('utf8');
}

test('Verga maps dashboard and action icons to local vectors without changing saved choices', async () => {
  const { state } = await appearanceFixture(async () => {});
  assert.equal(state.config.iconSet, 'verga');
  const { vergaIcon } = loadComponent('VergaIcons');
  const pairs = {
    dashboard: 'house', proxies: 'send', profiles: 'file_text', tools: 'settings_2',
    split: 'split', network: 'globe_2', direct: 'arrow_up_right', latency: 'zap',
    edit: 'pen_line', scan: 'scan_line', more: 'ellipsis', logs: 'scroll_text'
  };
  for (const [key, media] of Object.entries(pairs)) {
    assert.equal(vergaIcon(key).name, 'app.media.verga_' + media);
    const svg = readFileSync(new URL('../../entry/src/main/resources/base/media/verga_' + media + '.svg', import.meta.url), 'utf8');
    assert.match(svg, /<svg [^>]*viewBox="0 0 24 24"/);
  }
  assert.equal(vergaIcon('missing'), undefined);
  const { mod } = loadMenuIcon(state);
  assert.deepEqual(mod.menuIcon({ id: 1 }), { name: 'app.media.verga_pen_line' });
  assert.deepEqual(mod.menuIcon({ id: 4 }, true), { name: 'app.media.verga_danger_trash_2' });
  assert.deepEqual(mod.menuIcon({ id: 5 }, true), { name: 'app.media.verga_danger_x' });
  await state.save(next => { next.mode = 'dark'; });
  assert.deepEqual(mod.menuIcon({ id: 1 }), { name: 'app.media.verga_pen_line' });
  assert.deepEqual(mod.menuIcon({ id: 4 }, true), { name: 'app.media.verga_danger_trash_2' });
});

test('设置、关于和保活预览共用桌面图标的粉紫渐变，避免直接加载背景 SVG 退化为纯色', () => {
  const read = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
  const background = read('AppScope/resources/base/media/background.svg');
  const stops = Array.from(background.matchAll(/stop-color="(#[\da-f]{6})"/gi), match => match[1]);
  assert.ok(new Set(stops).size >= 2);
  const tiles = read('entry/src/main/ets/components/VergaTile.ets');
  const gradient = tiles.match(/\.linearGradient\(\{[^}]+\}/)?.[0];
  assert.deepEqual(gradient?.match(/#[\da-f]{6}/gi), stops);
  assert.match(tiles, /app\.media\.foreground/);
  for (const page of ['AboutPage', 'RunPage']) {
    const source = read('entry/src/main/ets/features/tools/' + page + '.ets');
    assert.match(source, /VergaLogo\(/);
    assert.doesNotMatch(source, /app\.media\.background\b/);
  }
});

test('关于页只显示版本号，GitHub 主页在开源项目与免责声明之间独占一张卡片', () => {
  const root = new URL('../../entry/src/main/', import.meta.url);
  const page = readFileSync(new URL('ets/features/tools/AboutPage.ets', root), 'utf8');
  assert.doesNotMatch(page, /arm64/i);
  const profile = page.slice(page.indexOf('  GitHubRow() {'), page.indexOf('  LegalRows() {'));
  assert.match(profile, /title:\s*'SJYssr'/);
  assert.match(profile, /avatar:\s*\$r\('app\.media\.sjyssr_avatar'\)/);
  assert.match(profile, /onTap:.*openGitHub\('https:\/\/github\.com\/SJYssr'\)/);
  assert.ok(readFileSync(new URL('resources/base/media/sjyssr_avatar.jpg', root)).length > 0);
  assert.match(page, /LegalRows\(\)\s*\{\s*ListRow\(\{\s*title:\s*\$r\('app\.string\.about_disclaimer'\)/);
  const sections = [...page.matchAll(/SettingsSection\(\{[^}]*?this\.(\w+)\(\)\s*\}\)/g)];
  assert.deepEqual(sections.slice(-3).map(match => match[1]), ['CommunityRows', 'GitHubRow', 'LegalRows']);
});

test('Verga menu variants keep the original strokes in dark mode and destructive actions', () => {
  const read = (scheme, name) => readFileSync(new URL(
    `../../entry/src/main/resources/${scheme}/media/verga_${name}.svg`, import.meta.url), 'utf8');
  const names = ['activity', 'arrow_down', 'arrow_down_up', 'check', 'circle_check', 'cloud_download',
    'copy', 'ellipsis', 'eye_off', 'file_text', 'folder_open', 'house', 'layers', 'link_2', 'list',
    'pen_line', 'refresh_cw', 'sliders_horizontal', 'trash_2', 'x'];
  for (const name of names) {
    const svg = read('base', name);
    assert.match(svg, /#1D2034/);
    assert.equal(read('dark', name), svg.replaceAll('#1D2034', '#F2F3F5'));
  }
  for (const name of ['trash_2', 'x']) {
    const svg = read('base', name);
    assert.equal(read('base', 'danger_' + name), svg.replaceAll('#1D2034', '#E5484D'));
    assert.equal(read('dark', 'danger_' + name), svg.replaceAll('#1D2034', '#FF6B6B'));
  }
});

test('menu icons follow all icon sets including sticker and adapt danger/ink colors to dark mode', async () => {
  const { state } = await appearanceFixture(async () => {});
  const { mod, boldData } = loadMenuIcon(state);
  const { menuIcon } = mod;

  await state.save(next => { next.iconSet = 'sticker'; next.mode = 'light'; });
  const editSticker = decodeMenuSvg(menuIcon({ id: 1 }));
  assert.ok(editSticker.includes('viewBox="-3 -3 30 30"'));
  assert.ok(editSticker.includes('stroke="#DCE1E8" stroke-width="6.6"'));
  assert.ok(editSticker.includes('stroke="#FFFFFF" stroke-width="5.2"'));
  assert.ok(editSticker.includes(`fill="${boldData.BOLD_ICONS.edit.sh}"`));
  assert.ok(editSticker.includes(`fill="${boldData.BOLD_ICONS.edit.c}"`));
  assert.ok(editSticker.includes(`rotate(${boldData.BOLD_ICONS.edit.rot} 12 12)`));
  assert.ok(editSticker.includes('mask="url(#c)"'));
  assert.ok(editSticker.includes('translate(-1.3 -1.3)'));

  const refreshSticker = decodeMenuSvg(menuIcon({ id: 2 }));
  assert.ok(refreshSticker.includes('stroke="#DCE1E8" stroke-width="6.6"'));
  assert.ok(refreshSticker.includes(`rotate(${boldData.BOLD_ICONS.refresh.rot} 12 12)`));
  assert.ok(!refreshSticker.includes('mask="url(#c)"'));

  const deleteSticker = decodeMenuSvg(menuIcon({ id: 4 }, true));
  assert.ok(deleteSticker.includes(`fill="${boldData.BOLD_ICONS.delete.c}"`));
  assert.ok(deleteSticker.includes(`fill="${boldData.BOLD_ICONS.delete.sh}"`));

  // 切回圆润风格并切换浅/深色：普通图标与删除图标均跟随深浅色语义色刷新。
  await state.save(next => { next.iconSet = 'bold'; next.mode = 'light'; });
  const editBoldLight = decodeMenuSvg(menuIcon({ id: 1 }));
  const deleteBoldLight = decodeMenuSvg(menuIcon({ id: 4 }, true));
  assert.ok(editBoldLight.includes('stroke="#182431"'));
  assert.ok(deleteBoldLight.includes('stroke="#E5484D"'));

  await state.save(next => { next.mode = 'dark'; });
  const editBoldDark = decodeMenuSvg(menuIcon({ id: 1 }));
  const deleteBoldDark = decodeMenuSvg(menuIcon({ id: 4 }, true));
  assert.ok(editBoldDark.includes('stroke="#F2F3F5"'));
  assert.ok(deleteBoldDark.includes('stroke="#FF6B6B"'));

  await state.save(next => { next.iconSet = 'glass'; });
  const editGlass = decodeMenuSvg(menuIcon({ id: 1 }));
  assert.ok(editGlass.includes('linearGradient'));
  assert.ok(editGlass.includes('#7CC8FF'));
  assert.ok(editGlass.includes('mask="url(#m)"'));

  await state.save(next => { next.iconSet = 'flow'; });
  const editFlow = decodeMenuSvg(menuIcon({ id: 1 }));
  assert.ok(editFlow.includes('#18C8F0'));
  assert.ok(editFlow.includes('stroke="url(#g)"'));
});

function loadBeforeComponent(relativePath, imports = {}) {
  const full = readFileSync(new URL(relativePath, import.meta.url), 'utf8');
  const cut = full.indexOf('@ComponentV2');
  assert.ok(cut > 0, `expected @ComponentV2 in ${relativePath}`);
  const code = ts.transpileModule(full.slice(0, cut), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, experimentalDecorators: true }
  }).outputText;
  const exports = {};
  new Function('exports', 'require', 'ObservedV2', 'Trace', '$r', code)(exports, name => {
    assert.ok(name in imports, `unexpected import ${name} from ${relativePath}`);
    return imports[name];
  }, type => type, () => {}, name => ({ name }));
  return exports;
}

test('RowExpandTransition 支持多页签展开配置、安全行 ID 编码与代次隔离', () => {
  const rowExpand = loadBeforeComponent('../../entry/src/main/ets/components/RowExpandTransition.ets', {
    './VergaTile': { VERGA_TILE_GAP: 12, VERGA_TILE_SIZE: 34 },
    '@kit.ArkUI': { UIContext: class {}, curves: {} },
    './AppearanceState': { AppearanceState: class {}, appAppearance: {} },
    './Theme': { COMPACT_TITLE_SIZE: 20, HEADER_ACTION_SIZE: 40, PAGE_GUTTER: 16 }
  });
  const {
    safeTransitionRowId, rowCornerRadii, isRectVisibleInHost, cardExpandProfile,
    DEFAULT_ROW_EXPAND_PROFILE, RowExpandController, destinationMask
  } = rowExpand;

  // 安全 ID 编码对中文、Emoji、空格与下划线无碰撞，且输出纯 ASCII。
  const ids = [
    safeTransitionRowId('policy_group_row', '🚀 节点选择'),
    safeTransitionRowId('policy_group_row', '🇭🇰 香港'),
    safeTransitionRowId('policy_group_row', 'a_'),
    safeTransitionRowId('policy_group_row', 'a_5f_'),
    safeTransitionRowId('policy_group_row', 'Proxy-1')
  ];
  assert.equal(new Set(ids).size, ids.length);
  for (const id of ids) {
    assert.match(id, /^[A-Za-z0-9_-]+$/);
  }

  // 分组行圆角与可见性判断。
  assert.deepEqual(rowCornerRadii(0, 1, 24), { top: 24, bottom: 24 });
  assert.deepEqual(rowCornerRadii(0, 3, 24), { top: 24, bottom: 0 });
  assert.deepEqual(rowCornerRadii(1, 3, 24), { top: 0, bottom: 0 });
  assert.deepEqual(rowCornerRadii(2, 3, 24), { top: 0, bottom: 24 });
  assert.equal(isRectVisibleInHost({ x: 20, y: 120, width: 350, height: 72, topRadius: 24, bottomRadius: 0, hostWidth: 390, hostHeight: 844 }), true);
  assert.equal(isRectVisibleInHost({ x: 20, y: -80, width: 350, height: 72, topRadius: 24, bottomRadius: 0, hostWidth: 390, hostHeight: 844 }), false);
  assert.equal(isRectVisibleInHost({ x: 20, y: 844, width: 350, height: 72, topRadius: 24, bottomRadius: 0, hostWidth: 390, hostHeight: 844 }), false);

  // 控制器按转场配置传递 titleGlide / cardExpandProfile，并隔离旧代次回调。
  const controller = new RowExpandController();
  const rectA = { x: 20, y: 100, width: 350, height: 102, topRadius: 26, bottomRadius: 26, hostWidth: 390, hostHeight: 844 };
  const rectB = { x: 20, y: 180, width: 350, height: 102, topRadius: 26, bottomRadius: 26, hostWidth: 390, hostHeight: 844 };
  let finished1 = 0;
  let finished2 = 0;
  const cardProfile = cardExpandProfile(15);
  assert.equal(cardProfile.titleGlide, false);
  assert.equal(cardProfile.contentTopOffset, 15);
  assert.equal(DEFAULT_ROW_EXPAND_PROFILE.titleGlide, true);

  const token1 = controller.beginOpen(rectA, 'dest-1', { finishTransition: () => { finished1++; } }, cardProfile);
  assert.equal(controller.active, true);
  assert.equal(controller.profile, cardProfile);
  assert.equal(destinationMask.hiddenRouteId, 'dest-1');

  const token2 = controller.beginClose(rectA, 'dest-1', { finishTransition: () => { finished2++; } }, () => rectB, cardProfile);
  assert.equal(finished1, 1);
  assert.equal(controller.refreshRect(), rectB);
  controller.complete(token1);
  assert.equal(controller.active, true, '过期代次不得误结束当前转场');
  controller.complete(token2);
  assert.equal(finished2, 1);
  assert.equal(controller.active, false);
  assert.equal(destinationMask.hiddenRouteId, '');
});

test('PolicyRowMeta 与 ProfileRowMeta 实时计算代理策略组与订阅卡片圆角与转场配置', () => {
  const rowExpand = loadBeforeComponent('../../entry/src/main/ets/components/RowExpandTransition.ets', {
    './VergaTile': { VERGA_TILE_GAP: 12, VERGA_TILE_SIZE: 34 },
    '@kit.ArkUI': { UIContext: class {}, curves: {} },
    './AppearanceState': { AppearanceState: class {}, appAppearance: {} },
    './Theme': { COMPACT_TITLE_SIZE: 20, HEADER_ACTION_SIZE: 40, PAGE_GUTTER: 16 }
  });
  const policyMeta = loadBeforeComponent('../../entry/src/main/ets/features/proxies/PolicyRowMeta.ets', {
    '../../client/Connection': { Connection: class {}, connection: {} },
    '../../components/LeafBadge': { REGION_BADGE_SIZE: 42 },
    '../../components/RowExpandTransition': rowExpand,
    '../../components/Theme': { HEADER_ACTION_SIZE: 40 },
    './PolicyRows': { PolicyCurrent: {}, PolicyGroupRow: {} },
    './Proxies': { ProxyBrowser: class {} },
    './ProxyView': {}
  });
  const profileMeta = loadBeforeComponent('../../entry/src/main/ets/features/profiles/ProfileRowMeta.ets', {
    '../../components/AppearanceState': { AppearanceState: class {}, appAppearance: {} },
    '../../components/RowExpandTransition': rowExpand,
    '../../components/VergaGlyph': { VergaGlyph: {} },
    './ProfileCard': { ProfileCard: {} },
    './Profiles': {}
  });

  // 代理：当前节点卡用卡片展开，策略组行用标题滑移并精确对齐 PolicyNodesPage 标题栏。
  assert.equal(policyMeta.POLICY_CURRENT_EXPAND_PROFILE.titleGlide, false);
  assert.equal(policyMeta.POLICY_GROUP_EXPAND_PROFILE.titleGlide, true);
  assert.equal(policyMeta.POLICY_GROUP_EXPAND_PROFILE.titleInset, 71);
  assert.equal(policyMeta.POLICY_GROUP_EXPAND_PROFILE.titleTargetLeft, 70);
  assert.equal(policyMeta.POLICY_GROUP_EXPAND_PROFILE.titleScale, 22 / 16);
  assert.deepEqual(policyMeta.policyGroupCorners(true, false), { top: 24, bottom: 0 });
  assert.deepEqual(policyMeta.policyGroupCorners(false, true), { top: 0, bottom: 24 });

  const groups = [
    { name: 'Proxy', profile: 'p1', first: true, last: false },
    { name: 'GLOBAL', profile: 'p1', first: false, last: true }
  ];
  assert.equal(policyMeta.policyPrimaryGroup(groups, 'rule')?.name, 'Proxy');
  assert.equal(policyMeta.policyPrimaryGroup(groups, 'global')?.name, 'GLOBAL');
  assert.equal(policyMeta.findPolicyGroup(groups, 'p1', 'GLOBAL')?.name, 'GLOBAL');
  assert.equal(policyMeta.findPolicyGroup(groups, 'p2', 'GLOBAL'), undefined);

  // 订阅：当前订阅卡四角 26vp，其他订阅按分组位置计算 24vp，已删除返回 undefined。
  const items = [{ id: 'p-cur' }, { id: 'p-a' }, { id: 'p-b' }, { id: 'p-c' }];
  const store = {
    items,
    selectedId: () => 'p-cur',
    find: id => items.find(item => item.id === id)
  };
  assert.deepEqual(profileMeta.profileCardCorners(store, 'p-cur'), { top: 26, bottom: 26 });
  assert.deepEqual(profileMeta.profileCardCorners(store, 'p-a'), { top: 24, bottom: 0 });
  assert.deepEqual(profileMeta.profileCardCorners(store, 'p-b'), { top: 0, bottom: 0 });
  assert.deepEqual(profileMeta.profileCardCorners(store, 'p-c'), { top: 0, bottom: 24 });
  assert.equal(profileMeta.profileCardCorners(store, 'missing'), undefined);
  assert.notEqual(profileMeta.profileCardRowId('sub_1'), profileMeta.profileCardRowId('sub_5f_1'));
});
