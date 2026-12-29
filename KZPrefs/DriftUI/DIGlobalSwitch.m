//
//  DIGlobalSwitch.m
//  DriftIslandPrefs
//
//  全局开关 —— 移植自「SuCollection / 苏苏开关」内嵌的日月星云动画开关控件。
//  原始实现为开源项目 DayNightSwitch (Finn Gaida) 的 Objective-C 移植, 苏苏版
//  额外加入了 CAGradientLayer 日月渐变、陨石坑渐变、星空弹跳与云朵浮动动画。
//  本文件完整保留该控件的绘制 / 动画 / 交互方法与逻辑, 未引入原插件的入口与 hook。
//

#import "DIGlobalSwitch.h"
#import <Preferences/PSSpecifier.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>
#import <notify.h>

static NSString *const kGlobalSwitchDomain = @"com.abgg332.driftisland";
static NSString *const kGlobalSwitchKey    = @"globalSwitch";

#pragma mark - 颜色常量 (与原版 DayNightSwitch 一致)

#define DNS_ON_KNOB      [UIColor colorWithRed:0.882 green:0.765 blue:0.325 alpha:1.0]
#define DNS_ON_SUBVIEW   [UIColor colorWithRed:0.992 green:0.875 blue:0.459 alpha:1.0]
#define DNS_OFF_KNOB     [UIColor colorWithRed:0.894 green:0.902 blue:0.788 alpha:1.0]
#define DNS_OFF_SUBVIEW  [UIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:1.0]
#define DNS_OFF_COLOR    [UIColor colorWithRed:0.235 green:0.255 blue:0.271 alpha:1.0]
#define DNS_OFF_BORDER   [UIColor colorWithRed:0.11 green:0.11 blue:0.11 alpha:1.0]
#define DNS_ON_COLOR     [UIColor colorWithRed:0.627 green:0.894 blue:0.98 alpha:1.0]
#define DNS_ON_BORDER    [UIColor colorWithRed:0.533 green:0.769 blue:0.843 alpha:1.0]

static UIColor *DNSGradStart(BOOL on) {
    return on ? [UIColor colorWithRed:0.63 green:0.86 blue:0.98 alpha:1.0]
              : [UIColor colorWithRed:0.16 green:0.18 blue:0.26 alpha:1.0];
}
static UIColor *DNSGradEnd(BOOL on) {
    return on ? [UIColor colorWithRed:0.36 green:0.72 blue:0.95 alpha:1.0]
              : [UIColor colorWithRed:0.30 green:0.32 blue:0.40 alpha:1.0];
}

#pragma mark - DIKnob (旋钮: 太阳/月亮 + 陨石坑)

@interface DIKnob : UIView
@property (nonatomic, assign) BOOL on;
@property (nonatomic, assign) BOOL expanded;
@property (nonatomic, strong) UIView *subview;
@property (nonatomic, strong) NSArray<UIView *> *craters;
@property (nonatomic, strong) CAGradientLayer *bodyGradient;
- (CGFloat)subviewMargin;
- (void)refreshExpandedAnimated:(BOOL)animated;
@end

@implementation DIKnob

- (CGFloat)subviewMargin { return self.frame.size.height / 12.0; }

- (NSArray<UIView *> *)setupCraters {
    CGFloat w = self.frame.size.width, h = self.frame.size.height;
    UIView *topLeft  = [[UIView alloc] initWithFrame:CGRectMake(0,     h * 0.10, w * 0.20, w * 0.20)];
    UIView *topRight = [[UIView alloc] initWithFrame:CGRectMake(w * 0.5, 0,      w * 0.30, w * 0.30)];
    UIView *bottom   = [[UIView alloc] initWithFrame:CGRectMake(w * 0.4, h * 0.5, w * 0.25, w * 0.25)];
    NSArray *all = @[topLeft, topRight, bottom];
    CGFloat m = [self subviewMargin];
    for (UIView *v in all) {
        v.backgroundColor = DNS_OFF_SUBVIEW;
        v.layer.masksToBounds = YES;
        v.layer.cornerRadius = v.frame.size.height / 2.0;
        v.layer.borderColor = DNS_OFF_KNOB.CGColor;
        v.layer.borderWidth = m;
    }
    self.craters = all;
    return all;
}

- (UIView *)setupSubview {
    CGFloat m = [self subviewMargin];
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(m, m,
                    self.frame.size.width  - m * 2,
                    self.frame.size.height - m * 2)];
    v.layer.masksToBounds = YES;
    v.layer.cornerRadius = v.frame.size.height / 2.0;
    v.backgroundColor = DNS_OFF_SUBVIEW;
    for (UIView *c in [self setupCraters]) [v addSubview:c];
    self.subview = v;
    return v;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _on = NO;
        _expanded = NO;
        self.layer.masksToBounds = YES;
        self.layer.cornerRadius = frame.size.height / 2.0;

        CAGradientLayer *g = [CAGradientLayer layer];
        g.frame = self.bounds;
        g.cornerRadius = frame.size.height / 2.0;
        g.colors = @[(id)DNS_OFF_KNOB.CGColor, (id)[UIColor colorWithRed:0.80 green:0.82 blue:0.73 alpha:1.0].CGColor];
        [self.layer insertSublayer:g atIndex:0];
        self.bodyGradient = g;

        [self addSubview:[self setupSubview]];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.bodyGradient.frame = self.bounds;
    self.bodyGradient.cornerRadius = self.frame.size.height / 2.0;
}

- (void)setOn:(BOOL)on {
    [self setOn:on animated:YES];
}

- (void)setOn:(BOOL)on animated:(BOOL)animated {
    if (_on == on && self.subview) { _on = on; return; }
    _on = on;
    void (^anim)(void) = ^{
        if (on) {
            self.bodyGradient.colors = @[(id)DNS_ON_KNOB.CGColor, (id)DNS_ON_SUBVIEW.CGColor];
            self.subview.backgroundColor = DNS_ON_SUBVIEW;
        } else {
            self.bodyGradient.colors = @[(id)DNS_OFF_KNOB.CGColor, (id)[UIColor colorWithRed:0.80 green:0.82 blue:0.73 alpha:1.0].CGColor];
            self.subview.backgroundColor = DNS_OFF_SUBVIEW;
        }
    };
    if (animated) {
        [UIView animateWithDuration:0.8 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction animations:anim completion:nil];
        [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self.subview.transform = CGAffineTransformMakeRotation(M_PI * (on ? 0.2 : -0.2));
        } completion:nil];
    } else {
        anim();
        self.subview.transform = CGAffineTransformMakeRotation(M_PI * (on ? 0.2 : -0.2));
    }
    [self refreshExpandedAnimated:animated];
}

- (void)setExpanded:(BOOL)expanded {
    [self setExpanded:expanded animated:YES];
}

- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    if (_expanded == expanded) return;
    _expanded = expanded;
    [self refreshExpandedAnimated:animated];
}

- (void)refreshExpandedAnimated:(BOOL)animated {
    CGFloat newWidth = self.frame.size.height * (self.expanded ? 1.25 : 1.0);
    CGFloat margin = self.superview ? self.superview.frame.size.height / 10.0 : self.frame.size.height / 10.0;
    CGFloat x = self.on ? (self.superview.frame.size.width - newWidth - margin)
                        : self.frame.origin.x;
    void (^anim)(void) = ^{
        self.frame = CGRectMake(x, self.frame.origin.y, newWidth, self.frame.size.height);
        self.subview.center = CGPointMake(self.on ? self.frame.size.width - self.frame.size.height / 2.0
                                                  : self.frame.size.height / 2.0,
                                          self.subview.center.y);
        for (UIView *v in self.craters) v.alpha = self.on ? 0.0 : 1.0;
    };
    if (animated) {
        [UIView animateWithDuration:0.8 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction animations:anim completion:nil];
    } else {
        anim();
    }
}

@end

#pragma mark - DIGlobalSwitch (外层开关)

@interface DIGlobalSwitch ()
@property (nonatomic, strong) DIKnob *knob;
@property (nonatomic, strong) CAGradientLayer *backgroundGradient;
@property (nonatomic, strong) CAShapeLayer *onBorder;
@property (nonatomic, strong) CAShapeLayer *offBorder;
@property (nonatomic, strong) NSArray<UIView *> *stars;
@property (nonatomic, strong) CAShapeLayer *cloud;
@property (nonatomic, assign) BOOL moved;
@property (nonatomic, assign) BOOL dragging;
@end

@implementation DIGlobalSwitch

- (CGFloat)borderWidth  { return self.frame.size.height / 7.0; }
- (CGFloat)knobMargin   { return self.frame.size.height / 10.0; }

- (DIKnob *)setupKnob {
    CGFloat m = [self knobMargin];
    CGFloat w = self.frame.size.height - m * 2;
    DIKnob *k = [[DIKnob alloc] initWithFrame:CGRectMake(m, m, w, w)];
    self.knob = k;
    return k;
}

- (NSArray *)setupBorders {
    CAShapeLayer *b1 = [CAShapeLayer layer], *b2 = [CAShapeLayer layer];
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, self.frame.size.width, self.frame.size.height)
                                                    cornerRadius:self.frame.size.height / 2.0];
    b1.path = path.CGPath; b1.fillColor = [UIColor clearColor].CGColor;
    b1.strokeColor = DNS_ON_BORDER.CGColor;  b1.lineWidth = [self borderWidth];
    b2.path = path.CGPath; b2.fillColor = [UIColor clearColor].CGColor;
    b2.strokeColor = DNS_OFF_BORDER.CGColor; b2.lineWidth = [self borderWidth];
    self.onBorder = b1; self.offBorder = b2;
    return @[b1, b2];
}

- (NSArray<UIView *> *)setupStars {
    CGFloat w = self.frame.size.width, h = self.frame.size.height, x = h * 0.05;
    UIView *s1 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.50, h * 0.16, x,       x)];
    UIView *s2 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.62, h * 0.33, x * 0.6, x * 0.6)];
    UIView *s3 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.70, h * 0.15, x,       x)];
    UIView *s4 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.83, h * 0.39, x * 1.4, x * 1.4)];
    UIView *s5 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.70, h * 0.54, x * 0.8, x * 0.8)];
    UIView *s6 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.52, h * 0.73, x * 1.3, x * 1.3)];
    UIView *s7 = [[UIView alloc] initWithFrame:CGRectMake(w * 0.82, h * 0.66, x * 1.1, x * 1.1)];
    NSArray *all = @[s1, s2, s3, s4, s5, s6, s7];
    for (UIView *s in all) {
        s.layer.masksToBounds = YES;
        s.layer.cornerRadius = s.frame.size.height / 2.0;
        s.backgroundColor = [UIColor whiteColor];
    }
    self.stars = all;
    return all;
}

/* 用贝塞尔路径画云 (替代原版 imageNamed:@"cloud", 避免依赖图片资源)。
   路径在 layer 本地坐标系(0,0)内绘制, 再通过 frame 放到开关内的位置。 */
- (CAShapeLayer *)buildCloudLayer {
    CGFloat w = self.frame.size.width, h = self.frame.size.height;
    CGRect r = CGRectMake(w / 3.0, h * 0.40, w / 3.0, w * 0.23);
    CGFloat cw = r.size.width, ch = r.size.height;
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(cw * 0.18, ch)];
    [p addArcWithCenter:CGPointMake(cw * 0.30, ch * 0.62) radius:ch * 0.36 startAngle:M_PI * 0.75 endAngle:M_PI * 1.85 clockwise:YES];
    [p addArcWithCenter:CGPointMake(cw * 0.56, ch * 0.42) radius:ch * 0.46 startAngle:M_PI * 1.05 endAngle:M_PI * 1.95 clockwise:YES];
    [p addArcWithCenter:CGPointMake(cw * 0.82, ch * 0.66) radius:ch * 0.34 startAngle:M_PI * 1.25 endAngle:M_PI * 0.15 clockwise:YES];
    [p closePath];
    CAShapeLayer *l = [CAShapeLayer layer];
    l.path = p.CGPath;
    l.fillColor = [UIColor whiteColor].CGColor;
    l.frame = r;
    l.transform = CATransform3DMakeScale(0, 0, 1);
    return l;
}

- (void)commonInit {
    _moved = NO; _dragging = NO;
    self.layer.masksToBounds = YES;
    self.layer.cornerRadius = self.frame.size.height / 2.0;

    CAGradientLayer *bg = [CAGradientLayer layer];
    bg.frame = self.bounds;
    bg.cornerRadius = self.frame.size.height / 2.0;
    bg.colors = @[(id)DNSGradStart(NO).CGColor, (id)DNSGradEnd(NO).CGColor];
    bg.startPoint = CGPointMake(0, 0);
    bg.endPoint = CGPointMake(1, 1);
    [self.layer insertSublayer:bg atIndex:0];
    self.backgroundGradient = bg;

    NSArray *borders = [self setupBorders];
    [self.layer addSublayer:borders[0]];
    [self.layer addSublayer:borders[1]];

    for (UIView *v in [self setupStars]) [self addSubview:v];
    [self addSubview:[self setupKnob]];
    self.cloud = [self buildCloudLayer];
    [self.layer addSublayer:self.cloud];

    _on = NO;
    /* 初始布局: 旋钮居左、星星显示、月亮坑显示 */
    self.knob.center = CGPointMake([self knobMargin] + self.knob.frame.size.width / 2.0,
                                   self.frame.size.height / 2.0);
    [self.knob setOn:NO animated:NO];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self commonInit];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.backgroundGradient.frame = self.bounds;
    self.backgroundGradient.cornerRadius = self.frame.size.height / 2.0;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, self.frame.size.width, self.frame.size.height)
                                                    cornerRadius:self.frame.size.height / 2.0];
    self.onBorder.path = path.CGPath;
    self.offBorder.path = path.CGPath;
}

- (void)setOn:(BOOL)on {
    [self setOn:on animated:YES];
}

- (void)setOn:(BOOL)on animated:(BOOL)animated {
    if (_on == on) { return; }
    _on = on;

    if (self.changeAction) self.changeAction(on);

    [self.knob setOn:on animated:animated];

    void (^anim)(void) = ^{
        CGFloat knobRadius = self.knob.frame.size.width / 2.0;
        if (on) {
            self.knob.center = CGPointMake(self.frame.size.width - knobRadius - [self knobMargin],
                                           self.knob.center.y);
            self.backgroundGradient.colors = @[(id)DNSGradStart(YES).CGColor, (id)DNSGradEnd(YES).CGColor];
            self.offBorder.strokeStart = 1.0;
            self.cloud.transform = CATransform3DIdentity;
        } else {
            self.knob.center = CGPointMake(knobRadius + [self knobMargin],
                                           self.knob.center.y);
            self.backgroundGradient.colors = @[(id)DNSGradStart(NO).CGColor, (id)DNSGradEnd(NO).CGColor];
            self.offBorder.strokeEnd = 1.0;
            self.cloud.transform = CATransform3DMakeScale(0, 0, 1);
        }
        for (NSUInteger i = 0; i < self.stars.count; i++) {
            self.stars[i].alpha = on ? 0.0 : 1.0;
        }
    };

    if (animated) {
        [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction animations:anim completion:^(BOOL finished) {
            if (on) { self.offBorder.strokeStart = 0.0; self.offBorder.strokeEnd = 0.0; }
            else    { self.offBorder.strokeStart = 0.0; self.offBorder.strokeEnd = 1.0; }
            if (!on) [self shineStars];
        }];
    } else {
        anim();
        if (on) { self.offBorder.strokeStart = 0.0; self.offBorder.strokeEnd = 0.0; }
        else    { self.offBorder.strokeStart = 0.0; self.offBorder.strokeEnd = 1.0; }
        if (!on) [self shineStars];
    }
}

/* 星空闪烁: 依次放大再还原 */
- (void)shineStars {
    for (NSUInteger i = 0; i < self.stars.count; i++) {
        UIView *star = self.stars[i];
        CGFloat delay = 0.1 * i;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.12 animations:^{
                star.transform = CGAffineTransformMakeScale(1.5, 1.5);
            } completion:^(BOOL f) {
                [UIView animateWithDuration:0.12 animations:^{
                    star.transform = CGAffineTransformIdentity;
                }];
            }];
        });
    }
}

/* 云朵缓慢浮动 */
- (void)startCloudFloating {
    [self.cloud removeAnimationForKey:@"float"];
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"position.y"];
    a.fromValue = @(self.cloud.position.y);
    a.toValue = @(self.cloud.position.y - 1.5);
    a.duration = 1.6;
    a.autoreverses = YES;
    a.repeatCount = HUGE_VALF;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.cloud addAnimation:a forKey:@"float"];
}

- (void)stopCloudFloating { [self.cloud removeAnimationForKey:@"float"]; }

#pragma mark 触摸交互

- (void)processTouches:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.moved) {
        self.on = !self.on;
        return;
    }
    CGFloat x = [[touches allObjects].lastObject locationInView:self].x;
    if (x > self.frame.size.width / 2.0 && !self.on)      self.on = YES;
    else if (x < self.frame.size.width / 2.0 && self.on)  self.on = NO;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    self.dragging = YES;
    [self.knob setExpanded:YES animated:YES];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    self.moved = YES;
    [self processTouches:touches withEvent:event];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    [self processTouches:touches withEvent:event];
    [self.knob setExpanded:NO animated:YES];
    self.dragging = NO;
    self.moved = NO;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    [self touchesEnded:touches withEvent:event];
}

@end

#pragma mark - DIGlobalSwitchPage (设置页容器)

/* 3.2.27: 改用内嵌的「骚强动态开关」原版 tweak —— 它是 hook 系统 UISwitch 的,
   所以这里必须放一个真正的 UISwitch (PSSwitchCell) 才会被 hook 成完美动画开关。
   上次自绘 DIGlobalSwitch 不显示的根因: viewDidLoad 里 self.view.bounds 尚未布局
   (宽度=0) → frame 为负 → 所有子视图失效, 只剩背景蓝色胶囊。
   开关读写 com.saoqiang.switchart 的 enabled (3.2.56 起 postinst 默认写 false, 默认关)。 */
static NSString *const kSQDomain = @"com.saoqiang.switchart";

@implementation DIGlobalSwitchPage

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];

        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"动画开关"];
        [group setProperty:@"开启后，系统内所有开关（含本页）显示动态动画效果；关闭则恢复系统原生样式。"
                   forKey:@"footerText"];
        [specs addObject:group];

        PSSpecifier *sw = [PSSpecifier preferenceSpecifierNamed:@"启用动画开关"
            target:self set:@selector(digsSet:specifier:) get:@selector(digsGet:)
            detail:nil cell:PSSwitchCell edit:nil];
        [sw setProperty:@"enabled" forKey:@"key"];
        [specs addObject:sw];

        _specifiers = specs;
    }
    return _specifiers;
}

- (id)digsGet:(PSSpecifier *)spec {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kSQDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"),
                                 (__bridge CFStringRef)kSQDomain));
    /* 3.2.56: 默认关闭 —— enabled 键缺失时按关处理(原为 YES) */
    return v ?: @NO;
}

- (void)digsSet:(id)value specifier:(PSSpecifier *)spec {
    CFPreferencesSetAppValue(CFSTR("enabled"), (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)kSQDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kSQDomain);
    notify_post("com.saoqiang.switchart.preferences-changed");
}

@end
