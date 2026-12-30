#include <limits.h>
/* 3.1.67 native recording right-slot adapter. Include AFTER Right367.
 * Evidence / README (kept here: this task creates ONLY this source file):
 * arm64 reference adds trailingAnimationView/setTrailingAnimationView: at
 * e36c..e3d0; these are NOT stock properties. 285c8..28690 compares the
 * identifier, allocates transformType=1, assigns its custom property AND adds
 * a subview. Added layout IMP29334 reads elementView.trailingTransformView,
 * hides it (296fc..29720, 2a478..2a49c), and centers the custom right container
 * on that native view (29958..299a0, 29e28..29e70). Container size at 7ed90 is
 * 36.3pt; inner asset sizing belongs to Right367 (20pt + independent control).
 * Registration strings/CFString payloads are encrypted in the original file.
 * Same-SHA offline Unicorn output in record-island-audit/decoded-strings.json
 * and emulation-events.json reports SAUIElementView, dealloc, and
 * SBSystemApertureSceneElement; CFString85310 -> payload852a0 -> NowPlaying.
 * This is offline decoding evidence, NOT a stock runtime observation. The
 * original static bytes alone do not identify those names. No dealloc hook or
 * stock trailingAnimationView assumption is used here. v367 device log confirms
 * SAUIElementView/_SAUIProvidedViewContainerView with the exact recording ID;
 * centers106.33/18.33 and153.67/18.33 do NOT establish any layoutMode value.
 *
 * Safety / lifecycle: ONLY exact system screen-recording identifier or vendor
 * ScreenReplayRecording substring. Capture a typed trailingTransformView from
 * a UIView host with a verified current recording element relationship. Never
 * inspect labels, sizes, arbitrary subviews or screen coordinates for identity.
 * Preserve last native center through countdown removal ONLY while that host's
 * live element relationship remains verified; no UIScreen.isCaptured gate.
 * Native hidden requests are remembered while replacing and restored on end,
 * disable, identity change, detach or unavailable frames. Unresolved hosts keep
 * native UI and emit bounded diagnostics through the parent's exported logger.
 * Per-install block closures retain their own original IMP: inherited hooks
 * cannot accidentally call a subclass's original through a shared global IMP.
 * Public static entry points: DIRecInstallNative367 / DIRecNativeRefresh367.
 */
extern void DIRecordingLog367(NSString *message);
static void DIRecNativeRefresh367(void);
static void DIRecNativeInvalidate367(id object);
static char DIRecNativeOwnerKey367, DIRecNativeSlotKey367;
static BOOL DIRecNativeBusy367, DIRecNativeInstalled367;
static NSUInteger DIRecNativeLayoutDepth369;
static BOOL DIRecNativeQueued369;
static NSUInteger DIRecNativeLogCount367;
static NSMutableSet<NSString *> *DIRecNativeHookKeys367;

static void DIRecNativeLog367(NSString *message) {
    if (DIRecNativeLogCount367++ < 160) DIRecordingLog367(message);
}
static const char *DIRecNativeType367(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) ++type;
    return type;
}
static BOOL DIRecNativeTypeIs367(Method m, unsigned index, char expected) {
    if (!m) return NO;
    char type[256] = {};
    if (index == 0) method_getReturnType(m, type, sizeof(type));
    else method_getArgumentType(m, index - 1, type, sizeof(type));
    return *DIRecNativeType367(type) == expected;
}
static BOOL DIRecNativeGetter367(Class cls, SEL sel) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    return m && method_getNumberOfArguments(m) == 2 && DIRecNativeTypeIs367(m, 0, '@');
}
static id DIRecNativeGet367(id object, NSString *name) {
    if (!object) return nil;
    SEL sel = NSSelectorFromString(name);
    if (!DIRecNativeGetter367(object_getClass(object), sel)) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, sel);
}
/* Canonical selector is layoutMode on the scene element (reference IMP29334
 * stores self at +f8 and sends layoutMode there). Offline same-SHA execution:
 * 0/3 -> right alpha0 at29be0; 1 -> alpha0 at2a5f8;
 * 2 -> alpha1 at29c28. Unknown modes fail closed. Enum names are NOT claimed
 * as device observations: v367 logs contain no layoutMode values. */
static BOOL DIRecNativeInteger367(id object, NSString *name, long long *value) {
    SEL sel = NSSelectorFromString(name);
    Method m = object ? class_getInstanceMethod(object_getClass(object), sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    char type[64] = {}; method_getReturnType(m, type, sizeof(type));
    const char *t = DIRecNativeType367(type);
    if (!t || !t[0] || t[1]) return NO;
    /* Call with the ACTUAL return ABI, never cast an object/bool/float getter. */
    switch (*t) {
#define DI_REC_INT367(code, ctype) case code: *value = ((ctype (*)(id, SEL))objc_msgSend)(object, sel); return YES
        DI_REC_INT367('c', signed char); DI_REC_INT367('C', unsigned char);
        DI_REC_INT367('s', short); DI_REC_INT367('S', unsigned short);
        DI_REC_INT367('i', int); DI_REC_INT367('I', unsigned int);
        DI_REC_INT367('l', long); DI_REC_INT367('L', unsigned long);
        DI_REC_INT367('q', long long);
        case 'Q': {
            unsigned long long n = ((unsigned long long (*)(id, SEL))objc_msgSend)(object, sel);
            if (n > (unsigned long long)LLONG_MAX) return NO;
            *value = (long long)n; return YES;
        }
#undef DI_REC_INT367
        default: return NO;
    }
}
static NSString *DIRecNativeModeText367(id object, NSString *name) {
    long long value = 0;
    return DIRecNativeInteger367(object, name, &value) ? [NSString stringWithFormat:@"%lld", value] : @"unknown";
}
static BOOL DIRecNativeRecording367(id object) {
    id identifier = DIRecNativeGet367(object, @"elementIdentifier");
    return [identifier isKindOfClass:NSString.class] &&
        ([identifier isEqualToString:@"systemApertureElementIdentifierScreenRecording"] ||
         [identifier rangeOfString:@"ScreenReplayRecording" options:NSCaseInsensitiveSearch].location != NSNotFound);
}
/* Relations are named system objects, never KVC/ivar or recursive view scans. */
static id DIRecNativeElement367(id owner, NSUInteger depth) {
    if (!owner || depth > 2) return nil;
    if (DIRecNativeRecording367(owner)) return owner;
    for (NSString *name in @[@"element", @"representedElement", @"sceneElement", @"pillElement", @"contentProvider"]) {
        id next = DIRecNativeGet367(owner, name);
        if (next && next != owner) {
            id element = DIRecNativeElement367(next, depth + 1);
            if (element) return element;
        }
    }
    return nil;
}

@interface DIRecNativeSlot367 : NSObject
@property(nonatomic, weak) UIView *host;
@property(nonatomic, weak) UIView *nativeView;
@property(nonatomic, weak) id element;
@property(nonatomic, weak) id provider;
@property(nonatomic, weak) UIView *anchor;
@property(nonatomic, strong) UIImageView *overlay;
@property(nonatomic) CGPoint center;
@property(nonatomic) BOOL hasCenter;
@property(nonatomic) BOOL replacing;
@property(nonatomic) BOOL requestedHidden;
@property(nonatomic) BOOL forcingHidden;
@property(nonatomic) NSUInteger logs;
@property(nonatomic, copy) NSString *gateDiagnostic;
@end
static NSHashTable<DIRecNativeSlot367 *> *DIRecNativeSlots367;
static void DIRecNativeRestore367(DIRecNativeSlot367 *slot) {
    UIView *native = slot.nativeView;
    BOOL restore = slot.replacing;
    slot.replacing = NO;
    if (native && restore) {
        slot.forcingHidden = YES;
        native.hidden = slot.requestedHidden;
        slot.forcingHidden = NO;
    }
    if (objc_getAssociatedObject(native, &DIRecNativeSlotKey367) == slot)
        objc_setAssociatedObject(native, &DIRecNativeSlotKey367, nil, OBJC_ASSOCIATION_ASSIGN);
    if (slot.overlay) {
        DIRecRightRestore367(slot.overlay);
        [slot.overlay removeFromSuperview];
        slot.overlay = nil;
    }
}
@implementation DIRecNativeSlot367
- (void)dealloc {
    /* Associations on native are nonretaining; clear before this object dies. */
    DIRecNativeRestore367(self);
}
@end

static BOOL DIRecNativeUnder367(UIView *view, UIView *host) {
    return view && host && (view == host || [view isDescendantOfView:host]);
}
static BOOL DIRecNativeLive367(DIRecNativeSlot367 *slot) {
    UIView *host = slot.host;
    id element = slot.element;
    if (!host || !host.window || !element || !DIRecNativeRecording367(element)) return NO;
    id current = DIRecNativeElement367(host, 0);
    /* A host explicitly reused for another element must never use cached state. */
    for (NSString *name in @[@"element", @"representedElement"]) {
        id assigned = DIRecNativeGet367(host, name);
        if (assigned && !DIRecNativeElement367(assigned, 0)) return NO;
    }
    if (current) return current == element;
    for (NSString *name in @[@"elementView", @"view"]) {
        id view = DIRecNativeGet367(element, name);
        if ([view isKindOfClass:UIView.class] && (view == host || DIRecNativeUnder367(host, view))) return YES;
    }
    /* A provider is valid only while its current element AND host link agree. */
    id provider = slot.provider;
    if (provider && DIRecNativeElement367(provider, 0) == element) {
        for (NSString *name in @[@"elementView", @"view"]) {
            id view = DIRecNativeGet367(provider, name);
            if ([view isKindOfClass:UIView.class] && (view == host || DIRecNativeUnder367(host, view))) return YES;
        }
    }
    /* Getter-derived anchor must still be returned by the live element. This
     * does not depend on countdown text/native trailing contents remaining. */
    UIView *anchor = slot.anchor;
    if (DIRecNativeUnder367(anchor, host)) {
        for (NSString *name in @[@"leadingView", @"minimalView", @"detachedMinimalView", @"trailingView"]) {
            if (DIRecNativeGet367(element, name) == anchor) return YES;
        }
    }
    return NO;
}
/* Identity alone is insufficient: the same scene survives minimal/expanded
 * and saved-content transitions. Only the reference's explicit right-visible
 * mode2 can authorize this adapter. renderMode is diagnostic only: the original
 * setRenderMode: hook belongs to CAGainMapLayer, NOT this layout enum. */
static BOOL DIRecNativeContext367(DIRecNativeSlot367 *slot, NSString **reason) {
    long long mode = -1;
    if (!DIRecNativeInteger367(slot.element, @"layoutMode", &mode)) {
        if (reason) *reason = @"unknown-layoutMode"; return NO;
    }
    if (mode != 2) { if (reason) *reason = @"not-reference-right-mode2"; return NO; }
    UIView *host = slot.host;
    if (!host || !host.window) { if (reason) *reason = @"detached-host"; return NO; }
    /* No geometry heuristic: verify visibility and actual getter ownership. */
    for (UIView *view = host; view; view = view.superview) {
        if (view.hidden || view.alpha <= 0) { if (reason) *reason = @"hidden-host-chain"; return NO; }
    }
    /* 369: minimalView/leadingView getters can alias the same accessory.
     * Getter identity does NOT establish the current role. mode2 is canonical. */
    if (reason) *reason = @"stable-reference-mode2-trailing";
    return YES;
}
static void DIRecNativeGateLog367(DIRecNativeSlot367 *slot, BOOL allowed, NSString *reason) {
    NSString *state = [NSString stringWithFormat:@"allow=%d reason=%@ layoutMode=%@ hostLayoutMode=%@ renderMode=%@ hostRenderMode=%@ role=trailingTransformView anchor=%@",
        allowed, reason, DIRecNativeModeText367(slot.element, @"layoutMode"),
        DIRecNativeModeText367(slot.host, @"layoutMode"), DIRecNativeModeText367(slot.element, @"renderMode"),
        DIRecNativeModeText367(slot.host, @"renderMode"), NSStringFromClass(slot.anchor.class)];
    if ([slot.gateDiagnostic isEqualToString:state]) return;
    slot.gateDiagnostic = state;
    DIRecNativeLog367([NSString stringWithFormat:@"context gate %@ host=%@ element=%@ identifier=%@ hasCenter=%d overlay=%d", state,
        NSStringFromClass(slot.host.class), NSStringFromClass([slot.element class]),
        DIRecNativeGet367(slot.element, @"elementIdentifier"), slot.hasCenter, slot.overlay != nil]);
}
static void DIRecNativeObserve367(id provider, UIView *host, UIView *anchor);
static void DIRecNativeQueue369(void) {
    if (DIRecNativeQueued369) return;
    DIRecNativeQueued369 = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        DIRecNativeQueued369 = NO;
        DIRecNativeRefresh367();
    });
}

static void DIRecNativeRefresh367(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ DIRecNativeRefresh367(); }); return;
    }
    if (DIRecNativeBusy367 || DIRecNativeLayoutDepth369) { DIRecNativeQueue369(); return; }
    DIRecNativeBusy367 = YES;
    for (DIRecNativeSlot367 *slot in DIRecNativeSlots367.allObjects) {
        UIView *host = slot.host;
        if (!DIRecRightReady367() || !DIRecNativeLive367(slot)) {
            if (slot.overlay && slot.logs++ < 8)
                DIRecNativeLog367([NSString stringWithFormat:@"restore host=%@ live=%d ready=%d", NSStringFromClass(host.class), DIRecNativeLive367(slot), DIRecRightReady367()]);
            DIRecNativeRestore367(slot); slot.hasCenter = NO; continue;
        }
        NSString *reason = nil;
        BOOL allowed = DIRecNativeContext367(slot, &reason);
        DIRecNativeGateLog367(slot, allowed, reason);
        if (!allowed) {
            DIRecNativeRestore367(slot);
            slot.hasCenter = NO; /* never inherit a position across layout roles */
            continue;
        }
        id value = DIRecNativeGet367(host, @"trailingTransformView");
        UIView *native = [value isKindOfClass:UIView.class] ? value : nil;
        if (native && !DIRecNativeUnder367(native, host)) native = nil;
        if (native && native != slot.nativeView) {
            DIRecNativeRestore367(slot);
            slot.nativeView = native;
            slot.hasCenter = NO;
        }
        if (native && native.superview && native.bounds.size.width > 0 && native.bounds.size.height > 0) {
            CGPoint center = [host convertPoint:native.center fromView:native.superview];
            if (isfinite(center.x) && isfinite(center.y)) { slot.center = center; slot.hasCenter = YES; }
        }
        /* A vanished countdown can leave a nil/detached native transform.
         * Its last measured position is usable only in the SAME verified host. */
        if (!slot.hasCenter) {
            DIRecNativeRestore367(slot);
            if (slot.logs++ < 8) DIRecNativeLog367([NSString stringWithFormat:@"unresolved trailingTransformView host=%@ element=%@; preserve native", NSStringFromClass(host.class), NSStringFromClass([slot.element class])]);
            continue;
        }
        if (!slot.overlay) {
            slot.overlay = [[UIImageView alloc] initWithFrame:CGRectZero];
            slot.overlay.userInteractionEnabled = NO;
            slot.overlay.contentMode = UIViewContentModeScaleAspectFit;
            slot.overlay.clipsToBounds = NO;
            [host addSubview:slot.overlay];
            if (slot.logs++ < 8) DIRecNativeLog367([NSString stringWithFormat:@"slot active host=%@ native=%@ element=%@ identifier=%@ center=%@", NSStringFromClass(host.class), NSStringFromClass(slot.nativeView.class), NSStringFromClass([slot.element class]), DIRecNativeGet367(slot.element, @"elementIdentifier"), NSStringFromCGPoint(slot.center)]);
        }
        /* Never inherit a UIKit transition's animation duration for a newly
         * created overlay (initial center is zero). Position atomically AFTER
         * layout, using only the native model center in the same host space. */
        [UIView performWithoutAnimation:^{
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            DIRecRightApply367(slot.overlay);
            slot.overlay.center = CGPointMake(slot.center.x + DIRecRightX367, slot.center.y + DIRecRightY367);
            [host bringSubviewToFront:slot.overlay];
            [CATransaction commit];
        }];
        native = slot.nativeView;
        if (native && DIRecNativeUnder367(native, host)) {
            if (!slot.replacing) { slot.requestedHidden = native.hidden; slot.replacing = YES; }
            objc_setAssociatedObject(native, &DIRecNativeSlotKey367, slot, OBJC_ASSOCIATION_ASSIGN);
            slot.forcingHidden = YES; native.hidden = YES; slot.forcingHidden = NO;
        }
    }
    DIRecNativeBusy367 = NO;
}

static void DIRecNativeObserve367(id provider, UIView *host, UIView *anchor) {
    if (![host isKindOfClass:UIView.class] || !DIRecNativeGetter367(host.class, NSSelectorFromString(@"trailingTransformView"))) return;
    id element = DIRecNativeElement367(provider, 0) ?: DIRecNativeElement367(host, 0);
    if (!element) {
        static NSUInteger unresolved;
        if (unresolved++ < 12) {
            NSMutableArray *relations = [NSMutableArray array];
            for (NSString *name in @[@"element", @"representedElement", @"sceneElement", @"pillElement", @"contentProvider"]) {
                id related = DIRecNativeGet367(host, name);
                if (related) [relations addObject:[NSString stringWithFormat:@"%@:%@ identifier=%@", name, NSStringFromClass([related class]), DIRecNativeGet367(related, @"elementIdentifier")]];
            }
            DIRecNativeLog367([NSString stringWithFormat:@"unresolved host=%@ provider=%@ hostIdentifier=%@ relations=%@; preserve native", NSStringFromClass(host.class), NSStringFromClass([provider class]), DIRecNativeGet367(host, @"elementIdentifier"), relations]);
        }
        return;
    }
    DIRecNativeSlot367 *slot = objc_getAssociatedObject(host, &DIRecNativeOwnerKey367);
    if (!slot) {
        slot = [DIRecNativeSlot367 new]; slot.host = host;
        objc_setAssociatedObject(host, &DIRecNativeOwnerKey367, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DIRecNativeSlots367 addObject:slot];
    }
    if (slot.element != element) {
        DIRecNativeRestore367(slot); slot.nativeView = nil;
        slot.hasCenter = NO; slot.anchor = nil;
    }
    slot.element = element;
    if (provider != host) slot.provider = provider;
    if (anchor && DIRecNativeUnder367(anchor, host)) slot.anchor = anchor;
    DIRecNativeQueue369();
}
static void DIRecNativeObserveView367(id element, id result, BOOL isHost) {
    if (!DIRecNativeRecording367(element) || ![result isKindOfClass:UIView.class]) return;
    UIView *view = result;
    UIView *host = view;
    for (NSUInteger depth = 0; host && depth < 10; ++depth, host = host.superview) {
        if (DIRecNativeGetter367(host.class, NSSelectorFromString(@"trailingTransformView"))) {
            DIRecNativeObserve367(element, host, isHost ? nil : view); return;
        }
    }
    static NSUInteger misses;
    if (misses++ < 12) DIRecNativeLog367([NSString stringWithFormat:@"recording getter view=%@ parent=%@ identifier=%@; no typed native host yet", NSStringFromClass(view.class), NSStringFromClass(view.superview.class), DIRecNativeGet367(element, @"elementIdentifier")]);
}

/* Every installation owns its own original IMP, including inherited methods.
 * Parent/subclass wrappers may both run, but neither indexes originals using
 * object_getClass(self), which would recurse when a superclass wrapper runs. */
static BOOL DIRecNativeBeginHook367(Class cls, SEL sel) {
    NSString *key = [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), NSStringFromSelector(sel)];
    if ([DIRecNativeHookKeys367 containsObject:key]) return NO;
    [DIRecNativeHookKeys367 addObject:key]; return YES;
}
static void DIRecNativeHookGetter367(Class cls, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!DIRecNativeGetter367(cls, sel) || !DIRecNativeBeginHook367(cls, sel)) return;
    __block IMP original = NULL;
    BOOL isHost = [@[@"elementView", @"view"] containsObject:name];
    IMP replacement = imp_implementationWithBlock(^id(id object) {
        id value = ((id (*)(id, SEL))original)(object, sel);
        if (!DIRecNativeBusy367 && [NSThread isMainThread]) {
            DIRecNativeObserveView367(object, value, isHost);
        }
        return value;
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
static void DIRecNativeHookLayout367(Class cls, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 2 || !DIRecNativeTypeIs367(m, 0, 'v') || !DIRecNativeBeginHook367(cls, sel)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIView *object) {
        BOOL main = [NSThread isMainThread];
        if (main) ++DIRecNativeLayoutDepth369;
        ((void (*)(id, SEL))original)(object, sel);
        if (main) --DIRecNativeLayoutDepth369;
        if (DIRecNativeBusy367 || !main) return;
        DIRecNativeObserve367(object, object, nil);
        DIRecNativeQueue369();
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
static void DIRecNativeHookObject367(Class cls, NSString *name, BOOL layoutArgument) {
    SEL sel = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 3 || !DIRecNativeTypeIs367(m, 0, 'v') || !DIRecNativeTypeIs367(m, 3, '@') || !DIRecNativeBeginHook367(cls, sel)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id object, id argument) {
        ((void (*)(id, SEL, id))original)(object, sel, argument);
        if (DIRecNativeBusy367 || ![NSThread isMainThread]) return;
        if (layoutArgument && [argument isKindOfClass:UIView.class]) DIRecNativeObserve367(object, argument, nil);
        else if ([object isKindOfClass:UIView.class]) DIRecNativeObserve367(object, object, nil);
        DIRecNativeQueue369();
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
static void DIRecNativeHookTransition367(Class cls) {
    SEL sel = NSSelectorFromString(@"contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 5 || !DIRecNativeTypeIs367(m, 0, 'v') || !DIRecNativeTypeIs367(m, 4, '@') || !DIRecNativeTypeIs367(m, 5, '@')) return;
    char type[256] = {}; method_getArgumentType(m, 2, type, sizeof(type));
    if (strcmp(DIRecNativeType367(type), @encode(CGSize)) != 0 || !DIRecNativeBeginHook367(cls, sel)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id object, CGSize size, id container, id coordinator) {
        /* A size transition in the SAME mode2 must not destroy the layer.
         * Actual mode exit is synchronously handled by setLayoutMode below. */
        BOOL main = [NSThread isMainThread];
        if (main) ++DIRecNativeLayoutDepth369;
        ((void (*)(id, SEL, CGSize, id, id))original)(object, sel, size, container, coordinator);
        if (main) --DIRecNativeLayoutDepth369;
        if (DIRecNativeBusy367 || ![NSThread isMainThread]) return;
        if ([container isKindOfClass:UIView.class]) DIRecNativeObserve367(object, container, nil);
        for (NSString *name in @[@"elementView", @"view"]) {
            id view = DIRecNativeGet367(object, name);
            if ([view isKindOfClass:UIView.class]) DIRecNativeObserve367(object, view, nil);
        }
        DIRecNativeQueue369();
    });
    MSHookMessageEx(cls, sel, replacement, &original);
}
/* Remove BEFORE a mode setter/transition mutates the scene, so a cached
 * overlay cannot ride the transition until the next 250ms timer tick. */
static void DIRecNativeInvalidate367(id object) {
    for (DIRecNativeSlot367 *slot in DIRecNativeSlots367.allObjects) {
        if (object == slot.element || object == slot.host || object == slot.provider) {
            DIRecNativeRestore367(slot); slot.hasCenter = NO;
        }
    }
}
static void DIRecNativeHookMode367(Class cls, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 3 || !DIRecNativeTypeIs367(m, 0, 'v')) return;
    char type[64] = {}; method_getArgumentType(m, 2, type, sizeof(type));
    const char *t = DIRecNativeType367(type);
    if (!t || !t[0] || t[1] || !strchr("cCsSiIlLqQ", *t)) return;
    if (!DIRecNativeBeginHook367(cls, sel)) return;
    __block IMP original = NULL;
    IMP replacement = NULL;
#define DI_REC_MODE367(code, ctype) case code: replacement = imp_implementationWithBlock(^(id object, ctype mode) { \
    BOOL main = [NSThread isMainThread] && !DIRecNativeBusy367; \
    long long previous = -1; \
    if (main && (long long)mode != 2 && (!DIRecNativeInteger367(object, @"layoutMode", &previous) || previous != (long long)mode)) DIRecNativeInvalidate367(object); \
    ((void (*)(id, SEL, ctype))original)(object, sel, mode); \
    if (main) DIRecNativeQueue369(); \
}); break
    switch (*t) {
        DI_REC_MODE367('c', signed char); DI_REC_MODE367('C', unsigned char);
        DI_REC_MODE367('s', short); DI_REC_MODE367('S', unsigned short);
        DI_REC_MODE367('i', int); DI_REC_MODE367('I', unsigned int);
        DI_REC_MODE367('l', long); DI_REC_MODE367('L', unsigned long);
        DI_REC_MODE367('q', long long); DI_REC_MODE367('Q', unsigned long long);
    }
#undef DI_REC_MODE367
    if (replacement) MSHookMessageEx(cls, sel, replacement, &original);
}
static BOOL DIRecNativeCandidate367(Class cls) {
    NSString *name = NSStringFromClass(cls);
    return [name isEqualToString:@"NBXPillElement"] || [name isEqualToString:@"SAUIElementView"] ||
        [name isEqualToString:@"SAUIElementViewController"] ||
        ([name containsString:@"SystemAperture"] && ([name containsString:@"Element"] || [name containsString:@"AccessoryView"]));
}
static void DIRecNativeScan367(void) {
    int count = objc_getClassList(NULL, 0);
    if (count <= 0 || count > 100000) return;
    Class *classes = (Class *)calloc((size_t)count, sizeof(Class));
    if (!classes) return;
    int actual = objc_getClassList(classes, count);
    NSUInteger matched = 0;
    for (int i = 0; i < MIN(count, actual); ++i) {
        Class cls = classes[i];
        if (class_isMetaClass(cls) || !DIRecNativeCandidate367(cls)) continue;
        ++matched;
        NSString *diagKey = [NSString stringWithFormat:@"meta/%@", NSStringFromClass(cls)];
        if (![DIRecNativeHookKeys367 containsObject:diagKey]) {
            [DIRecNativeHookKeys367 addObject:diagKey];
            NSMutableArray *evidence = [NSMutableArray array];
            for (NSString *name in @[@"elementIdentifier", @"element", @"representedElement", @"contentProvider", @"elementView", @"view", @"leadingView", @"trailingView", @"minimalView", @"detachedMinimalView", @"trailingTransformView", @"leadingTransformView", @"minimalTransformView", @"_layoutSceneViewInElementView:", @"contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:", @"setElement:", @"setRepresentedElement:", @"trailingAnimationView", @"layoutMode", @"setLayoutMode:", @"renderMode", @"setRenderMode:"]) {
                Method method = class_getInstanceMethod(cls, NSSelectorFromString(name));
                if (method) [evidence addObject:[NSString stringWithFormat:@"%@=%s", name, method_getTypeEncoding(method) ?: "?"]];
            }
            unsigned ownCount = 0, metaCount = 0;
            Method *own = class_copyMethodList(cls, &ownCount);
            Method *meta = class_copyMethodList(object_getClass(cls), &metaCount);
            free(own); free(meta);
            DIRecNativeLog367([NSString stringWithFormat:@"stock class=%@ super=%@ ownMethods=%u meta=%@ metaMethods=%u selectors=%@", NSStringFromClass(cls), NSStringFromClass(class_getSuperclass(cls)), ownCount, NSStringFromClass(object_getClass(cls)), metaCount, evidence]);
        }
        if (DIRecNativeGetter367(cls, NSSelectorFromString(@"elementIdentifier"))) {
            for (NSString *name in @[@"leadingView", @"trailingView", @"minimalView", @"detachedMinimalView", @"elementView", @"view"]) DIRecNativeHookGetter367(cls, name);
        }
        if ([cls isSubclassOfClass:UIView.class] && DIRecNativeGetter367(cls, NSSelectorFromString(@"trailingTransformView"))) {
            DIRecNativeHookLayout367(cls, @"layoutSubviews");
            DIRecNativeHookLayout367(cls, @"didMoveToWindow");
            DIRecNativeHookObject367(cls, @"setElement:", NO);
            DIRecNativeHookObject367(cls, @"setRepresentedElement:", NO);
        }
        DIRecNativeHookMode367(cls, @"setLayoutMode:");
        DIRecNativeHookObject367(cls, @"_layoutSceneViewInElementView:", YES);
        DIRecNativeHookTransition367(cls);
    }
    free(classes);
    DIRecNativeLog367([NSString stringWithFormat:@"runtime scan classes=%d aperture/NBX candidates=%lu registered=%lu; missing identity/slot stays native", actual, (unsigned long)matched, (unsigned long)DIRecNativeSlots367.allObjects.count]);
}
static void DIRecInstallNative367(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ DIRecInstallNative367(); }); return;
    }
    if (DIRecNativeInstalled367) return;
    DIRecNativeInstalled367 = YES;
    DIRecNativeSlots367 = [NSHashTable weakObjectsHashTable];
    DIRecNativeHookKeys367 = [NSMutableSet set];
    __block IMP originalHidden = NULL;
    IMP hiddenReplacement = imp_implementationWithBlock(^(UIView *view, BOOL hidden) {
        DIRecNativeSlot367 *slot = objc_getAssociatedObject(view, &DIRecNativeSlotKey367);
        if (slot.replacing && !slot.forcingHidden) {
            slot.requestedHidden = hidden;
            if (DIRecRightReady367()) hidden = YES;
        }
        ((void (*)(id, SEL, BOOL))originalHidden)(view, @selector(setHidden:), hidden);
    });
    MSHookMessageEx(UIView.class, @selector(setHidden:), hiddenReplacement, &originalHidden);
    DIRecNativeScan367();
    /* Timer touches only captured, exact recording slots. It does not scan the
     * window tree. Three delayed class retries handle lazy system class loading. */
    static dispatch_source_t lifecycle;
    lifecycle = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(lifecycle, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), NSEC_PER_SEC / 4, NSEC_PER_SEC / 20);
    __block NSUInteger ticks = 0;
    dispatch_source_set_event_handler(lifecycle, ^{
        ++ticks;
        if (ticks == 4 || ticks == 12 || ticks == 40) DIRecNativeScan367();
        DIRecNativeRefresh367();
    });
    dispatch_resume(lifecycle);
    DIRecNativeLog367(@"native adapter installed; right player independent of left enable; exact recording identifiers only");
}
