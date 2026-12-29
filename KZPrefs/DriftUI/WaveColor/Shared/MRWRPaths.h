#pragma once
#import <Foundation/Foundation.h>

#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
#import <roothide.h>
#endif

// RootHide's private jbroot preference file is the authoritative shared store.
// Ordinary rootless keeps mobile preferences outside /var/jb.
static inline NSString *MRWRResolvedPreferencesPath(void) {
    NSString *mobilePath = @"/var/mobile/Library/Preferences/org.local.mruwavecolorrebuild.plist";
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
    return jbroot(mobilePath);
#else
    return mobilePath;
#endif
}
