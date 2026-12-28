#import "KZPickListController.h"
#import "../Common/KZPrefsCommon.h"
#import <objc/message.h>

#pragma mark - 岛背景素材列表（GIF / MP4 单文件）

@interface KZBGListController : KZPickListController
@end

@implementation KZBGListController

- (NSString *)kzGroupTitle { return @"点一下即可切换（GIF 或 MP4）"; }
- (NSString *)kzBuiltinName { return @"无"; }
- (NSString *)kzSelectionKey { return kKZKeyBGSet; }

- (NSString *)kzCurrentName {
    NSString *cur = KZPrefStr(kKZKeyBGSet);
    if (![cur isKindOfClass:[NSString class]] || cur.length == 0) return @"无";
    if (![KZBGFileNames() containsObject:cur]) return @"无";
    return cur;
}

- (NSArray<NSString *> *)kzCustomNames { return KZBGFileNames(); }

- (void)kzDeleteCustomName:(NSString *)name {
    if (!name.length) return;
    NSArray *cands = @[ @"/var/mobile/DynamicIsland/bg", @"/var/jb/var/mobile/DynamicIsland/bg" ];
    for (NSString *root in cands) {
        NSString *p = [root stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p])
            [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
    }
}

- (void)kzImport {
    NSMutableArray *types = [NSMutableArray array];
    Class UTTypeCls = NSClassFromString(@"UTType");
    if (UTTypeCls && [UTTypeCls respondsToSelector:@selector(typeWithIdentifier:)]) {
        for (NSString *ident in @[@"com.compuserve.gif", @"public.gif",
                                  @"public.movie", @"public.mpeg-4", @"com.apple.quicktime-movie"]) {
            id t = ((id (*)(id, SEL, id))objc_msgSend)(UTTypeCls, @selector(typeWithIdentifier:), ident);
            if (t && ![types containsObject:t]) [types addObject:t];
        }
    }
    if (!types.count) {
        KZShowAlert(self, @"这个系统版本不支持从文件导入", nil);
        return;
    }
    UIDocumentPickerViewController *d = KZMakeDocPicker(types);
    if (!d) { KZShowAlert(self, @"这个系统版本不支持从文件导入", nil); return; }
    d.delegate = self;
    d.allowsMultipleSelection = NO;
    [self presentViewController:d animated:YES completion:nil];
}

- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSURL *u = urls.firstObject;
    NSString *root = KZBGRootEnsure();
    if (!root.length) {
        KZShowAlert(self, @"没有可以写入的目录", @"导入失败，把手机重启后再试一次");
        return;
    }
    KZBGListController *ss = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL access = [u startAccessingSecurityScopedResource];
        NSError *err = nil;
        NSString *name = u.lastPathComponent;
        NSString *ext = name.pathExtension.lowercaseString;
        if (![ext isEqualToString:@"gif"] && ![ext isEqualToString:@"mp4"] &&
            ![ext isEqualToString:@"mov"] && ![ext isEqualToString:@"m4v"]) {
            ext = @"gif";
            name = [[name stringByDeletingPathExtension] stringByAppendingPathExtension:ext];
        }
        NSString *dst = [root stringByAppendingPathComponent:name];
        NSFileManager *fm = [NSFileManager defaultManager];
        // 覆盖同名
        if ([fm fileExistsAtPath:dst]) [fm removeItemAtPath:dst error:nil];
        BOOL ok = [fm copyItemAtPath:u.path toPath:dst error:&err];
        if (access) [u stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                KZPrefSet(kKZKeyBGSet, name);
                KZPost();
                [ss kzReloadList];
            } else {
                KZShowAlert(ss, @"导入失败", err.localizedDescription ?: @"文件读不出来");
            }
        });
    });
}

@end
