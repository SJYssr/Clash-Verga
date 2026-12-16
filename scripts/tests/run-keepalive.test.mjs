import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';
import test from 'node:test';

const require = createRequire(import.meta.url);
const ts = require(process.env.ARKCLASH_TYPESCRIPT);
const SlotType = { SERVICE_INFORMATION: 2, LIVE_VIEW: 4 };
const ContentType = { NOTIFICATION_CONTENT_BASIC_TEXT: 0, NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW: 5 };

function statusRequests(env) {
  return env.published.filter(request => request.notificationSlotType === SlotType.SERVICE_INFORMATION);
}

function loadModule(relative, bindings, extras = {}) {
  const file = new URL(relative, import.meta.url);
  const source = readFileSync(file, 'utf8')
    .replace(/^\s*@ObservedV2\s*$/gm, '')
    .replace(/@Trace\s+/g, '')
    .replace(/^\s*import\s+lazy\s+/gm, 'import ');
  const code = ts.transpileModule(source, {
    fileName: file.pathname.split('/').at(-1),
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 }
  }).outputText;
  const mod = { exports: {} };
  const context = {
    Date, Promise, Error, JSON, Number, Math, Set, Map, String, ArrayBuffer, Uint8Array,
    setTimeout, clearTimeout, setInterval, clearInterval,
    canIUse: () => true,
    ...extras,
    require(name) {
      if (name === '@kit.PerformanceAnalysisKit') {
        return { hilog: { info() {}, warn() {}, error() {} } };
      }
      if (name in bindings) {
        return bindings[name];
      }
      assert.fail(`unexpected module ${name}`);
    },
    module: mod,
    exports: mod.exports
  };
  vm.runInNewContext(code, context);
  return mod.exports;
}

async function flushQueue() {
  for (let i = 0; i < 12; ++i) {
    await new Promise(resolve => setImmediate(resolve));
  }
}

function createKeepFixture(options = {}) {
  const env = {
    notificationEnabled: options.notificationEnabled ?? true,
    grantOnRequest: false,
    permissionRequests: 0,
    preferenceReads: [],
    saved: { ...(options.saved ?? {}) },
    startedModes: [],
    stopCount: 0,
    published: [],
    activeNotifications: new Map((options.notifications ?? []).map(request => [request.id, request])),
    settingsOpened: 0,
    intervals: [],
    clearedIntervals: [],
    listeners: new Map(),
    nextTaskId: 10
  };
  let nextTimer = 1;
  const prefs = {
    getSync(key, fallback) {
      env.preferenceReads.push(key);
      return key in env.saved ? env.saved[key] : fallback;
    },
    putSync(key, value) { env.saved[key] = value; },
    async flush() {}
  };
  const abilityContext = {
    applicationInfo: { name: 'io.verge.harmony.client' },
    resourceManager: {
      getStringByNameSync(name, ...args) {
        if (name === 'keep_notification_title') return 'Clash verga 已连接';
        if (name === 'keep_notification_text') return `↑ ${args[0]}  ↓ ${args[1]}`;
        if (name === 'keep_status_text') return '正在后台运行，点按返回首页';
        return name;
      }
    },
    getApplicationContext() {
      return { on() {} };
    }
  };
  const abilityKit = {
    AbilityConstant: { MemoryLevel: { MEMORY_LEVEL_CRITICAL: 1, MEMORY_LEVEL_BACKGROUND_CRITICAL: 2 } },
    wantAgent: {
      OperationType: { START_ABILITY: 2 },
      WantAgentFlags: { UPDATE_PRESENT_FLAG: 1 },
      async getWantAgent(info) { return { info }; }
    }
  };
  class ContinuousTaskRequest {
    constructor() {
      this.backgroundTaskModes = [];
      this.backgroundTaskSubmodes = [];
    }
    isModeSupported() {
      return options.taskKeepingSupported === true && this.backgroundTaskModes.includes(9);
    }
  }
  const mod = loadModule('../../entry/src/main/ets/client/BackgroundKeep.ets', {
    '@kit.AbilityKit': abilityKit,
    '@kit.ArkData': { preferences: { getPreferencesSync: () => prefs } },
    '@kit.BasicServicesKit': {},
    '@kit.BackgroundTasksKit': {
      backgroundTaskManager: {
        ContinuousTaskRequest,
        BackgroundTaskMode: { MODE_TASK_KEEPING: 9 },
        BackgroundTaskSubmode: { SUBMODE_NORMAL_NOTIFICATION: 2 },
        ContinuousTaskCancelReason: { USER_CANCEL: 1, USER_CANCEL_REMOVE_NOTIFICATION: 2, SYSTEM_CANCEL: 3 },
        async startBackgroundRunning(_ctx, modes) {
          env.startedModes.push([...modes]);
          if (modes.includes('taskKeeping') && options.taskKeepingRefused) {
            throw Object.assign(new Error('refused'), { code: 9800005 });
          }
          const id = ++env.nextTaskId;
          return { notificationId: id + 100, continuousTaskId: id };
        },
        async stopBackgroundRunning() {
          env.stopCount++;
        },
        on(name, callback) {
          env.listeners.set(name, callback);
        }
      }
    },
    '@kit.NetworkKit': {
      statistics: {
        async getIfaceRxBytes() { return 2048; },
        async getIfaceTxBytes() { return 1024; }
      }
    },
    '@kit.NotificationKit': {
      notificationManager: {
        SlotType, ContentType,
        async isNotificationEnabled() { return env.notificationEnabled; },
        async requestEnableNotification() {
          env.permissionRequests++;
          if (env.grantOnRequest) {
            env.notificationEnabled = true;
            return;
          }
          throw Object.assign(new Error('denied'), { code: 1600004 });
        },
        async openNotificationSettingsWithResult() { env.settingsOpened++; },
        async openNotificationSettings() { env.settingsOpened++; },
        async publish(request) {
          env.published.push(request);
          if (request.notificationSlotType === SlotType.SERVICE_INFORMATION) {
            await options.onStatusPublish?.(request);
          }
          env.activeNotifications.set(request.id, request);
        },
        async cancel(id, label) {
          if (!env.activeNotifications.has(id) || env.activeNotifications.get(id).label !== label) {
            throw Object.assign(new Error('notification not found'), { code: 1600007 });
          }
          env.activeNotifications.delete(id);
        },
        async getActiveNotifications() {
          return [...env.activeNotifications.values()];
        }
      }
    }
  }, {
    setInterval(fn, ms) {
      const id = nextTimer++;
      env.intervals.push({ id, fn, ms });
      return id;
    },
    clearInterval(id) {
      env.clearedIntervals.push(id);
    }
  });
  const keep = new mod.BackgroundKeep();
  keep.restore(abilityContext);
  return { env, keep, context: abilityContext };
}

test('通知保活只在已连接且退到后台时发静音状态通知，实况窗刷新不重发，回前台和断开时撤销', async () => {
  const { env, keep } = createKeepFixture({ saved: { backgroundKeep: true } });
  keep.sync(true);
  await flushQueue();
  assert.equal(env.published.length, 1);
  const [live] = env.published;
  assert.equal(live.notificationSlotType, SlotType.LIVE_VIEW);
  assert.equal(live.id, env.nextTaskId + 100);
  assert.equal(live.content.notificationContentType, ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW);
  assert.equal(live.template.name, 'downloadTemplate');

  keep.setStatusVisible(true);
  await flushQueue();
  assert.equal(statusRequests(env).length, 1);
  const [status] = statusRequests(env);
  assert.ok(Number.isInteger(status.id));
  assert.notEqual(status.id, live.id);
  assert.equal(status.content.notificationContentType, ContentType.NOTIFICATION_CONTENT_BASIC_TEXT);
  assert.equal(status.content.normal.title, 'Clash verga 已连接');
  assert.equal(status.content.normal.text, '正在后台运行，点按返回首页');
  assert.equal(status.isAlertOnce, true);
  assert.equal(status.tapDismissed, false);
  assert.deepEqual({ ...status.notificationFlags }, {
    soundEnabled: 2, vibrationEnabled: 2, bannerEnabled: 2, lockScreenEnabled: 2
  });
  const want = status.wantAgent.info.wants[0];
  assert.equal(want.bundleName, 'io.verge.harmony.client');
  assert.equal(want.abilityName, 'EntryAbility');
  assert.ok(env.activeNotifications.has(status.id));

  keep.setStatusVisible(true);
  keep.sync(true);
  assert.equal(env.intervals.length, 1);
  env.intervals[0].fn();
  await flushQueue();
  assert.equal(statusRequests(env).length, 1);
  assert.equal(env.published.filter(request => request.id === live.id).length, 2);
  keep.setStatusVisible(false);
  await flushQueue();
  assert.equal(env.activeNotifications.has(status.id), false);
  assert.ok(env.activeNotifications.has(live.id));
  assert.equal(keep.running, true);

  keep.setStatusVisible(true);
  await flushQueue();
  assert.deepEqual(statusRequests(env).map(request => request.id), [status.id, status.id]);
  assert.ok(env.activeNotifications.has(status.id));
  keep.sync(false);
  await flushQueue();
  assert.equal(env.activeNotifications.has(status.id), false);
  assert.equal(keep.running, false);
});

test('长时任务暂停和取消时撤销状态通知，恢复活跃后只补发一次', async () => {
  const { env, keep } = createKeepFixture({ saved: { backgroundKeep: true } });
  keep.sync(true);
  keep.setStatusVisible(true);
  await flushQueue();
  const [status] = statusRequests(env);
  const id = env.nextTaskId;
  assert.ok(env.activeNotifications.has(status.id));
  env.listeners.get('continuousTaskSuspend')({ continuousTaskId: id, suspendReason: 4 });
  await flushQueue();
  assert.equal(env.activeNotifications.has(status.id), false);
  env.listeners.get('continuousTaskActive')({ id });
  env.listeners.get('continuousTaskActive')({ id });
  await flushQueue();
  assert.ok(env.activeNotifications.has(status.id));
  assert.equal(statusRequests(env).length, 2);
  env.listeners.get('continuousTaskCancel')({ id, reason: 2 });
  await flushQueue();
  assert.equal(env.activeNotifications.has(status.id), false);
  assert.equal(keep.state, 'removed');
});

test('用户拒绝通知后不强跳系统设置，重新开启保活可再次申请并恢复状态图标', async () => {
  const { env, keep, context } = createKeepFixture({ notificationEnabled: false });
  keep.sync(true);
  keep.setStatusVisible(true);
  await keep.setEnabled(context, true);
  await flushQueue();
  assert.equal(keep.enabled, true);
  assert.equal(keep.permissionMissing, true);
  assert.equal(keep.state, 'failed');
  assert.equal(env.permissionRequests, 1);
  assert.equal(env.settingsOpened, 0);
  assert.equal(env.startedModes.length, 0);
  assert.equal(env.published.length, 0);
  await keep.setEnabled(context, false);
  await flushQueue();
  assert.equal(env.saved.backgroundKeep, false);
  assert.equal(keep.state, 'off');
  env.grantOnRequest = true;
  await keep.setEnabled(context, true);
  await flushQueue();
  assert.equal(env.saved.backgroundKeep, true);
  assert.equal(env.permissionRequests, 2);
  assert.equal(env.settingsOpened, 0);
  assert.equal(keep.permissionMissing, false);
  assert.equal(keep.running, true);
  assert.deepEqual(env.startedModes, [['dataTransfer']]);
  assert.equal(statusRequests(env).length, 1);
  const [status] = statusRequests(env);
  assert.ok(env.activeNotifications.has(status.id));
  await keep.setEnabled(context, false);
  await flushQueue();
  assert.equal(env.activeNotifications.has(status.id), false);
  assert.ok(env.clearedIntervals.includes(env.intervals[0].id));
});

test('状态通知发布期间已回前台，迟到的发布结果不残留，重启也只清理自己的状态通知', async () => {
  let release;
  const gate = new Promise(resolve => { release = resolve; });
  const { env, keep } = createKeepFixture({ saved: { backgroundKeep: true }, onStatusPublish: () => gate });
  keep.sync(true);
  keep.setStatusVisible(true);
  await flushQueue();
  assert.equal(statusRequests(env).length, 1);
  const [status] = statusRequests(env);
  keep.setStatusVisible(false);
  await flushQueue();
  release();
  await flushQueue();
  assert.equal(env.activeNotifications.has(status.id), false);
  assert.equal(keep.running, true);

  const unrelated = { ...status, id: status.id + 1 };
  const restart = createKeepFixture({ notifications: [status, unrelated] });
  await flushQueue();
  assert.deepEqual([...restart.env.activeNotifications.keys()], [unrelated.id]);
});

test('系统拒绝状态通知不会中断后台任务与原有实况窗进度', async () => {
  const { env, keep } = createKeepFixture({
    saved: { backgroundKeep: true },
    onStatusPublish() { throw Object.assign(new Error('refused'), { code: 1600004 }); }
  });
  keep.sync(true);
  await flushQueue();
  keep.setStatusVisible(true);
  await flushQueue();
  assert.equal(statusRequests(env).length, 1);
  assert.equal(keep.running, true);
  assert.equal(env.stopCount, 0);
  assert.equal(env.intervals.length, 1);
  env.intervals[0].fn();
  await flushQueue();
  assert.equal(env.published.filter(request => request.notificationSlotType === SlotType.LIVE_VIEW).length, 2);
  assert.equal(keep.running, true);
});

test('支持计算任务时无需通知权限，授权后也不额外发状态通知', async () => {
  for (const notificationEnabled of [false, true]) {
    const { env, keep, context } = createKeepFixture({ taskKeepingSupported: true, notificationEnabled });
    await flushQueue();
    assert.equal(keep.channel, 'taskKeeping');
    assert.equal(keep.needsNotification, false);
    await keep.setEnabled(context, true);
    keep.sync(true);
    keep.setStatusVisible(true);
    await flushQueue();
    assert.deepEqual(env.startedModes, [['taskKeeping']]);
    assert.equal(keep.running, true);
    assert.equal(env.permissionRequests, 0);
    assert.equal(env.published.length, 0);
    assert.equal(env.intervals.length, 0);
  }
});

test('计算任务被拒时自动回退到通知保活，外部授权后回前台自动恢复', async () => {
  const { env, keep, context } = createKeepFixture({
    taskKeepingSupported: true,
    taskKeepingRefused: true,
    notificationEnabled: false
  });
  await flushQueue();
  await keep.setEnabled(context, true);
  keep.sync(true);
  await flushQueue();

  assert.equal(keep.channel, 'dataTransfer');
  assert.equal(keep.needsNotification, true);
  assert.equal(keep.permissionMissing, true);
  assert.equal(keep.state, 'failed');
  assert.deepEqual(env.startedModes, [['taskKeeping']]);

  env.notificationEnabled = true;
  keep.foreground();
  await flushQueue();
  assert.equal(env.settingsOpened, 0);
  assert.equal(keep.notificationAllowed, true);
  assert.equal(keep.permissionMissing, false);
  assert.deepEqual(env.startedModes, [['taskKeeping'], ['dataTransfer']]);
  assert.equal(keep.state, 'active');
  assert.equal(env.published.length, 1);
  assert.equal(env.published[0].tapDismissed, false);
  assert.equal('actionButtons' in env.published[0], false);
  assert.equal(keep.lastTrafficText, '↑ 1.0 KB  ↓ 2.0 KB');
  assert.equal(env.intervals.length, 1);
});

test('保活被系统暂停或通知被移除后，记录暂停原因且 retry 可显式恢复运行', async () => {
  const { env, keep, context } = createKeepFixture({
    taskKeepingSupported: false,
    notificationEnabled: true
  });
  await flushQueue();
  await keep.setEnabled(context, true);
  keep.sync(true);
  await flushQueue();

  const firstTaskId = env.nextTaskId;
  env.listeners.get('continuousTaskSuspend')({ continuousTaskId: firstTaskId, suspendReason: 4 });
  assert.equal(keep.state, 'suspended');
  assert.equal(keep.suspendReason, 4);
  assert.equal(keep.running, false);

  keep.retry();
  await flushQueue();
  assert.equal(env.stopCount, 1);
  assert.equal(keep.state, 'active');
  assert.equal(keep.suspendReason, 0);
  assert.equal(keep.running, true);

  const secondTaskId = env.nextTaskId;
  env.listeners.get('continuousTaskCancel')({ id: secondTaskId, reason: 2 });
  assert.equal(keep.state, 'removed');
  assert.equal(keep.running, false);

  keep.retry();
  await flushQueue();
  assert.equal(keep.state, 'active');
  assert.equal(keep.running, true);
});

test('手机在系统设置修改通知授权后按连接状态恢复或停用，不会在启动或回前台时弹授权框', async () => {
  const { env, keep } = createKeepFixture({ notificationEnabled: false, saved: { backgroundKeep: true } });
  await flushQueue();
  assert.equal(keep.enabled, true);
  assert.equal(keep.permissionMissing, true);
  assert.equal(env.startedModes.length, 0);

  env.notificationEnabled = true;
  keep.foreground();
  await flushQueue();
  assert.equal(keep.permissionMissing, false);
  assert.equal(keep.state, 'idle');
  assert.equal(env.startedModes.length, 0);
  keep.sync(true);
  await flushQueue();
  assert.equal(keep.running, true);
  assert.deepEqual(env.startedModes, [['dataTransfer']]);

  env.notificationEnabled = false;
  keep.foreground();
  await flushQueue();
  assert.equal(keep.running, false);
  assert.equal(env.stopCount, 1);
  assert.equal(keep.permissionMissing, true);
  env.notificationEnabled = true;
  keep.foreground();
  await flushQueue();
  assert.equal(keep.running, true);
  assert.deepEqual(env.startedModes, [['dataTransfer'], ['dataTransfer']]);
  assert.equal(env.permissionRequests, 0);
  assert.equal(env.settingsOpened, 0);
});

test('手机忽略旧版保活方式和按需运行偏好，统一按总开关启动通知任务', async () => {
  const retired = ['backgroundKeepMode', 'trustedWifiEnabled', 'trustedWifiSsids'];
  for (const mode of ['pip', 'audio', 'location', 'unknown']) {
    const { env, keep } = createKeepFixture({
      saved: { backgroundKeep: true, backgroundKeepMode: mode, trustedWifiEnabled: true, trustedWifiSsids: '["Home"]' }
    });
    keep.sync(true);
    keep.setStatusVisible(true);
    await flushQueue();
    assert.equal(keep.needsNotification, true);
    assert.equal(keep.running, true);
    assert.deepEqual(env.startedModes, [['dataTransfer']]);
    assert.equal(statusRequests(env).length, 1);
    assert.deepEqual(env.preferenceReads.filter(key => retired.includes(key)), []);
  }

  const disabled = createKeepFixture({ saved: { backgroundKeep: false, backgroundKeepMode: 'pip' } });
  disabled.keep.sync(true);
  disabled.keep.setStatusVisible(true);
  await flushQueue();
  assert.equal(disabled.keep.state, 'off');
  assert.equal(disabled.env.startedModes.length, 0);
  assert.equal(disabled.env.published.length, 0);
});

test('后台保活与连接流程不再监听 Wi-Fi，也不再提供保活方式和单独授权入口', () => {
  for (const file of ['client/Connection', 'client/BackgroundKeep']) {
    const source = readFileSync(new URL(`../../entry/src/main/ets/${file}.ets`, import.meta.url), 'utf8');
    assert.doesNotMatch(source, /trustedWifi|wifiManager\.on\(|wifiConnectionChange/i, file);
  }
  const page = readFileSync(new URL('../../entry/src/main/ets/features/tools/RunPage.ets', import.meta.url), 'utf8');
  assert.doesNotMatch(page, /run_keep_mode|run_permission|run_section_on_demand|trustedWifi|requestNotificationPermission/i);
  const manifest = readFileSync(new URL('../../entry/src/main/module.json5', import.meta.url), 'utf8');
  assert.doesNotMatch(manifest, /ohos\.permission\.(?:LOCATION|APPROXIMATELY_LOCATION|LOCATION_IN_BACKGROUND|MICROPHONE)\b/);
});

test('WindowInsets 在自由多窗与非自由多窗间切换沉浸式布局和避让区，销毁时注销监听', async () => {
  const insets = { top: 0, bottom: 0, keyboard: 0 };
  const handlers = new Map();
  const fullScreenCalls = [];
  const offCalls = [];
  let avoidTop = 120;
  let avoidBottom = 84;
  const fakeWindow = {
    isInFreeWindowMode() { return false; },
    getWindowAvoidArea(type) {
      return type === 0 ? { topRect: { height: avoidTop } } : { bottomRect: { height: avoidBottom } };
    },
    async setWindowLayoutFullScreen(value) { fullScreenCalls.push(value); },
    on(event, fn) { handlers.set(event, fn); },
    off(event) { offCalls.push(event); handlers.delete(event); }
  };
  const { observeWindowInsets } = loadModule('../../entry/src/main/ets/pages/WindowInsets.ets', {
    '@kit.ArkUI': { window: { AvoidAreaType: { TYPE_SYSTEM: 0, TYPE_NAVIGATION_INDICATOR: 4 } } },
    '../components/WindowInsets': { windowInsets: () => insets }
  });

  const detach = observeWindowInsets(fakeWindow);
  await flushQueue();
  assert.deepEqual(fullScreenCalls, [true]);
  assert.deepEqual(insets, { top: 120, bottom: 84, keyboard: 0 });

  handlers.get('keyboardHeightChange')(680);
  assert.equal(insets.keyboard, 680);

  handlers.get('freeWindowModeChange')(true);
  await flushQueue();
  assert.deepEqual(fullScreenCalls, [true, false]);
  assert.deepEqual(insets, { top: 0, bottom: 0, keyboard: 680 });

  avoidTop = 96;
  handlers.get('avoidAreaChange')();
  assert.deepEqual(insets, { top: 0, bottom: 0, keyboard: 680 });

  handlers.get('freeWindowModeChange')(false);
  await flushQueue();
  assert.deepEqual(fullScreenCalls, [true, false, true]);
  assert.deepEqual(insets, { top: 96, bottom: 84, keyboard: 680 });

  detach();
  assert.equal(insets.keyboard, 0);
  assert.deepEqual(offCalls, ['avoidAreaChange', 'freeWindowModeChange', 'windowStatusChange', 'keyboardHeightChange']);
});
