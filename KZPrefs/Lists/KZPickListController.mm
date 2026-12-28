#import "KZPickListController.h"
#import "../Common/KZPrefsCommon.h"

@implementation KZPickListController

- (NSString *)kzGroupTitle { return @""; }
- (void)kzPrepare {}
- (NSString *)kzBuiltinName { return @""; }
- (NSString *)kzSelectionKey { return @""; }
- (NSString *)kzCurrentName { return [self kzBuiltinName]; }
- (NSArray<NSString *> *)kzCustomNames { return @[]; }
- (void)kzDeleteCustomName:(NSString *)name { (void)name; }
- (void)kzImport {}
- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls { (void)urls; }

- (id)specifiers {
    if (_specifiers == nil) {
        [self kzPrepare];
        NSMutableArray *arr = [NSMutableArray array];
        [arr addObject:[PSSpecifier groupSpecifierWithName:[self kzGroupTitle]]];

        NSArray<NSString *> *names = [self kzCustomNames];
        NSString *cur = [self kzCurrentName];

        NSMutableArray<NSString *> *all = [NSMutableArray arrayWithObject:[self kzBuiltinName]];
        [all addObjectsFromArray:names];

        for (NSInteger i = 0; i < (NSInteger)all.count; i++) {
            NSString *name = all[i];
            NSString *title = [name isEqualToString:cur] ? [@"✓  " stringByAppendingString:name] : name;
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:title
                                                            target:self set:nil get:nil detail:nil
                                                              cell:PSButtonCell edit:nil];
            [s setButtonAction:@selector(kzPickCell:)];
            [s setProperty:@(i) forKey:@"kzIndex"];
            [s setProperty:name forKey:@"kzName"];
            [arr addObject:s];
        }

        PSSpecifier *imp = [PSSpecifier preferenceSpecifierNamed:@"导入素材"
                                                          target:self set:nil get:nil detail:nil
                                                            cell:PSButtonCell edit:nil];
        [imp setButtonAction:@selector(kzImport)];
        [arr addObject:imp];

        _specifiers = arr;
    }
    if (!_kzLongPressed) {
        _kzLongPressed = YES;
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(kzLongPress:)];
        lp.minimumPressDuration = 0.6;
        [self.table addGestureRecognizer:lp];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _specifiers = nil;
    [self reloadSpecifiers];
}

// 2.0.22：导入完成回到主线程刷新列表
- (void)kzReloadList {
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)kzPickCell:(id)sender {
    NSString *name = nil;
    @try {
        if ([sender respondsToSelector:@selector(propertyForKey:)]) name = [sender propertyForKey:@"kzName"];
        if (![name isKindOfClass:[NSString class]] && [sender isKindOfClass:[UITableViewCell class]]) {
            id sp = nil;
            @try { sp = [(UITableViewCell *)sender valueForKey:@"specifier"]; } @catch (...) {}
            if ([sp respondsToSelector:@selector(propertyForKey:)]) name = [sp propertyForKey:@"kzName"];
        }
    } @catch (...) {}
    if (![name isKindOfClass:[NSString class]] || name.length == 0) return;

    if ([name isEqualToString:[self kzBuiltinName]]) KZPrefClear([self kzSelectionKey]);
    else KZPrefSet([self kzSelectionKey], name);
    KZPost();
    KZPostMat();   // 2.9.11：换了素材，强制插件重读
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)kzLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    CGPoint pt = [g locationInView:self.table];
    NSIndexPath *ip = [self.table indexPathForRowAtPoint:pt];
    if (!ip) return;
    NSArray<NSString *> *names = [self kzCustomNames];
    if (ip.row <= 0) return;                          // row 0 = 内置素材，不能删
    if (ip.row > (NSInteger)names.count) return;      // 最后一行是「导入素材」
    _kzEditMode = YES;
    _specifiers = nil;
    [self reloadSpecifiers];
    if (!self.navigationItem.rightBarButtonItem) {
        self.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                          target:self
                                                          action:@selector(kzExitEdit)];
    }
}

- (void)kzExitEdit {
    _kzEditMode = NO;
    self.navigationItem.rightBarButtonItem = nil;
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    if (!_kzEditMode) { cell.accessoryView = nil; return; }
    NSArray<NSString *> *names = [self kzCustomNames];
    if (ip.row <= 0) { cell.accessoryView = nil; return; }
    if (ip.row > (NSInteger)names.count) { cell.accessoryView = nil; return; }
    UIButton *minus = [UIButton buttonWithType:UIButtonTypeCustom];
    minus.frame = CGRectMake(0, 0, 26, 26);
    minus.backgroundColor = [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:1.0];
    minus.layer.cornerRadius = 13;
    minus.clipsToBounds = YES;
    [minus setTitle:@"\u2212" forState:UIControlStateNormal];
    [minus setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    minus.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    minus.tag = 9000 + ip.row;
    [minus addTarget:self action:@selector(kzDeleteRow:) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = minus;
}

- (void)kzDeleteRow:(UIButton *)b {
    NSInteger row = b.tag - 9000;
    NSArray<NSString *> *names = [self kzCustomNames];
    NSInteger ci = row - 1;
    if (ci < 0 || ci >= (NSInteger)names.count) return;
    NSString *name = names[ci];
    [self kzDeleteCustomName:name];
    if ([[self kzCurrentName] isEqualToString:name]) KZPrefClear([self kzSelectionKey]);
    KZPost();
    KZPostMat();   // 2.9.11：删了素材，强制插件重读
    _specifiers = nil;
    [self reloadSpecifiers];
    if ([self kzCustomNames].count == 0) [self kzExitEdit];
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self kzHandlePickedURLs:urls];
}

@end
