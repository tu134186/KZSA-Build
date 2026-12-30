/* 3.1.67: independent right recording material.
 * Include after DIRecPref/DIRecNumber in DIRecordingFrames364.mm. The parent
 * calls Reload on initial setup and preferences changes, and owns native-slot
 * visibility and center + X/Y. This player never tags a left replacement view.
 * Public entry points and preference state are main-thread confined. */
static BOOL DIRecRightOn367;
static double DIRecRightFPS367 = 50;
static double DIRecRightSize367, DIRecRightX367, DIRecRightY367;
static NSString *DIRecRightFolder367;
static NSArray<UIImage *> *DIRecRightFrames367;
static NSUInteger DIRecRightGeneration367;
static NSObject *DIRecRightToken367;
static NSHashTable<UIImageView *> *DIRecRightViews367;
static char DIRecRightStateKey367, DIRecRightPlaybackKey367;
/* Parent assigns DIRecNativeRefresh367 before the initial Reload. Publish calls
 * this on main after updating existing views, including async decode completion,
 * so a newly-ready right material can create its first native-slot overlay. */
static void (*DIRecRightChanged367)(void);

@interface DIRecRightViewState367 : NSObject
@property(nonatomic, strong) UIImage *image;
@property(nonatomic, copy) NSArray<UIImage *> *animationImages;
@property(nonatomic) NSTimeInterval animationDuration;
@property(nonatomic) NSInteger animationRepeatCount;
@property(nonatomic) CGRect bounds;
@property(nonatomic) BOOL wasAnimating;
@end
@implementation DIRecRightViewState367
@end

static BOOL DIRecRightReady367(void) {
    return DIRecRightOn367 && DIRecRightFrames367.count > 0;
}

/* Keep the weak registration when suspending for decode/disable, so a published
 * result can refresh the same live slot. Explicit Restore also unregisters it. */
static void DIRecRightSuspend367(UIImageView *view) {
    DIRecRightViewState367 *state = objc_getAssociatedObject(view, &DIRecRightStateKey367);
    if (!state) return;
    [view stopAnimating];
    view.animationImages = nil;
    view.image = state.image;
    view.bounds = state.bounds;
    view.animationDuration = state.animationDuration;
    view.animationRepeatCount = state.animationRepeatCount;
    view.animationImages = state.animationImages;
    if (state.wasAnimating) [view startAnimating];
    objc_setAssociatedObject(view, &DIRecRightPlaybackKey367, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &DIRecRightStateKey367, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DIRecRightRestore367(UIImageView *view) {
    if (!view) return;
    DIRecRightSuspend367(view);
    [DIRecRightViews367 removeObject:view];
}

static void DIRecRightApply367(UIImageView *view) {
    if (!view) return;
    if (!DIRecRightViews367) DIRecRightViews367 = [NSHashTable weakObjectsHashTable];
    [DIRecRightViews367 addObject:view];
    if (!DIRecRightReady367()) {
        DIRecRightSuspend367(view);
        return;
    }
    DIRecRightViewState367 *state = objc_getAssociatedObject(view, &DIRecRightStateKey367);
    if (!state) {
        state = [DIRecRightViewState367 new];
        state.image = view.image;
        state.bounds = view.bounds;
        state.animationImages = view.animationImages;
        state.animationDuration = view.animationDuration;
        state.animationRepeatCount = view.animationRepeatCount;
        state.wasAnimating = view.isAnimating;
        objc_setAssociatedObject(view, &DIRecRightStateKey367, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect bounds = view.bounds;
    CGFloat side = (CGFloat)fmax(0.5, 20 + DIRecRightSize367);
    bounds.size = CGSizeMake(side, side);
    if (!CGRectEqualToRect(view.bounds, bounds)) view.bounds = bounds;
    /* Center is deliberately untouched: only the parent knows the native slot.
     * A new token restarts playback after FPS changes even with identical frames. */
    BOOL multiple = DIRecRightFrames367.count > 1;
    if (objc_getAssociatedObject(view, &DIRecRightPlaybackKey367) != DIRecRightToken367 ||
        view.image != DIRecRightFrames367.firstObject ||
        (multiple && view.animationImages != DIRecRightFrames367) ||
        (!multiple && view.animationImages.count)) {
        [view stopAnimating];
        view.animationImages = nil;
        view.image = DIRecRightFrames367.firstObject;
        view.animationDuration = DIRecRightFrames367.count / DIRecRightFPS367;
        view.animationRepeatCount = 0;
        if (multiple) {
            view.animationImages = DIRecRightFrames367;
            [view startAnimating];
        }
        objc_setAssociatedObject(view, &DIRecRightPlaybackKey367, DIRecRightToken367, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (multiple && !view.isAnimating) {
        [view startAnimating];
    }
}

static void DIRecRightPublish367(BOOL playbackChanged) {
    if (playbackChanged || !DIRecRightToken367) DIRecRightToken367 = [NSObject new];
    for (UIImageView *view in DIRecRightViews367.allObjects) DIRecRightApply367(view);
    if (DIRecRightChanged367) DIRecRightChanged367();
}

static NSString *DIRecRightDirectory367(id folder) {
    if (![folder isKindOfClass:NSString.class] || ![folder length]) return DIRecRoot;
    if (![folder isEqualToString:[folder lastPathComponent]] ||
        [folder isEqual:@".."] || [folder isEqual:@"."]) return nil;
    NSString *root = [DIRecRoot stringByResolvingSymlinksInPath];
    NSString *dir = [[DIRecRoot stringByAppendingPathComponent:folder] stringByResolvingSymlinksInPath];
    return [dir hasPrefix:[root stringByAppendingString:@"/"]] ? dir : nil;
}

static void DIRecRightReload367(BOOL force) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ DIRecRightReload367(force); });
        return;
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)DIRecDomain);
    BOOL on = [DIRecPref(@"recordRightAnimOn") boolValue];
    double fps = DIRecNumber(@"recordRightFPS", 50, 10, 200);
    double size = DIRecNumber(@"recordRightScaleAdj", 0, -20, 20);
    double x = DIRecNumber(@"recordRightOffsetX", 0, -20, 20);
    double y = DIRecNumber(@"recordRightOffsetY", 0, -20, 20);
    NSString *dir = DIRecRightDirectory367(DIRecPref(@"recordRightAnimFolder"));
    BOOL sameFolder = dir == DIRecRightFolder367 || [dir isEqualToString:DIRecRightFolder367];
    BOOL sourceChanged = force || !sameFolder || (on && !DIRecRightOn367);
    BOOL playbackChanged = on != DIRecRightOn367 || fps != DIRecRightFPS367;
    BOOL geometryChanged = size != DIRecRightSize367 || x != DIRecRightX367 || y != DIRecRightY367;
    DIRecRightOn367 = on; DIRecRightFPS367 = fps;
    DIRecRightSize367 = size; DIRecRightX367 = x; DIRecRightY367 = y;
    DIRecRightFolder367 = dir;
    if (!on) {
        ++DIRecRightGeneration367;
        DIRecRightFrames367 = nil;
        if (sourceChanged || playbackChanged || geometryChanged) DIRecRightPublish367(YES);
        return;
    }
    if (!sourceChanged) {
        if (playbackChanged || geometryChanged) DIRecRightPublish367(playbackChanged);
        return;
    }
    NSUInteger generation = ++DIRecRightGeneration367;
    DIRecRightFrames367 = nil;
    DIRecRightPublish367(YES); /* Do not display old-folder frames while decoding. */
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.abgg332.record-right-frames367", DISPATCH_QUEUE_SERIAL);
    });
    dispatch_async(queue, ^{
        @autoreleasepool {
            NSFileManager *fm = NSFileManager.defaultManager;
            NSArray<NSString *> *names = dir ? [fm contentsOfDirectoryAtPath:dir error:NULL] : @[];
            names = [names sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                NSComparisonResult order = [a compare:b options:NSNumericSearch | NSCaseInsensitiveSearch];
                return order == NSOrderedSame ? [a compare:b options:NSLiteralSearch] : order;
            }];
            NSString *prefix = [[dir stringByResolvingSymlinksInPath] stringByAppendingString:@"/"];
            NSMutableArray<UIImage *> *frames = [NSMutableArray array];
            NSUInteger bytes = 0;
            const NSUInteger budget = 64 * 1024 * 1024;
            for (NSString *name in names) {
                @autoreleasepool {
                    if (![@[@"png", @"jpg", @"jpeg"] containsObject:name.pathExtension.lowercaseString]) continue;
                    NSString *path = [[dir stringByAppendingPathComponent:name] stringByResolvingSymlinksInPath];
                    if (![path hasPrefix:prefix]) continue;
                    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
                    if (!source) continue;
                    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                        (id)kCGImageSourceThumbnailMaxPixelSize:@256,
                        (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
                        (id)kCGImageSourceShouldCacheImmediately:@YES};
                    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
                    CFRelease(source);
                    if (!cg) continue;
                    size_t row = CGImageGetBytesPerRow(cg), height = CGImageGetHeight(cg);
                    if (height && row > (budget - bytes) / height) {
                        CGImageRelease(cg);
                        [frames removeAllObjects];
                        NSLog(@"[录屏帧367右] 素材超出64MiB解码预算: %@", dir);
                        break;
                    }
                    bytes += row * height;
                    UIImage *frame = [UIImage imageWithCGImage:cg];
                    CGImageRelease(cg);
                    if (frame) [frames addObject:frame];
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != DIRecRightGeneration367 || !DIRecRightOn367) return;
                DIRecRightFrames367 = [frames copy];
                NSLog(@"[录屏帧367右] directory=%@ frames=%lu FPS=%.0f", dir,
                    (unsigned long)DIRecRightFrames367.count, DIRecRightFPS367);
                if (!DIRecRightFrames367.count) NSLog(@"[录屏帧367右] 无可用PNG/JPG帧: %@", dir);
                DIRecRightPublish367(YES);
            });
        }
    });
}
