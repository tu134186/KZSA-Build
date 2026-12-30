// KZPillHide.xm —— 隐藏药丸黑底
// 按漂流岛 Tweak.mm:8556-9245（rascalblackpill 0.1 移植）的「只改渲染状态 + 记账还原」
// 思路做模块化适配重写：仅隐藏明确的 _SBGainMapView / 黑底 platter，展开态立即还原，
// 不移除系统视图、不写 frame；视图 tag 基准 KZ_MOD_TAG_BASE + 3 (0x4B73)。
#import "../../Common/KZTweakCommon.h"
#import "KZPillHideAPI.h"

static char kKZPillHideOrigHiddenKey;
static NSHashTable<UIView *> *gKZPillHidden = nil;

static BOOL kzPHIsExpanded(UIView *v) {
    CGRect b = v.bounds;
    return b.size.width > 230 || b.size.height > 60;
}

static BOOL kzPHIsGainView(UIView *v) {
    NSString *cn = NSStringFromClass(v.class);
    if ([cn containsString:@"GainMap"] || [cn containsString:@"BlackPill"]) return YES;
    if (v.backgroundColor && CGColorEqualToColor(v.backgroundColor.CGColor, UIColor.blackColor.CGColor)
        && v.bounds.size.width <= 60 && v.bounds.size.height <= 60) return YES;
    return NO;
}

static BOOL kzPHIsPlatter(UIView *v) {
    NSString *cn = NSStringFromClass(v.class);
    return [cn containsString:@"MTMaterialView"] || [cn containsString:@"Platter"];
}

static void kzPHHideOne(UIView *v) {
    if (!v || v.hidden) return;
    NSNumber *orig = objc_getAssociatedObject(v, &kKZPillHideOrigHiddenKey);
    if (!orig) {
        objc_setAssociatedObject(v, &kKZPillHideOrigHiddenKey, @(v.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!gKZPillHidden) gKZPillHidden = [NSHashTable weakObjectsHashTable];
        [gKZPillHidden addObject:v];
        v.tag = KZ_MOD_TAG_BASE + 3;
    }
    v.hidden = YES;
}

static void kzPHUnhideOne(UIView *v) {
    NSNumber *orig = objc_getAssociatedObject(v, &kKZPillHideOrigHiddenKey);
    if (!orig) return;
    v.hidden = [orig boolValue];
    objc_setAssociatedObject(v, &kKZPillHideOrigHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (gKZPillHidden) [gKZPillHidden removeObject:v];
}

void KZPillHideRestoreAll(void) {
    for (UIView *v in [gKZPillHidden allObjects]) kzPHUnhideOne(v);
}

static void kzPHWalk(UIView *root) {
    if (!root) return;
    for (UIView *sub in root.subviews) {
        if (kzPHIsGainView(sub) || kzPHIsPlatter(sub)) kzPHHideOne(sub);
        kzPHWalk(sub);
    }
}

void KZPillHideApplyContainer(UIView *container) {
    if (!container || !KZPillHideEnabled() || kzPHIsExpanded(container)) {
        KZPillHideRestoreAll();
        return;
    }
    // 只处理容器内部与其直接父层中的 GainMap，避免误伤控制中心/其它窗口
    UIView *parent = container.superview;
    if (parent) {
        for (UIView *sib in parent.subviews) {
            if (sib != container && kzPHIsGainView(sib)) kzPHHideOne(sib);
        }
    }
    kzPHWalk(container);
}
