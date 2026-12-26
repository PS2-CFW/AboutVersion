// AboutVersion - shows iOS 26.0 in Settings > General > About (display only).
// Runs only inside the Settings app (com.apple.Preferences).
// Nothing else on the phone sees the fake version.

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <substrate.h>
#import <dlfcn.h>

static NSString *const kFakeVersion = @"26.0";
static NSString *const kFakeBuild = @"23A000";
static NSString *realVersion = nil;

typedef CFTypeRef (*MGCopyAnswerFn)(CFStringRef key);
typedef CFStringRef (*MGGetStringAnswerFn)(CFStringRef key);
typedef CFDictionaryRef (*CFCopySystemVersionDictionaryFn)(void);

static MGCopyAnswerFn origMGCopyAnswer = NULL;
static MGGetStringAnswerFn origMGGetStringAnswer = NULL;
static CFCopySystemVersionDictionaryFn origCFCopySystemVersionDictionary = NULL;

static BOOL isVersionKey(CFStringRef key) {
    if (!key || CFGetTypeID(key) != CFStringGetTypeID()) return NO;
    return CFEqual(key, CFSTR("ProductVersion")) ||
           CFEqual(key, CFSTR("HumanReadableProductVersionString"));
}

// MobileGestalt: MGCopyAnswer returns an owned object (Copy rule).
static CFTypeRef myMGCopyAnswer(CFStringRef key) {
    if (isVersionKey(key)) return CFRetain((__bridge CFStringRef)kFakeVersion);
    if (key && CFEqual(key, CFSTR("ProductVersionExtra"))) return NULL;
    return origMGCopyAnswer ? origMGCopyAnswer(key) : NULL;
}

static CFStringRef myMGGetStringAnswer(CFStringRef key) {
    if (isVersionKey(key)) return (__bridge CFStringRef)kFakeVersion;
    if (key && CFEqual(key, CFSTR("ProductVersionExtra"))) return NULL;
    return origMGGetStringAnswer ? origMGGetStringAnswer(key) : NULL;
}

static CFDictionaryRef myCFCopySystemVersionDictionary(void) {
    CFDictionaryRef orig = origCFCopySystemVersionDictionary
        ? origCFCopySystemVersionDictionary() : NULL;
    if (!orig) return NULL;
    CFMutableDictionaryRef d = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, orig);
    CFRelease(orig);
    CFDictionarySetValue(d, CFSTR("ProductVersion"), CFSTR("26.0"));
    CFDictionarySetValue(d, CFSTR("ProductBuildVersion"), CFSTR("23A000"));
    CFDictionaryRemoveValue(d, CFSTR("ProductVersionExtra"));
    return d;
}

// Text shown in the About rows ("Version", "iOS 15.8.2 (19H384)"...).
static NSString *fakeText(NSString *text) {
    if (!text || realVersion.length == 0) return text;
    if ([realVersion isEqualToString:kFakeVersion]) return text;
    if ([text rangeOfString:realVersion].location == NSNotFound) return text;
    return [text stringByReplacingOccurrencesOfString:realVersion
                                           withString:kFakeVersion];
}

%hook UILabel

- (void)setText:(NSString *)text {
    %orig(fakeText(text));
}

- (void)setAttributedText:(NSAttributedString *)text {
    if (text && realVersion.length) {
        NSString *s = [text string];
        if ([s rangeOfString:realVersion].location != NSNotFound) {
            NSMutableAttributedString *m = [text mutableCopy];
            [m.mutableString setString:fakeText([m string])];
            %orig(m);
            return;
        }
    }
    %orig(text);
}

%end

%hook UIDevice

- (NSString *)systemVersion {
    return kFakeVersion;
}

%end

%ctor {
    realVersion = [[[UIDevice currentDevice] systemVersion] copy];
    %init;

    void *mg = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
    if (!mg) {
        mg = dlopen("/System/Library/PrivateFrameworks/MobileGestalt.framework/MobileGestalt", RTLD_LAZY);
    }
    if (mg) {
        void *p = dlsym(mg, "MGCopyAnswer");
        if (p) MSHookFunction(p, (void *)&myMGCopyAnswer, (void **)&origMGCopyAnswer);
        p = dlsym(mg, "MGGetStringAnswer");
        if (p) MSHookFunction(p, (void *)&myMGGetStringAnswer, (void **)&origMGGetStringAnswer);
    }

    void *sv = dlsym(RTLD_DEFAULT, "_CFCopySystemVersionDictionary");
    if (sv) {
        MSHookFunction(sv, (void *)&myCFCopySystemVersionDictionary,
                       (void **)&origCFCopySystemVersionDictionary);
    }
}
