#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

// 素材列表公共基类：列表构建 / 点选切换 / 长按编辑 / 红减号删除 / 文档选择回调转发。
@interface KZPickListController : PSListController <UIDocumentPickerDelegate> {
    BOOL _kzEditMode;
    BOOL _kzLongPressed;
}
- (NSString *)kzGroupTitle;
- (void)kzPrepare;
- (NSString *)kzBuiltinName;
- (NSString *)kzSelectionKey;
- (NSString *)kzCurrentName;
- (NSArray<NSString *> *)kzCustomNames;
- (void)kzDeleteCustomName:(NSString *)name;
- (void)kzImport;
- (void)kzHandlePickedURLs:(NSArray<NSURL *> *)urls;
- (void)kzReloadList;
@end
