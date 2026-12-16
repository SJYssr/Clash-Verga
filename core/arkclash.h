// Clash Verga 的 VPN 扩展通过此接口调用 libclash.so。声明与 core/cmd/clash/lib.go 同步。
// 所有非 NULL 的字符串返回值（含错误、空串和 JSON）均由调用方通过本头文件末尾的释放函数回收。
#ifndef ARKCLASH_CORE_H
#define ARKCLASH_CORE_H

#ifdef __cplusplus
extern "C" {
#endif

// 以 JSON 对象传入启动选项。启动成功返回 NULL，失败返回错误信息。
char *ArkClashStart(char *optionsJSON);
char *ArkClashStop(void);
// 工作线程执行全堆 GC 并归还闲置页，执行过回收返回 1。
int ArkClashReclaimMemory(void);
// 挂接、分离 TUN 和更新 VPN 状态成功时均返回 NULL，状态查询则始终返回 JSON。
char *ArkClashAttachTun(int fd, char *optionsJSON, char *bootId, char *profile,
                       unsigned long long configRevision);
char *ArkClashDetachTun(void);
char *ArkClashUpdateVpnState(char *intent, char *forward, int vpnCreated);
char *ArkClashRuntimeStatus(void);
// path/profile 为空时清空已断开的配置。expectedProfile 为 NULL 表示不检查，
// 空串表示只接受空内核。切换成功返回 NULL，失败返回错误信息。
char *ArkClashReload(char *path, char *profile, char *expectedProfile);
// 预下载配置文件 path 引用且本地缺失的 rule-provider，减少首次切换时的等待。
// 仅限工作线程调用。返回的 JSON 包含下载数量 downloaded，失败时还包含错误信息 error。
char *ArkClashPrefetch(char *path);
// 经内核下载，参数和结果都是 JSON（core/internal/subfetch 的 Request、Result）。
// 请求结束前会阻塞，只能在工作线程上调用。
char *ArkClashFetch(char *requestJSON);

// 命令回调：Go 收到经 controller 鉴权的 profiles/vpn POST 后调用。
// name 带 profiles/ 或 vpn/ 前缀，name 和 body 仅在回调期间有效。回复时须沿用原命令的 id。
typedef void (*ArkClashCommandHandler)(long long id, const char *name,
                                       const char *body);
void ArkClashSetCommandHandler(ArkClashCommandHandler handler);
// status 是 HTTP 状态码，body 是 JSON；body 的所有权留在调用方。
void ArkClashReply(long long id, int status, char *body);
// 向界面订阅的控制器事件流（子路由 /events）推送 JSON 对象，输入仍归调用方所有。
void ArkClashEmit(char *eventJSON);
// 没有运行中的配置时返回空串。
char *ArkClashRunningProfile(void);
// 返回 mihomo 的版本号，与应用版本号无关。
char *ArkClashVersion(void);
void ArkClashFree(char *p);

#ifdef __cplusplus
}
#endif

#endif
