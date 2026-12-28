#import "../Common/KZPrefsCommon.h"

// ============================================================================
// KZSegmentCell —— 整行分段按钮（无标题、占满一行），用于「消失效果」「粒子颜色」。
//
// 原版诗句面板用的是 Preferences 私有类 PSSegmentCell（漂流的
// noticefx/xc.lzsxcl.dynamicPrefs.bundle/Root.plist 里 cell=PSSegmentCell），
// 我们不复用私有类，自己画一个外观一致的：UISegmentedControl 默认样式，
// 左右各留 8pt、高 32pt、行高 50pt。
//
// plist 写法：
//   cell       PCTableCell          （必须写，否则 PSListController 不知道行类型）
//   cellClass  KZSegmentCell        （由 KZSubPageController 转成 Class）
//   validTitles  <array> 字符串
//   validValues  <array> 值（字符串或数字都行，写入时保持原类型）
// ============================================================================

@interface PSSpecifier (KZSeg)
- (id)performGetter;
- (void)performSetterWithValue:(id)value;
@end

@interface KZSegmentCell : PSTableCell
@end

@implementation KZSegmentCell {
    UISegmentedControl *_seg;
    NSArray *_values;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault
                    reuseIdentifier:reuseIdentifier
                          specifier:specifier])) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        _seg = [[UISegmentedControl alloc] initWithItems:@[]];
        _seg.apportionsSegmentWidthsByContent = NO;
        [_seg addTarget:self
                 action:@selector(kzSegChanged:)
       forControlEvents:UIControlEventValueChanged];
        [self.contentView addSubview:_seg];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _seg.selectedSegmentIndex = UISegmentedControlNoSegment;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];

    NSArray *titles = [specifier propertyForKey:@"validTitles"];
    NSArray *values = [specifier propertyForKey:@"validValues"];
    if (![titles isKindOfClass:NSArray.class]) titles = @[];
    if (![values isKindOfClass:NSArray.class]) values = @[];
    _values = values;

    // 重建分段（标题可能随语言/配置变化）
    [_seg removeAllSegments];
    for (NSUInteger i = 0; i < titles.count; i++) {
        id t = titles[i];
        [_seg insertSegmentWithTitle:[t isKindOfClass:NSString.class] ? t : [t description]
                             atIndex:i animated:NO];
    }

    id cur = [specifier performGetter];
    NSInteger idx = UISegmentedControlNoSegment;
    if (cur != nil) {
        for (NSUInteger i = 0; i < values.count; i++) {
            id v = values[i];
            if ([v isEqual:cur]) { idx = (NSInteger)i; break; }
            if ([[v description] isEqualToString:[cur description]]) { idx = (NSInteger)i; break; }
        }
    }
    if (idx == UISegmentedControlNoSegment) idx = 0;
    if (idx >= (NSInteger)_seg.numberOfSegments) idx = (NSInteger)_seg.numberOfSegments - 1;
    _seg.selectedSegmentIndex = idx;

    self.textLabel.text = nil;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.contentView.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;
    CGFloat margin = 8.0;
    CGFloat h = MIN(32.0, MAX(24.0, b.size.height - 12.0));
    _seg.frame = CGRectMake(margin, floorf((b.size.height - h) / 2.0),
                            b.size.width - margin * 2.0, h);
}

- (void)kzSegChanged:(UISegmentedControl *)seg {
    NSInteger i = seg.selectedSegmentIndex;
    if (i < 0 || i >= (NSInteger)_values.count) return;
    [self.specifier performSetterWithValue:_values[(NSUInteger)i]];
    UISelectionFeedbackGenerator *fb = [[UISelectionFeedbackGenerator alloc] init];
    [fb selectionChanged];
}

// 分段行不需要点击高亮 / 不能进入编辑
- (void)setSelected:(BOOL)selected animated:(BOOL)animated {}
- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {}
- (BOOL)canBeHidden { return YES; }

@end
