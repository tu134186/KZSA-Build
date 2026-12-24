#import <Foundation/Foundation.h>

// 设置面板 · 诊断数据（2.0.26.11 从 Common/KZPrefsState.mm 挪到 Diag 模块）
// 读运行期写到 com.minis.kzprobe 的 ver / dump / cvlog / caught / lastRec，
// 组装成摘要文本与最近日志文本；依赖 Common（KZPrefsCommon.h）的偏好与素材辅助函数。
NSString *KZDiagValue(NSString *key);
NSString *KZDiagSummaryText(void);
NSString *KZDiagLogText(void);
void KZDiagClearLogs(void);
