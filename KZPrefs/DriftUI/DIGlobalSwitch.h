//
//  DIGlobalSwitch.h
//  DriftIslandPrefs
//
//  全局开关 —— 移植自「SuCollection / 苏苏开关」内嵌的日月星云动画开关控件
//  (DayNightSwitch 的 Objective-C 增强版: 旋钮陨石坑 + 日月渐变 + 星空闪烁 + 云朵)。
//  仅移植开关控件本身的实现方法与交互逻辑, 不引入原插件的 PreferenceLoader 入口、
//  preference bundle 与 SpringBoard hook 注入。
//

#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>

#pragma mark - 日月星云动画开关控件

@interface DIGlobalSwitch : UIControl

/// 当前开关状态 (YES=开/白天, NO=关/夜晚)。设置时带动画并触发 changeAction。
@property (nonatomic, assign) BOOL on;

/// 状态变化回调 (用户点击/拖动引起)。
@property (nonatomic, copy) void (^changeAction)(BOOL on);

- (instancetype)initWithFrame:(CGRect)frame;

@end

#pragma mark - 设置页容器

@interface DIGlobalSwitchPage : PSListController
@end
