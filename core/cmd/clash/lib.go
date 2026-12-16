//go:build ohos

// Package main 将 mihomo 编译为 libclash.so，仅由 Clash Verga 的 VPN 扩展加载。
// C 接口须与 core 目录的公共头文件同步，调用方须通过库导出的释放函数回收非空指针返回值。
package main

/*
#include <stdlib.h>

// 命令回调的参数顺序与类型须和公共头文件一致。
typedef void (*ArkClashCommandHandler)(long long id, const char *name, const char *body);

static void arkclashCallCommandHandler(ArkClashCommandHandler h, long long id, const char *name, const char *body) {
	h(id, name, body);
}
*/
import "C"

import (
	"encoding/json"
	"runtime/debug"
	"strings"
	"sync"
	"time"
	"unsafe"

	"github.com/VOD-Studio/ArkClash/core/internal/api"
	corecfg "github.com/VOD-Studio/ArkClash/core/internal/config"
	"github.com/VOD-Studio/ArkClash/core/internal/ctrl"
	"github.com/VOD-Studio/ArkClash/core/internal/diagnostics"
	"github.com/VOD-Studio/ArkClash/core/internal/engine"
	"github.com/VOD-Studio/ArkClash/core/internal/platform"
	"github.com/VOD-Studio/ArkClash/core/internal/subfetch"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/log"
)

var (
	runtimeEngine = engine.New()
	reclaimMu     sync.Mutex
	lastReclaim   time.Time
)

const (
	// 降低稳态 Go 堆冗余并约束配置解析峰值，避免移动端 VPN 扩展常驻堆与峰值 RSS 过高。
	coreGCPercent   = 40
	coreMemoryLimit = 80 << 20
)

func init() {
	debug.SetGCPercent(coreGCPercent)
	debug.SetMemoryLimit(coreMemoryLimit)
	if platform.TunDNS != engine.TunDNS || platform.TunDNS6 != engine.TunDNS6 {
		panic("platform TUN DNS constants out of sync with engine")
	}
	// 入口装配平台日志格式化回调，避免 platform 反向依赖 diagnostics。
	platform.StartHilog(func(event log.Event) string {
		return diagnostics.DescribeLog(event).Message
	})
	srv := api.InstallOnce(runtimeEngine)
	srv.SetMemoryReader(platform.ReadProcessMemory)
}

func subfetchView() subfetch.RuntimeView {
	status, homeDir, stillCurrent := runtimeEngine.ObserveSubfetch()
	return subfetch.RuntimeView{
		Running:      status.Running,
		HomeDir:      homeDir,
		Forward:      status.Forward,
		Route:        subfetch.Route{BootID: status.BootID, ForwardRevision: status.ForwardRevision},
		StillCurrent: stillCurrent,
	}
}

func errorString(err error) *C.char {
	if err == nil {
		return nil
	}
	return C.CString(err.Error())
}

// 启动成功返回 NULL。选项解析或内核启动失败时，调用方负责释放错误字符串。
//
//export ArkClashStart
func ArkClashStart(optionsJSON *C.char) *C.char {
	var opts corecfg.StartOptions
	if err := json.Unmarshal([]byte(C.GoString(optionsJSON)), &opts); err != nil {
		return errorString(err)
	}
	err := runtimeEngine.Start(opts)
	if err == nil {
		schedulePostOpReclaim()
	}
	return errorString(err)
}

//export ArkClashStop
func ArkClashStop() *C.char {
	err := runtimeEngine.Stop()
	if err == nil {
		schedulePostOpReclaim()
	}
	return errorString(err)
}

func reclaimMemory(minInterval time.Duration) bool {
	// 一轮压力或连续阶段可能触发多次通知；回收期间和刚收完的通知均无需再做全堆 GC。
	if !reclaimMu.TryLock() {
		return false
	}
	defer reclaimMu.Unlock()
	if !lastReclaim.IsZero() && time.Since(lastReclaim) < minInterval {
		return false
	}
	debug.FreeOSMemory()
	lastReclaim = time.Now()
	return true
}

// 启动、热切换或预下载产生的瞬时解析内存延后异步归还给系统，不拖慢当前操作。
func schedulePostOpReclaim() {
	go func() {
		time.Sleep(2 * time.Second)
		reclaimMemory(2 * time.Second)
	}()
}

//export ArkClashReclaimMemory
func ArkClashReclaimMemory() C.int {
	if reclaimMemory(10 * time.Second) {
		return 1
	}
	return 0
}

//export ArkClashAttachTun
func ArkClashAttachTun(fd C.int, optionsJSON, bootID, profile *C.char, configRevision C.ulonglong) *C.char {
	var network engine.TunNetworkOptions
	if err := json.Unmarshal([]byte(C.GoString(optionsJSON)), &network); err != nil {
		return errorString(err)
	}
	// 鸿蒙上 VPN 进程受 protectProcessNet 与 blockedApplications 隔离且禁用 netlink，
	// system/mixed 协议栈无法完成本地 TCP 回环握手，入口兜底回退到纯用户态 gVisor。
	switch strings.ToLower(network.Stack) {
	case "system", "mixed":
		network.Stack = "gvisor"
	}
	return errorString(runtimeEngine.AttachTun(int(fd), network, engine.AttachIdentity{
		BootID: C.GoString(bootID), Profile: C.GoString(profile), ConfigRevision: uint64(configRevision),
	}))
}

//export ArkClashDetachTun
func ArkClashDetachTun() *C.char {
	err := runtimeEngine.DetachTun()
	if err == nil {
		schedulePostOpReclaim()
	}
	return errorString(err)
}

//export ArkClashUpdateVpnState
func ArkClashUpdateVpnState(intent, forward *C.char, vpnCreated C.int) *C.char {
	return errorString(runtimeEngine.SetVpnStateFromHost(C.GoString(intent), C.GoString(forward), vpnCreated != 0))
}

//export ArkClashRuntimeStatus
func ArkClashRuntimeStatus() *C.char {
	return C.CString(runtimeEngine.RuntimeStatusJSON())
}

// 热切换到 path 指向的配置，profile 为目标编号。expectedProfile 传 NULL 时跳过当前编号校验，
// 传空串则要求当前无配置。成功返回 NULL，失败返回需由调用方释放的错误信息。
//
//export ArkClashReload
func ArkClashReload(path, profile, expectedProfile *C.char) *C.char {
	var expected *string
	if expectedProfile != nil {
		expected = new(C.GoString(expectedProfile))
	}
	err := runtimeEngine.Reload(C.GoString(path), C.GoString(profile), expected)
	if err == nil {
		schedulePostOpReclaim()
	}
	return errorString(err)
}

// 预下载配置文件 path 引用且本地缺失的 rule-provider。下载结束前会阻塞，只能在工作线程上调用。
// 返回的 JSON 包含下载数量，失败时还包含错误信息，由调用方负责释放。
//
//export ArkClashPrefetch
func ArkClashPrefetch(path *C.char) *C.char {
	n, err := subfetch.Prefetch(C.GoString(path), subfetchView)
	if n > 0 {
		schedulePostOpReclaim()
	}
	result := api.PrefetchResult{Downloaded: n}
	if err != nil {
		result.Error = err.Error()
	}
	data, _ := json.Marshal(result)
	return C.CString(string(data))
}

// 由内核下载订阅或处理系统已下载的正文，参数和结果分别见 subfetch.Request 和 subfetch.Result。
// 请求结束前会阻塞，只能在工作线程上调用。返回的 JSON 由调用方负责释放。
//
//export ArkClashFetch
func ArkClashFetch(requestJSON *C.char) *C.char {
	var req subfetch.Request
	result := subfetch.Result{}
	if err := json.Unmarshal([]byte(C.GoString(requestJSON)), &req); err != nil {
		result.Error = err.Error()
	} else {
		result = subfetch.Fetch(req, subfetchView)
	}
	data, _ := json.Marshal(result)
	return C.CString(string(data))
}

// 订阅和 VPN 命令回调运行在 Go 线程上，name 和 body 仅在回调期间有效。
// 异步处理须先复制这两个参数，回复时沿用原命令的 id。
//
//export ArkClashSetCommandHandler
func ArkClashSetCommandHandler(handler C.ArkClashCommandHandler) {
	if handler == nil {
		ctrl.SetCommandDispatcher(nil)
		return
	}
	ctrl.SetCommandDispatcher(func(id int64, name, body string) {
		cName := C.CString(name)
		cBody := C.CString(body)
		C.arkclashCallCommandHandler(handler, C.longlong(id), cName, cBody)
		C.free(unsafe.Pointer(cName))
		C.free(unsafe.Pointer(cBody))
	})
}

// 原请求超时或断开后丢弃迟到的回复。body 仍归调用方所有。
//
//export ArkClashReply
func ArkClashReply(id C.longlong, status C.int, body *C.char) {
	ctrl.ReplyCommand(int64(id), int(status), []byte(C.GoString(body)))
}

// VPN 进程的 ArkTS 通过此接口推送 JSON 事件，event 仍归调用方所有。
//
//export ArkClashEmit
func ArkClashEmit(event *C.char) {
	ctrl.EmitRaw([]byte(C.GoString(event)))
}

// 没有运行中的配置时返回空串，调用方仍须释放。
//
//export ArkClashRunningProfile
func ArkClashRunningProfile() *C.char {
	profile, _ := runtimeEngine.RunningProfile()
	return C.CString(profile)
}

// 返回 mihomo 内核版本，字符串由调用方负责释放。
//
//export ArkClashVersion
func ArkClashVersion() *C.char {
	return C.CString(constant.Version)
}

//export ArkClashFree
func ArkClashFree(p *C.char) {
	C.free(unsafe.Pointer(p))
}

func main() {}
