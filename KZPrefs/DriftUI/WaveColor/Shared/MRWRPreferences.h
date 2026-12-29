#pragma once
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import "MRWRPaths.h"

// A separate domain keeps this recreation's settings independent of the sample.
static NSString *const MRWRPreferencesDomain = @"org.local.mruwavecolorrebuild";
static NSString *const MRWRPreferencesNotification = @"org.local.mruwavecolorrebuild.prefs-updated";

// Four RGB stops verified in the provided GoldAssistant 1.75 preset #1.
// Only the color values are referenced; the UI and rendering remain our own.
static inline NSDictionary *MRWRRecommendedGradient(void) {
    return @{@"colorMode": @"gradient", @"gradientColor1": @"#2F5BFF",
             @"gradientColor2": @"#7A2BFF", @"gradientColor3": @"#FF2F9A",
             @"gradientColor4": @"#4D7CFF", @"gradientDirection": @0};
}

static inline NSDictionary *MRWRDefaultPreferences(void) {
    NSMutableDictionary *values = [MRWRRecommendedGradient() mutableCopy];
    [values addEntriesFromDictionary:@{@"enabled": @YES, @"transparentBackground": @YES,
                                      @"waveColor": @"#2F5BFF", @"flowEnabled": @NO}];
    return [values copy];
}

static inline NSDictionary *MRWRReadPreferences(void) {
    CFStringRef domain = (__bridge CFStringRef)MRWRPreferencesDomain;
    CFPreferencesAppSynchronize(domain);
    NSDictionary *stored = [NSDictionary dictionaryWithContentsOfFile:MRWRResolvedPreferencesPath()];
    if (![stored isKindOfClass:NSDictionary.class]) stored = @{};
    NSMutableDictionary *values = [MRWRDefaultPreferences() mutableCopy];
    for (NSString *key in [MRWRDefaultPreferences() allKeys]) {
        id value = stored[key];
        if (!value) value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, domain));
        if (value) values[key] = value;
    }
    return [values copy];
}

static inline UIColor *MRWRColorFromHex(id value, UIColor *fallback) {
    if (![value isKindOfClass:NSString.class]) return fallback;
    NSString *hex = [[(NSString *)value stringByTrimmingCharactersInSet:
                     NSCharacterSet.whitespaceAndNewlineCharacterSet] uppercaseString];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    if (hex.length != 6) return fallback;
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:
                               @"0123456789ABCDEF"] invertedSet];
    if ([hex rangeOfCharacterFromSet:invalid].location != NSNotFound) return fallback;
    unsigned int raw = 0;
    if (![[NSScanner scannerWithString:hex] scanHexInt:&raw]) return fallback;
    CGFloat red = ((raw >> 16) & 255) / 255.0;
    CGFloat green = ((raw >> 8) & 255) / 255.0;
    CGFloat blue = (raw & 255) / 255.0;
    return [UIColor colorWithRed:red green:green blue:blue alpha:1.0];
}
