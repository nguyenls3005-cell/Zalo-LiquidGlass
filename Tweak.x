#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

static NSString *const kCompatibilityKey = @"UIDesignRequiresCompatibility";

%hook NSBundle

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (self == [NSBundle mainBundle] && [key isEqualToString:kCompatibilityKey]) {
        return @NO;
    }
    return %orig;
}

%end

%ctor {
    @autoreleasepool {
        NSOperatingSystemVersion ver = [[NSProcessInfo processInfo] operatingSystemVersion];
        if (ver.majorVersion < 26) {
            return;
        }

        CFPreferencesSetAppValue(
            CFSTR("com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck"),
            kCFBooleanTrue,
            kCFPreferencesCurrentApplication
        );
        CFPreferencesSetAppValue(
            CFSTR("com.apple.SwiftUI.IgnoreSolariumOptOut"),
            kCFBooleanTrue,
            kCFPreferencesCurrentApplication
        );
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
    }
}
