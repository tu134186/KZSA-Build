#import <Foundation/Foundation.h>

// 纯 Foundation + zlib 的 zip 读取（从 KZPrefs.mm 抽出来的独立模块，可单独编译测试）。
//
// 成功：返回 @[ @{@"name": NSString, @"data": NSData} ]（跳过目录 / __MACOSX / ._ / .DS_Store，
// 按 zip 里的原始顺序）。正常 zip 的行为与旧实现 KZUnzipData 完全一致。
// 读不出（不是 zip / 加密 / zip64 / 分卷 / 内容校验不通过）：返回空数组，并在 outError 写入中文原因。
NSArray<NSDictionary *> *KZUnzipDataWithError(NSData *data, NSString **outError);

// 兼容旧调用：出错时返回空数组（不给原因）。
NSArray<NSDictionary *> *KZUnzipData(NSData *data);
