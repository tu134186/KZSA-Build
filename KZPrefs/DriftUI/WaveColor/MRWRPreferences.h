#pragma once
#import <UIKit/UIKit.h>
#import "Shared/MRWRPreferences.h"

FOUNDATION_EXPORT BOOL MRWRStorePreferences(NSDictionary *changes, NSError **error);
FOUNDATION_EXPORT BOOL MRWRStorePreference(NSString *key, id value, NSError **error);
FOUNDATION_EXPORT NSString *MRWRHexStringFromColor(UIColor *color);
