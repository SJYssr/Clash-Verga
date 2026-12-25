// 仅在宿主执行真实数据与交互逻辑；系统接口替身用于故障注入，不进入 HAP。
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import { readFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
import { createHash } from 'node:crypto';
import { EventEmitter, once } from 'node:events';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const compiler = process.argv[2] ?? process.env.ARKCLASH_TYPESCRIPT ??
  '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript/lib/typescript.js';
assert.ok(existsSync(compiler), '请将 TypeScript 编译器路径作为第一个参数传入');
const ts = require(compiler);
const ets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../entry/src/main/ets');
const homeSource = path.join(ets, 'features/home');
const sandbox = await fs.mkdtemp(path.join(tmpdir(), 'arkclash-dashboard-host-'));
const clock = { now: 100000 };
const timers = new Map();
const sockets = [];
const requests = [];
const handles = new Map();
let timerId = 0;
let legacyPreferences = {};
let failRename = false;
let updatePreference = true;
let updateDistribution = 'none';
let updateDeviceTypes = ['phone', 'tablet', '2in1'];
let galleryUpdates = 0;
let saveTarget = '';
const transfers = new Map();
const transferEvents = new EventEmitter();
const packageBytes = Buffer.from('synthetic HAP');
const appGallery = {
  UpdateAvailableCode: { LATER_VERSION_EXIST: 1 }, ShowUpdateResultCode: { SHOW_DIALOG_SUCCESS: 0 },
  checkAppUpdate: async () => ({ updateAvailable: 1 }),
  showUpdateDialog: async () => { galleryUpdates++; return 0; }
};
const transfer = { agent: {
  Action: { DOWNLOAD: 1 }, Mode: { FOREGROUND: 1 },
  create: async (_context, options) => {
    const events = new Map();
    const task = { tid: String(transfers.size + 1), options,
      on: (event, callback) => events.set(event, callback),
      start: async () => { transferEvents.emit('started', task); },
      emit: (event, value) => events.get(event)?.(value)
    };
    transfers.set(task.tid, task);
    return task;
  },
  remove: async (id) => { transfers.delete(id); }
} };
class FixtureDate extends Date { static now() { return clock.now; } }
class FixtureSocket {
  constructor(route, receive) { this.route = route; this.receive = receive; this.active = false; sockets.push(this); }
  start() { this.active = true; }
  stop() { this.active = false; }
  emit(payload) { this.receive(JSON.stringify(payload)); }
}
const io = {
  OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4, READ_ONLY: 8, READ_WRITE: 16 },
  access: async (file) => { try { await fs.access(file); return true; } catch (error) {
    if (error.code === 'ENOENT') { return false; } throw error;
  } },
  readText: (file) => fs.readFile(file, 'utf8'),
  open: async (file, mode) => {
    const handle = await fs.open(file, mode === io.OpenMode.READ_ONLY ? 'r' : 'w');
    handles.set(handle.fd, handle);
    handle.lock = async () => {};
    return handle;
  },
  stat: (file) => fs.stat(file),
  copyFile: async (source, target) => { await handles.get(target).writeFile(await handles.get(source).readFile()); },
  write: (fd, text) => handles.get(fd).write(text),
  close: async (handle) => { handles.delete(handle.fd); await handle.close(); },
  rename: async (from, to) => { if (failRename) { throw new Error('injected rename failure'); } await fs.rename(from, to); },
  unlink: (file) => fs.unlink(file)
};
const http = {
  RequestMethod: { GET: 'GET', HEAD: 'HEAD', POST: 'POST' }, HttpDataType: { STRING: 0 },
  createHttp: () => {
    const request = {
      destroyed: false, settled: false,
      streaming: false, listeners: new Map(),
      on(name, callback) { this.listeners.set(name, callback); },
      off(name) { this.listeners.delete(name); },
      emit(name, value) { this.listeners.get(name)?.(value); },
      requestInStream(url, options) { this.streaming = true; return this.request(url, options); },
      request(url, options) {
        this.url = url; this.options = options;
        return new Promise((resolve, reject) => { this.resolve = resolve; this.reject = reject; });
      },
      destroy() { this.destroyed = true; }
    };
    requests.push(request); return request;
  }
};
const probeToken = 'probe-unit-fixture';
const runtimeFixture = { CONTROLLER_ADDRESS: '127.0.0.1:19090', readRuntime: async () => ({ secret: probeToken }) };
const modules = new Map();
const context = vm.createContext({
  console, Date: FixtureDate, Set, Map, JSON, Math, Number, String, Array, Object, Error, Uint8Array, ArrayBuffer,
  RegExp, encodeURIComponent, decodeURIComponent,
  Curve: { EaseOut: 'EaseOut', Linear: 'Linear' },
  PlayMode: { Alternate: 'Alternate', Normal: 'Normal' },
  $r: (key) => key,
  setInterval: (callback) => { timers.set(++timerId, callback); return timerId; },
  clearInterval: (id) => timers.delete(id),
  setTimeout: (callback) => { timers.set(++timerId, callback); return timerId; },
  clearTimeout: (id) => timers.delete(id)
});
let uiFlushes = 0;
const arkUiFixture = {
  curves: {
    cubicBezierCurve: (x1, y1, x2, y2) => ({ kind: 'bezier', x1, y1, x2, y2 }),
    springCurve: (v, m, s, d) => ({ kind: 'springCurve', v, m, s, d }),
    springMotion: (r, d) => ({ kind: 'springMotion', r, d })
  },
  UIUtils: { flushUIUpdates: () => { uiFlushes++; } }
};
function load(file) {
  const absolute = path.resolve(file);
  if (modules.has(absolute)) { return modules.get(absolute).exports; }
  const record = { exports: {} }; modules.set(absolute, record);
  const source = readFileSync(absolute, 'utf8').replace(/^\s*@ObservedV2\s*$/gm, '').replace(/@Trace\s+/g, '');
  const compiled = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }, fileName: absolute + '.ts'
  }).outputText;
  const scopedRequire = (name) => {
    if (name === '@kit.AbilityKit') { return { bundleManager: {
      BundleFlag: { GET_BUNDLE_INFO_WITH_APPLICATION: 1, GET_BUNDLE_INFO_WITH_HAP_MODULE: 2 },
      getBundleInfoForSelf: async () => ({
        versionName: '0.5.1',
        appInfo: { appDistributionType: updateDistribution },
        hapModulesInfo: [{ name: 'entry', deviceTypes: updateDeviceTypes }]
      })
    } }; }
    if (name === '@kit.AppGalleryKit') { return { updateManager: appGallery }; }
    if (name === '@kit.BasicServicesKit') { return { request: transfer }; }
    if (name === '@kit.CoreFileKit') { return { fileIo: io,
      hash: { hash: async (file) => createHash('sha256').update(await fs.readFile(file)).digest('hex') },
      picker: { DocumentSaveOptions: class {}, DocumentViewPicker: class {
        async save() { return saveTarget === '' ? [] : [saveTarget]; }
      } }
    }; }
    if (name === '@kit.ArkData') { return { preferences: {
      getPreferences: async (_context, options) => options.name === 'app-update' ? {
        get: async () => updatePreference, put: async (_key, value) => { updatePreference = value; }, flush: async () => {}
      } : { getAll: async () => structuredClone(legacyPreferences) }
    } }; }
    if (name === '@kit.NetworkKit') { return { http }; }
    if (name === '@kit.ArkTS') { return {
      url: { URL: { parseURL: (address, base) => new URL(address, base) } },
      util: {
        TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
        TextDecoder: { create: () => {
          const decoder = new TextDecoder();
          return { decodeToString: (bytes, options) => decoder.decode(bytes, options) };
        } }
      }
    }; }
    if (name === '@kit.ArkUI') { return arkUiFixture; }
    if (name === '@kit.PerformanceAnalysisKit') { return { hidebug: {
      getAppNativeMemInfoAsync: async () => ({ pss: 11n, rss: 17n })
    } }; }
    if (name.endsWith('/Runtime')) { return runtimeFixture; }
    if (name.endsWith('/Controller') || name === './Controller') { throw new Error('探测不得查询代理端口'); }
    if (name.endsWith('/ControllerSocket') || name === './ControllerSocket') { return { ControllerSocket: FixtureSocket }; }
    return load(path.resolve(path.dirname(absolute), name + '.ets'));
  };
  new vm.Script(`(function(require,module,exports){${compiled}\n})`, { filename: absolute })
    .runInContext(context)(scopedRequire, record, record.exports);
  return record.exports;
}
const plain = (subject) => JSON.parse(JSON.stringify(subject));
const flush = () => new Promise((resolve) => setImmediate(resolve));
async function startUpdateDownload(updates, context, name) {
  const started = once(transferEvents, 'started');
  const finished = updates.download(context, name);
  const startArgs = await Promise.race([started, finished]);
  assert.ok(startArgs, '预期文件下载已开始');
  const [task] = startArgs;
  return { task, finished };
}
function respond(request, payload, code = 200) {
  assert.ok(request && !request.settled, '预期存在一个待返回的请求');
  request.settled = true;
  if (request.streaming) {
    request.emit('headersReceive', { 'status-line': `HTTP/1.1 ${code} Result` });
    if (!request.destroyed) {
      request.emit('dataReceive', new TextEncoder().encode(typeof payload === 'string' ? payload : JSON.stringify(payload)).buffer);
      request.emit('dataEnd');
    }
    request.resolve(code);
  } else {
    request.resolve({ responseCode: code, result: JSON.stringify(payload) });
  }
}
function respondProbe(request, payload = {}, status = 200, revision = 7, bootId = 'host-boot') {
  const command = JSON.parse(request.options.extraData);
  respond(request, { status,
    body: command.bodyMode === 'none' ? '' : typeof payload === 'string' ? payload : JSON.stringify(payload),
    url: command.url, location: '', delay: 37, bootId, revision });
}
function assertCoreRequest(request, target, method, timeout = 5000) {
  const address = new URL(request.url);
  assert.equal(address.origin, 'http://127.0.0.1:19090');
  assert.equal(address.pathname, '/arkclash/probe');
  assert.equal(address.search, '');
  const command = JSON.parse(request.options.extraData);
  assert.equal(command.url, target);
  assert.equal(command.method, method);
  assert.equal(command.timeout, timeout);
  assert.equal(request.options.method, 'POST');
  assert.equal(request.options.usingProxy, false);
  assert.equal(request.options.header.Authorization, `Bearer ${probeToken}`);
  assert.equal(request.options.maxRedirects, 0);
  assert.equal(request.url.includes(probeToken), false);
}
async function makeContext(name) { const filesDir = path.join(sandbox, name); await fs.mkdir(filesDir); return { filesDir }; }

function verifyDashboardOrbit() {
  const { OrbitClock, orbitAngle, ORBIT_CAMERA, CYCLE_MS: cycle, PASS_INTERVAL_MS, PASS_PEAK_MS,
    VIOLET_ORBIT: violet, ROSE_ORBIT: rose } = load(path.join(homeSource, 'DashboardOrbit.ets'));
  assert.equal(cycle, 15600);
  assert.equal(violet.period * 2, cycle);
  assert.equal(rose.period * 3, cycle);
  assert.equal(PASS_INTERVAL_MS * 5, cycle);

  const orbit = new OrbitClock();
  assert.equal(orbit.sync(true, 100), 0);
  assert.equal(orbit.sync(true, 600), 0, '连接成功不重置连接中的起转时间');
  assert.equal(orbit.sync(false, 900), 800);
  assert.equal(orbit.sync(false, 1500), 800);
  assert.equal(orbit.sync(true, 10000), 800, '回到首页时不补算离屏时间');
  assert.equal(orbit.sync(false, 10000 + cycle + 300), 1100, '只在双轨同时回到起点时折返计时');

  // 按轨道倾角做透视投影，再旋转到屏幕坐标。两颗光球在不同平面，仍须避免视觉重叠。
  function project(track, elapsed) {
    const rad = Math.PI / 180;
    const angle = orbitAngle(track, elapsed) * rad;
    const tilt = track.tilt * rad;
    const axis = track.axis * rad;
    const radius = track.radius / (1 + track.radius * Math.sin(angle) * Math.sin(tilt) / ORBIT_CAMERA);
    const x = radius * Math.cos(angle);
    const y = radius * Math.sin(angle) * Math.cos(tilt);
    return [x * Math.cos(axis) - y * Math.sin(axis), x * Math.sin(axis) + y * Math.cos(axis)];
  }
  for (const [track, quarterTurn] of [[violet, 90], [rose, 270]]) {
    const delta = orbitAngle(track, track.period / 4) - orbitAngle(track, 0);
    assert.equal((delta + 360) % 360, quarterTurn, '紫球顺时针，粉球逆时针');
    const [x, y] = project(track, 0);
    const [endX, endY] = project(track, cycle);
    assert.ok(Math.hypot(x - endX, y - endY) < 1e-6, '双轨循环首尾须连续');
  }
  const gaps = [];
  const step = 10;
  for (let ms = 0; ms < cycle; ms += step) {
    const [x, y] = project(violet, ms);
    const [u, v] = project(rose, ms);
    assert.ok(Math.min(Math.hypot(x, y), Math.hypot(u, v)) >= 82, `${ms} ms 时光球遮挡中心图标`);
    const gap = Math.hypot(x - u, y - v);
    assert.ok(gap >= 18, `${ms} ms 时双球间距不足 18 vp`);
    gaps.push(gap);
  }
  // 透视会使交会时刻略微偏离等分点，按屏幕间距的局部极小值校验星芒亮起的时机。
  const passes = [];
  gaps.forEach((gap, i) => {
    if (gap < gaps.at(i - 1) && gap <= gaps[(i + 1) % gaps.length]) { passes.push(i * step); }
  });
  assert.equal(passes.length, 5, '完整周期内应交会五次');
  passes.forEach((ms, i) => {
    const peak = PASS_PEAK_MS + i * PASS_INTERVAL_MS;
    assert.ok(Math.abs(ms - peak) < 90, `第 ${i + 1} 次交会在 ${ms} ms，星芒峰值在 ${peak} ms`);
  });
}

// 跳过 ArkUI 声明式布局，保留常量、组件真实的手势回调和异步提交路径。
function dashboardGesture(name, deps) {
  const file = path.join(homeSource, name + '.ets');
  const source = readFileSync(file, 'utf8');
  const constants = source.slice(source.indexOf(';', source.lastIndexOf('import ')) + 1, source.indexOf('@ComponentV2'));
  const begin = source.indexOf('export struct ' + name);
  const end = source.indexOf('  build() {', begin);
  assert.ok(begin > 0 && end > begin);
  const logic = constants + source.slice(begin, end).replace('export struct ', 'class ')
    .replace(/@(Local|Param|Event)\s+/g, '').replace(/@Monitor\([^)]+\)/g, '') + '}';
  const compiled = ts.transpileModule(logic, {
    compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }, fileName: file + '.ts'
  }).outputText;
  const create = new vm.Script(`(function(${Object.keys(deps).join(',')}){${compiled}\nreturn new ${name}();})`,
    { filename: file }).runInContext(context);
  return create(...Object.values(deps));
}

function verifyTrafficInspection(chart) {
  const traffic = { stale: false, samples: Array.from({ length: 30 }, (_, i) => ({ timestamp: (i + 1) * 1000 })) };
  const TouchType = { Down: 0, Move: 1, Up: 2, Cancel: 3 };
  const row = dashboardGesture('DashboardRates', { appAppearance: {}, traffic, TouchType, trafficCursor: chart.trafficCursor });
  row.active = true;
  row.connected = true;
  row.chartWidth = 347;
  const touch = (type, x) => row.touch({ type, touches: [{ x }] });
  for (const x of [81, 266]) {
    touch(TouchType.Down, x);
    row.inspect();
    assert.equal(row.cursor, 16000, '从左右图的相同位置进入，选中同一秒');
    touch(TouchType.Move, x + 100);
    assert.equal(row.cursor, 30000, '横拖越界后停在当前曲线末尾');
    touch(TouchType.Cancel, x);
    assert.equal(row.cursor, -1);
    assert.equal(row.snapshot.length, 0);
  }
  touch(TouchType.Down, 6);
  row.inspect();
  traffic.samples.shift();
  touch(TouchType.Move, 1);
  assert.equal(row.cursor, 1000, '拖动中保留按下时的时间窗');
  touch(TouchType.Up, 1);
  assert.equal(row.cursor, -1);
  traffic.stale = true;
  row.inspect();
  assert.equal(row.cursor, -1, '过期数据不接受长按');
}

async function verifyDashboardModeDrag() {
  const changes = [];
  const messages = [];
  const conn = {
    mode: 'rule', modePending: false, busy: false,
    changeMode(mode) {
      return new Promise((resolve, reject) => {
        changes.push({ mode, commit: () => { this.mode = mode; resolve(); }, reject });
      });
    }
  };
  const card = dashboardGesture('DashboardModeCard', { appAppearance: {}, connection: conn });
  card.visible = true;
  card.trackWidth = 308;
  card.getUIContext = () => ({ getPromptAction: () => ({ showToast: ({ message }) => messages.push(message) }) });
  const drag = (offsetX, offsetY = 0) => ({ offsetX, offsetY });
  const begin = () => card.startDrag(card.selectedIndex(), drag(8));

  card.startDrag(1, drag(8));
  card.finishDrag(drag(110));
  begin();
  card.finishDrag(drag(48));
  begin();
  card.moveDrag(drag(360));
  assert.equal(card.thumbPosition(), 2);
  assert.equal(card.selectedIndex(), 0, '跟手预览不提前改动实际模式');
  card.moveDrag(drag(-200));
  assert.equal(card.thumbPosition(), 0);
  card.finishDrag(drag(0));
  for (const cancel of [() => card.cancelDrag(), () => card.aboutToDisappear(), () => card.moveDrag(drag(120, 80))]) {
    begin();
    card.moveDrag(drag(120));
    cancel();
    card.finishDrag(drag(120));
    assert.equal(card.thumbPosition(), 0);
  }
  for (const flag of ['busy', 'modePending']) {
    begin();
    conn[flag] = true;
    card.finishDrag(drag(120));
    void card.choose(1);
    conn[flag] = false;
  }
  begin();
  card.visible = false;
  card.finishDrag(drag(200));
  card.visible = true;
  assert.equal(changes.length, 0, '未选中的起点、未过半格、反向拖回、取消、忙碌及离屏均不提交');

  begin();
  card.moveDrag(drag(210));
  card.finishDrag(drag(80));
  card.finishDrag(drag(160));
  void card.choose(2);
  assert.deepEqual(changes.map(change => change.mode), ['global'], '只按最后落点提交一次，等待期间忽略重复操作');
  assert.equal(card.thumbPosition(), 1);
  assert.equal(conn.mode, 'rule');
  changes[0].commit();
  await flush();
  assert.equal(card.selectedIndex(), 1);
  begin();
  card.finishDrag(drag(-130));
  assert.equal(changes[1].mode, 'rule');
  changes[1].reject(new Error('injected mode change failure'));
  await flush();
  assert.equal(card.thumbPosition(), 1, '切换失败时滑块恢复实际模式');
  assert.deepEqual(messages, ['app.string.dash_mode_failed']);
  const tap = card.choose(2);
  changes[2].commit();
  await tap;
  assert.equal(card.selectedIndex(), 2, '失败后仍可点击切换');
}

async function verifyServiceFavicons(services) {
  const { ServiceFaviconStore } = load(path.join(homeSource, 'ServiceIcons.ets'));
  const { filesDir } = await makeContext('service-icons');
  const cacheDir = path.join(filesDir, 'cache');
  await fs.mkdir(cacheDir);
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
  const dataUri = 'data:image/png;base64,' + png;
  let cursor = requests.length;
  // 图标先异步读磁盘。单次 flush 无法保证文件系统回调已经完成。
  async function until(ready, message) {
    const deadline = Date.now() + 3000;
    while (!await ready()) {
      if (Date.now() >= deadline) { assert.fail(message); }
      await new Promise((resolve) => setTimeout(resolve, 5));
    }
  }
  async function nextIconRequest(target, mode = 'favicon') {
    await until(() => requests[cursor]?.options, '未收到图标请求 ' + target);
    const request = requests[cursor++];
    const command = JSON.parse(request.options.extraData);
    assertCoreRequest(request, target, 'GET', command.timeout);
    assert.ok(command.timeout > 0 && command.timeout <= 10000);
    assert.equal(command.bodyMode, mode);
    assert.equal(command.noRedirect, true, '图标和网站首页均不能跟随到其他站点');
    assert.doesNotMatch(request.options.extraData, /private-path|zone=1|probe-unit-fixture/);
    return request;
  }
  async function expectIcon(store, slot) {
    await until(() => store.images[slot.id] !== undefined || requests.length > cursor,
      '未收到图标 ' + slot.id);
    assert.equal(requests.length, cursor, '出现意外的图标请求');
    assert.equal(store.images[slot.id], dataUri);
  }
  const observe = (store, slots, active = slots) =>
    store.observe(filesDir, cacheDir, 'icon-route', slots, active.map((slot) => slot.id));

  const builtin = services.createCustomService('github.com', '', []);
  const site = services.createCustomService('https://status.example.org:8443/private-path?zone=1#top', '', []);
  const icons = new ServiceFaviconStore();
  observe(icons, [builtin, site], [builtin]);
  await flush();
  assert.equal(requests.length, cursor, '内置服务和不可见网站不需要网络图标');
  observe(icons, [builtin, site]);
  respondProbe(await nextIconRequest('https://status.example.org:8443/favicon.ico'), png);
  await expectIcon(icons, site);
  const cacheFile = path.join(cacheDir, 'service-icons.json');
  await until(() => io.access(cacheFile), '图标缓存未落盘');
  const cache = await io.readText(cacheFile);
  assert.ok(cache.includes(png), '图标必须写入本机缓存');
  assert.doesNotMatch(cache, /private-path|zone=1/, '缓存不得保存检测路径和参数');
  observe(icons, [builtin, site], []);
  const reopened = new ServiceFaviconStore();
  observe(reopened, [site]);
  await expectIcon(reopened, site);

  const linked = services.createCustomService('https://links.example.org/private-path?zone=1', '', []);
  observe(reopened, [linked]);
  respondProbe(await nextIconRequest('https://links.example.org/favicon.ico'), '', 404);
  respondProbe(await nextIconRequest('https://links.example.org/', 'small'),
    '<link rel="icon" href="https://external.example.org/icon.png">' +
    '<link rel="icon" href="/assets/brand.png">');
  respondProbe(await nextIconRequest('https://links.example.org/assets/brand.png'), png);
  await expectIcon(reopened, linked);

  const apple = services.createCustomService('https://apple.example.org', '', []);
  observe(reopened, [apple]);
  respondProbe(await nextIconRequest('https://apple.example.org/favicon.ico'), '', 404);
  respondProbe(await nextIconRequest('https://apple.example.org/', 'small'), '<html><head></head></html>');
  respondProbe(await nextIconRequest('https://apple.example.org/apple-touch-icon.png'), png);
  await expectIcon(reopened, apple);

  const pending = services.createCustomService('https://pending.example.org', '', []);
  for (const pause of [true, false]) {
    observe(reopened, [pending]);
    const inFlight = await nextIconRequest('https://pending.example.org/favicon.ico');
    if (pause) { observe(reopened, [pending], []); }
    else { observe(reopened, [builtin]); }
    assert.equal(inFlight.destroyed, true, '暂停或删除服务必须取消正在下载的图标');
    respondProbe(inFlight, png);
    await flush();
    assert.equal(reopened.images[pending.id], undefined, '取消之后的迟到响应不能写回图标');
    assert.equal(requests.length, cursor, '取消后不能继续尝试备用图标地址');
  }
}

try {
  const { isNewerRelease, AppUpdateState } = load(path.join(ets, 'client/AppUpdate.ets'));
  assert.equal(isNewerRelease('0.9.9', 'v0.10.0'), true);
  assert.equal(isNewerRelease('0.10.0', 'v0.9.9'), false);
  assert.equal(isNewerRelease('0.5.1', 'v0.5.1'), false);
  assert.throws(() => isNewerRelease('0.5.1', 'latest'), /app_update_version/);
  const updateContext = { cacheDir: sandbox };
  const updates = new AppUpdateState();
  await updates.setForeground(updateContext, true);
  assert.equal(timers.size, 1);
  await updates.setForeground(updateContext, false);
  assert.equal(timers.size, 0);
  await updates.setForeground(updateContext, true);
  await updates.setAutomatic(updateContext, false);
  assert.equal(timers.size, 0);
  assert.equal(updatePreference, false);
  await updates.setAutomatic(updateContext, true);
  timers.values().next().value();
  await flush();
  const packageName = 'ArkClash-0.6.0-unsigned.hap';
  const digest = createHash('sha256').update(packageBytes).digest('hex');
  respond(requests.at(-1), { tag_name: 'v0.6.0', assets: [
    { name: packageName, digest: `sha256:${digest}`, size: packageBytes.length },
    { name: 'ArkClash-0.6.0-debug-signed.hap', digest: 'invalid', size: 1 },
    { name: '../other.hap', digest: `sha256:${digest}`, size: 1 }
  ] });
  await flush();
  assert.equal(updates.release.available, 'v0.6.0');
  assert.equal(updates.release.assets.length, 1);
  const asset = updates.release.assets[0];
  assert.equal(asset.url, `https://github.com/VOD-Studio/ArkClash/releases/download/v0.6.0/${packageName}`);
  const canceledDownload = await startUpdateDownload(updates, updateContext, asset.name);
  await updates.cancel();
  await canceledDownload.finished;
  assert.equal(updates.phase, 'idle');
  assert.equal(transfers.size, 0);
  const corruptDownload = await startUpdateDownload(updates, updateContext, asset.name);
  await fs.writeFile(corruptDownload.task.options.saveas, Buffer.alloc(packageBytes.length));
  corruptDownload.task.emit('completed');
  await assert.rejects(corruptDownload.finished, /app_update_checksum/);
  assert.equal(await io.access(corruptDownload.task.options.saveas), false);
  const validDownload = await startUpdateDownload(updates, updateContext, asset.name);
  await fs.writeFile(validDownload.task.options.saveas, packageBytes);
  validDownload.task.emit('completed');
  await validDownload.finished;
  assert.equal(updates.phase, 'ready');
  assert.equal(await updates.save(updateContext), false);
  assert.equal(updates.phase, 'ready');
  saveTarget = path.join(sandbox, packageName);
  assert.equal(await updates.save(updateContext), true);
  assert.deepEqual(await fs.readFile(saveTarget), packageBytes);
  assert.equal(await io.access(validDownload.task.options.saveas), false);
  updateDistribution = 'app_gallery';
  await updates.check(updateContext);
  assert.equal(updates.release.galleryUpdate, true);
  await updates.install(updateContext);
  assert.equal(galleryUpdates, 1);
  updateDistribution = 'none';
  // 平板/PC 专用包优先选择对应的 tablet-pc 发布资产，不回落到含 phone 声明的通用包。
  updateDeviceTypes = ['tablet', '2in1'];
  const tabletCheck = updates.check(updateContext);
  await flush();
  respond(requests.at(-1), { tag_name: 'v0.6.5', assets: [
    { name: 'ArkClash-0.6.5-unsigned.hap', digest: `sha256:${digest}`, size: packageBytes.length },
    { name: 'ArkClash-0.6.5-tablet-pc-unsigned.hap', digest: `sha256:${digest}`, size: packageBytes.length },
    { name: 'ArkClash-0.6.5-tablet-pc-debug-signed.hap', digest: `sha256:${digest}`, size: packageBytes.length }
  ] });
  await tabletCheck;
  assert.deepEqual(plain(updates.release.assets.map((item) => item.name)), [
    'ArkClash-0.6.5-tablet-pc-unsigned.hap',
    'ArkClash-0.6.5-tablet-pc-debug-signed.hap'
  ]);
  updateDeviceTypes = ['phone', 'tablet', '2in1'];
  requests.length = 0;
  timers.clear();
  const runControls = load(path.join(homeSource, 'HomeRunControls.ets'));
  assert.equal(runControls.homeShouldStopRuntime('started', 'preparing', false, false, false, 'running'), true);
  for (const resources of [[true, false, false], [false, true, false], [false, false, true]]) {
    for (const forward of ['failed', 'stopped']) {
      assert.equal(runControls.homeHasPendingCleanup(forward, ...resources, 'running'), true);
      assert.equal(runControls.homeShouldStopRuntime('stopped', forward, ...resources, 'running'), true);
      assert.equal(runControls.homeRunActionLabel('stopped', forward, ...resources, 'running'),
        'app.string.dash_stop_retry');
    }
  }
  for (const host of ['running', 'stopped']) {
    assert.equal(runControls.homeShouldStopRuntime('stopped', 'stopped', false, false, false, host), false);
    assert.equal(runControls.homeRuntimeAppearsStarted('stopped', 'stopped', false, false, false, host), false);
    assert.equal(runControls.homeRunActionLabel('stopped', 'stopped', false, false, false, host),
      'app.string.action_connect');
  }
  assert.equal(runControls.homeRuntimeAppearsStarted('started', 'preparing', false, false, false, 'running'), true);
  assert.equal(runControls.homeHasPendingCleanup('running', true, true, true, 'running'), false);
  assert.equal(runControls.homeRunActionLabel('started', 'running', true, true, true, 'running'),
    'app.string.action_disconnect');
  assert.equal(runControls.homeShouldStopRuntime('stopped', 'failed', false, false, false, 'unknown'), true);
  assert.equal(runControls.homeRunActionLabel('stopped', 'stopped', false, false, false, 'unknown'),
    'app.string.dash_runtime_stop_confirm');
  assert.equal(runControls.homeShouldStopRuntime('started', 'stopped', false, false, false, 'running'), false);
  assert.equal(runControls.homeRunActionLabel('started', 'stopped', false, false, false, 'running'),
    'app.string.action_connect');
  assert.equal(runControls.homeRunActionLabel('stopped', 'failed', false, false, false, 'running'),
    'app.string.dash_stop_retry');
  const fallback = 'app.string.dash_vpn_connect_failed';
  assert.equal(runControls.homeRunFailureMessage('vpn_no_profile', false, fallback), 'app.string.dash_vpn_no_profile');
  assert.equal(runControls.homeRunFailureMessage('vpn_authorization_denied', false, fallback),
    'app.string.dash_vpn_authorization_denied');
  assert.equal(runControls.homeRunFailureMessage('vpn_create_failed', false, fallback),
    'app.string.dash_vpn_create_failed');
  assert.equal(runControls.homeRunFailureMessage('vpn_attach_failed', false, fallback),
    'app.string.dash_vpn_attach_failed');
  assert.equal(runControls.homeRunFailureMessage('vpn_create_failed;vpn_destroy_failed', false, fallback),
    'app.string.dash_cleanup_required');
  assert.equal(runControls.homeRunFailureMessage('conflict', true, fallback), 'app.string.dash_cleanup_required');
  assert.equal(runControls.homeRunFailureMessage('unexpected error', false, fallback), fallback);
  verifyDashboardOrbit();
  await verifyDashboardModeDrag();
  const layout = load(path.join(homeSource, 'DashboardLayout.ets'));
  const services = load(path.join(homeSource, 'Services.ets'));
  const { DashboardSettings } = load(path.join(homeSource, 'DashboardSettings.ets'));
  const freshContext = await makeContext('fresh');
  const fresh = new DashboardSettings(); await fresh.load(freshContext);
  assert.equal(fresh.ready, true);
  assert.deepEqual(plain(fresh.cards),
    ['mode', 'services', 'exit', 'lan', 'profile', 'vpn', 'connections']);
  assert.equal(layout.dashboardCardHalf('exit'), false);
  assert.equal(layout.dashboardCardHalf('lan'), false);
  assert.equal(layout.dashboardCardHalf('profile'), true);
  assert.equal(layout.dashboardCardHalf('vpn'), true);
  assert.equal(fresh.services.length, 13);
  assert.equal(fresh.services.filter((slot) => slot.visible).length, 13);
  assert.deepEqual(plain(fresh.services.slice(0, 2).map((slot) => slot.id)), ['google', 'github']);
  assert.equal(layout.DASHBOARD_CARDS.includes('lanp'), false);
  assert.deepEqual(plain(layout.dashboardCards(['lanp'])), ['lan']);
  assert.deepEqual(plain(layout.dashboardCards(['lan', 'lanp'])), ['lan']);
  // 历史布局里的代理组和速率卡不再展示，其他卡片按原顺序保留。
  await fresh.commit({ cards: ['speed', 'status', 'proxyGroups', 'mode', 'groups'] }, fresh.revision);
  assert.deepEqual(plain(fresh.cards), ['exit', 'mode']);
  assert.deepEqual(plain(layout.dashboardCards(['memory', 'memoryInfo', 'status'])), ['exit']);
  assert.deepEqual(plain(layout.visibleDashboardCards(['memory'])), ['mode', 'services', 'exit']);
  assert.deepEqual(plain(layout.visibleDashboardCards(['profile', 'vpn', 'exit'])),
    ['mode', 'services', 'profile', 'vpn', 'exit']);
  assert.deepEqual(plain(layout.visibleDashboardCards(['groups', 'mode', 'lan', 'proxyGroups'])),
    ['mode', 'services', 'exit', 'lan']);
  assert.deepEqual(plain(layout.visibleDashboardCards(['groups', 'proxyGroups'])), ['mode', 'services', 'exit']);
  assert.deepEqual(plain(layout.visibleDashboardCards([])), ['mode', 'services', 'exit']);
  assert.deepEqual(plain(layout.visibleDashboardCards(['mode', 'exit', 'serviceStatus', 'services'])),
    ['mode', 'exit', 'services'], '已有的服务入口保留顺序，历史别名不重复添加');
  assert.equal(layout.LEGACY_DASHBOARD_CARDS.includes('groups'), false);
  const homePageSource = await fs.readFile(path.join(homeSource, 'HomePage.ets'), 'utf8');
  assert.doesNotMatch(homePageSource, /DashboardGroups|DashboardMemory|DashboardDrag|dash_edit_cards|DashboardAddSheet/);
  assert.match(homePageSource, /DashboardHero\(/);
  const profileCardSource = await fs.readFile(path.join(homeSource, 'DashboardProfile.ets'), 'utf8');
  assert.doesNotMatch(profileCardSource, /app.string.card_group/);
  const lanCardSource = await fs.readFile(path.join(homeSource, 'DashboardLan.ets'), 'utf8');
  assert.doesNotMatch(lanCardSource, /changeAllowLan|tools_lan_sharing|copyProxy/);
  assert.match(lanCardSource, /this.settings.hideIp/);

  await fresh.commit({ cards: [] }, fresh.revision);
  assert.deepEqual(plain(fresh.cards), []);

  const savedLayout = path.join(freshContext.filesDir, 'dashboard.json');
  const historicalLayout = JSON.parse(await fs.readFile(savedLayout, 'utf8'));
  historicalLayout.cards = ['lan', 'groups', 'profile', 'proxyGroups', 'vpn'];
  delete historicalLayout.servicesExplicit;
  historicalLayout.services = [
    { id: 'youtube', visible: false },
    { id: 'web.old', url: 'https://previous.example.org/', name: '旧网站', icon: 'cloud', customField: 'keep' }
  ];
  await fs.writeFile(savedLayout, JSON.stringify(historicalLayout));
  const upgraded = new DashboardSettings(); await upgraded.load(freshContext);
  assert.deepEqual(plain(upgraded.cards), ['lan', 'profile', 'vpn']);
  assert.equal(upgraded.services.length, 14, '无完整列表标记时补齐旧版未记录的内置项');
  assert.equal(upgraded.services[0].visible, false);
  assert.equal(services.serviceSlotName(upgraded.services[1]), '旧网站');
  assert.equal(services.serviceSlotUrl(upgraded.services[1]), 'https://previous.example.org/');
  assert.deepEqual(plain(layout.visibleDashboardCards(upgraded.cards)), ['mode', 'services', 'exit', 'lan', 'profile', 'vpn']);
  assert.deepEqual(JSON.parse(await fs.readFile(savedLayout, 'utf8')), historicalLayout, '读取旧版布局不改写原配置');
  await upgraded.commit({ services: upgraded.services.filter((item) => item.id !== 'google') }, upgraded.revision);
  await upgraded.refresh(freshContext);
  assert.equal(upgraded.services.some((slot) => slot.id === 'google'), false, '删掉默认服务后不再补回');
  assert.deepEqual(plain(upgraded.services[1].raw), { ...historicalLayout.services[1], visible: true });

  const website = services.createCustomService('  Status.Example.org:443/health?zone=1#top  ', ' 状态页 ',
    fresh.services);
  const websiteUrl = 'https://status.example.org/health?zone=1';
  assert.equal(services.isCustomService(website), true);
  assert.equal(services.serviceSlotUrl(website), websiteUrl);
  assert.equal(services.serviceSlotName(website), '状态页');
  assert.equal('icon' in website.raw, false);
  assert.equal(website.visible, true);
  assert.equal(website.id.includes('example.org'), false);
  const plainSite = services.createCustomService('http://example.org', '', [website]);
  assert.notEqual(plainSite.id, website.id);
  assert.equal(services.serviceSlotName(plainSite), 'example.org');
  assert.equal(services.serviceSlotUrl(plainSite), 'http://example.org/');
  const customPort = services.createCustomService('status.example.org:8443', '', []);
  assert.equal(services.serviceSlotUrl(customPort), 'https://status.example.org:8443/');
  assert.equal(services.serviceSlotName(customPort), 'status.example.org:8443');
  assert.throws(() => services.createCustomService('github.com', '', fresh.services), /duplicate/);
  assert.throws(() => services.createCustomService('google.com', '', fresh.services), /duplicate/);
  assert.throws(() => services.createCustomService(websiteUrl, '其他名称', [website]), /duplicate/);
  for (const bad of ['', '   ', 'not a url', 'ftp://example.org', 'file:///tmp/x', 'javascript:alert(1)',
    'https://', 'http:///empty-host', '//example.org', 'https://example.org:99999', 'https://example.org/%XY',
    'https://u:p@example.org/', 'https://@example.org', 'example.org\\path', 'example.org/a\nb',
    '-site.example.org', 'https://broken..example.org', 'example.org:0', 'data:text/plain,abc',
    'example.org/' + '测'.repeat(700)]) {
    assert.throws(() => services.createCustomService(bad, '', []), /invalid/);
  }
  const restoredSlots = services.decodeServiceSlots([
    { id: website.id, url: 'file:///tmp/x', icon: 'invalid' },
    { id: 'unknown-service', url: websiteUrl },
    { id: 'github', url: websiteUrl }
  ]);
  assert.equal(services.serviceSlotUrl(restoredSlots[0]), '');
  assert.equal(services.serviceSlotUrl(restoredSlots[1]), '');
  assert.equal(services.serviceSlotUrl(restoredSlots[2]), 'https://github.com/');
  const customContext = await makeContext('custom-websites');
  const customSettings = new DashboardSettings(); await customSettings.load(customContext);
  await customSettings.commit({ services: [website, ...customSettings.services, plainSite] }, customSettings.revision);
  const customReload = new DashboardSettings(); await customReload.load(customContext);
  assert.deepEqual(plain(customReload.services[0]), plain(website));
  assert.deepEqual(plain(customReload.services.at(-1)), plain(plainSite));
  await customReload.commit({ services: customReload.services.slice(1).map((slot) =>
    slot.id === plainSite.id ? { ...slot, visible: false } : slot) }, customReload.revision);
  const afterRemoval = new DashboardSettings(); await afterRemoval.load(customContext);
  assert.equal(afterRemoval.services.some((slot) => slot.id === website.id), false);
  assert.equal(afterRemoval.services.at(-1).visible, false);
  assert.equal(services.serviceSlotUrl(afterRemoval.services.at(-1)), 'http://example.org/');

  const hidden = afterRemoval.services.at(-1);
  const lastVisible = afterRemoval.services[0];
  await afterRemoval.commit({ services: [lastVisible, hidden] }, afterRemoval.revision);
  await afterRemoval.commit({ services: [hidden] }, afterRemoval.revision);
  await afterRemoval.refresh(customContext);
  assert.deepEqual(plain(afterRemoval.services), [plain(hidden)], '删除最后一个可见服务不会自动打开隐藏项');
  failRename = true;
  await assert.rejects(afterRemoval.commit({ services: [] }, afterRemoval.revision));
  assert.deepEqual(plain(afterRemoval.services), [plain(hidden)], '清空写入失败须回滚');
  failRename = false;
  await afterRemoval.retryDraft();
  await afterRemoval.commit({ hideIp: true }, afterRemoval.revision);
  const emptyServices = new DashboardSettings(); await emptyServices.load(customContext);
  assert.deepEqual(plain(emptyServices.services), [], '删除全部服务后重启仍为空');
  const restoredGoogle = services.createCustomService('google.com', '', emptyServices.services);
  assert.equal(restoredGoogle.id, 'google');
  assert.equal(services.serviceSlotName(restoredGoogle), 'Google');
  assert.equal(services.serviceSlotUrl(restoredGoogle), 'https://www.google.com/generate_204');
  assert.equal(services.serviceInfo(restoredGoogle.id).icon, 'app.media.svc_google');
  const restoredGithub = services.createCustomService('github.com', '代码托管', [restoredGoogle]);
  assert.equal(restoredGithub.id, 'github');
  const githubStatus = services.createCustomService('github.com/status', '', [restoredGithub]);
  assert.equal(services.isCustomService(githubStatus), true);
  assert.equal(services.serviceSlotUrl(githubStatus), 'https://github.com/status');
  for (const address of ['https://www.google.com/?zone=1', 'https://github.com:8443/', 'http://github.com/']) {
    const alternate = services.createCustomService(address, '', fresh.services);
    assert.equal(services.isCustomService(alternate), true);
    assert.equal(services.serviceSlotUrl(alternate), address);
  }
  await emptyServices.commit({ services: [restoredGoogle, restoredGithub, githubStatus] }, emptyServices.revision);
  await emptyServices.refresh(customContext);
  assert.deepEqual(plain(emptyServices.services.map((slot) => slot.id)), ['google', 'github', githubStatus.id]);
  assert.equal(services.serviceSlotName(emptyServices.services[1]), '代码托管');

  const legacyIds = ['google', 'youtube', 'github', 'telegram', 'x', 'instagram', 'netflix', 'spotify', 'wikipedia',
    'reddit', 'discord', 'tiktok', 'chatgpt', 'claude', 'gemini', 'perplexity', 'deepseek', 'poe', 'huggingface',
    'bilibili', 'baidu', 'netease', 'future-id'];
  const oldSlots = legacyIds.map((id, index) => ({ id, visible: index % 2 === 0, drawer: { custom: index } }));
  legacyPreferences = { serviceLayout: JSON.stringify(oldSlots), drawerOptions: { untouched: true }, hideIp: true };
  const legacyContext = await makeContext('legacy');
  const migrated = new DashboardSettings(); await migrated.load(legacyContext);
  assert.equal(migrated.ready, true);
  assert.deepEqual(plain(migrated.cards), ['mode', ...layout.LEGACY_DASHBOARD_CARDS]);
  assert.deepEqual(plain(migrated.services.slice(0, oldSlots.length).map((slot) => slot.id)), legacyIds);
  assert.equal(migrated.services.find((slot) => slot.id === 'youtube').visible, false);
  assert.equal(migrated.services.find((slot) => slot.id === 'future-id').legacy, true);
  const before = JSON.parse(await fs.readFile(path.join(legacyContext.filesDir, 'dashboard.json'), 'utf8'));
  assert.deepEqual(before.legacyPreferences, legacyPreferences);
  const reversed = migrated.services.slice().reverse();
  await migrated.commit({ services: reversed }, migrated.revision);
  assert.deepEqual(plain(services.encodeServiceSlots(migrated.services)).find((slot) => slot.id === 'future-id').drawer,
    { custom: 22 });
  const reopened = new DashboardSettings(); await reopened.load(legacyContext);
  assert.equal(reopened.services.length, migrated.services.length);
  assert.equal(reopened.hideIp, true);
  await reopened.commit({ services: reopened.services.map((slot) => ({ ...slot, visible: false })) }, reopened.revision);
  await reopened.refresh(legacyContext);
  assert.equal(reopened.services.length, migrated.services.length);
  assert.equal(reopened.services.some((slot) => slot.visible), false);

  const documentPath = path.join(legacyContext.filesDir, 'dashboard.json');
  const external = JSON.parse(await fs.readFile(documentPath, 'utf8'));
  external.revision++; external.futureField = { keep: true };
  await fs.writeFile(documentPath, JSON.stringify(external));
  await assert.rejects(reopened.commit({ cards: ['exit', 'profile'] }, reopened.revision));
  assert.equal(reopened.failure, 'conflict'); assert.equal(reopened.hasDraft, true);
  await reopened.retryDraft();
  assert.deepEqual(plain(reopened.cards), ['exit', 'profile']);
  assert.deepEqual(JSON.parse(await fs.readFile(documentPath, 'utf8')).futureField, { keep: true });
  const stable = await fs.readFile(documentPath, 'utf8');
  failRename = true;
  await assert.rejects(reopened.commit({ cards: ['exit', 'services'] }, reopened.revision));
  assert.equal(await fs.readFile(documentPath, 'utf8'), stable);
  assert.deepEqual(plain(reopened.cards), ['exit', 'profile']);
  failRename = false; await reopened.retryDraft();
  assert.deepEqual(plain(reopened.cards), ['exit', 'services']);
  const retained = await fs.readFile(documentPath, 'utf8');
  failRename = true;
  const unsaved = reopened.commit({ hideIp: false }, reopened.revision);
  reopened.discardDraft();
  await assert.rejects(unsaved);
  assert.equal(reopened.hasDraft, true);
  assert.equal(reopened.hideIp, true);
  reopened.discardDraft();
  assert.equal(reopened.hasDraft, false);
  assert.equal(reopened.failure, '');
  failRename = false;
  await reopened.retryDraft();
  assert.equal(await fs.readFile(documentPath, 'utf8'), retained);
  legacyPreferences = { serviceLayout: '{broken' };
  const corruptContext = await makeContext('corrupt'); const corrupt = new DashboardSettings();
  await corrupt.load(corruptContext); assert.equal(corrupt.ready, false);
  assert.equal(await io.access(path.join(corruptContext.filesDir, 'dashboard.json')), false);
  assert.equal(legacyPreferences.serviceLayout, '{broken');
  corrupt.discardDraft();
  assert.equal(corrupt.failure, 'read');

  const { Traffic, appendTrafficSample, HISTORY_SIZE } = load(path.join(ets, 'client/Traffic.ets'));
  const traffic = new Traffic(); traffic.start('/unused', 'shell'); traffic.start('/unused', 'card');
  const socket = sockets.at(-1);
  for (let index = 0; index < 35; index++) {
    clock.now += 1000; socket.emit({ up: index, down: index * 2, upTotal: index * 10, downTotal: index * 20 });
    for (const callback of timers.values()) { callback(); }
  }
  assert.equal(traffic.samples.length, HISTORY_SIZE); assert.equal(HISTORY_SIZE, 30);
  traffic.stop('shell'); assert.equal(socket.active, true);
  clock.now += 5000; for (const callback of timers.values()) { callback(); }
  assert.equal(traffic.stale, true);
  socket.emit({ up: 7, down: 11 }); for (const callback of timers.values()) { callback(); }
  assert.ok(traffic.samples.some((sample) => !sample.available));
  const chart = load(path.join(homeSource, 'TrafficChart.ets'));
  verifyTrafficInspection(chart);
  const history = [{ timestamp: 1000 }, { timestamp: 30000 }];
  assert.equal(chart.trafficCursor([], 0), -1);
  assert.equal(chart.trafficCursor(history, Number.NaN), -1);
  assert.equal(chart.trafficCursor(history, -0.1), 1000);
  assert.equal(chart.trafficCursor(history, 0.5), 16000);
  assert.equal(chart.trafficCursor(history, 1.1), 30000);
  assert.equal(chart.trafficCursor(history.slice(1), 0.25), 30000);
  assert.ok(Math.abs(chart.trafficPosition(history, 16000) - 15 / 29) < Number.EPSILON);
  assert.equal(chart.trafficPosition(history, 30000), 1);
  assert.equal(chart.trafficPosition([], 30000), 0);
  assert.ok((chart.dashboardTrafficPath(traffic.samples, true, 290, 56).match(/M/g) ?? []).length >= 2);
  traffic.stop('card'); assert.equal(socket.active, false); assert.equal(timers.size, 0);
  assert.equal(traffic.stale, false, '退订但未断开连接时保留最后速率，避免回前台闪成过期');
  socket.emit({ up: 999, down: 999 }); assert.equal(traffic.up, 7);
  traffic.start('/unused', 'card');
  assert.equal(traffic.stale, false, '回前台重新订阅时保留已有速率');
  const resumedSocket = sockets.at(-1);
  clock.now += 200;
  resumedSocket.emit({ up: 42, down: 84, upTotal: 420, downTotal: 840 });
  assert.equal(traffic.up, 42, '重连后的首条速率推送立即发布，不等待 1 秒定时器');
  assert.equal(traffic.down, 84);
  clock.now += 5000; for (const callback of timers.values()) { callback(); }
  assert.equal(traffic.stale, true, '重连后长时间无推送仍应标记过期');
  const listenerEvents = [];
  traffic.addSpeedListener('keepalive', (up, down) => listenerEvents.push([up, down]));
  resumedSocket.active = false;
  traffic.start('/unused', 'keepalive');
  assert.equal(resumedSocket.active, true, '套接字断开后再次 start 应主动拉起');
  clock.now += 1000;
  resumedSocket.emit({ up: 512, down: 2048 });
  clock.now += 5000; for (const callback of timers.values()) { callback(); }
  traffic.stop('card');
  traffic.stop('keepalive');
  traffic.reset(); assert.equal(traffic.upTotal, 0); assert.equal(traffic.samples.length, 0); assert.equal(traffic.stale, true);
  assert.deepEqual(listenerEvents, [[512, 2048], [0, 0], [0, 0]]);
  traffic.removeSpeedListener('keepalive');

  // 跨整秒边界抖动（如 10.995s -> 12.015s -> 12.990s -> 14.020s）不得被误判为断档或覆写丢点。
  const jitter = new Traffic();
  jitter.start('/unused', 'card');
  const jitterSocket = sockets.at(-1);
  for (const [at, up, down] of [[200995, 100, 200], [202015, 0, 0], [202990, 0, 0], [204020, 300, 400]]) {
    clock.now = at;
    jitterSocket.emit({ up, down });
  }
  assert.equal(jitter.samples.length, 4, '跨整秒抖动应保留全部 4 个连续采样点');
  assert.ok(jitter.samples.every((sample) => sample.available), '正常每秒推送抖动不得插入假断档');
  const jitterGraph = chart.dashboardTrafficGraph(jitter.samples, true, 290, 56);
  assert.equal((jitterGraph.line.match(/M/g) ?? []).length, 1, '连续采样只应绘制一条完整曲线');
  assert.ok(jitterGraph.area.length > 0, '连续曲线应绘制闭合面积填充');
  const firstY = Number(/M[0-9.-]+ ([0-9.-]+)/.exec(jitterGraph.line)?.[1] ?? 56);
  assert.ok(firstY < 56, '0 B/s 基线应保留在底边裁剪线内');
  const orphanGraph = chart.dashboardTrafficGraph([
    { timestamp: 1000, up: 10, down: 10, available: true },
    { timestamp: 2000, up: 0, down: 0, available: false },
    { timestamp: 3000, up: 20, down: 20, available: true }
  ], true, 290, 56);
  assert.equal(orphanGraph.area, '', '孤立单点不应生成零宽面积毛刺');
  jitter.stop('card');

  // 短暂离开首页（如切后台或切页签 8 秒）恢复订阅时无缝续接曲线，不插入中间断档；久离超过 1 分钟重新起画。
  const resumedTraffic = new Traffic();
  resumedTraffic.start('/unused', 'card');
  const resumedFirstSocket = sockets.at(-1);
  for (let index = 0; index < 5; index++) {
    clock.now += 1000;
    resumedFirstSocket.emit({ up: 100 + index * 20, down: 200 + index * 30 });
  }
  resumedTraffic.stop('card');
  clock.now += 8000;
  resumedTraffic.start('/unused', 'card');
  const resumedSecondSocket = sockets.at(-1);
  clock.now += 1000;
  resumedSecondSocket.emit({ up: 220, down: 350 });
  const recent = resumedTraffic.samples.at(-1);
  const previous = resumedTraffic.samples.at(-2);
  assert.equal(recent.timestamp - previous.timestamp, 1000, '离开期间不延展曲线');
  assert.equal(recent.capturedAt - previous.capturedAt, 9000, '长按查看的是实际采样时刻');
  assert.equal(recent.capturedAt, clock.now);
  assert.equal(resumedTraffic.samples.length, 6, '短暂离开恢复订阅应无缝接续采样');
  assert.ok(resumedTraffic.samples.every((sample) => sample.available), '短暂离开恢复订阅不得插入空白断档');
  assert.equal((chart.dashboardTrafficGraph(resumedTraffic.samples, false, 290, 56).line.match(/M/g) ?? []).length, 1,
    '短暂离开恢复后曲线保持单段连续');
  resumedTraffic.stop('card');
  clock.now += 70000;
  resumedTraffic.start('/unused', 'card');
  const resumedThirdSocket = sockets.at(-1);
  clock.now += 1000;
  resumedThirdSocket.emit({ up: 50, down: 90 });
  assert.equal(resumedTraffic.samples.length, 1, '离开超过 1 分钟且无内核历史回填时应清空旧曲线重新起画');
  assert.equal(resumedTraffic.samples[0].available, true);
  resumedTraffic.stop('card');

  // 冷启动或久离重进时，/arkclash/traffic 首帧携带最近 30 秒历史曲线直接回填并衔接后续实时推送。
  const hydratedTraffic = new Traffic();
  hydratedTraffic.start('/unused', 'dashboard-hero');
  const hydratedSocket = sockets.at(-1);
  assert.equal(hydratedSocket.route, '/arkclash/traffic');
  clock.now = 500000;
  const serverHistory = [];
  for (let i = 0; i < 30; i++) {
    // 故意混入毫秒抖动（+/-30ms）验证秒槽对齐不产生假断档。
    serverHistory.push({ timestamp: 470000 + i * 1000 + (i % 2 === 0 ? -25 : 30), up: (i + 1) * 100, down: (i + 1) * 200 });
  }
  hydratedSocket.emit({ up: 3000, down: 6000, upTotal: 90000, downTotal: 180000, history: serverHistory });
  assert.equal(hydratedTraffic.samples.length, HISTORY_SIZE, '首帧应直接回填满 30 秒历史曲线');
  assert.ok(hydratedTraffic.samples.every((sample) => sample.available), '回填历史不得因毫秒抖动出现假断档');
  assert.equal(hydratedTraffic.samples[0].capturedAt, serverHistory[0].timestamp);
  assert.equal(hydratedTraffic.samples.at(-1).capturedAt, serverHistory.at(-1).timestamp);
  assert.equal((chart.dashboardTrafficGraph(hydratedTraffic.samples, false, 290, 56).line.match(/M/g) ?? []).length, 1);
  clock.now += 1000;
  hydratedSocket.emit({ up: 3500, down: 7000, upTotal: 93500, downTotal: 187000 });
  assert.equal(hydratedTraffic.samples.length, HISTORY_SIZE);
  assert.equal(hydratedTraffic.samples.at(-1).up, 3500);
  assert.equal(hydratedTraffic.samples.at(-1).timestamp - hydratedTraffic.samples.at(-2).timestamp, 1000);
  // 后台久停导致过期后，前台再次 start 应重连套接字拉取最新历史而非停在过期态。
  clock.now += 5000; for (const callback of timers.values()) { callback(); }
  assert.equal(hydratedTraffic.stale, true);
  let stoppedCount = 0;
  const origStop = hydratedSocket.stop.bind(hydratedSocket);
  hydratedSocket.stop = () => { stoppedCount++; origStop(); };
  hydratedTraffic.start('/unused', 'dashboard-hero');
  assert.equal(stoppedCount, 1);
  assert.equal(hydratedSocket.active, true);
  hydratedTraffic.stop('dashboard-hero');

  const duplicate = appendTrafficSample([{ timestamp: 1000, up: 2, down: 3, available: true }],
    { timestamp: 1900, up: 8, down: 9, available: true });
  assert.equal(duplicate.length, 1); assert.equal(duplicate[0].up, 8);

  const checks = load(path.join(ets, 'client/ServiceCheck.ets'));
  assert.equal(checks.serviceReachability(200), 'reachable');
  assert.equal(checks.serviceReachability(403), 'restricted');
  const task = new checks.ServiceCheckTask();
  const probeTarget = 'https://www.google.com/generate_204?first=one&second=two';
  const run = task.run('/unused', [{ id: 'legacy-test', url: probeTarget }], 'route-a', true);
  await flush(); assertCoreRequest(requests.at(-1), probeTarget, 'GET', 10000); respondProbe(requests.at(-1), {}, 403);
  const checked = await run;
  assert.equal(checked[0].reachability, 'restricted'); assert.equal(checked[0].availability, 'unknown');
  assert.equal(checked[0].bootId, 'host-boot'); assert.equal(checked[0].revision, 7);
  const methodRun = new checks.ServiceCheckTask().run('/unused', [{ id: 'legacy-test', url: probeTarget }], 'route-a', true);
  await flush(); respondProbe(requests.at(-1), {}, 405);
  const methodResult = (await methodRun)[0];
  assert.equal(methodResult.httpCode, 405); assert.equal(methodResult.reachability, 'restricted');
  assert.equal(methodResult.availability, 'unknown'); assert.equal(methodResult.failure, '');
  for (const code of [429, 504, 503, 403]) {
    const failedRun = new checks.ServiceCheckTask().run('/unused', [{ id: 'google', url: probeTarget }], 'route-a', true);
    await flush(); respond(requests.at(-1), { message: 'fixture-control-error' }, code);
    if (code === 504) {
      await flush();
      respond(requests.at(-1), { message: 'fixture-control-error' }, code);
    }
    const failed = (await failedRun)[0];
    assert.equal(failed.httpCode, 0);
    assert.equal(failed.controlStatus, code === 504 || code === 503 ? 0 : code);
    assert.equal(failed.availability, code === 504 ? 'timeout' : code === 503 ? 'failed' : 'unknown');
    assert.equal(failed.failure, code === 429 ? 'capacity' : code === 504 ? 'timeout' : code === 503 ? 'transport' : 'controller');
    if (code === 429) { assert.equal(failed.reachability, 'notChecked'); }
  }
  const changedRun = new checks.ServiceCheckTask().run('/unused', [{ id: 'google', url: probeTarget }], 'route-a', true);
  const changedFailure = assert.rejects(changedRun, (error) => error.reason === 'routeChanged');
  await flush(); respond(requests.at(-1), { message: 'route changed' }, 409); await changedFailure;
  const mixedRun = new checks.ServiceCheckTask().run('/unused', [
    { id: 'google', url: probeTarget }, { id: 'github', url: 'https://github.com/' }
  ], 'route-a', true);
  const mixedFailure = assert.rejects(mixedRun, (error) => error.reason === 'routeChanged');
  await flush(); respondProbe(requests.at(-2), {}, 200, 7); respondProbe(requests.at(-1), {}, 200, 8); await mixedFailure;
  const directRun = new checks.ServiceCheckTask().run('/unused', [{ id: 'legacy-test', url: probeTarget }], 'direct', false);
  await flush(); const directRequest = requests.at(-1);
  assert.equal(directRequest.url, probeTarget); assert.equal(directRequest.options.method, 'GET');
  assert.equal(directRequest.options.header.Authorization, undefined); assert.equal(directRequest.options.usingProxy, false);
  respond(directRequest, {}, 405); const directResult = (await directRun)[0];
  assert.equal(directResult.httpCode, 405); assert.equal(directResult.reachability, 'restricted');
  assert.equal(directResult.availability, 'unknown');
  assert.equal(directResult.routed, false); assert.equal(directResult.bootId, '');

  const claudeRun = new checks.ServiceCheckTask().run('/unused',
    [{ id: 'claude', url: 'https://claude.ai/' }], 'route-a', true);
  await flush();
  const claudeRequest = requests.at(-1);
  assertCoreRequest(claudeRequest, 'https://claude.ai/cdn-cgi/trace', 'GET', 10000);
  assert.match(JSON.parse(claudeRequest.options.extraData).headers['User-Agent'], /Chrome\/120/);
  respondProbe(claudeRequest, 'loc=JP\n');
  const claudeResult = (await claudeRun)[0];
  assert.equal(claudeResult.availability, 'available'); assert.equal(claudeResult.region, 'JP');
  assert.equal(claudeResult.reachability, 'reachable'); assert.equal(claudeResult.delay, 37);

  const chatRun = new checks.ServiceCheckTask().run('/unused',
    [{ id: 'chatgpt', url: 'https://chatgpt.com/' }], 'route-a', true);
  await flush(); respondProbe(requests.at(-1), 'Request is not allowed. Please try again later.', 403);
  await flush(); respondProbe(requests.at(-1), 'loc=JP\n');
  await flush(); respondProbe(requests.at(-1), '{}');
  const chatResult = (await chatRun)[0];
  assert.equal(chatResult.httpCode, 403); assert.equal(chatResult.availability, 'available');
  assert.equal(chatResult.reachability, 'reachable'); assert.equal(chatResult.region, 'JP');

  const changingChat = new checks.ServiceCheckTask().run('/unused',
    [{ id: 'chatgpt', url: 'https://chatgpt.com/' }], 'route-a', true);
  const changingChatRejected = assert.rejects(changingChat, (error) => error.reason === 'routeChanged');
  await flush(); respondProbe(requests.at(-1), 'Request is not allowed. Please try again later.', 403);
  await flush(); const traceBeforeChange = requests.at(-1);
  respondProbe(traceBeforeChange, 'loc=JP\n', 200, 8);
  await changingChatRejected; await flush();
  assert.equal(requests.at(-1), traceBeforeChange, '多步检测切换路由后不能继续或发布混合出口结果');

  const { DashboardServiceState } = load(path.join(homeSource, 'DashboardServiceState.ets'));
  const webChecks = new DashboardServiceState();
  const beforeCustom = requests.length;
  webChecks.observe('/unused', 'custom', true, true, [website.id], restoredSlots);
  await flush();
  assert.equal(requests.length, beforeCustom, '恢复的无效网址不得触发探测');
  webChecks.observe('/unused', 'custom', true, true, [website.id], [website]);
  await flush();
  assertCoreRequest(requests.at(-1), websiteUrl, 'GET', 10000);
  assert.equal(JSON.parse(requests.at(-1).options.extraData).bodyMode, 'none');
  respondProbe(requests.at(-1), {}, 200); await flush();
  assert.equal(webChecks.results[website.id].reachability, 'reachable');
  assert.equal(webChecks.results[website.id].availability, 'unknown', '自定义网址只表示可达性');
  const manualCheck = webChecks.run([website.id]);
  await flush();
  assertCoreRequest(requests.at(-1), websiteUrl, 'GET', 10000);
  respondProbe(requests.at(-1), {}, 403); await manualCheck;
  assert.equal(webChecks.results[website.id].reachability, 'restricted');
  const pendingWebsite = webChecks.run([website.id]); await flush();
  const previousWebsiteRequest = requests.at(-1);
  const changedWebsiteUrl = 'https://status.example.org/v2/health';
  const changedSlots = services.decodeServiceSlots([{ ...website.raw, url: changedWebsiteUrl }]);
  webChecks.observe('/unused', 'custom', true, true, [website.id], changedSlots);
  await flush();
  assert.equal(previousWebsiteRequest.destroyed, true);
  assert.equal(webChecks.results[website.id], undefined, '相同编号换网址时不能复用旧结果');
  assertCoreRequest(requests.at(-1), changedWebsiteUrl, 'GET', 10000);
  respondProbe(previousWebsiteRequest, {}, 500); await pendingWebsite;
  assert.equal(webChecks.results[website.id], undefined);
  const deletedRequest = requests.at(-1);
  webChecks.observe('/unused', 'custom', true, true, [], []);
  assert.equal(deletedRequest.destroyed, true);
  respondProbe(deletedRequest, {}, 200); await flush();
  assert.equal(webChecks.results[website.id], undefined, '删除服务后丢弃在途结果');
  webChecks.suspend();
  await verifyServiceFavicons(services);

  const state = new DashboardServiceState(); state.observe('/unused', 'route-a', true, true, []);
  const oldRun = state.run(['google']); await flush(); const oldRequest = requests.at(-1);
  state.observe('/unused', 'route-b', true, true, []); assert.equal(oldRequest.destroyed, true);
  const newRun = state.run(['google']); await flush(); const newRequest = requests.at(-1);
  respondProbe(oldRequest); respondProbe(newRequest); await Promise.all([oldRun, newRun]);
  assert.equal(state.results.google.route, 'route-b');
  const cancelledRun = state.run(['google']); await flush(); const cancelledRequest = requests.at(-1);
  state.observe('/unused', 'route-b', true, false, []); respondProbe(cancelledRequest, {}, 500); await cancelledRun;
  assert.equal(cancelledRequest.destroyed, true); assert.equal(state.results.google.httpCode, 200);
  state.observe('/unused', 'route-b', true, true, []);
  const obsoleteRun = state.run(['google']); await flush(); respond(requests.at(-1), { message: 'route changed' }, 409);
  await obsoleteRun; assert.equal(state.failed, true); assert.equal(Object.keys(state.results).length, 0);

  const automatic = new DashboardServiceState();
  const beforeAutomatic = requests.length;
  automatic.observe('/unused', 'auto-a', true, false, ['google']);
  await flush(); assert.equal(requests.length, beforeAutomatic);
  automatic.observe('/unused', 'auto-a', true, true, ['google']);
  await flush(); const automaticGoogle = requests.at(-1);
  assertCoreRequest(automaticGoogle, 'https://www.google.com/generate_204', 'GET', 10000);
  automatic.observe('/unused', 'auto-a', true, true, ['google', 'github']);
  await flush(); assert.equal(requests.at(-1), automaticGoogle);
  respondProbe(automaticGoogle, {}, 204); await flush();
  const automaticGithub = requests.at(-1);
  assertCoreRequest(automaticGithub, 'https://github.com/', 'GET', 10000);
  assert.equal(automatic.results.google.httpCode, 204);
  automatic.observe('/unused', 'auto-a', true, true, ['google']);
  assert.equal(automaticGithub.destroyed, true);
  respondProbe(automaticGithub, {}, 403); await flush();
  assert.equal(automatic.results.github, undefined);
  automatic.observe('/unused', 'auto-a', true, false, ['google']);
  automatic.observe('/unused', 'auto-a', true, true, ['google']);
  await flush(); assert.equal(requests.at(-1), automaticGithub);

  clock.now += 60001;
  automatic.observe('/unused', 'auto-a', true, true, ['google', 'github']);
  await flush();
  const expiredGoogle = requests.at(-2); const expiredGithub = requests.at(-1);
  assertCoreRequest(expiredGoogle, 'https://www.google.com/generate_204', 'GET', 10000);
  assertCoreRequest(expiredGithub, 'https://github.com/', 'GET', 10000);
  respondProbe(expiredGoogle, {}, 204); await flush();
  assert.equal(automatic.results.google.checkedAt, clock.now, '单项检测完成后立即更新结果，不等待同批次其他服务');
  assert.equal(automatic.busy, true);
  assert.deepEqual(plain(automatic.busyIds), ['github']);
  respond(expiredGithub, {}, 429); await flush();
  assert.equal(automatic.results.github.reachability, 'notChecked');
  assert.equal(automatic.results.github.failure, 'capacity');
  assert.equal(automatic.busy, false);
  assert.deepEqual(plain(automatic.busyIds), []);
  automatic.observe('/unused', 'auto-a', true, true, ['google', 'github']);
  await flush(); assert.equal(requests.at(-1), expiredGithub);
  automatic.observe('/unused', 'auto-a', true, true, ['google', 'github', 'youtube']);
  await flush(); const cancelledAutomatic = requests.at(-1);
  automatic.cancel();
  automatic.observe('/unused', 'auto-a', true, true, ['google', 'github']);
  automatic.observe('/unused', 'auto-a', true, true, ['google', 'github', 'youtube']);
  respondProbe(cancelledAutomatic); await flush();
  assert.equal(cancelledAutomatic.destroyed, true);
  assert.equal(automatic.results.youtube, undefined);
  assert.equal(requests.at(-1), cancelledAutomatic);

  automatic.observe('/unused', 'auto-b', true, true, ['google']);
  await flush(); const routeBRequest = requests.at(-1);
  automatic.observe('/unused', 'auto-c', true, true, ['google']);
  await flush(); const routeCRequest = requests.at(-1);
  respondProbe(routeBRequest, {}, 200); respondProbe(routeCRequest, {}, 403); await flush();
  assert.equal(routeBRequest.destroyed, true);
  assert.equal(automatic.results.google.route, 'auto-c');
  assert.equal(automatic.results.google.httpCode, 403);
  assert.equal(automatic.results.google.availability, 'restricted');
  automatic.observe('/unused', 'auto-d', true, true, ['google', 'github']);
  await flush(); const rejectedBatch = requests.slice(-2);
  respond(rejectedBatch[0], {}, 409); await flush();
  respondProbe(rejectedBatch[1]); await flush();
  assert.equal(automatic.failed, true);
  assert.deepEqual(plain(automatic.results), {});
  assert.equal(rejectedBatch[1].destroyed, true);
  assert.equal(requests.at(-1), rejectedBatch[1]);
  automatic.observe('/unused', 'auto-d', true, false, ['google']);

  const suspendedServices = new DashboardServiceState();
  suspendedServices.observe('/unused', 'suspend-a', true, true, ['google']);
  await flush(); respondProbe(requests.at(-1), {}, 204); await flush();
  assert.equal(suspendedServices.results.google.httpCode, 204);
  suspendedServices.suspend();
  suspendedServices.observe('/unused', 'suspend-a', true, true, ['google', 'github']);
  await flush();
  assert.equal(suspendedServices.results.google.httpCode, 204, '挂起再挂载保留同路由结果');
  const suspendedGithub = requests.at(-1);
  assertCoreRequest(suspendedGithub, 'https://github.com/', 'GET', 10000);
  respondProbe(suspendedGithub, {}, 200); await flush();
  assert.equal(suspendedServices.results.github.httpCode, 200, '挂起不锁死自动检测');
  suspendedServices.suspend();

  const { savedMainGroup, shouldPrepareCore, vergeAction } = load(path.join(homeSource, 'VergeModel.ets'));
  for (const flag of [0, 1, 2, 3, 4]) {
    const allowed = [true, true, false, true, true];
    assert.equal(shouldPrepareCore(...allowed), true);
    allowed[flag] = !allowed[flag];
    assert.equal(shouldPrepareCore(...allowed), false);
  }
  assert.equal(vergeAction(false, true, false, false, false), 'import');
  assert.equal(vergeAction(true, true, false, false, false), 'start');
  assert.equal(vergeAction(true, true, false, false, true), 'stop');
  assert.equal(vergeAction(true, true, true, false, true), 'wait');
  assert.equal(vergeAction(true, false, false, false, false), 'wait');
  const saved = { mode: 'rule', online: false, groups: ['GLOBAL', 'Hidden', 'Proxy', 'Sub'], nodes: {
    GLOBAL: { name: 'GLOBAL', type: 'Selector', now: 'Direct', members: ['Direct'] },
    Direct: { name: 'Direct', type: 'Direct' }, Hidden: { name: 'Hidden', hidden: true },
    Proxy: { name: 'Proxy', type: 'Selector', now: 'Sub', members: ['Sub'] },
    Sub: { name: 'Sub', type: 'Selector', now: 'Node', members: ['Node', 'Proxy'] },
    Node: { name: 'Node', id: 'n1', type: 'Socks5' }
  } };
  assert.equal(savedMainGroup(saved).nodeId, 'n1');
  assert.equal(savedMainGroup({ ...saved, mode: 'global' }).node, 'Direct');
  assert.equal(savedMainGroup({ ...saved, online: true }), undefined);
  assert.equal(savedMainGroup({ ...saved, mode: 'direct' }), undefined);
  saved.nodes.Sub.now = 'Proxy';
  assert.equal(savedMainGroup(saved), undefined, '循环选择不能造成离线首页死循环');
  saved.nodes.Sub.now = 'Direct';
  assert.equal(savedMainGroup(saved), undefined, '旧配置的选择不在新成员中时不能显示');

  const exits = load(path.join(ets, 'client/ExitIp.ets'));
  assert.equal(exits.validExitAddress('2001:db8::1'), true); assert.equal(exits.validExitAddress(':::'), false);
  assert.equal(exits.validExitAddress('999.1.2.3'), false);
  const { parseExitIpQuality } = load(path.join(ets, 'client/ExitIpQuality.ets'));
  const ipQuality = (body, ip = '198.51.100.2') => parseExitIpQuality(JSON.stringify(body), ip, 'test');
  assert.equal(ipQuality({ ip: '198.51.100.3', type: 'isp' }), undefined);
  assert.equal(ipQuality({ ip: '198.51.100.2', is_proxy: false }), undefined);
  assert.equal(parseExitIpQuality('{', '198.51.100.2', 'test'), undefined);
  assert.equal(ipQuality({ ip: '198.51.100.2', type: 'isp', is_vpn: true }).level, 'good');
  assert.equal(ipQuality({ ip: '198.51.100.2', company: { type: 'hosting' } }).level, 'normal');
  assert.equal(ipQuality({ ip: '198.51.100.2', is_mobile: true }).type, 'mobile');
  assert.equal(ipQuality({ ip: '198.51.100.2', type: 'government' }).type, 'business');
  assert.equal(ipQuality({ ip: '198.51.100.2', type: 'isp', privacy: { is_abuser: true } }).level, 'risky');
  assert.equal(ipQuality({ ip: '2001:0db8:0:0:0:0:0:1', type: 'isp' }, '2001:db8::1').type, 'residential');
  assert.equal(ipQuality({ ip: '2001:db8::2', type: 'isp' }, '2001:db8::1'), undefined);
  // 离页取消了进行中的探测，同一路由回来要立即重测，不能停在加载骨架等满 60 秒。
  assert.equal(exits.parseExitLocation('not JSON'), undefined);
  assert.equal(exits.parseExitLocation('null'), undefined);
  assert.equal(exits.parseExitLocation('{"ip":"999.1.1.1"}'), undefined);
  assert.equal(exits.parseExitLocation('{"success":false,"ip":"192.0.2.18"}'), undefined);
  const sample = exits.parseExitLocation(JSON.stringify({
    ip: ' 2001:db8::23 ', location: { country_code: 'us', country: 'USA' }, asn: { asn: 64512, org: 'Lab' }
  }));
  assert.equal(sample.countryCode, 'US'); assert.equal(sample.country, 'USA');
  assert.equal(sample.org, 'Lab'); assert.equal(sample.asn, 'AS64512');
  assert.equal(exits.parseExitLocation('{"ip":"192.0.2.4","asn":"AS64513"}').asn, 'AS64513');
  assert.equal(exits.parseExitLocation('{"ip":"192.0.2.4","connection":{"asn":64514,"isp":"ISP"}}').org, 'ISP');
  const ipLocateUrl = 'https://iplocate.io/api/lookup/';
  const combined = new exits.ExitIpProbe();
  const combinedStart = requests.length;
  combined.observe('/unused', 'combined', true, true);
  await flush(); assertCoreRequest(requests.at(-1), ipLocateUrl, 'GET');
  respondProbe(requests.at(-1), { ip: '192.0.2.9', country: 'Example', country_code: 'DE',
    asn: { asn: 'AS64520', name: 'Test network', type: 'hosting' }, privacy: { is_hosting: true } });
  await flush();
  assert.equal(combined.result.asn, 'AS64520'); assert.equal(combined.result.org, 'Test network');
  assert.equal(combined.quality.type, 'hosting'); assert.equal(combined.quality.source, 'iplocate.io');
  assert.equal(combined.busy, false);
  assert.equal(requests.length, combinedStart + 1, '完整归属和类型不重复查询或发送地址');
  const routedFallback = combined.refresh(); await flush();
  respond(requests.at(-1), { error: 'probe_failed' }, 503); await flush();
  assertCoreRequest(requests.at(-1), 'https://ident.me/json', 'GET');
  respondProbe(requests.at(-1), { ip: '2001:db8::5', cc: 'jp', country: 'Japan',
    aso: 'Test operator', asn: 64516, type: ' ISP ' });
  await routedFallback;
  assert.equal(combined.failed, false);
  assert.equal(combined.result.routed, true); assert.equal(combined.result.ip, '2001:db8::5');
  assert.equal(combined.result.countryCode, 'JP'); assert.equal(combined.result.org, 'Test operator');
  assert.equal(combined.result.asn, 'AS64516'); assert.equal(combined.quality.type, 'residential');
  assert.equal(combined.quality.source, 'ident.me'); assert.equal(requests.length, combinedStart + 3);
  combined.observe('/unused', 'direct', false, true, false);
  assert.equal(combined.result, undefined); assert.equal(combined.quality, undefined);
  const consent = new exits.ExitIpProbe();
  const startCount = requests.length;
  consent.observe('/unused', 'direct', false, true, false);
  await flush(); assert.equal(requests.length, startCount);
  const priorTimers = new Set(timers.keys());
  consent.observe('/unused', 'just-connected', true, true, true);
  await flush(); assertCoreRequest(requests.at(-1), ipLocateUrl, 'GET');
  respond(requests.at(-1), { message: 'route changed' }, 409); await flush();
  const reconnect = [...timers.entries()].find(([id]) => !priorTimers.has(id));
  assert.ok(reconnect);
  timers.delete(reconnect[0]); reconnect[1](); await flush();
  assert.equal(requests.length, startCount + 2);
  respond(requests.at(-1), { message: 'route changed' }, 409); await flush();
  assert.equal([...timers.keys()].filter(id => !priorTimers.has(id)).length, 0);
  consent.observe('/unused', 'different-route', true, true, true);
  await flush(); respond(requests.at(-1), { message: 'route changed' }, 409); await flush();
  const afterDisconnect = [...timers.entries()].find(([id]) => !priorTimers.has(id));
  assert.ok(afterDisconnect);
  consent.observe('/unused', 'direct', false, true, false);
  assert.equal(timers.has(afterDisconnect[0]), false);
  afterDisconnect[1](); await flush();
  assert.equal(requests.length, startCount + 3);
  const { DashboardRouteProbes } = load(path.join(homeSource, 'DashboardRouteProbes.ets'));
  const autoExit = new exits.ExitIpProbe();
  let starts = 0;
  let cancels = 0;
  const session = new DashboardRouteProbes(autoExit, () => { cancels++; }, () => { starts++; });
  const beforeAuto = requests.length;
  const beforeCold = timerId;
  session.observe('/unused', 'off', false, true, false);
  await flush();
  assert.equal(timerId, beforeCold, '未连接的冷启动不安排直连探测');
  assert.equal(requests.length, beforeAuto, '未连接时不自动查询直连出口');
  session.observe('/unused', 'route-1', true, true, true);
  const firstTimer = timerId;
  session.observe('/unused', 'route-1', true, true, true);
  assert.equal(timerId, firstTimer, '同路由的重复通知不重复安排测速');
  const fireAuto = () => {
    const callback = timers.get(timerId);
    assert.equal(typeof callback, 'function');
    timers.delete(timerId);
    callback();
  };
  fireAuto();
  assert.equal(starts, 1);
  await flush();
  respondProbe(requests.at(-1), { ip: '192.0.2.55', country_code: 'JP' });
  await flush();
  respondProbe(requests.at(-1), { ip: '192.0.2.55', type: 'isp' });
  await flush();
  assert.equal(autoExit.busy, false);
  assert.equal(autoExit.result.route, 'route-1');
  session.observe('/unused', 'route-1', true, false, true);
  session.observe('/unused', 'route-1', true, true, true);
  fireAuto(); await flush();
  assert.equal(starts, 2);
  assert.equal(autoExit.busy, true, '已成功的出口也应在短时间内返回前台后重测');
  const oldRoute = requests.at(-1);
  session.observe('/unused', 'route-2', true, true, true);
  assert.equal(oldRoute.destroyed, true);
  const expired = timers.get(timerId);
  session.observe('/unused', 'route-3', true, true, true);
  expired(); await flush();
  assert.equal(starts, 2);
  assert.equal(requests.at(-1), oldRoute);
  fireAuto(); await flush();
  assert.equal(starts, 3);
  respondProbe(requests.at(-1), { ip: '192.0.2.55', country_code: 'DE' });
  respondProbe(oldRoute, { ip: '192.0.2.66', country_code: 'SG' });
  await flush();
  assert.equal(autoExit.result.route, 'route-3');
  assert.equal(autoExit.result.countryCode, 'DE', '切换前的迟到结果不得覆盖新出口');
  session.observe('/unused', 'route-4', true, true, true);
  session.manualLatency();
  fireAuto(); await flush();
  assert.equal(starts, 3, '用户已手动测速时不自动补测');
  const lastAutoRequest = requests.at(-1);
  session.observe('/unused', 'route-5', true, true, true);
  const whenHidden = timers.get(timerId);
  session.observe('/unused', 'route-5', true, false, true);
  assert.equal(timers.has(timerId), false);
  whenHidden();
  respondProbe(lastAutoRequest, {}, 500); await flush();
  assert.equal(starts, 3);
  assert.ok(cancels >= starts);
  session.observe('/unused', 'off', false, true, false);
  assert.equal(autoExit.result, undefined);
  assert.equal(autoExit.quality, undefined);
  assert.equal(requests.at(-1), lastAutoRequest, '离页后排队的旧回调不能恢复请求');
  const pendingDirect = timers.get(timerId);
  assert.equal(typeof pendingDirect, 'function', '已连接后断开应安排直连出口探测');
  session.observe('/unused', 'off', false, false, false);
  pendingDirect(); await flush();
  assert.equal(requests.at(-1), lastAutoRequest, '首页隐藏时不查直连出口');
  session.observe('/unused', 'off', false, true, false);
  fireAuto(); await flush();
  const autoDirect = requests.at(-1);
  assert.notEqual(autoDirect, lastAutoRequest);
  assert.equal(autoDirect.options.usingProxy, false);
  assert.equal(autoDirect.options.header.Authorization, undefined);
  respond(autoDirect, { ip: '203.0.113.77', country_code: 'CN' }); await flush();
  assert.equal(autoExit.result.routed, false);
  assert.equal(autoExit.result.ip, '203.0.113.77');
  respond(requests.at(-1), { ip: '203.0.113.77', type: 'isp' }); await flush();
  assert.equal(autoExit.busy, false);
  assert.equal(starts, 3, '直连不测代理节点');
  const afterDirect = timerId;
  session.observe('/unused', 'off', false, true, false);
  session.observe('/unused', 'off', false, false, false);
  session.observe('/unused', 'off', false, true, false);
  assert.equal(timerId, afterDirect, '同一次断开完成后不重复查询');

  session.observe('/unused', 'route-6', true, true, false);
  await flush();
  const lateProxy = requests.at(-1);
  session.observe('/unused', 'switching', false, false, false);
  assert.equal(lateProxy.destroyed, true);
  session.observe('/unused', 'off', false, true, false);
  const cancelledDirect = timers.get(timerId);
  session.observe('/unused', 'route-7', true, true, false);
  await flush();
  const reconnected = requests.at(-1);
  cancelledDirect(); await flush();
  assert.equal(requests.at(-1), reconnected, '快速重连应取消未执行的直连查询');
  respondProbe(lateProxy, { ip: '192.0.2.66' }); await flush();
  assert.equal(autoExit.result, undefined);
  session.observe('/unused', 'off', false, true, false);
  fireAuto(); await flush();
  const directInFlight = requests.at(-1);
  respondProbe(reconnected, { ip: '192.0.2.67' }); await flush();
  assert.equal(autoExit.result, undefined, '断开后的旧代理响应不能写回');
  session.observe('/unused', 'route-8', true, true, false);
  assert.equal(directInFlight.destroyed, true);
  await flush();
  const finalProxy = requests.at(-1);
  respond(directInFlight, { ip: '203.0.113.78' }); await flush();
  assert.equal(autoExit.result, undefined, '重新连接后的旧直连响应不能写回');
  session.observe('/unused', 'route-8', true, false, false);
  respondProbe(finalProxy, {}, 500); await flush();

  const leaving = new exits.ExitIpProbe(); leaving.observe('/unused', 'leave-a', true, true);
  await flush(); const leftRequest = requests.at(-1);
  leaving.observe('/unused', 'leave-a', true, false); await flush();
  assert.equal(leftRequest.destroyed, true); assert.equal(leaving.busy, false);
  // 取消的请求结束后才释放探测名额。
  respondProbe(leftRequest, {}, 500); await flush();
  leaving.observe('/unused', 'leave-a', true, true); await flush();
  assert.notEqual(requests.at(-1), leftRequest, '回到页面应重新探测'); assert.equal(leaving.busy, true);
  respondProbe(requests.at(-1), { ip: '192.0.2.9' }); await flush();
  assert.equal(leaving.result.ip, '192.0.2.9');
  const leavingQuality = requests.at(-1);
  leaving.cancel(); respondProbe(leavingQuality, {}, 500); await flush();

  const exit = new exits.ExitIpProbe(); exit.observe('/unused', 'route-a', true, true);
  await flush(); const oldExitRequest = requests.at(-1);
  exit.observe('/unused', 'route-b', true, true); await flush(); const newExitRequest = requests.at(-1);
  respondProbe(oldExitRequest, { ip: '192.0.2.1' });
  respondProbe(newExitRequest, { ip: '198.51.100.2', country_code: 'US' });
  await flush(); assert.equal(oldExitRequest.destroyed, true);
  assert.equal(exit.result.route, 'route-b'); assert.equal(exit.result.ip, '198.51.100.2');
  assertCoreRequest(newExitRequest, ipLocateUrl, 'GET'); assert.equal(exit.result.bootId, 'host-boot');
  assert.equal(exit.qualityBusy, true); assert.equal(exit.quality, undefined);
  assertCoreRequest(requests.at(-1), 'https://ident.me/json', 'GET');
  respondProbe(requests.at(-1), { ip: '198.51.100.2', type: 'isp' }); await flush();
  assert.equal(exit.quality.type, 'residential'); assert.equal(exit.quality.level, 'good');
  assert.equal(exit.qualityBusy, false); assert.equal(exit.busy, false);
  // 已连接态下路由 revision 连续递增（如后台自动组测速完成）：保留已显示的 IP 与质量并标为 stale，不回退骨架屏。
  exit.observe('/unused', 'route-c', true, true); await flush();
  assert.equal(exit.result.ip, '198.51.100.2'); assert.equal(exit.quality.level, 'good');
  assert.equal(exit.stale, true); assert.equal(exit.busy, true);
  respond(requests.at(-1), { message: 'route changed' }, 409); await flush();
  assert.equal(exit.failure, 'routeChanged'); assert.equal(exit.result.ip, '198.51.100.2');
  assert.equal(exit.quality.level, 'good'); assert.equal(exit.stale, true);
  exit.observe('/unused', 'route-d', true, true); await flush();
  assert.equal(exit.result.ip, '198.51.100.2'); assert.equal(exit.quality.level, 'good');
  respondProbe(requests.at(-1), { ip: '198.51.100.2', country_code: 'US' }, 200, 8); await flush();
  assert.equal(exit.stale, false); assert.equal(exit.quality.level, 'good'); assert.equal(exit.busy, false);
  // 真实换到新出口 IP 时替换为新 IP 并重查质量，同 boot 下的后续 revision 不丢弃匹配 result.ip 的质量结果。
  exit.observe('/unused', 'route-e', true, true); await flush();
  assert.equal(exit.result.ip, '198.51.100.2'); assert.equal(exit.stale, true);
  respondProbe(requests.at(-1), { ip: '198.51.100.8', country_code: 'JP' }, 200, 9); await flush();
  assert.equal(exit.result.ip, '198.51.100.8'); assert.equal(exit.quality, undefined); assert.equal(exit.qualityBusy, true);
  respondProbe(requests.at(-1), { ip: '198.51.100.8', type: 'business' }, 200, 10); await flush();
  assert.equal(exit.quality.ip, '198.51.100.8'); assert.equal(exit.quality.type, 'business'); assert.equal(exit.busy, false);
  // 手动刷新继续保持严格 409 失效语义；先切回原测试 IP 供后续断言复用。
  exit.observe('/unused', 'route-b', true, true); await flush();
  respondProbe(requests.at(-1), { ip: '198.51.100.2', country_code: 'US' }, 200, 11); await flush();
  const retry = exit.refresh(); await flush(); respondProbe(requests.at(-1), {}, 500);
  await flush(); respondProbe(requests.at(-1), { success: false }); await flush();
  assertCoreRequest(requests.at(-1), 'https://ipwho.is/', 'GET');
  respond(requests.at(-1), { error: 'probe_failed' }, 503); await flush();
  assertCoreRequest(requests.at(-1), 'https://api.ip.sb/geoip', 'GET');
  respondProbe(requests.at(-1), '<html>not JSON</html>'); await flush();
  assertCoreRequest(requests.at(-1), 'https://api.ipapi.is/', 'GET');
  respondProbe(requests.at(-1), { error: 'rate limited' }, 429); await retry;
  assert.equal(exit.failure, 'transport');
  assert.equal(exit.failed, true); assert.equal(exit.stale, true); assert.equal(exit.result.ip, '198.51.100.2');
  const obsoleteExit = exit.refresh(); await flush(); respond(requests.at(-1), { message: 'route changed' }, 409);
  await obsoleteExit; assert.equal(exit.failure, 'routeChanged'); assert.equal(exit.result, undefined);
  exit.observe('/unused', 'direct', false, true); await flush(); const directExitRequest = requests.at(-1);
  assert.equal(directExitRequest.url, ipLocateUrl);
  assert.equal(directExitRequest.options.header.Authorization, undefined); assert.equal(directExitRequest.options.usingProxy, false);
  respond(directExitRequest, { ip: '203.0.113.9' }); await flush();
  assert.equal(exit.result.ip, '203.0.113.9'); assert.equal(exit.result.routed, false);
  const directQualityRequest = requests.at(-1);
  assert.equal(directQualityRequest.options.header.Authorization, undefined);
  respond(directQualityRequest, { ip: '203.0.113.9', type: 'hosting' }); await flush();
  assert.equal(exit.quality.level, 'normal');
  exit.observe('/unused', 'direct-again', false, true); await flush();
  const cachedGeoRequest = requests.at(-1); respond(cachedGeoRequest, { ip: '203.0.113.9' }); await flush();
  assert.equal(exit.quality.level, 'normal'); assert.equal(exit.busy, false);
  assert.equal(requests.at(-1), cachedGeoRequest);
  const refreshQuality = exit.refresh(); await flush();
  respond(requests.at(-1), { ip: '203.0.113.9' }); await flush();
  respond(requests.at(-1), { ip: '203.0.113.9', type: 'hosting', is_tor: true }); await refreshQuality;
  assert.equal(exit.quality.level, 'risky');
  exit.observe('/unused', 'next-route', false, true); await flush();
  respond(requests.at(-1), { ip: '203.0.113.10' }); await flush();
  const obsoleteQualityRequest = requests.at(-1);
  exit.observe('/unused', 'last-route', false, true); await flush();
  assert.equal(obsoleteQualityRequest.destroyed, true);
  respond(requests.at(-1), { ip: '203.0.113.11' }); await flush();
  const lastQualityRequest = requests.at(-1);
  respond(obsoleteQualityRequest, { ip: '203.0.113.10', type: 'isp' }); await flush();
  assert.equal(exit.quality, undefined);
  respond(lastQualityRequest, { ip: '203.0.113.11' }); await flush();
  assert.equal(requests.at(-1).url, 'https://api.ipapi.is/?q=203.0.113.11');
  respond(requests.at(-1), { ip: '203.0.113.11', company: { type: 'business' } }); await flush();
  assert.equal(exit.quality.ip, '203.0.113.11'); assert.equal(exit.quality.type, 'business');
  const cancelledQuality = exit.refresh(); await flush();
  respond(requests.at(-1), { ip: '203.0.113.11' }); await flush();
  const hiddenQualityRequest = requests.at(-1); exit.observe('/unused', 'last-route', false, false);
  respond(hiddenQualityRequest, { ip: '203.0.113.11', type: 'hosting' }); await cancelledQuality;
  assert.equal(hiddenQualityRequest.destroyed, true); assert.equal(exit.quality, undefined);

  const coordinatedServices = new DashboardServiceState();
  const coordinatedExit = new exits.ExitIpProbe();
  const coordinatedStart = requests.length;
  const coordinatedIds = ['google', 'github', 'youtube'];
  coordinatedServices.observe('/unused', 'before-switch', true, true, coordinatedIds);
  coordinatedExit.observe('/unused', 'before-switch', true, true);
  await flush();
  const retiringRequests = requests.slice(coordinatedStart);
  assert.equal(retiringRequests.length, 4);
  coordinatedServices.observe('/unused', 'discarded-switch', true, true, coordinatedIds);
  coordinatedExit.observe('/unused', 'after-switch', true, true);
  await flush();
  assert.equal(requests.length, coordinatedStart + 4, '取消尚未返回时不得抢占内核的执行名额');
  coordinatedServices.observe('/unused', 'discarded-switch', true, false, coordinatedIds);
  coordinatedServices.observe('/unused', 'after-switch', true, true, coordinatedIds);
  await flush();
  const bypass = new checks.ServiceCheckTask().run('/unused',
    [{ id: 'legacy-test', url: probeTarget }], 'stopped', false);
  await flush();
  const bypassRequest = requests.at(-1);
  assert.equal(bypassRequest.url, probeTarget);
  respond(bypassRequest, {}, 204);
  assert.equal((await bypass)[0].httpCode, 204, '停止后的直连不能被旧内核请求阻塞');
  for (const request of retiringRequests) {
    assert.equal(request.destroyed, true);
    respondProbe(request, { ip: '192.0.2.4' });
  }
  await flush();
  const admittedRequests = requests.slice(coordinatedStart + 5);
  assert.equal(admittedRequests.length, 4, '已取消的排队任务不得再次发送');
  for (const request of admittedRequests) {
    respondProbe(request, { ip: '198.51.100.7', country_code: 'US' });
  }
  await flush();
  respondProbe(requests.at(-1), { ip: '198.51.100.7', type: 'isp' });
  await flush();
  for (const id of coordinatedIds) {
    assert.equal(coordinatedServices.results[id].route, 'after-switch');
    assert.equal(coordinatedServices.results[id].reachability, 'reachable');
  }
  assert.equal(coordinatedExit.result.ip, '198.51.100.7');
  assert.equal(coordinatedExit.result.route, 'after-switch');
  assert.equal(coordinatedExit.quality.level, 'good');
  assert.equal(coordinatedExit.busy, false);
  coordinatedServices.observe('/unused', 'after-switch', true, false, coordinatedIds);
  coordinatedExit.observe('/unused', 'after-switch', true, false);

  const { MemoryStats, UiMemoryStats } = load(path.join(ets, 'client/Stats.ets'));
  const coreMemory = new MemoryStats();
  coreMemory.start('/unused', 'dashboard-memory');
  assert.equal(sockets.at(-1).route, '/arkclash/memory');
  sockets.at(-1).emit({ pssSwap: 48 * 1024 * 1024, rss: 64 * 1024 * 1024 });
  assert.equal(coreMemory.received, true);
  assert.equal(coreMemory.coreBytes, 64 * 1024 * 1024);
  assert.equal(coreMemory.corePssSwapBytes, 48 * 1024 * 1024);
  coreMemory.stop('dashboard-memory');
  assert.equal(coreMemory.received, true, '隐藏退订不清空核心内存缓存');
  coreMemory.reset();
  assert.equal(coreMemory.received, false); assert.equal(coreMemory.coreBytes, 0);
  assert.equal(coreMemory.corePssSwapBytes, 0);
  const memory = new UiMemoryStats(); await memory.refresh();
  assert.equal(memory.pssSwapBytes, 11 * 1024); assert.equal(memory.rssBytes, 17 * 1024);
  console.log('dashboard host: defaults, lossless migration, atomic failure, conflict recovery, traffic gaps, cancellation and route isolation passed');
} finally {
  for (const handle of handles.values()) { await handle.close(); }
  await fs.rm(sandbox, { recursive: true, force: true });
}
