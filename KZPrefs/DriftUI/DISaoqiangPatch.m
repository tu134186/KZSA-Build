#import "DISaoqiangPatch.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

/* 3.2.32 — 按用户截图删除内置主题款式(3.2.25 之前保留的 11 个里删 8 个)。
   3.2.31 的菜单过滤没有生效, 原因: 当时用 saoqiang_switchart_theme 取按钮再取 menu,
   该属性实际不是主题按钮; 且原控制器 updateThemeLabels 可能在主线程异步刷新菜单。
   修复: 改为遍历页面视图树找到挂了 theme UIMenu 的控件, 按标题剔除主题的 UIAction,
   并在 updateThemeLabels 之后延迟再审一次, 保证菜单每次重建都被过滤。
   3.2.32.1: 按图一再追加删除 5 个主题(须佐与夜凯 / 极光 / 荧光珊瑚 / 星云 / 冥龙锁链),
   共剔除 13 个, 只保留 6 个: 鸦群与白鸽 / 彩虹云 / 写轮眼·蓝 / 写轮眼·绿 / 果冻 / 昼夜。
   仍然不改 themeNames 的数量/顺序, 保留原索引契约, 不破坏预览与已保存配置。 */

static BOOL diSQInstalled = NO;

static id diSQMsg0(id obj, SEL sel) {
    if (!obj || !sel || ![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static void diSQDispatchMain(double delay, dispatch_block_t block) {
    if (!block) return;
    if (delay <= 0) {
        if ([NSThread isMainThread]) block();
        else dispatch_async(dispatch_get_main_queue(), block);
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), block);
    }
}

/* 3.2.47: 用户要求把之前删除的素材全部加回, 不再过滤任何主题 —— 返回空数组,
   原版设置页的 19 套内置主题完整保留(与全局开关页一致)。 */
static NSArray<NSString *> *diSQRemovedThemes(void) {
    return @[];
}

/* 去掉空白, 兼容标题里的空格差异 */
static NSString *diSQNormalize(NSString *s) {
    if (![s isKindOfClass:[NSString class]]) return @"";
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    return [[s componentsSeparatedByCharactersInSet:ws] componentsJoinedByString:@""];
}

static BOOL diSQIsRemovedTheme(id nameObj) {
    NSString *name = diSQNormalize((NSString *)nameObj);
    if (name.length == 0) return NO;
    for (NSString *r in diSQRemovedThemes()) {
        if ([name rangeOfString:r].location != NSNotFound) return YES;
    }
    return NO;
}

/* 返回过滤后的 UIMenu; 若无变化返回 nil */
static UIMenu *diSQFilteredMenu(id menuObj) {
    if (![menuObj isKindOfClass:[UIMenu class]]) return nil;
    UIMenu *menu = (UIMenu *)menuObj;
    NSArray<UIMenuElement *> *children = menu.children;
    if (children.count == 0) return nil;
    NSMutableArray<UIMenuElement *> *kept = [NSMutableArray arrayWithCapacity:children.count];
    BOOL changed = NO;
    for (UIMenuElement *el in children) {
        NSString *title = nil;
        @try { title = diSQMsg0(el, @selector(title)); } @catch (NSException *e) { title = nil; }
        if (diSQIsRemovedTheme(title)) { changed = YES; continue; }
        [kept addObject:el];
    }
    if (!changed) return nil;
    UIMenu *newMenu = nil;
    @try {
        if ([UIMenu respondsToSelector:@selector(menuWithTitle:image:identifier:options:children:)]) {
            newMenu = [UIMenu menuWithTitle:menu.title image:menu.image
                                 identifier:menu.identifier options:menu.options
                                   children:kept];
        } else if ([UIMenu respondsToSelector:@selector(menuWithTitle:children:)]) {
            newMenu = [UIMenu menuWithTitle:menu.title children:kept];
        }
    } @catch (NSException *e) { newMenu = nil; }
    return newMenu;
}

/* 递归遍历视图树, 找到带主题菜单的控件并替换为过滤后的菜单 */
static void diSQFilterMenusInView(id viewObj) {
    if (![viewObj isKindOfClass:[UIView class]]) return;
    UIView *view = (UIView *)viewObj;
    @try {
        if ([view respondsToSelector:@selector(menu)] && [view respondsToSelector:@selector(setMenu:)]) {
            id m = diSQMsg0(view, @selector(menu));
            if ([m isKindOfClass:[UIMenu class]]) {
                UIMenu *fm = diSQFilteredMenu(m);
                if (fm) {
                    SEL setSel = @selector(setMenu:);
                    ((void (*)(id, SEL, id))objc_msgSend)(view, setSel, fm);
                }
            }
        }
    } @catch (NSException *e) { }
    NSArray<UIView *> *subs = view.subviews;
    for (UIView *sub in subs) {
        diSQFilterMenusInView(sub);
    }
}

/* 对控制器当前视图外的 window/nav 也做一次(防止控件不在 self.view 内) */
static void diSQFilterForController(id vcObj) {
    if (![vcObj isKindOfClass:[UIViewController class]]) return;
    UIViewController *vc = (UIViewController *)vcObj;
    @try { diSQFilterMenusInView(vc.view); } @catch (NSException *e) { }
    @try {
        UIView *navView = vc.navigationController.view;
        if (navView) diSQFilterMenusInView(navView);
    } @catch (NSException *e) { }
}

@implementation DISaoqiangPatch

/* 删语言按钮 + 浅色背景 + 过滤主题菜单 (在 push 之后由 DI 页面直接调用, 不 hook 生命周期) */
+ (void)applyAppearance:(id)vcObj {
    if (![vcObj isKindOfClass:[UIViewController class]]) return;
    UIViewController *vc = (UIViewController *)vcObj;
    @try {
        vc.navigationItem.rightBarButtonItem = nil;
        SEL viewIfLoadedSel = NSSelectorFromString(@"viewIfLoaded");
        if ([vc respondsToSelector:viewIfLoadedSel]) {
            id v = diSQMsg0(vc, viewIfLoadedSel);
            if ([v isKindOfClass:[UIView class]]) {
                [(UIView *)v setBackgroundColor:[UIColor systemGroupedBackgroundColor]];
            }
        }
        if ([vc respondsToSelector:@selector(tableView)]) {
            id tvObj = diSQMsg0(vc, @selector(tableView));
            if ([tvObj isKindOfClass:[UITableView class]]) {
                UITableView *tv = (UITableView *)tvObj;
                tv.backgroundColor = [UIColor systemGroupedBackgroundColor];
                tv.separatorColor = [UIColor separatorColor];
            }
        }
    } @catch (NSException *e) { /* 外观微调失败不影响原页面 */ }
    diSQFilterForController(vc);
}

+ (void)installIfNeeded {
    if (diSQInstalled) return;
    Class cls = NSClassFromString(@"SaoqiangSwitchArtRootListController");
    if (!cls) return;

    /* 1) 主题标签/菜单刷新后, 延迟过滤菜单 (原方法可能在主线程异步刷新) */
    SEL utlSel = NSSelectorFromString(@"saoqiang_switchart_updateThemeLabels");
    Method utl = class_getInstanceMethod(cls, utlSel);
    if (utl) {
        IMP origIMP = method_getImplementation(utl);
        IMP newIMP = imp_implementationWithBlock(^void(id self) {
            @try {
                ((void (*)(id, SEL))origIMP)(self, utlSel);
            } @catch (NSException *e) { }
            /* 立即一次 + 延迟一次, 覆盖异步重建菜单的情况 */
            diSQFilterForController(self);
            __weak id weakSelf = self;
            diSQDispatchMain(0.05, ^{
                id s = weakSelf;
                if (s) diSQFilterForController(s);
            });
            diSQDispatchMain(0.25, ^{
                id s = weakSelf;
                if (s) diSQFilterForController(s);
            });
        });
        method_setImplementation(utl, newIMP);
    }

    /* 2) 主题切换后也会重建菜单, 再兜底过滤一次 */
    SEL tcSel = NSSelectorFromString(@"saoqiang_switchart_themeChanged:");
    Method tcM = class_getInstanceMethod(cls, tcSel);
    if (tcM) {
        IMP origIMP = method_getImplementation(tcM);
        IMP newIMP = imp_implementationWithBlock(^void(id self, long idx) {
            @try {
                ((void (*)(id, SEL, long))origIMP)(self, tcSel, idx);
            } @catch (NSException *e) { }
            __weak id weakSelf = self;
            diSQDispatchMain(0.05, ^{
                id s = weakSelf;
                if (s) diSQFilterForController(s);
            });
        });
        method_setImplementation(tcM, newIMP);
    }

    /* 3) 原控制器若重建右上角语言按钮, 立即清掉 */
    SEL langSel = NSSelectorFromString(@"saoqiang_switchart_updateLanguageMenu");
    Method langM = class_getInstanceMethod(cls, langSel);
    if (langM) {
        IMP origIMP = method_getImplementation(langM);
        IMP newIMP = imp_implementationWithBlock(^void(id self) {
            @try {
                ((void (*)(id, SEL))origIMP)(self, langSel);
            } @catch (NSException *e) { }
            @try {
                if ([self isKindOfClass:[UIViewController class]]) {
                    ((UIViewController *)self).navigationItem.rightBarButtonItem = nil;
                }
            } @catch (NSException *e) { }
        });
        method_setImplementation(langM, newIMP);
    }

    diSQInstalled = YES;
}

@end
