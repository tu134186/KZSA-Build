#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/* 3.2.30/3.2.31: 骚强动态开关设置页定制补丁
   在 SaoqiangSwitchArtPrefs.bundle 被 dlopen、SaoqiangSwitchArtRootListController
   类可用之后调用 installIfNeeded，对原控制器做一次性处理:
     - 主题菜单生成后剔除 10 个被删除的主题 (保留 9 个, 不改数组索引契约)
     - 删除右上角「语言」按钮 (只保留中文)
     - 页面浅色背景 (由 applyAppearance: 在 push 后调用)
     - 标题「骚强动态开关」改名由 zh-Hans.lproj 本地化覆盖处理
*/
@interface DISaoqiangPatch : NSObject
+ (void)installIfNeeded;
+ (void)applyAppearance:(id)vc;
@end

NS_ASSUME_NONNULL_END
