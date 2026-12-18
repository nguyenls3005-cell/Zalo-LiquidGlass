//
// ZolaPush.m
// Ultra-lightweight symmetric App Group & Keychain redirection dylib for Zalo
// (Main App + NotificationServiceExtension) on self-signed iOS IPAs.
//
// Frameworks: Foundation, Security ONLY (NO UIKit, NO CydiaSubstrate / ElleKit).
//

#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/fat.h>
#import <libkern/OSByteOrder.h>
#include <stdlib.h>
#import "fishhook.h"

#pragma mark - Cached Runtime Entitlements State

static NSSet<NSString *> *gRealAppGroups = nil;
static NSString *gRealAppGroup = nil;
static NSString *gRealTeamID = nil;
static NSString *gRealKeychainGroup = nil;
static NSString *gFallbackKeychainGroup = nil;

static os_unfair_lock gInitLock = OS_UNFAIR_LOCK_INIT;
static os_unfair_lock gDirLock = OS_UNFAIR_LOCK_INIT;
static NSMutableSet<NSString *> *gCreatedSubdirs = nil;

#pragma mark - Mach-O LC_CODE_SIGNATURE & mobileprovision Entitlements Parser

static const uint32_t kZPCSMagicEmbeddedSignature = 0xFADE0CC0u;
static const uint32_t kZPCSMagicEntitlements      = 0xFADE7171u;

typedef struct {
    uint32_t type;
    uint32_t offset;
} ZPCSBlobIndex;

typedef struct {
    uint32_t magic;
    uint32_t length;
    uint32_t count;
} ZPCSSuperBlob;

typedef struct {
    uint32_t magic;
    uint32_t length;
} ZPCSGenericBlob;

static NSDictionary * _Nullable ZPParseEntitlementsFromMachOFile(NSString *execPath) {
    if (!execPath.length) return nil;
    // Memory-map read-only to keep heap footprint near zero inside 24 MB NSE limit
    NSData *mapped = [NSData dataWithContentsOfFile:execPath options:NSDataReadingMappedIfSafe error:nil];
    if (!mapped || mapped.length < sizeof(struct mach_header_64)) return nil;

    const uint8_t *bytes = (const uint8_t *)mapped.bytes;
    size_t totalLen = mapped.length;
    size_t sliceOff = 0;
    size_t sliceLen = totalLen;

    uint32_t magic = 0;
    memcpy(&magic, bytes, sizeof(magic));

    if (magic == FAT_MAGIC || magic == FAT_CIGAM) {
        if (totalLen < sizeof(struct fat_header)) return nil;
        struct fat_header fh;
        memcpy(&fh, bytes, sizeof(fh));
        uint32_t nfat = OSSwapBigToHostInt32(fh.nfat_arch);
        if (nfat > 32) return nil;
        size_t archTableEnd = sizeof(struct fat_header) + (size_t)nfat * sizeof(struct fat_arch);
        if (archTableEnd > totalLen) return nil;

        BOOL found = NO;
        for (uint32_t i = 0; i < nfat; i++) {
            struct fat_arch fa;
            memcpy(&fa, bytes + sizeof(struct fat_header) + i * sizeof(struct fat_arch), sizeof(fa));
            cpu_type_t ct = (cpu_type_t)OSSwapBigToHostInt32((uint32_t)fa.cputype);
            if (ct == CPU_TYPE_ARM64) {
                uint32_t off = OSSwapBigToHostInt32(fa.offset);
                uint32_t sz  = OSSwapBigToHostInt32(fa.size);
                if ((size_t)off + (size_t)sz <= totalLen && sz >= sizeof(struct mach_header_64)) {
                    sliceOff = off;
                    sliceLen = sz;
                    found = YES;
                    break;
                }
            }
        }
        if (!found) return nil;
    }

    const uint8_t *base = bytes + sliceOff;
    if (sliceLen < sizeof(struct mach_header_64)) return nil;

    struct mach_header_64 hdr;
    memcpy(&hdr, base, sizeof(hdr));
    if (hdr.magic != MH_MAGIC_64) return nil;

    size_t cmdsEnd = sizeof(struct mach_header_64) + (size_t)hdr.sizeofcmds;
    if (cmdsEnd > sliceLen) return nil;

    uint32_t csOff = 0, csSize = 0;
    size_t cur = sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < hdr.ncmds; i++) {
        if (cur + sizeof(struct load_command) > cmdsEnd) break;
        struct load_command lc;
        memcpy(&lc, base + cur, sizeof(lc));
        if (lc.cmdsize < sizeof(struct load_command) || cur + lc.cmdsize > cmdsEnd) break;
        if (lc.cmd == LC_CODE_SIGNATURE && lc.cmdsize >= sizeof(struct linkedit_data_command)) {
            struct linkedit_data_command ldc;
            memcpy(&ldc, base + cur, sizeof(ldc));
            csOff = ldc.dataoff;
            csSize = ldc.datasize;
            break;
        }
        cur += lc.cmdsize;
    }

    if (csOff == 0 || csSize < sizeof(ZPCSSuperBlob) || (size_t)csOff + (size_t)csSize > sliceLen) {
        return nil;
    }

    const uint8_t *sbPtr = base + csOff;
    ZPCSSuperBlob sb;
    memcpy(&sb, sbPtr, sizeof(sb));
    if (OSSwapBigToHostInt32(sb.magic) != kZPCSMagicEmbeddedSignature) return nil;

    uint32_t blobCount = OSSwapBigToHostInt32(sb.count);
    if (blobCount > 64) return nil;
    size_t idxEnd = sizeof(ZPCSSuperBlob) + (size_t)blobCount * sizeof(ZPCSBlobIndex);
    if (idxEnd > (size_t)csSize) return nil;

    for (uint32_t i = 0; i < blobCount; i++) {
        ZPCSBlobIndex bi;
        memcpy(&bi, sbPtr + sizeof(ZPCSSuperBlob) + i * sizeof(ZPCSBlobIndex), sizeof(bi));
        uint32_t boff = OSSwapBigToHostInt32(bi.offset);
        if ((size_t)boff + sizeof(ZPCSGenericBlob) > (size_t)csSize) continue;

        ZPCSGenericBlob gb;
        memcpy(&gb, sbPtr + boff, sizeof(gb));
        uint32_t bm = OSSwapBigToHostInt32(gb.magic);
        uint32_t bl = OSSwapBigToHostInt32(gb.length);
        if (bm == kZPCSMagicEntitlements && bl > sizeof(ZPCSGenericBlob) && (size_t)boff + (size_t)bl <= (size_t)csSize) {
            NSData *xmlData = [NSData dataWithBytes:(sbPtr + boff + sizeof(ZPCSGenericBlob))
                                             length:(bl - sizeof(ZPCSGenericBlob))];
            id plist = [NSPropertyListSerialization propertyListWithData:xmlData
                                                                 options:NSPropertyListImmutable
                                                                  format:NULL
                                                                   error:nil];
            if ([plist isKindOfClass:[NSDictionary class]]) {
                return (NSDictionary *)plist;
            }
        }
    }
    return nil;
}

static NSDictionary * _Nullable ZPParseEntitlementsFromProvisionFile(NSString *provisionPath) {
    if (!provisionPath.length) return nil;
    NSData *raw = [NSData dataWithContentsOfFile:provisionPath options:NSDataReadingMappedIfSafe error:nil];
    if (!raw || raw.length < 32) return nil;

    NSData *startMarker = [@"<plist" dataUsingEncoding:NSASCIIStringEncoding];
    NSData *endMarker   = [@"</plist>" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange sRange = [raw rangeOfData:startMarker options:0 range:NSMakeRange(0, raw.length)];
    if (sRange.location == NSNotFound) return nil;
    NSRange eRange = [raw rangeOfData:endMarker options:0 range:NSMakeRange(sRange.location, raw.length - sRange.location)];
    if (eRange.location == NSNotFound) return nil;

    NSUInteger len = (eRange.location + eRange.length) - sRange.location;
    NSData *xmlData = [raw subdataWithRange:NSMakeRange(sRange.location, len)];
    id plist = [NSPropertyListSerialization propertyListWithData:xmlData
                                                         options:NSPropertyListImmutable
                                                          format:NULL
                                                           error:nil];
    if ([plist isKindOfClass:[NSDictionary class]]) {
        id ent = ((NSDictionary *)plist)[@"Entitlements"];
        if ([ent isKindOfClass:[NSDictionary class]]) {
            return (NSDictionary *)ent;
        }
    }
    return nil;
}

static NSString * _Nullable ZPResolveParentMainAppBundleID(void) {
    NSBundle *mainBundle = [NSBundle mainBundle];
    NSString *bundlePath = mainBundle.bundlePath;
    if (!bundlePath.length) return mainBundle.bundleIdentifier;

    // Inside *.app/PlugIns/*.appex -> walk up 2 levels to parent *.app/Info.plist
    if ([bundlePath.pathExtension.lowercaseString isEqualToString:@"appex"]) {
        NSString *parentAppPath = [[bundlePath stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
        NSString *parentInfoPath = [parentAppPath stringByAppendingPathComponent:@"Info.plist"];
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:parentInfoPath];
        NSString *parentBid = info[@"CFBundleIdentifier"];
        if ([parentBid isKindOfClass:[NSString class]] && parentBid.length > 0) {
            return parentBid;
        }
    }
    return mainBundle.bundleIdentifier;
}

static void ZPLoadRuntimeEntitlements(void) {
    NSDictionary *ent = nil;

    // Priority 1: Current process executable Mach-O LC_CODE_SIGNATURE (0xFADE7171)
    const char *img0 = _dyld_get_image_name(0);
    if (img0 && img0[0] != '\0') {
        ent = ZPParseEntitlementsFromMachOFile([NSString stringWithUTF8String:img0]);
    }
    if (!ent) {
        ent = ZPParseEntitlementsFromMachOFile([NSBundle mainBundle].executablePath);
    }

    // Priority 2: embedded.mobileprovision in current bundle (or parent .app bundle for .appex)
    if (!ent) {
        NSString *bp = [NSBundle mainBundle].bundlePath;
        if (bp.length) {
            ent = ZPParseEntitlementsFromProvisionFile([bp stringByAppendingPathComponent:@"embedded.mobileprovision"]);
            if (!ent && [bp.pathExtension.lowercaseString isEqualToString:@"appex"]) {
                NSString *parentApp = [[bp stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
                ent = ZPParseEntitlementsFromProvisionFile([parentApp stringByAppendingPathComponent:@"embedded.mobileprovision"]);
            }
        }
    }

    if (!ent) return;

    // 1. Parse App Groups
    id rawGroups = ent[@"com.apple.security.application-groups"];
    NSMutableSet<NSString *> *groupSet = [NSMutableSet set];
    NSString *firstGroup = nil;
    if ([rawGroups isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)rawGroups) {
            if ([item isKindOfClass:[NSString class]]) {
                NSString *g = [(NSString *)item stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if (g.length > 0) {
                    [groupSet addObject:g];
                    if (!firstGroup) firstGroup = g;
                }
            }
        }
    }
    gRealAppGroups = [groupSet copy];
    gRealAppGroup = [firstGroup copy];

    // 2. Parse Team ID & Application Identifier
    NSString *appId = [ent[@"application-identifier"] isKindOfClass:[NSString class]] ? ent[@"application-identifier"] : nil;
    NSString *teamId = [ent[@"com.apple.developer.team-identifier"] isKindOfClass:[NSString class]] ? ent[@"com.apple.developer.team-identifier"] : nil;
    if (!teamId.length && appId.length) {
        NSRange dot = [appId rangeOfString:@"."];
        if (dot.location != NSNotFound && dot.location > 0) {
            teamId = [appId substringToIndex:dot.location];
        }
    }
    gRealTeamID = [teamId copy];

    // 3. Parse Keychain Access Groups (ensure Main App & NSE resolve to IDENTICAL realKeychainGroup!)
    id rawKC = ent[@"keychain-access-groups"];
    NSMutableArray<NSString *> *kcList = [NSMutableArray array];
    if ([rawKC isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)rawKC) {
            if ([item isKindOfClass:[NSString class]] && ((NSString *)item).length > 0) {
                [kcList addObject:(NSString *)item];
            }
        }
    }

    NSString *parentBid = ZPResolveParentMainAppBundleID();
    NSString *parentAppId = (gRealTeamID.length && parentBid.length)
        ? [NSString stringWithFormat:@"%@.%@", gRealTeamID, parentBid]
        : nil;

    gFallbackKeychainGroup = [(kcList.firstObject ?: appId) copy];

    NSString *chosenKC = nil;
    // 3a. Prefer an explicitly shared custom keychain group (e.g. TEAM.group.keychain.* or TEAM.shared.*)
    for (NSString *kc in kcList) {
        NSString *low = kc.lowercaseString;
        if (([low containsString:@".group."] || [low containsString:@"keychain"] || [low containsString:@"shared"]) &&
            ![low hasSuffix:@".*"]) {
            chosenKC = kc;
            break;
        }
    }
    // 3b. Otherwise prefer the parent Main App's application-identifier if permitted in keychain-access-groups (exact or TEAM.*)
    if (!chosenKC && parentAppId.length) {
        NSString *wildcard = gRealTeamID.length ? [gRealTeamID stringByAppendingString:@".*"] : nil;
        if ([kcList containsObject:parentAppId] || (wildcard.length && [kcList containsObject:wildcard])) {
            chosenKC = parentAppId;
        }
    }
    // 3c. Fallback: strip extension suffix from application-identifier if present in kcList
    if (!chosenKC && appId.length) {
        NSString *stripped = [appId stringByDeletingPathExtension];
        if (stripped.length && [kcList containsObject:stripped]) {
            chosenKC = stripped;
        }
    }
    if (!chosenKC) {
        chosenKC = gFallbackKeychainGroup;
    }
    gRealKeychainGroup = [chosenKC copy];
}

#pragma mark - Original Zalo App Group & Keychain Identification

static BOOL ZPIsOriginalZaloAppGroup(NSString * _Nullable groupID) {
    if (![groupID isKindOfClass:[NSString class]] || groupID.length == 0) return NO;
    // Production 6 groups + inhouse 5 groups + prefix/suffix pattern match
    if ([groupID isEqualToString:@"group.vn.com.vng.zingalo"] ||
        [groupID isEqualToString:@"group.noti.vn.com.vng.zingalo"] ||
        [groupID isEqualToString:@"group.zsettings.vn.com.vng.zingalo"] ||
        [groupID isEqualToString:@"group.zfriends.vn.com.vng.zingalo"] ||
        [groupID isEqualToString:@"group.zcontacts.vn.com.vng.zingalo"] ||
        [groupID isEqualToString:@"group.zgroups.vn.com.vng.zingalo"] ||
        [groupID isEqualToString:@"group.vn.com.vng.zalo.inhouse"] ||
        [groupID isEqualToString:@"group.zsettings.vn.com.vng.zalo.inhouse"] ||
        [groupID isEqualToString:@"group.zfriends.vn.com.vng.zalo.inhouse"] ||
        [groupID isEqualToString:@"group.zcontacts.vn.com.vng.zalo.inhouse"] ||
        [groupID isEqualToString:@"group.zgroups.vn.com.vng.zalo.inhouse"]) {
        return YES;
    }
    if ([groupID hasPrefix:@"group."] &&
        ([groupID containsString:@"vn.com.vng.zingalo"] || [groupID containsString:@"vn.com.vng.zalo.inhouse"])) {
        return YES;
    }
    return NO;
}

static NSString *ZPSanitizedSubdirForGroup(NSString *groupID) {
    static NSCharacterSet *allowed = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-"];
    });
    NSMutableString *out = [NSMutableString stringWithCapacity:groupID.length];
    for (NSUInteger i = 0; i < groupID.length; i++) {
        unichar c = [groupID characterAtIndex:i];
        if ([allowed characterIsMember:c]) {
            [out appendFormat:@"%C", c];
        } else {
            [out appendString:@"_"];
        }
    }
    return out.length ? [out copy] : @"default";
}

static BOOL ZPIsOriginalZaloKeychainGroup(id _Nullable rawGroup) {
    if (![rawGroup isKindOfClass:[NSString class]]) return NO;
    NSString *s = (NSString *)rawGroup;
    if (!s.length) return NO;
    if (gRealKeychainGroup.length > 0 && [s isEqualToString:gRealKeychainGroup]) return NO;
    if (gRealTeamID.length > 0 && [s hasPrefix:[gRealTeamID stringByAppendingString:@"."]]) return NO;
    return [s containsString:@"CVB6BX97VM"] ||
           [s containsString:@"vn.com.vng.zalo"] ||
           [s containsString:@"zingalo"];
}

#pragma mark - 1. NSFileManager App Group Container Redirection (6-into-1 Subdirectory Isolation)

static NSURL * (*ZPOrigContainerURL)(id, SEL, NSString *) = NULL;

static NSURL *ZPHookContainerURL(NSFileManager *self, SEL _cmd, NSString *groupIdentifier) {
    if (groupIdentifier.length > 0 &&
        gRealAppGroup.length > 0 &&
        ![gRealAppGroups containsObject:groupIdentifier] &&
        ZPIsOriginalZaloAppGroup(groupIdentifier)) {
        NSURL *realBaseURL = ZPOrigContainerURL ? ZPOrigContainerURL(self, _cmd, gRealAppGroup) : nil;
        if (realBaseURL) {
            NSString *subName = ZPSanitizedSubdirForGroup(groupIdentifier);
            NSURL *agRoot = [realBaseURL URLByAppendingPathComponent:@"ZolaPush_AG" isDirectory:YES];
            NSURL *isolatedURL = [agRoot URLByAppendingPathComponent:subName isDirectory:YES];
            NSString *path = isolatedURL.path;
            if (path.length) {
                BOOL needsMkdir = NO;
                os_unfair_lock_lock(&gDirLock);
                if (!gCreatedSubdirs) gCreatedSubdirs = [NSMutableSet set];
                if (![gCreatedSubdirs containsObject:path]) {
                    needsMkdir = YES;
                    [gCreatedSubdirs addObject:path];
                }
                os_unfair_lock_unlock(&gDirLock);
                if (needsMkdir) {
                    [self createDirectoryAtURL:isolatedURL
                   withIntermediateDirectories:YES
                                    attributes:nil
                                         error:nil];
                }
            }
            return isolatedURL;
        }
    }
    return ZPOrigContainerURL ? ZPOrigContainerURL(self, _cmd, groupIdentifier) : nil;
}

#pragma mark - 2. NSUserDefaults Suite Redirection

static id __attribute__((ns_returns_retained)) (*ZPOrigUDInitWithSuite)(__attribute__((ns_consumed)) id, SEL, NSString *) = NULL;

static id __attribute__((ns_returns_retained)) ZPHookUDInitWithSuite(__attribute__((ns_consumed)) id self, SEL _cmd, NSString *suitename) {
    NSString *targetSuite = suitename;
    if (suitename.length > 0 &&
        gRealAppGroup.length > 0 &&
        ![gRealAppGroups containsObject:suitename] &&
        ZPIsOriginalZaloAppGroup(suitename)) {
        targetSuite = gRealAppGroup;
    }
    return ZPOrigUDInitWithSuite ? ZPOrigUDInitWithSuite(self, _cmd, targetSuite) : self;
}

#pragma mark - 3. Keychain SecItem* Redirection & -34018 Fallback

static OSStatus (*ZPOrigSecItemAdd)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*ZPOrigSecItemCopyMatching)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*ZPOrigSecItemUpdate)(CFDictionaryRef, CFDictionaryRef) = NULL;
static OSStatus (*ZPOrigSecItemDelete)(CFDictionaryRef) = NULL;

static NSMutableDictionary * _Nullable ZPRewriteKeychainDict(CFDictionaryRef dict,
                                                             NSString * _Nullable overrideGroup,
                                                             BOOL forceStripGroup,
                                                             BOOL *outDidChange) {
    if (outDidChange) *outDidChange = NO;
    if (!dict) return nil;
    NSDictionary *nsDict = (__bridge NSDictionary *)dict;
    id existingGroup = nsDict[(__bridge id)kSecAttrAccessGroup];
    if (!existingGroup) return nil;

    if (forceStripGroup) {
        NSMutableDictionary *mut = [nsDict mutableCopy];
        [mut removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
        if (outDidChange) *outDidChange = YES;
        return mut;
    }

    if (overrideGroup.length) {
        if (![existingGroup isKindOfClass:[NSString class]] || ![(NSString *)existingGroup isEqualToString:overrideGroup]) {
            NSMutableDictionary *mut = [nsDict mutableCopy];
            mut[(__bridge id)kSecAttrAccessGroup] = overrideGroup;
            if (outDidChange) *outDidChange = YES;
            return mut;
        }
    }
    return nil;
}

static BOOL ZPShouldRewriteKeychainDict(CFDictionaryRef dict) {
    if (!dict) return NO;
    NSDictionary *nsDict = (__bridge NSDictionary *)dict;
    return ZPIsOriginalZaloKeychainGroup(nsDict[(__bridge id)kSecAttrAccessGroup]);
}

static OSStatus ZPHookSecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    if (!ZPOrigSecItemAdd) return errSecUnimplemented;
    @autoreleasepool {
        CFDictionaryRef firstAttrs = attributes;
        NSMutableDictionary *rewritten = nil;
        if (ZPShouldRewriteKeychainDict(attributes) && gRealKeychainGroup.length) {
            rewritten = ZPRewriteKeychainDict(attributes, gRealKeychainGroup, NO, NULL);
            if (rewritten) firstAttrs = (__bridge CFDictionaryRef)rewritten;
        }

        OSStatus st = ZPOrigSecItemAdd(firstAttrs, result);
        if (st == errSecMissingEntitlement) {
            if (gFallbackKeychainGroup.length && ![gFallbackKeychainGroup isEqualToString:gRealKeychainGroup]) {
                BOOL changed = NO;
                NSMutableDictionary *fb = ZPRewriteKeychainDict(attributes, gFallbackKeychainGroup, NO, &changed);
                if (changed && fb) {
                    st = ZPOrigSecItemAdd((__bridge CFDictionaryRef)fb, result);
                }
            }
            if (st == errSecMissingEntitlement) {
                BOOL changed = NO;
                NSMutableDictionary *stripped = ZPRewriteKeychainDict(attributes, nil, YES, &changed);
                if (changed && stripped) {
                    st = ZPOrigSecItemAdd((__bridge CFDictionaryRef)stripped, result);
                }
            }
        }
        return st;
    }
}

static OSStatus ZPHookSecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    if (!ZPOrigSecItemCopyMatching) return errSecUnimplemented;
    @autoreleasepool {
        CFDictionaryRef firstQuery = query;
        NSMutableDictionary *rewritten = nil;
        if (ZPShouldRewriteKeychainDict(query) && gRealKeychainGroup.length) {
            rewritten = ZPRewriteKeychainDict(query, gRealKeychainGroup, NO, NULL);
            if (rewritten) firstQuery = (__bridge CFDictionaryRef)rewritten;
        }

        OSStatus st = ZPOrigSecItemCopyMatching(firstQuery, result);
        if (st == errSecMissingEntitlement) {
            if (gFallbackKeychainGroup.length && ![gFallbackKeychainGroup isEqualToString:gRealKeychainGroup]) {
                BOOL changed = NO;
                NSMutableDictionary *fb = ZPRewriteKeychainDict(query, gFallbackKeychainGroup, NO, &changed);
                if (changed && fb) {
                    st = ZPOrigSecItemCopyMatching((__bridge CFDictionaryRef)fb, result);
                }
            }
            if (st == errSecMissingEntitlement) {
                BOOL changed = NO;
                NSMutableDictionary *stripped = ZPRewriteKeychainDict(query, nil, YES, &changed);
                if (changed && stripped) {
                    st = ZPOrigSecItemCopyMatching((__bridge CFDictionaryRef)stripped, result);
                }
            }
        }
        return st;
    }
}

static OSStatus ZPHookSecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    if (!ZPOrigSecItemUpdate) return errSecUnimplemented;
    @autoreleasepool {
        CFDictionaryRef q1 = query;
        CFDictionaryRef a1 = attributesToUpdate;
        NSMutableDictionary *rq = nil;
        NSMutableDictionary *ra = nil;
        if (gRealKeychainGroup.length) {
            if (ZPShouldRewriteKeychainDict(query)) {
                rq = ZPRewriteKeychainDict(query, gRealKeychainGroup, NO, NULL);
                if (rq) q1 = (__bridge CFDictionaryRef)rq;
            }
            if (ZPShouldRewriteKeychainDict(attributesToUpdate)) {
                ra = ZPRewriteKeychainDict(attributesToUpdate, gRealKeychainGroup, NO, NULL);
                if (ra) a1 = (__bridge CFDictionaryRef)ra;
            }
        }

        OSStatus st = ZPOrigSecItemUpdate(q1, a1);
        if (st == errSecMissingEntitlement) {
            if (gFallbackKeychainGroup.length && ![gFallbackKeychainGroup isEqualToString:gRealKeychainGroup]) {
                BOOL cq = NO, ca = NO;
                NSMutableDictionary *fbQ = ZPRewriteKeychainDict(query, gFallbackKeychainGroup, NO, &cq);
                NSMutableDictionary *fbA = ZPRewriteKeychainDict(attributesToUpdate, gFallbackKeychainGroup, NO, &ca);
                if (cq || ca) {
                    st = ZPOrigSecItemUpdate(fbQ ? (__bridge CFDictionaryRef)fbQ : query,
                                             fbA ? (__bridge CFDictionaryRef)fbA : attributesToUpdate);
                }
            }
            if (st == errSecMissingEntitlement) {
                BOOL cq = NO, ca = NO;
                NSMutableDictionary *stQ = ZPRewriteKeychainDict(query, nil, YES, &cq);
                NSMutableDictionary *stA = ZPRewriteKeychainDict(attributesToUpdate, nil, YES, &ca);
                if (cq || ca) {
                    st = ZPOrigSecItemUpdate(stQ ? (__bridge CFDictionaryRef)stQ : query,
                                             stA ? (__bridge CFDictionaryRef)stA : attributesToUpdate);
                }
            }
        }
        return st;
    }
}

static OSStatus ZPHookSecItemDelete(CFDictionaryRef query) {
    if (!ZPOrigSecItemDelete) return errSecUnimplemented;
    @autoreleasepool {
        CFDictionaryRef firstQuery = query;
        NSMutableDictionary *rewritten = nil;
        if (ZPShouldRewriteKeychainDict(query) && gRealKeychainGroup.length) {
            rewritten = ZPRewriteKeychainDict(query, gRealKeychainGroup, NO, NULL);
            if (rewritten) firstQuery = (__bridge CFDictionaryRef)rewritten;
        }

        OSStatus st = ZPOrigSecItemDelete(firstQuery);
        if (st == errSecMissingEntitlement) {
            if (gFallbackKeychainGroup.length && ![gFallbackKeychainGroup isEqualToString:gRealKeychainGroup]) {
                BOOL changed = NO;
                NSMutableDictionary *fb = ZPRewriteKeychainDict(query, gFallbackKeychainGroup, NO, &changed);
                if (changed && fb) {
                    st = ZPOrigSecItemDelete((__bridge CFDictionaryRef)fb);
                }
            }
            if (st == errSecMissingEntitlement) {
                BOOL changed = NO;
                NSMutableDictionary *stripped = ZPRewriteKeychainDict(query, nil, YES, &changed);
                if (changed && stripped) {
                    st = ZPOrigSecItemDelete((__bridge CFDictionaryRef)stripped);
                }
            }
        }
        return st;
    }
}

#pragma mark - Runtime Swizzle Helper & Constructor

static BOOL ZPSwizzleInstanceMethod(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    if (!cls || !sel || !newImp) return NO;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    IMP orig = method_getImplementation(m);
    if (orig == newImp) return NO;
    if (class_addMethod(cls, sel, newImp, method_getTypeEncoding(m))) {
        if (outOrig) *outOrig = orig;
        return YES;
    }
    IMP prev = method_setImplementation(m, newImp);
    if (outOrig) *outOrig = prev;
    return YES;
}

__attribute__((constructor, visibility("default"), used))
static void ZolaPushInit(void) {
    os_unfair_lock_lock(&gInitLock);
    const char *alreadyHooked = getenv("ZOLAPUSH_HOOKED");
    if (alreadyHooked && alreadyHooked[0] == '1') {
        os_unfair_lock_unlock(&gInitLock);
        return;
    }
    setenv("ZOLAPUSH_HOOKED", "1", 1);
    os_unfair_lock_unlock(&gInitLock);

    @autoreleasepool {
        ZPLoadRuntimeEntitlements();

        // 1. Hook NSFileManager containerURLForSecurityApplicationGroupIdentifier:
        if (gRealAppGroup.length > 0) {
            IMP origFM = NULL;
            if (ZPSwizzleInstanceMethod([NSFileManager class],
                                        @selector(containerURLForSecurityApplicationGroupIdentifier:),
                                        (IMP)ZPHookContainerURL,
                                        &origFM)) {
                ZPOrigContainerURL = (NSURL * (*)(id, SEL, NSString *))origFM;
            }

            // 2. Hook NSUserDefaults initWithSuiteName:
            IMP origUD = NULL;
            if (ZPSwizzleInstanceMethod([NSUserDefaults class],
                                        @selector(initWithSuiteName:),
                                        (IMP)ZPHookUDInitWithSuite,
                                        &origUD)) {
                ZPOrigUDInitWithSuite = (id __attribute__((ns_returns_retained)) (*)(__attribute__((ns_consumed)) id, SEL, NSString *))origUD;
            }
        }

        // 3. Hook Keychain SecItem* APIs via fishhook
        struct rebinding rebinds[] = {
            { "SecItemAdd",          (void *)ZPHookSecItemAdd,          (void **)&ZPOrigSecItemAdd },
            { "SecItemCopyMatching", (void *)ZPHookSecItemCopyMatching, (void **)&ZPOrigSecItemCopyMatching },
            { "SecItemUpdate",       (void *)ZPHookSecItemUpdate,       (void **)&ZPOrigSecItemUpdate },
            { "SecItemDelete",       (void *)ZPHookSecItemDelete,       (void **)&ZPOrigSecItemDelete },
        };
        rebind_symbols(rebinds, sizeof(rebinds) / sizeof(rebinds[0]));
    }
}
