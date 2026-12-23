#import <Foundation/Foundation.h>

// 纯 Foundation + zlib 的 zip 读取（从 KZPrefs.mm 抽出来的独立模块，可单独编译测试）。
//
// 成功：返回 @[ @{@"name": NSString, @"data": NSData} ]（跳过目录 / __MACOSX / ._ / .DS_Store，
// 按 zip 里的原始顺序）。正常 zip 的行为与旧实现 KZUnzipData 完全一致。
// 读不出（不是 zip / 加密 / zip64 / 分卷 / 内容校验不通过）：返回空数组，并在 outError 写入中文原因。
// 注意：KZPrefs.mm 是 ObjC++ 编译（.mm），KZZip.m 是 ObjC 编译（.m）——
// 必须用 extern "C" 让两边符号名一致，否则运行时 dlopen 找不到符号（2.0.20 的设置页崩溃就是这个）。
#ifdef __cplusplus
extern "C" {
#endif
NSArray<NSDictionary *> *KZUnzipDataWithError(NSData *data, NSString **outError);
NSArray<NSDictionary *> *KZUnzipData(NSData *data);
#ifdef __cplusplus
}
#endif
