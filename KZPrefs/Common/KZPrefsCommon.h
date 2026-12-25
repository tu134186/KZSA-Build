#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <notify.h>

// 设置面板公共模块（Common）：偏好读写、弹窗、文件选择、图片处理、素材目录/列表辅助。
// 依赖方向：Common ← Zip / UI / Lists（列表页只通过本头访问公共能力）。

#define KZ_DOMAIN @"com.minis.kzsa"
#define KZ_DIAG_DOMAIN @"com.minis.kzprobe"
#define KZ_NOTIFY "com.minis.kzsa.changed"
#define KZ_DANCE_BUILTIN @"小狗跳舞"
#define KZ_EYE_BUILTIN @"鼬"

extern NSString *const kKZKeyEnabled;
extern NSString *const kKZKeyHideDot;
extern NSString *const kKZKeyBreathe;
extern NSString *const kKZKeyBreatheDur;
extern NSString *const kKZKeyBreatheMin;
extern NSString *const kKZKeyScale;
extern NSString *const kKZKeyOffX;
extern NSString *const kKZKeyOffY;
extern NSString *const kKZKeyDuration;
extern NSString *const kKZKeyEyeRoot;
extern NSString *const kKZKeyEyeSet;
extern NSString *const kKZKeyEyeCustomItems;
extern NSString *const kKZKeyEyeOrder;
extern NSString *const kKZKeyEyePreset;
extern NSString *const kKZKeyDanceRoot;
extern NSString *const kKZKeyDanceSet;
extern NSString *const kKZKeyDanceSpeed;
extern NSString *const kKZKeyDanceOn;
extern NSString *const kKZKeyStretchOn;
extern NSString *const kKZKeyReverseSpin;
extern NSString *const kKZKeyDanceScale;
extern NSString *const kKZKeyDanceOffX;
extern NSString *const kKZKeyDanceOffY;
extern NSString *const kKZKeyDiagMode;
extern NSString *const kKZKeyMidOn;
extern NSString *const kKZKeyMidSet;
extern NSString *const kKZKeyMidRoot;
extern NSString *const kKZKeyMidScale;
extern NSString *const kKZKeyMidOffX;
extern NSString *const kKZKeyMidOffY;

id KZPrefRaw(NSString *key);
NSString *KZPrefStr(NSString *key);
void KZPrefSet(NSString *key, id value);
void KZPrefClear(NSString *key);
void KZPost(void);
void KZShowAlert(UIViewController *vc, NSString *title, NSString *msg);

NSArray *KZImagePickTypes(void);
NSArray *KZZipPickTypes(void);
UIDocumentPickerViewController *KZMakeDocPicker(NSArray *types);
UIImage *KZNormalizeFrame(UIImage *img);
UIImage *KZNormalizeEye(UIImage *img);
BOOL KZIsImageExt(NSString *name);
BOOL KZDirWritable(NSString *dir);

NSString *KZEyeRootExisting(void);
NSString *KZEyeRootEnsure(void);
NSArray<NSString *> *KZEyeFileNames(void);
NSString *KZEyeSelName(void);
void KZEyeOrderAdd(NSString *name);
void KZEyeOrderRemove(NSString *name);
NSString *KZEyeFilePath(NSString *name);
void KZEyeMigrateLegacy(void);

NSString *KZDanceRootEnsure(void);
NSArray<NSString *> *KZDanceSetNames(void);

NSArray *KZMidPickTypes(void);
NSString *KZMidRootEnsure(void);
NSArray<NSString *> *KZMidFileNames(void);
NSString *KZMidFilePath(NSString *name);

