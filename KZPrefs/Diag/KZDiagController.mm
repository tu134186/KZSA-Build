#import "KZDiagController.h"
#import "KZDiagData.h"
#import "../Common/KZPrefsCommon.h"

@interface KZDiagController ()
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UILabel *logLabel;
@end

@implementation KZDiagController

- (UILabel *)kzLabel:(NSString *)text mono:(BOOL)mono size:(CGFloat)size color:(UIColor *)color {
    UILabel *l = [[UILabel alloc] init];
    l.numberOfLines = 0;
    l.textColor = color;
    l.font = mono ? [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightRegular]
                  : [UIFont systemFontOfSize:size];
    l.text = text;
    return l;
}

- (UIView *)kzCardWithTitle:(NSString *)title body:(UILabel *)body {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 11;
    UIStackView *s = [[UIStackView alloc] init];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 8;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:s];
    UILabel *t = [self kzLabel:title mono:NO size:14 color:[UIColor labelColor]];
    t.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [s addArrangedSubview:t];
    [s addArrangedSubview:body];
    [NSLayoutConstraint activateConstraints:@[
        [s.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [s.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [s.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [s.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
    return card;
}

- (UIView *)kzButtonsCard {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 11;
    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    [copy setTitle:@"复制诊断信息" forState:UIControlStateNormal];
    copy.titleLabel.font = [UIFont systemFontOfSize:16];
    [copy addTarget:self action:@selector(kzCopy) forControlEvents:UIControlEventTouchUpInside];
    UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
    [clear setTitle:@"清空日志" forState:UIControlStateNormal];
    clear.titleLabel.font = [UIFont systemFontOfSize:16];
    [clear setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    [clear addTarget:self action:@selector(kzClear) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[copy, clear]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:card.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [row.heightAnchor constraintEqualToConstant:48],
    ]];
    return card;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"诊断信息";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    UILabel *hint = [self kzLabel:@"诊断模式关闭时只记录异常和关键状态；打开后记录每次注入 / 拉伸 / 跳舞的详细过程。把下面的文本复制出来发给 AI 就能定位问题。"
                             mono:NO size:13 color:[UIColor secondaryLabelColor]];
    [stack addArrangedSubview:hint];

    self.summaryLabel = [self kzLabel:KZDiagSummaryText() mono:YES size:12 color:[UIColor labelColor]];
    [stack addArrangedSubview:[self kzCardWithTitle:@"KZSA 诊断摘要" body:self.summaryLabel]];

    self.logLabel = [self kzLabel:KZDiagLogText() mono:YES size:11 color:[UIColor labelColor]];
    [stack addArrangedSubview:[self kzCardWithTitle:@"最近日志（最多 20000 字）" body:self.logLabel]];

    [stack addArrangedSubview:[self kzButtonsCard]];

    UILayoutGuide *fg = scroll.frameLayoutGuide;
    UILayoutGuide *cg = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:cg.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:cg.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:cg.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:cg.trailingAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:fg.widthAnchor constant:-32],
    ]];
}

- (void)kzCopy {
    NSString *text = [NSString stringWithFormat:@"%@\n\n%@", KZDiagSummaryText(), KZDiagLogText()];
    [UIPasteboard generalPasteboard].string = text;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"已复制"
                                                               message:@"诊断信息已复制到剪贴板，直接发给 AI 就行"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)kzClear {
    KZDiagClearLogs();
    self.summaryLabel.text = KZDiagSummaryText();
    self.logLabel.text = KZDiagLogText();
}

@end
