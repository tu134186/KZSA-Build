/* Recording-only trailing slot. Never infer a right position from screen size.
 * Vendor registers leading/minimal but NOT trailing (arm64 46c0..47d4).
 * Runtime evidence gate: exact recording identifier + trailingView getter +
 * countdown class or a visible 1/2/3 UILabel within that returned subtree.
 * Unproven native layouts are diagnostic-only. Original vendor stays intact. */
@interface DIRecTrailingSlot366 : NSObject
@property(nonatomic, weak) id element;
@property(nonatomic, weak) UIView *nativeView;
@property(nonatomic, weak) UIView *leadingView;
@property(nonatomic, weak) UIView *host;
@property(nonatomic, strong) UIImageView *overlay;
@property(nonatomic) CGRect baseBounds;
@property(nonatomic) CGPoint baseCenter;
@property(nonatomic) BOOL hiddenBefore;
@property(nonatomic) BOOL replacing;
@property(nonatomic) BOOL proven;
@end
@implementation DIRecTrailingSlot366
- (void)dealloc {
    BOOL restore = _replacing; _replacing = NO;
    if (restore) _nativeView.hidden = _hiddenBefore;
    [_overlay stopAnimating]; [_overlay removeFromSuperview];
}
@end
static NSHashTable<DIRecTrailingSlot366 *> *DIRecTrailingSlots;
static char DIRecTrailingKey, DIRecNativeSlotKey;
static BOOL DIRecTrailingBusy;
static BOOL DIRecIsRecordingElement(id element) {
    SEL sel = NSSelectorFromString(@"elementIdentifier");
    if (![element respondsToSelector:sel]) return NO;
    id identifier = ((id (*)(id, SEL))objc_msgSend)(element, sel);
    return [identifier isKindOfClass:NSString.class] &&
        ([identifier isEqualToString:@"systemApertureElementIdentifierScreenRecording"] ||
         [identifier rangeOfString:@"ScreenReplayRecording" options:NSCaseInsensitiveSearch].location != NSNotFound);
}
static BOOL DIRecCountdownEvidence(UIView *view, NSUInteger depth) {
    if (!view || depth > 4) return NO;
    NSString *name = NSStringFromClass(view.class).lowercaseString;
    if ([name containsString:@"countdown"]) return YES;
    if ([view isKindOfClass:UILabel.class]) {
        NSString *s = ((UILabel *)view).text;
        if ([@[@"1", @"2", @"3"] containsObject:s]) return YES;
    }
    for (UIView *child in view.subviews)
        if (DIRecCountdownEvidence(child, depth + 1)) return YES;
    return NO;
}
static void (*DIRecOrigHidden366)(UIView *, SEL, BOOL);
static void DIRecHidden366(UIView *view, SEL cmd, BOOL hidden) {
    DIRecTrailingSlot366 *slot = objc_getAssociatedObject(view, &DIRecNativeSlotKey);
    if (slot.replacing && DIRecOn && DIRecImage) {
        slot.hiddenBefore = hidden; /* preserve latest system request for restore */
        DIRecOrigHidden366(view, cmd, YES);
        return;
    }
    DIRecOrigHidden366(view, cmd, hidden);
}
static void DIRecTrailingRestore(DIRecTrailingSlot366 *slot) {
    if (slot.replacing && slot.nativeView)
        DIRecOrigHidden366(slot.nativeView, @selector(setHidden:), slot.hiddenBefore);
    slot.replacing = NO;
    [slot.overlay stopAnimating];
    [slot.overlay removeFromSuperview];
    slot.overlay = nil;
}
static void DIRecTrailingHeartbeat(UIImageView *view) {
    NSString *key = @"com.wkk.recordeyex.heartbeat";
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:DIRecVendor];
    if (![prefs[@"heartbeatEnabled"] boolValue]) {
        [view.layer removeAnimationForKey:key]; view.layer.opacity = 1; return;
    }
    double speed = [prefs[@"heartbeatSpeed"] respondsToSelector:@selector(doubleValue)] ? [prefs[@"heartbeatSpeed"] doubleValue] : 1;
    if (!isfinite(speed)) speed = 1;
    double duration = 1 / fmax(.1, fmin(3, speed));
    CAAnimation *existing = [view.layer animationForKey:key];
    if (existing && fabs(existing.duration - duration) < .0001) return;
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    animation.values = @[@1, @.18, @1, @.35, @1];
    animation.keyTimes = @[@0, @.18, @.36, @.68, @1];
    animation.duration = duration; animation.repeatCount = HUGE_VALF;
    [view.layer addAnimation:animation forKey:key];
}
static void DIRecTrailingRefresh(void) {
    if (DIRecTrailingBusy) return;
    DIRecTrailingBusy = YES;
    for (DIRecTrailingSlot366 *slot in DIRecTrailingSlots.allObjects) {
        UIView *native = slot.nativeView;
        UIView *leading = slot.leadingView;
        /* The native leading recording view must remain in this live host.
         * If the countdown disappears we keep the last PROVEN geometry only;
         * if the recording anchor disappears, remove our overlay immediately. */
        if (!slot.proven && native.superview && leading && native != leading &&
            ![leading isDescendantOfView:native] &&
            (leading == native.superview || [leading isDescendantOfView:native.superview]) &&
            DIRecCountdownEvidence(native, 0)) {
            slot.proven = YES; slot.host = native.superview;
            slot.baseBounds = native.bounds; slot.baseCenter = native.center;
        }
        UIView *host = slot.host;
        BOOL anchor = host && host.window && leading &&
            (leading == host || [leading isDescendantOfView:host]);
        for (UIView *visible = leading; anchor && visible; visible = visible.superview) {
            if (visible.hidden || visible.alpha < .01) anchor = NO;
        }
        if (!DIRecOn || !DIRecImage || !slot.proven || !DIRecIsRecordingElement(slot.element) || !anchor) {
            DIRecTrailingRestore(slot); continue;
        }
        if (native.superview == host && native.bounds.size.width > 0 && native.bounds.size.height > 0) {
            slot.baseBounds = native.bounds; slot.baseCenter = native.center;
        }
        if (!slot.overlay) {
            UIImageView *overlay = [[UIImageView alloc] initWithFrame:CGRectZero];
            overlay.userInteractionEnabled = NO; overlay.contentMode = UIViewContentModeScaleAspectFit;
            overlay.clipsToBounds = NO;
            slot.overlay = overlay;
            [host addSubview:overlay];
            NSLog(@"[录屏帧366] trailing replacement active native=%@ host=%@ bounds=%@ center=%@", NSStringFromClass(native.class), NSStringFromClass(host.class), NSStringFromCGRect(slot.baseBounds), NSStringFromCGPoint(slot.baseCenter));
        }
        if (native && !slot.replacing) {
            slot.hiddenBefore = native.hidden; slot.replacing = YES;
            DIRecOrigHidden366(native, @selector(setHidden:), YES);
        }
        /* Same parent and native center: no guessed left/right coordinate.
         * The vendor's material base size is 20pt. Shared controls apply once. */
        UIImageView *overlay = slot.overlay;
        if (!DIRecTagged(overlay)) DIRecSetImage(overlay, @selector(setImage:), DIRecImage);
        NSValue *base = [NSValue valueWithCGRect:CGRectMake(0, 0, 20, 20)];
        objc_setAssociatedObject(overlay, &DIRecBaseBounds, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(overlay, &DIRecBaseCenter, [NSValue valueWithCGPoint:slot.baseCenter], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DIRecGeometry(overlay);
        DIRecTrailingHeartbeat(overlay);
    }
    DIRecTrailingBusy = NO;
}
static void DIRecObserveLeading366(id element, UIView *view) {
    if (![view isKindOfClass:UIView.class] || !DIRecIsRecordingElement(element)) return;
    DIRecTrailingSlot366 *slot = objc_getAssociatedObject(element, &DIRecTrailingKey);
    if (!slot) {
        slot = [DIRecTrailingSlot366 new]; slot.element = element;
        objc_setAssociatedObject(element, &DIRecTrailingKey, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DIRecTrailingSlots addObject:slot];
    }
    slot.leadingView = view;
}
static id DIRecObserveTrailing366(id element, id result) {
    if (!DIRecIsRecordingElement(element) || ![result isKindOfClass:UIView.class]) return result;
    UIView *native = result;
    DIRecTrailingSlot366 *slot = objc_getAssociatedObject(element, &DIRecTrailingKey);
    if (!slot) {
        slot = [DIRecTrailingSlot366 new]; slot.element = element;
        objc_setAssociatedObject(element, &DIRecTrailingKey, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DIRecTrailingSlots addObject:slot];
    }
    if (slot.nativeView != native) {
        DIRecTrailingRestore(slot);
        if (slot.nativeView) objc_setAssociatedObject(slot.nativeView, &DIRecNativeSlotKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        slot.nativeView = native; slot.proven = NO; slot.host = nil;
        objc_setAssociatedObject(native, &DIRecNativeSlotKey, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    static NSUInteger diagnostics;
    if (diagnostics < 12) {
        ++diagnostics;
        NSMutableArray *children = [NSMutableArray array];
        for (UIView *v in native.subviews) if (children.count < 8) [children addObject:NSStringFromClass(v.class)];
        NSLog(@"[录屏帧366] recording trailing=%@ parent=%@ bounds=%@ countdownEvidence=%d children=%@", NSStringFromClass(native.class), NSStringFromClass(native.superview.class), NSStringFromCGRect(native.bounds), DIRecCountdownEvidence(native, 0), children);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (native != slot.nativeView) return;
        UIView *host = native.superview;
        UIView *leading = slot.leadingView;
        if (host && leading && native != leading && ![leading isDescendantOfView:native] &&
            (leading == host || [leading isDescendantOfView:host]) && DIRecCountdownEvidence(native, 0)) {
            slot.proven = YES; slot.host = host;
            slot.baseBounds = native.bounds; slot.baseCenter = native.center;
        }
        DIRecTrailingRefresh();
    });
    return result;
}
static id (*DIRecOrigPillLeading366)(id, SEL), (*DIRecOrigSceneLeading366)(id, SEL);
static id (*DIRecOrigPillTrailing366)(id, SEL), (*DIRecOrigSceneTrailing366)(id, SEL);
static id DIRecPillLeading366(id self, SEL cmd) { id v = DIRecOrigPillLeading366(self, cmd); DIRecObserveLeading366(self, v); return v; }
static id DIRecSceneLeading366(id self, SEL cmd) { id v = DIRecOrigSceneLeading366(self, cmd); DIRecObserveLeading366(self, v); return v; }
static id DIRecPillTrailing366(id self, SEL cmd) { return DIRecObserveTrailing366(self, DIRecOrigPillTrailing366(self, cmd)); }
static id DIRecSceneTrailing366(id self, SEL cmd) { return DIRecObserveTrailing366(self, DIRecOrigSceneTrailing366(self, cmd)); }
static void (*DIRecOrigElementLayout366)(UIView *, SEL), (*DIRecOrigAccessoryLayout366)(UIView *, SEL);
static void DIRecElementLayout366(UIView *self, SEL cmd) { DIRecOrigElementLayout366(self, cmd); DIRecTrailingRefresh(); }
static void DIRecAccessoryLayout366(UIView *self, SEL cmd) { DIRecOrigAccessoryLayout366(self, cmd); DIRecTrailingRefresh(); }
static BOOL DIRecObjectGetter366(Class cls, SEL sel) {
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char type[16] = {}; method_getReturnType(method, type, sizeof(type));
    return type[0] == '@';
}
static void DIRecInstallTrailing366(void) {
    DIRecTrailingSlots = [NSHashTable weakObjectsHashTable];
    Class pill = NSClassFromString(@"SBSystemApertureStatusBarPillElement");
    Class scene = NSClassFromString(@"SBSystemApertureSceneElement");
    SEL leading = NSSelectorFromString(@"leadingView"), trailing = NSSelectorFromString(@"trailingView");
    if (DIRecObjectGetter366(pill, leading)) MSHookMessageEx(pill, leading, (IMP)DIRecPillLeading366, (IMP *)&DIRecOrigPillLeading366);
    if (DIRecObjectGetter366(scene, leading)) MSHookMessageEx(scene, leading, (IMP)DIRecSceneLeading366, (IMP *)&DIRecOrigSceneLeading366);
    if (DIRecObjectGetter366(pill, trailing)) MSHookMessageEx(pill, trailing, (IMP)DIRecPillTrailing366, (IMP *)&DIRecOrigPillTrailing366);
    if (DIRecObjectGetter366(scene, trailing)) MSHookMessageEx(scene, trailing, (IMP)DIRecSceneTrailing366, (IMP *)&DIRecOrigSceneTrailing366);
    MSHookMessageEx(UIView.class, @selector(setHidden:), (IMP)DIRecHidden366, (IMP *)&DIRecOrigHidden366);
    Class element = NSClassFromString(@"SAUIElementView"), accessory = NSClassFromString(@"SBSystemApertureSceneElementAccessoryView");
    if (element && class_getInstanceMethod(element, @selector(layoutSubviews))) MSHookMessageEx(element, @selector(layoutSubviews), (IMP)DIRecElementLayout366, (IMP *)&DIRecOrigElementLayout366);
    if (accessory && class_getInstanceMethod(accessory, @selector(layoutSubviews))) MSHookMessageEx(accessory, @selector(layoutSubviews), (IMP)DIRecAccessoryLayout366, (IMP *)&DIRecOrigAccessoryLayout366);
    /* Countdown removal does not necessarily trigger another getter/layout.
     * Refresh only registered recording slots; native anchor visibility gates it. */
    static dispatch_source_t lifecycle;
    lifecycle = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(lifecycle, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), NSEC_PER_SEC / 4, NSEC_PER_SEC / 20);
    dispatch_source_set_event_handler(lifecycle, ^{ DIRecTrailingRefresh(); });
    dispatch_resume(lifecycle);
    NSLog(@"[录屏帧366] trailing hooks pill=%d scene=%d; unproven slots remain native", DIRecOrigPillTrailing366 != NULL, DIRecOrigSceneTrailing366 != NULL);
}
