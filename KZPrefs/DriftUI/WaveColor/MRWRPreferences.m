#import "MRWRPreferences.h"

BOOL MRWRStorePreferences(NSDictionary *changes, NSError **error) {
    if (![changes isKindOfClass:NSDictionary.class] || changes.count == 0) return NO;
    for (id key in changes) {
        if (![key isKindOfClass:NSString.class] || ![(NSString *)key length] || changes[key] == NSNull.null) return NO;
    }
    @synchronized (MRWRPreferencesDomain) {
        NSString *file = MRWRResolvedPreferencesPath();
        NSFileManager *manager = NSFileManager.defaultManager;
        NSDictionary *existing = [NSDictionary dictionaryWithContentsOfFile:file];
        if ([manager fileExistsAtPath:file] && !existing) {
            if (error) *error = [NSError errorWithDomain:MRWRPreferencesDomain code:1
                userInfo:@{NSLocalizedDescriptionKey: @"原来的设置文件无法读取。"}];
            return NO;
        }
        NSMutableDictionary *values = [MRWRReadPreferences() mutableCopy];
        if (existing) [values addEntriesFromDictionary:existing];
        [values addEntriesFromDictionary:changes];
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
            format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
        if (!data || ![manager createDirectoryAtPath:file.stringByDeletingLastPathComponent
            withIntermediateDirectories:YES attributes:nil error:error] ||
            ![data writeToFile:file options:NSDataWritingAtomic error:error]) return NO;
        // Shared state is readable by the player process as well as Settings.
        [manager setAttributes:@{NSFilePosixPermissions: @0644} ofItemAtPath:file error:NULL];
        CFStringRef domain = (__bridge CFStringRef)MRWRPreferencesDomain;
        CFPreferencesSetMultiple((__bridge CFDictionaryRef)values, NULL, domain,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesAppSynchronize(domain);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)MRWRPreferencesNotification, NULL, NULL, true);
    }
    return YES;
}

BOOL MRWRStorePreference(NSString *key, id value, NSError **error) {
    if (![key isKindOfClass:NSString.class] || !key.length || !value) return NO;
    return MRWRStorePreferences(@{key: value}, error);
}

NSString *MRWRHexStringFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, alpha = 1;
    UIColor *resolved = [color resolvedColorWithTraitCollection:UITraitCollection.currentTraitCollection];
    if (![resolved getRed:&r green:&g blue:&b alpha:&alpha]) {
        CGFloat white = 0;
        if ([resolved getWhite:&white alpha:&alpha]) r = g = b = white;
    }
    unsigned int ri = (unsigned int)(MIN(1.0, MAX(0.0, r)) * 255 + 0.5);
    unsigned int gi = (unsigned int)(MIN(1.0, MAX(0.0, g)) * 255 + 0.5);
    unsigned int bi = (unsigned int)(MIN(1.0, MAX(0.0, b)) * 255 + 0.5);
    return [NSString stringWithFormat:@"#%02X%02X%02X", ri, gi, bi];
}
