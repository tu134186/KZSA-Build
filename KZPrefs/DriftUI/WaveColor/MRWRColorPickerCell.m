#import "MRWRColorPickerCell.h"
#import "MRWRPreferences.h"
#import "MRWRTheme.h"
#import <QuartzCore/QuartzCore.h>

@interface MRWRColorPickerCell ()
@property(nonatomic, strong) UIView *swatch;
@end
@implementation MRWRColorPickerCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    (void)style;
    self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    if (self) {
        _swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 36, 28)];
        _swatch.layer.cornerRadius = 7;
        _swatch.layer.borderWidth = 0.5;
        self.accessoryView = _swatch;
    }
    return self;
}
- (void)configureTitle:(NSString *)title hex:(NSString *)hex {
    self.backgroundColor = MRWRThemeCellColor(self.traitCollection);
    self.tintColor = MRWRThemeAccent();
    self.textLabel.text = title;
    self.detailTextLabel.text = hex;
    self.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    self.swatch.backgroundColor = MRWRColorFromHex(hex, UIColor.systemBlueColor);
    self.swatch.layer.borderColor = UIColor.separatorColor.CGColor;
    self.accessibilityValue = hex;
}
@end
