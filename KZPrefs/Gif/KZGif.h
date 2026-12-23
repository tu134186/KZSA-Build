#import <UIKit/UIKit.h>

// GIF 拆帧独立模块（2.0.27）：只用 ImageIO/UIKit，不依赖设置面板其它代码。
// 正常返回最多 maxFrames 帧 UIImage；不是 GIF 或读不出时返回空数组。
// 注意 KZPrefs 内调用方是 .mm（ObjC++）编译，必须 extern "C" 统一符号名。
#ifdef __cplusplus
extern "C" {
#endif
NSArray<UIImage *> *KZGifImagesFromData(NSData *data, NSUInteger maxFrames);
#ifdef __cplusplus
}
#endif
