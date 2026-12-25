#import "KZPickListController.h"
#import "../Common/KZPrefsCommon.h"

#pragma mark - 中间素材列表（GIF / 视频 单文件）

@interface KZMidListController : KZPickListController
@end

@implementation KZMidListController

- (NSString *)kzGroupTitle { return @"点一下即可切换（GIF 或 视频）"; }
- (NSString *)kzBuiltinName { return @"无"; }
- (NSString *)kzSelectionKey { return kKZKeyMidSet; }

- (NSString *)kzCurrentName {
    NSString *cur = KZPrefStr(kKZKeyMidSet);
    if (![cur isKindOfClass:[NSString class]] || cur.length == 0) return @"无";
    if (![KZMidFileNames() containsObject:cur]) return @"无";
    return cur;
}

- (NSArray<NSString *> *)kzCustomNames { return KZMidFileNames(); }

- (void)kzDeleteCustomName:(NSString *)name {
    NSString *p = KZMidFilePath(name);
    if (p.length) [[NSFileManager defaultManager] removeItemAtPath:p error:nil];
}

- (void)kzImport {
    UIDocumentPickerViewController *d = KZMakeDocPicker(KZMidPickTypes());
    if (!d) {
        KZShowAlert(self, @"这个系统版本不支持从文件导入", nil);
        return;
    }
    d.delegate = self;
    d.allowsMultipleSelection = NO;
    [self presentViewController:d animated:YES completion:nil];
}

- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) return;
    NSURL *u = urls.firstObject;
    NSString *root = KZMidRootEnsure();
    if (!root.length) {
        KZShowAlert(self, @"没有可以写入的目录", @"导入失败，把手机重启后再试一次");
        return;
    }
    KZMidListController *ss = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL access = [u startAccessingSecurityScopedResource];
        NSData *data = [NSData dataWithContentsOfURL:u];
        if (access) [u stopAccessingSecurityScopedResource];
        if (data.length < 100) {
            KZShowAlert(ss, @"读不到这个文件", @"文件可能是空的，或者还没下载到手机上，重试一次");
            return;
        }
        NSString *name = u.lastPathComponent;
        if (!name.length) name = @"mid.gif";
        NSString *ext = [name pathExtension].lowercaseString;
        if (!([ext isEqualToString:@"gif"] || [ext isEqualToString:@"mp4"] ||
              [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"])) {
            KZShowAlert(ss, @"这个格式不行", @"只能导入 GIF 或 视频（mp4 / mov / m4v）");
            return;
        }
        NSString *dst = [root stringByAppendingPathComponent:name];
        if (![data writeToFile:dst atomically:YES]) {
            KZShowAlert(ss, @"导入失败", @"写不进去，换个名字或检查空间");
            return;
        }
        KZPrefSet(kKZKeyMidRoot, root);
        KZPrefSet(kKZKeyMidSet, name);
        KZPost();
        dispatch_async(dispatch_get_main_queue(), ^{
            [ss kzReloadList];
            KZShowAlert(ss, @"导入成功", [NSString stringWithFormat:@"「%@」已导入并选中", name]);
        });
    });
}
@end
