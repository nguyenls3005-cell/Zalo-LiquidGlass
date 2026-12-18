#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <PhotosUI/PhotosUI.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <CoreLocation/CoreLocation.h>
#import <UserNotifications/UserNotifications.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CallKit/CallKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreText/CoreText.h>
#include "fishhook.h"

#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <unistd.h>
#include <math.h>
#include <string.h>
#include <stdlib.h>
#include <pthread.h>
#include <zlib.h>
#import <CommonCrypto/CommonDigest.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach/mach.h>

static NSString *const kCompatibilityKey = @"UIDesignRequiresCompatibility";
static NSString *const kPrefShowDockLabels = @"ZLG_ShowDockLabels";
static NSString *const kPrefGlassNavBar = @"ZLG_GlassNavBar";
static NSString *const kPrefGlassBubbles = @"ZLG_GlassBubbles";
static NSString *const kPrefDisableLiquidGlass = @"ZLG_DisableLiquidGlass";
static NSString *const kPrefShowRAM = @"ZLG_ShowRAM";
static NSString *const kPrefAccentHex = @"ZLG_AccentHex";
static NSString *const kPrefHideTabContacts = @"ZLG_HideTab_1";
static NSString *const kPrefHideTabDiscovery = @"ZLG_HideTab_2";
static NSString *const kPrefHideTabNewsfeed = @"ZLG_HideTab_3";
static NSString *const kPrefBlurSwitcher = @"ZLG_BlurPrivacySwitcher";
static NSString *const kPrefWallpaperBlur = @"ZLG_WallpaperBlur";

// Dan Google Cloud OAuth iOS Client ID vao day (vd: @"123456789-xxxx.apps.googleusercontent.com")
// de tat ca moi nguoi chi can an "Dang nhap voi Google" la vao thang khong can nhap gi them:
static NSString *const kZLGDefaultGoogleClientID = @"431489350519-eap06o6bo20j4rc26r7rkgt0pauri8e7.apps.googleusercontent.com";
static NSString *const kPrefGoogleClientID = @"ZLG_GoogleClientID";
static NSString *const kPrefGoogleAccessToken = @"ZLG_GoogleAccessToken";
static NSString *const kPrefGoogleRefreshToken = @"ZLG_GoogleRefreshToken";
static NSString *const kPrefGoogleTokenExpiry = @"ZLG_GoogleTokenExpiry";
static NSString *const kPrefGoogleUserName = @"ZLG_GoogleUserName";
static NSString *const kPrefGoogleUserEmail = @"ZLG_GoogleUserEmail";
static NSString *const kPrefGoogleDriveFreeGB = @"ZLG_GoogleDriveFreeGB";
static NSString *const kPrefGoogleUserAvatarURL = @"ZLG_GoogleUserAvatarURL";
static NSString *const kPrefAutoBackup = @"ZLG_AutoBackup";
static NSString *const kPrefLastAutoBackupModTime = @"ZLG_LastAutoBackupModTime";
static NSString *const kPrefLastAutoBackupSig = @"ZLG_LastAutoBackupSig";
static NSString *const kPrefLastAutoBackupRunTime = @"ZLG_LastAutoBackupRunTime";
static BOOL gBackupInProgress = NO;
static NSTimer *gAutoBackupTimer = nil;
static NSString *const kPrefBackgroundLocation = @"ZLG_BackgroundLocation";
static NSString *const kPrefCallConfirm = @"ZLG_CallConfirm";
static NSString *const kPrefAntiRecall = @"ZLG_AntiRecall";
static NSString *const kPrefGhostMode = @"ZLG_GhostMode";
static NSString *const kPrefRecallOpacity = @"ZLG_RecallOpacity";
static NSString *const kPrefRecalledMsgIDs = @"ZLG_RecalledMsgIDs_v5";
static NSString *const kPrefCustomNotifSoundName = @"ZLG_CustomNotifSoundName";
static NSString *const kPrefCustomFontName = @"ZLG_CustomFontName";
static NSString *const kPrefCustomFontFile = @"ZLG_CustomFontFile";
static NSString *const kPrefCustomFontDisplay = @"ZLG_CustomFontDisplay";
static NSString *gZLGActiveCustomFontPSName = nil;
static NSString *zlg_fontsDir(void);
static BOOL zlg_registerFontFileAtURL(NSURL *url, NSString **outPSName, NSString **outErr);
static NSString *const kPrefCustomNotifSoundFile = @"ZLG_CustomNotifSoundFile";
static NSString *const kPrefCustomRingtoneName = @"ZLG_CustomRingtoneName";
static NSString *const kPrefCustomRingtoneFile = @"ZLG_CustomRingtoneFile";
static AVAudioPlayer *gZLGPreviewPlayer = nil;
static IMP orig_UNContentSetSound = NULL;
static IMP orig_AVAudioPlayerInitURL = NULL;
static IMP orig_CXConfigSetRingtone = NULL;
static IMP orig_CXReportIncomingCall = NULL;
static IMP orig_UNRequestWithID = NULL;
static IMP orig_AVAudioPlayerInitURLHint = NULL;
static IMP orig_CXConfigGetRingtone = NULL;
static IMP orig_ZCloudFileLimit = NULL;
static NSString *const kPrefZCloudUnlock = @"ZLG_ZCloudUnlock";
static NSString *const kPrefCallRecord = @"ZLG_CallRecord";

static NSString *zlg_librarySoundsDir(void) {
    NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [lib stringByAppendingPathComponent:@"Sounds"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

static NSString *zlg_customSoundPathForKey(NSString *fileKey) {
    NSString *fn = [[NSUserDefaults standardUserDefaults] stringForKey:fileKey];
    if (fn.length == 0) return nil;
    NSString *p = [zlg_librarySoundsDir() stringByAppendingPathComponent:fn];
    return [[NSFileManager defaultManager] fileExistsAtPath:p] ? p : nil;
}

static void zlg_cleanupOldSoundsWithPrefix(NSString *prefix) {
    if (prefix.length == 0) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = zlg_librarySoundsDir();
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:dir error:nil];
    for (NSString *name in items) {
        if ([name hasPrefix:prefix]) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:name] error:nil];
        }
    }
}

static NSString *zlg_uniqueSoundFileName(BOOL isRingtone, NSString *ext) {
    NSString *safeExt = (ext.length > 0) ? ext.lowercaseString : @"wav";
    long long ts = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
    return [NSString stringWithFormat:@"%@%lld.%@", isRingtone ? @"zlg_ring_" : @"zlg_notif_", ts, safeExt];
}

static NSString *zlg_writePresetWavToLibrarySounds(NSString *presetId, NSString *destFileName) {
    NSString *path = [zlg_librarySoundsDir() stringByAppendingPathComponent:destFileName];
    const int sampleRate = 44100;
    double duration = 0.65;
    if ([presetId hasPrefix:@"ring_"]) duration = 2.0;
    int numSamples = (int)(sampleRate * duration);
    NSMutableData *pcm = [NSMutableData dataWithLength:(NSUInteger)numSamples * 2];
    int16_t *samples = (int16_t *)pcm.mutableBytes;

    for (int i = 0; i < numSamples; i++) {
        double t = (double)i / (double)sampleRate;
        double val = 0.0;
        if ([presetId isEqualToString:@"notif_glass"]) {
            double f = (t < 0.14) ? 1046.5 : 1318.5;
            double env = (t < 0.14) ? exp(-t * 10.0) : exp(-(t - 0.14) * 7.5);
            val = sin(2.0 * M_PI * f * t) * env;
        } else if ([presetId isEqualToString:@"notif_crystal"]) {
            double f = (t < 0.12) ? 880.0 : 1318.5;
            double env = (t < 0.12) ? exp(-t * 12.0) : exp(-(t - 0.12) * 6.5);
            val = (sin(2.0 * M_PI * f * t) + 0.35 * sin(2.0 * M_PI * f * 2.0 * t)) * 0.7 * env;
        } else if ([presetId isEqualToString:@"notif_pop"]) {
            double f = (t < 0.09) ? 698.46 : 1046.5;
            double env = exp(-t * 11.0);
            val = sin(2.0 * M_PI * f * t) * env;
        } else if ([presetId isEqualToString:@"notif_tritone"]) {
            double f = (t < 0.13) ? 987.77 : ((t < 0.26) ? 1174.66 : 1479.98);
            double env = exp(-fmod(t, 0.13) * 8.0) * (t < 0.60 ? 1.0 : 0.0);
            val = sin(2.0 * M_PI * f * t) * env;
        } else if ([presetId isEqualToString:@"ring_classic"]) {
            double pulse = (fmod(t, 1.0) < 0.45 && (int)(t * 20) % 2 == 0) ? 1.0 : 0.0;
            val = (sin(2.0 * M_PI * 440.0 * t) + sin(2.0 * M_PI * 480.0 * t)) * 0.45 * pulse;
        } else if ([presetId isEqualToString:@"ring_marimba"]) {
            int step = (int)(t / 0.22) % 4;
            double freqs[4] = {523.25, 659.25, 783.99, 1046.50};
            double lt = fmod(t, 0.22);
            val = sin(2.0 * M_PI * freqs[step] * t) * exp(-lt * 10.0);
        } else if ([presetId isEqualToString:@"ring_silk"]) {
            double f = (fmod(t, 1.0) < 0.5) ? 587.33 : 880.0;
            double lt = fmod(t, 0.5);
            val = (sin(2.0 * M_PI * f * t) + 0.3 * sin(2.0 * M_PI * f * 2.0 * t)) * 0.7 * exp(-lt * 5.0);
        } else {
            int step = (int)(t / 0.25) % 4;
            double freqs[4] = {659.25, 783.99, 987.77, 1318.51};
            double lt = fmod(t, 0.25);
            val = sin(2.0 * M_PI * freqs[step] * t) * exp(-lt * 8.0);
        }
        int32_t s = (int32_t)(val * 24000.0);
        if (s > 32767) s = 32767;
        if (s < -32768) s = -32768;
        samples[i] = (int16_t)s;
    }

    uint32_t dataSize = (uint32_t)pcm.length;
    uint32_t riffSize = 36 + dataSize;
    uint16_t audioFmt = 1, channels = 1, blockAlign = 2, bits = 16;
    uint32_t byteRate = sampleRate * 2;
    uint32_t sr = sampleRate, fmtSize = 16;

    NSMutableData *wav = [NSMutableData dataWithCapacity:44 + dataSize];
    [wav appendBytes:"RIFF" length:4];
    [wav appendBytes:&riffSize length:4];
    [wav appendBytes:"WAVEfmt " length:8];
    [wav appendBytes:&fmtSize length:4];
    [wav appendBytes:&audioFmt length:2];
    [wav appendBytes:&channels length:2];
    [wav appendBytes:&sr length:4];
    [wav appendBytes:&byteRate length:4];
    [wav appendBytes:&blockAlign length:2];
    [wav appendBytes:&bits length:2];
    [wav appendBytes:"data" length:4];
    [wav appendBytes:&dataSize length:4];
    [wav appendData:pcm];
    [wav writeToFile:path atomically:YES];
    return path;
}

static void zlg_playPreviewSoundAtPath(NSString *path) {
    if (!path) return;
    @try {
        AVAudioSession *sess = [AVAudioSession sharedInstance];
        [sess setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
        [sess setActive:YES error:nil];
        NSURL *u = [NSURL fileURLWithPath:path];
        if (gZLGPreviewPlayer) {
            [gZLGPreviewPlayer stop];
            gZLGPreviewPlayer = nil;
        }
        gZLGPreviewPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:u error:nil];
        [gZLGPreviewPlayer prepareToPlay];
        [gZLGPreviewPlayer play];
    } @catch (NSException *e) {}
}

static void zlg_extractAudioFromVideoToLibrarySounds(NSURL *videoURL, BOOL isRingtone, NSString *displayName, void (^completion)(BOOL ok, NSString * _Nullable outPath, NSString * _Nullable errMsg)) {
    if (!videoURL) {
        if (completion) completion(NO, nil, @"Không tìm thấy file video.");
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:videoURL options:nil];
    if ([asset tracksWithMediaType:AVMediaTypeAudio].count == 0) {
        if (completion) completion(NO, nil, @"Video này không có âm thanh.");
        return;
    }
    NSString *prefix = isRingtone ? @"zlg_ring_" : @"zlg_notif_";
    zlg_cleanupOldSoundsWithPrefix(prefix);
    NSString *destName = zlg_uniqueSoundFileName(isRingtone, @"m4a");
    NSString *destPath = [zlg_librarySoundsDir() stringByAppendingPathComponent:destName];
    [[NSFileManager defaultManager] removeItemAtPath:destPath error:nil];

    AVAssetExportSession *exporter = [[AVAssetExportSession alloc] initWithAsset:asset presetName:AVAssetExportPresetAppleM4A];
    if (!exporter) {
        if (completion) completion(NO, nil, @"Không tạo được bộ tách âm thanh.");
        return;
    }
    exporter.outputURL = [NSURL fileURLWithPath:destPath];
    exporter.outputFileType = AVFileTypeAppleM4A;

    // iOS custom notification / CallKit sounds must be <= 30 seconds
    CMTime dur = asset.duration;
    double maxSec = isRingtone ? 29.0 : 28.0;
    if (CMTIME_IS_VALID(dur) && CMTimeGetSeconds(dur) > maxSec) {
        exporter.timeRange = CMTimeRangeMake(kCMTimeZero, CMTimeMakeWithSeconds(maxSec, 600));
    }

    [exporter exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (exporter.status == AVAssetExportSessionStatusCompleted && [[NSFileManager defaultManager] fileExistsAtPath:destPath]) {
                NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
                [ud setObject:(displayName.length > 0 ? displayName : destName) forKey:(isRingtone ? kPrefCustomRingtoneName : kPrefCustomNotifSoundName)];
                [ud setObject:destName forKey:(isRingtone ? kPrefCustomRingtoneFile : kPrefCustomNotifSoundFile)];
                [ud synchronize];
                zlg_playPreviewSoundAtPath(destPath);
                if (completion) completion(YES, destPath, nil);
            } else {
                NSString *msg = exporter.error.localizedDescription ?: @"Không tách được âm thanh từ video.";
                if (completion) completion(NO, nil, msg);
            }
        });
    }];
}
static NSMutableSet<NSString *> *gBlacklistedSharedIDs = nil;
static NSMutableArray<NSString *> *gZLGDebugLogs = nil;

static void zlg_log(NSString *fmt, ...) {
    if (!fmt) return;
    va_list args;
    va_start(args, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gZLGDebugLogs) gZLGDebugLogs = [NSMutableArray array];
        static NSDateFormatter *df = nil;
        static dispatch_once_t dfOnce;
        dispatch_once(&dfOnce, ^{
            df = [[NSDateFormatter alloc] init];
            df.dateFormat = @"HH:mm:ss";
        });
        NSString *line = [NSString stringWithFormat:@"[%@] %@", [df stringFromDate:[NSDate date]], msg];
        [gZLGDebugLogs addObject:line];
        if (gZLGDebugLogs.count > 250) [gZLGDebugLogs removeObjectAtIndex:0];
    });
}

static NSString *zlg_dumpObjectSummary(id obj, int maxFields) {
    if (!obj) return @"nil";
    NSMutableArray *parts = [NSMutableArray array];
    Class cls = [obj class];
    [parts addObject:[NSString stringWithFormat:@"cls=%@", NSStringFromClass(cls)]];
    unsigned int pCount = 0;
    objc_property_t *props = class_copyPropertyList(cls, &pCount);
    int added = 0;
    if (props) {
        for (unsigned int i = 0; i < pCount && added < maxFields; i++) {
            const char *pn = property_getName(props[i]);
            if (!pn) continue;
            NSString *pName = [NSString stringWithUTF8String:pn];
            @try {
                if ([obj respondsToSelector:NSSelectorFromString(pName)]) {
                    id val = [obj valueForKey:pName];
                    if (val) {
                        NSString *vs = ([val isKindOfClass:[NSString class]] || [val isKindOfClass:[NSNumber class]])
                            ? [NSString stringWithFormat:@"%@", val]
                            : NSStringFromClass([val class]);
                        if (vs.length > 40) vs = [vs substringToIndex:40];
                        [parts addObject:[NSString stringWithFormat:@"p:%@=%@", pName, vs]];
                        added++;
                    }
                }
            } @catch (NSException *e) {}
        }
        free(props);
    }
    unsigned int iCount = 0;
    Ivar *ivars = class_copyIvarList(cls, &iCount);
    if (ivars) {
        for (unsigned int i = 0; i < iCount && added < maxFields * 2; i++) {
            const char *in = ivar_getName(ivars[i]);
            const char *it = ivar_getTypeEncoding(ivars[i]);
            if (!in || !it) continue;
            NSString *iName = [NSString stringWithUTF8String:in];
            if (it[0] == '@') {
                id val = object_getIvar(obj, ivars[i]);
                if (val) {
                    NSString *vs = ([val isKindOfClass:[NSString class]] || [val isKindOfClass:[NSNumber class]])
                        ? [NSString stringWithFormat:@"%@", val]
                        : NSStringFromClass([val class]);
                    if (vs.length > 40) vs = [vs substringToIndex:40];
                    [parts addObject:[NSString stringWithFormat:@"i:%@=%@", iName, vs]];
                    added++;
                }
            } else if (it[0] == 'q' || it[0] == 'Q' || it[0] == 'l' || it[0] == 'L') {
                ptrdiff_t off = ivar_getOffset(ivars[i]);
                int64_t num = *(const int64_t *)((const char *)(__bridge const void *)obj + off);
                if (num != 0) {
                    [parts addObject:[NSString stringWithFormat:@"i:%@=%lld", iName, num]];
                    added++;
                }
            }
        }
        free(ivars);
    }
    return [parts componentsJoinedByString:@" | "];
}
static const NSInteger kRecallTrashTag = 926099;
static uint64_t gZLGRecallEpoch = 1;
static const void *kCellRecallEpochKey = &kCellRecallEpochKey;
static const void *kCellRecallResultKey = &kCellRecallResultKey;
static const void *kCellRecallTimeKey = &kCellRecallTimeKey;
static IMP origTableCellPrepareForReuse = NULL;
static IMP origCollCellPrepareForReuse = NULL;
static NSMutableSet<NSString *> *gRecalledMsgIDs = nil;
static NSMutableSet<NSString *> *gRecalledTexts = nil;
static BOOL gZLGAllowCallBypass = NO;
static NSString *gBackupStatusBanner = nil;

static const NSInteger kStatsOverlayTag = 926030;
static const NSInteger kSettingsButtonTag = 926031;
static const NSInteger kInjectedBadgeLabelTag = 926032;
static const NSInteger kPrivacyBlurTag = 926050;
static const NSInteger kHeaderLeftPillTag = 926061;
static const NSInteger kHeaderRightPillTag = 926062;
static const NSInteger kBubbleGlassTag = 926070;
static const NSInteger kChatInputGlassTag = 926071;
static const NSInteger kAppWallpaperWindowTag = 926080;
static const NSInteger kChatWallpaperTag = 926082;
static const NSInteger kWallpaperDimTag = 926081;

static const void *kSavedTabTitleKey = &kSavedTabTitleKey;
static const void *kOriginalVCsKey = &kOriginalVCsKey;
static const void *kSavedTabImageKey = &kSavedTabImageKey;
static const void *kSavedTabSelImageKey = &kSavedTabSelImageKey;
static const void *kSavedVCTabTitleKey = &kSavedVCTabTitleKey;
static const void *kNavGlassAppliedKey = &kNavGlassAppliedKey;
static const void *kLinkedPillKey = &kLinkedPillKey;
static const void *kPillDarkModeKey = &kPillDarkModeKey;
static const void *kSpringHookedKey = &kSpringHookedKey;
static const void *kSavedBubbleBgKey = &kSavedBubbleBgKey;
static const void *kSavedBubbleImgKey = &kSavedBubbleImgKey;

static IMP origObjectForInfoKey = NULL;
static IMP origScrollLayout = NULL;
static IMP origVisualEffectLayout = NULL;
static IMP origTabBarLayout = NULL;
static IMP origNavBarLayout = NULL;
static IMP origVCViewWillAppear = NULL;
static IMP origVCViewDidAppear = NULL;
static IMP origVCViewDidLayoutSubviews = NULL;
static IMP origTableCellLayout = NULL;
static IMP origCollCellLayout = NULL;
static IMP origCollReusableLayout = NULL;
static IMP origTBCSetVCs = NULL;
static IMP origTBCViewWillAppear = NULL;
static IMP origTBCSetSelectedVC = NULL;
static IMP origTBCSetSelectedIndex = NULL;
static IMP origViewSetBgColor = NULL;
static IMP origViewDidMoveToWindow = NULL;
static IMP origTableCellSetBgView = NULL;
static IMP origTableCellSetBgColor = NULL;
static IMP origHeaderFooterLayout = NULL;
static IMP origViewSetTintColor = NULL;
static IMP origLabelSetTextColor = NULL;
static IMP origImageViewSetTintColor = NULL;
static IMP origGradSetColors = NULL;
static IMP origControlSendAction = NULL;
static IMP origControlSendUIAction = NULL;
static IMP origWindowSendEvent = NULL;

static NSTimer *gStatsTimer = nil;
static __weak UITabBar *gCurrentTabBar = nil;
static __weak UITabBarController *gCurrentTabBarController = nil;

static UIImage *gCachedChatWallpaper = nil;
static BOOL gChatWallpaperChecked = NO;
static BOOL gChatWallpaperIsLight = NO;
static UIImage *gCachedAppWallpaper = nil;
static BOOL gAppWallpaperChecked = NO;
static BOOL gAppWallpaperIsLight = NO;
static const NSInteger kSearchBackdropTag = 926072;
static const NSInteger kPinnedGlassTag = 926073;

static BOOL isCurrentWallpaperLight(BOOL isChat);
static UIImage *loadWallpaperImage(BOOL isChat);

#pragma mark - Preferences

static BOOL prefShowDockLabels(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefShowDockLabels] == nil) return YES;
    return [ud boolForKey:kPrefShowDockLabels];
}

static BOOL prefGlassNavBar(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefGlassNavBar] == nil) return YES;
    return [ud boolForKey:kPrefGlassNavBar];
}

static BOOL gPrefCacheValid = NO;
static BOOL gCachedGlassBubbles = YES;
static BOOL gCachedDisableGlass = NO;
static BOOL gCachedAntiRecall = YES;
static UIColor *gCachedAccentColor = nil;
static BOOL gAccentCacheValid = NO;

static void zlg_invalidatePrefCache(void) {
    gPrefCacheValid = NO;
    gAccentCacheValid = NO;
}

static void zlg_ensurePrefCache(void) {
    if (gPrefCacheValid) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    gCachedGlassBubbles = ([ud objectForKey:kPrefGlassBubbles] == nil) ? YES : [ud boolForKey:kPrefGlassBubbles];
    gCachedDisableGlass = [ud boolForKey:kPrefDisableLiquidGlass];
    gCachedAntiRecall = ([ud objectForKey:kPrefAntiRecall] == nil) ? YES : [ud boolForKey:kPrefAntiRecall];
    gPrefCacheValid = YES;
}

static BOOL prefGlassBubbles(void) {
    zlg_ensurePrefCache();
    return gCachedGlassBubbles;
}

static BOOL prefDisableLiquidGlass(void) {
    zlg_ensurePrefCache();
    return gCachedDisableGlass;
}

static BOOL prefShowRAM(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPrefShowRAM];
}

static BOOL prefBlurSwitcher(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPrefBlurSwitcher];
}

static BOOL prefCallConfirm(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefCallConfirm] == nil) return YES;
    return [ud boolForKey:kPrefCallConfirm];
}

static BOOL prefAntiRecall(void) {
    zlg_ensurePrefCache();
    return gCachedAntiRecall;
}

static BOOL prefGhostMode(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPrefGhostMode];
}

static BOOL prefZCloudUnlock(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefZCloudUnlock] == nil) return YES;
    return [ud boolForKey:kPrefZCloudUnlock];
}

static BOOL prefCallRecord(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefCallRecord] == nil) return YES;
    return [ud boolForKey:kPrefCallRecord];
}

static CGFloat prefRecallOpacity(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefRecallOpacity] == nil) return 0.50;
    CGFloat v = (CGFloat)[ud floatForKey:kPrefRecallOpacity];
    return MAX(0.20, MIN(1.0, v));
}

static void zlg_loadRecalledMsgIDsIfNeeded(void) {
    if (gRecalledMsgIDs) return;
    NSArray *arr = [[NSUserDefaults standardUserDefaults] arrayForKey:kPrefRecalledMsgIDs];
    gRecalledMsgIDs = arr ? [NSMutableSet setWithArray:arr] : [NSMutableSet set];
}

static BOOL zlg_isExcludedFieldName(NSString *name) {
    if (!name) return YES;
    NSString *clean = [name hasPrefix:@"_"] ? [name substringFromIndex:1] : name;
    NSString *low = clean.lowercaseString;
    return [low containsString:@"thread"] || [low containsString:@"user"] ||
           [low containsString:@"sender"] || [low containsString:@"owner"] || [low containsString:@"fuid"] || [low containsString:@"tuid"] ||
           [low containsString:@"group"] || [low containsString:@"room"] ||
           [low containsString:@"conv"] || [low containsString:@"chat"] ||
           [low containsString:@"peer"] || [low containsString:@"from"] ||
           [low containsString:@"target"] || [low containsString:@"avatar"] ||
           [low containsString:@"icon"] || [low containsString:@"session"] ||
           [low containsString:@"account"] || [low containsString:@"device"] ||
           [low containsString:@"time"] || [low containsString:@"date"] ||
           [low containsString:@"width"] || [low containsString:@"height"] ||
           [low containsString:@"size"] || [low containsString:@"color"] ||
           [low containsString:@"font"] || [low containsString:@"index"] ||
           [low containsString:@"section"] || [low containsString:@"row"] ||
           [low containsString:@"count"] || [low containsString:@"type"] ||
           [low containsString:@"status"] || [low containsString:@"state"];
}

static BOOL zlg_isCandidateIDFieldName(NSString *name) {
    if (!name || zlg_isExcludedFieldName(name)) return NO;
    NSString *clean = [name hasPrefix:@"_"] ? [name substringFromIndex:1] : name;
    NSString *low = clean.lowercaseString;
    return [low isEqualToString:@"clientid"] ||
           [low isEqualToString:@"globalid"] ||
           [low isEqualToString:@"composekey"] ||
           [low isEqualToString:@"globalmsgid"] ||
           [low isEqualToString:@"globalmessageid"] ||
           [low isEqualToString:@"msgid"] ||
           [low isEqualToString:@"messageid"] ||
           [low isEqualToString:@"climsgid"] ||
           [low isEqualToString:@"localmsgid"] ||
           [low isEqualToString:@"servermsgid"];
}

static BOOL zlg_isModelSubFieldName(NSString *low) {
    if ([low containsString:@"superview"] || [low containsString:@"window"] ||
        [low containsString:@"responder"] || [low containsString:@"delegate"] ||
        [low containsString:@"datasource"] || [low containsString:@"controller"] ||
        [low containsString:@"tableview"] || [low containsString:@"collectionview"] ||
        [low containsString:@"layer"] || [low containsString:@"trait"] ||
        [low containsString:@"constraint"] || [low containsString:@"gesture"]) {
        return NO;
    }
    return [low containsString:@"model"] || [low containsString:@"entity"] ||
           [low containsString:@"msg"] || [low containsString:@"message"] ||
           [low containsString:@"item"] || [low containsString:@"data"] ||
           [low containsString:@"node"] || [low containsString:@"layout"] ||
           [low containsString:@"bubble"] || [low containsString:@"cell"] ||
           [low containsString:@"info"] || [low containsString:@"object"] ||
           [low containsString:@"undo"] || [low containsString:@"list"];
}

static BOOL zlg_looksLikeMessageIDString(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length < 10 || s.length > 80) return NO;
    if ([s isEqualToString:@"0"] || [s isEqualToString:@"-1"]) return NO;
    return YES;
}

static void zlg_getCachedFieldsForClass(Class cls, NSArray<NSString *> **outIDProps, NSArray<NSString *> **outSubProps, NSArray<NSDictionary *> **outIDIvars) {
    static NSMutableDictionary<NSString *, NSArray *> *sIDPropCache = nil;
    static NSMutableDictionary<NSString *, NSArray *> *sSubPropCache = nil;
    static NSMutableDictionary<NSString *, NSArray *> *sIDIvarCache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sIDPropCache = [NSMutableDictionary dictionary];
        sSubPropCache = [NSMutableDictionary dictionary];
        sIDIvarCache = [NSMutableDictionary dictionary];
    });
    NSString *cName = NSStringFromClass(cls);
    NSArray *cachedIDs = sIDPropCache[cName];
    NSArray *cachedSubs = sSubPropCache[cName];
    NSArray *cachedIvars = sIDIvarCache[cName];
    if (cachedIDs && cachedSubs && cachedIvars) {
        *outIDProps = cachedIDs;
        *outSubProps = cachedSubs;
        if (outIDIvars) *outIDIvars = cachedIvars;
        return;
    }
    NSMutableArray *idProps = [NSMutableArray array];
    NSMutableArray *subProps = [NSMutableArray array];
    unsigned int pCount = 0;
    objc_property_t *props = class_copyPropertyList(cls, &pCount);
    if (props) {
        for (unsigned int i = 0; i < pCount; i++) {
            const char *pn = property_getName(props[i]);
            if (!pn) continue;
            NSString *pName = [NSString stringWithUTF8String:pn];
            NSString *low = pName.lowercaseString;
            if (zlg_isCandidateIDFieldName(pName)) [idProps addObject:pName];
            else if (zlg_isModelSubFieldName(low)) [subProps addObject:pName];
        }
        free(props);
    }
    NSMutableArray *idIvars = [NSMutableArray array];
    if (![cls isSubclassOfClass:[UIView class]]) {
        unsigned int iCount = 0;
        Ivar *ivars = class_copyIvarList(cls, &iCount);
        if (ivars) {
            for (unsigned int i = 0; i < iCount; i++) {
                const char *in = ivar_getName(ivars[i]);
                const char *it = ivar_getTypeEncoding(ivars[i]);
                if (!in || !it) continue;
                NSString *iName = [NSString stringWithUTF8String:in];
                if (!zlg_isCandidateIDFieldName(iName)) continue;
                if (it[0] == '@' || it[0] == 'q' || it[0] == 'Q' || it[0] == 'l' || it[0] == 'L') {
                    ptrdiff_t off = ivar_getOffset(ivars[i]);
                    [idIvars addObject:@{@"ptr": [NSValue valueWithPointer:(void *)ivars[i]], @"off": @((long long)off), @"type": @((int)it[0])}];
                }
            }
            free(ivars);
        }
    }
    sIDPropCache[cName] = idProps;
    sSubPropCache[cName] = subProps;
    sIDIvarCache[cName] = idIvars;
    *outIDProps = idProps;
    *outSubProps = subProps;
    if (outIDIvars) *outIDIvars = idIvars;
}

static void zlg_collectIDsAndSubObjects(id obj, NSMutableSet<NSString *> *idsOut, NSMutableArray *subsOut) {
    if (!obj) return;
    if ([obj isKindOfClass:[NSArray class]]) {
        for (id el in (NSArray *)obj) {
            if ([el isKindOfClass:[NSString class]] && zlg_looksLikeMessageIDString((NSString *)el)) {
                [idsOut addObject:(NSString *)el];
            } else if ([el isKindOfClass:[NSNumber class]] && [(NSNumber *)el longLongValue] > 1000000000LL) {
                [idsOut addObject:[(NSNumber *)el stringValue]];
            } else if (el) {
                [subsOut addObject:el];
            }
        }
        return;
    }
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *dict = (NSDictionary *)obj;
        for (id k in dict) {
            NSString *ks = [k isKindOfClass:[NSString class]] ? (NSString *)k : [k description];
            id v = dict[k];
            if (!v) continue;
            if (zlg_isCandidateIDFieldName(ks)) {
                if ([v isKindOfClass:[NSString class]] && zlg_looksLikeMessageIDString((NSString *)v)) [idsOut addObject:(NSString *)v];
                else if ([v isKindOfClass:[NSNumber class]] && [(NSNumber *)v longLongValue] > 1000000000LL) [idsOut addObject:[(NSNumber *)v stringValue]];
            } else if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]]) {
                [subsOut addObject:v];
            }
        }
        return;
    }

    Class cls = [obj class];
    NSString *cName = NSStringFromClass(cls);
    if ([cName hasPrefix:@"NS"] || [cName hasPrefix:@"__NS"] || [cName hasPrefix:@"CA"] ||
        [cName isEqualToString:@"UIView"] || [cName isEqualToString:@"UILabel"] || [cName isEqualToString:@"UIImageView"]) {
        return;
    }

    NSArray<NSString *> *idProps = nil;
    NSArray<NSString *> *subProps = nil;
    NSArray<NSDictionary *> *idIvars = nil;
    zlg_getCachedFieldsForClass(cls, &idProps, &subProps, &idIvars);

    for (NSString *pName in idProps) {
        @try {
            SEL s = NSSelectorFromString(pName);
            if (![obj respondsToSelector:s]) continue;
            id val = [obj valueForKey:pName];
            if (!val || val == obj) continue;
            if ([val isKindOfClass:[NSString class]] && zlg_looksLikeMessageIDString((NSString *)val)) {
                [idsOut addObject:(NSString *)val];
            } else if ([val isKindOfClass:[NSNumber class]] && [(NSNumber *)val longLongValue] > 1000000000LL) {
                [idsOut addObject:[(NSNumber *)val stringValue]];
            }
        } @catch (NSException *e) {}
    }
    for (NSString *pName in subProps) {
        @try {
            SEL s = NSSelectorFromString(pName);
            if (![obj respondsToSelector:s]) continue;
            id val = [obj valueForKey:pName];
            if (val && val != obj && ![val isKindOfClass:[NSValue class]] &&
                ![val isKindOfClass:[NSString class]] && ![val isKindOfClass:[NSNumber class]]) {
                [subsOut addObject:val];
            }
        } @catch (NSException *e) {}
    }

    for (NSDictionary *ivInfo in idIvars) {
        int t = [ivInfo[@"type"] intValue];
        if (t == '@') {
            Ivar iv = (Ivar)[ivInfo[@"ptr"] pointerValue];
            id val = object_getIvar(obj, iv);
            if ([val isKindOfClass:[NSString class]] && zlg_looksLikeMessageIDString((NSString *)val)) {
                [idsOut addObject:(NSString *)val];
            } else if ([val isKindOfClass:[NSNumber class]] && [(NSNumber *)val longLongValue] > 1000000000LL) {
                [idsOut addObject:[(NSNumber *)val stringValue]];
            }
        } else {
            ptrdiff_t off = (ptrdiff_t)[ivInfo[@"off"] longLongValue];
            int64_t num = *(const int64_t *)((const char *)(__bridge const void *)obj + off);
            if (num > 1000000000LL) {
                [idsOut addObject:[NSString stringWithFormat:@"%lld", num]];
            }
        }
    }
}

static void zlg_addRecalledIDsFromObject(id obj, int depth) {
    if (!obj || depth > 2) return;
    zlg_loadRecalledMsgIDsIfNeeded();
    if (!gBlacklistedSharedIDs) gBlacklistedSharedIDs = [NSMutableSet set];
    NSMutableSet<NSString *> *foundIDs = [NSMutableSet set];
    NSMutableArray *subs = [NSMutableArray array];
    zlg_collectIDsAndSubObjects(obj, foundIDs, subs);
    BOOL added = NO;
    for (NSString *mid in foundIDs) {
        if ([gBlacklistedSharedIDs containsObject:mid]) continue;
        if (![gRecalledMsgIDs containsObject:mid]) {
            [gRecalledMsgIDs addObject:mid];
            added = YES;
        }
    }
    if (added) {
        gZLGRecallEpoch++;
        NSArray *all = gRecalledMsgIDs.allObjects;
        if (all.count > 500) {
            all = [all subarrayWithRange:NSMakeRange(all.count - 500, 500)];
            gRecalledMsgIDs = [NSMutableSet setWithArray:all];
        }
        [[NSUserDefaults standardUserDefaults] setObject:all forKey:kPrefRecalledMsgIDs];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
    if (depth < 2) {
        for (id sub in subs) {
            zlg_addRecalledIDsFromObject(sub, depth + 1);
        }
    }
}

static void zlg_extractIDsRecursive(id obj, int depth, NSMutableSet<NSString *> *outIDs) {
    if (!obj || depth > 2) return;
    NSMutableArray *subs = [NSMutableArray array];
    zlg_collectIDsAndSubObjects(obj, outIDs, subs);
    if (depth == 0 && ([obj isKindOfClass:[UITableViewCell class]] || [obj isKindOfClass:[UICollectionViewCell class]])) {
        UIView *cv = [obj isKindOfClass:[UITableViewCell class]] ? ((UITableViewCell *)obj).contentView : ((UICollectionViewCell *)obj).contentView;
        for (UIView *sv in cv.subviews) {
            zlg_collectIDsAndSubObjects(sv, outIDs, subs);
        }
    }
    if (depth < 2) {
        for (id sub in subs) {
            zlg_extractIDsRecursive(sub, depth + 1, outIDs);
        }
    }
}

static BOOL zlg_isObjectRecalled(id obj, int depth) {
    if (!obj) return NO;
    zlg_loadRecalledMsgIDsIfNeeded();
    if (gRecalledMsgIDs.count == 0) return NO;
    NSMutableSet<NSString *> *foundIDs = [NSMutableSet set];
    zlg_extractIDsRecursive(obj, 0, foundIDs);
    for (NSString *mid in foundIDs) {
        if ([gRecalledMsgIDs containsObject:mid]) return YES;
    }
    return NO;
}

static void zlg_installZaloBehaviorHooks(void);
static void zlg_refreshVisibleChatCells(void);

static BOOL prefWallpaperBlur(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefWallpaperBlur] == nil) return YES;
    return [ud boolForKey:kPrefWallpaperBlur];
}

static BOOL isTabIndexHidden(NSInteger idx) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if (idx == 1) return [ud boolForKey:kPrefHideTabContacts];
    if (idx == 2) return [ud boolForKey:kPrefHideTabDiscovery];
    if (idx == 3) return [ud boolForKey:kPrefHideTabNewsfeed];
    return NO;
}

static UIColor *colorFromHex(NSString *hex) {
    if (hex.length != 6) return nil;
    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hex];
    if (![scanner scanHexInt:&rgb]) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

static NSString *hexFromColor(UIColor *color) {
    if (!color) return nil;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return [NSString stringWithFormat:@"%02X%02X%02X",
            (int)round(r * 255.0),
            (int)round(g * 255.0),
            (int)round(b * 255.0)];
}

static UIColor *prefAccentColor(void) {
    if (!gAccentCacheValid) {
        NSString *hex = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefAccentHex];
        gCachedAccentColor = colorFromHex(hex);
        gAccentCacheValid = YES;
    }
    return gCachedAccentColor;
}

#pragma mark - Window & Helpers

static UIWindow *activeKeyWindow(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            scene.activationState == UISceneActivationStateForegroundActive) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            for (UIWindow *w in ws.windows) {
                if (w.tag == 997701 || w.windowLevel >= UIWindowLevelAlert) continue;
                if (w.isKeyWindow) return w;
            }
            for (UIWindow *w in ws.windows) {
                if (w.tag == 997701 || w.windowLevel >= UIWindowLevelAlert) continue;
                if (!w.hidden) return w;
            }
            if (ws.windows.firstObject && ws.windows.firstObject.tag != 997701) return ws.windows.firstObject;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.windows.firstObject) return ws.windows.firstObject;
        }
    }
    return nil;
}

static UIViewController *topMostViewController(void) {
    UIWindow *win = activeKeyWindow();
    UIViewController *topVC = win.rootViewController;
    while (topVC.presentedViewController) {
        topVC = topVC.presentedViewController;
    }
    return topVC;
}

static UIViewController *zlg_activeLeafViewController(void) {
    UIViewController *vc = topMostViewController();
    for (int i = 0; i < 10 && vc; i++) {
        if (vc.presentedViewController) {
            vc = vc.presentedViewController;
        } else if ([vc isKindOfClass:[UITabBarController class]] && ((UITabBarController *)vc).selectedViewController) {
            vc = ((UITabBarController *)vc).selectedViewController;
        } else if ([vc isKindOfClass:[UINavigationController class]] && ((UINavigationController *)vc).topViewController) {
            vc = ((UINavigationController *)vc).topViewController;
        } else {
            break;
        }
    }
    return vc;
}

static UIViewController *findOwningViewController(UIView *view) {
    UIResponder *r = view;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]]) {
            return (UIViewController *)r;
        }
        r = [r nextResponder];
    }
    return nil;
}

static BOOL isContainerOrSystemVC(UIViewController *vc) {
    if (!vc) return YES;
    if ([vc isKindOfClass:[UINavigationController class]] ||
        [vc isKindOfClass:[UITabBarController class]] ||
        [vc isKindOfClass:[UIPageViewController class]] ||
        [vc isKindOfClass:[UISplitViewController class]] ||
        [vc isKindOfClass:[UIAlertController class]] ||
        [vc isKindOfClass:[UIDocumentPickerViewController class]] ||
        [vc isKindOfClass:[UIActivityViewController class]]) {
        return YES;
    }
    NSString *clsName = NSStringFromClass([vc class]);
    return [clsName containsString:@"ZLGSettings"] ||
           [clsName hasPrefix:@"DOC"] ||
           [clsName containsString:@"DocumentPicker"] ||
           [clsName containsString:@"DocumentBrowser"] ||
           [clsName containsString:@"FileProvider"] ||
           [clsName containsString:@"RemoteView"] ||
           [clsName containsString:@"QLPreview"] ||
           [clsName containsString:@"SFSafari"] ||
           [clsName containsString:@"AVPlayer"] ||
           [clsName containsString:@"UIInputWindow"] ||
           [clsName containsString:@"PHPicker"] ||
           [clsName containsString:@"UIColorPicker"] ||
           [clsName containsString:@"Keyboard"] ||
           [clsName containsString:@"TUI"] ||
           [clsName containsString:@"Assistant"] ||
           [clsName containsString:@"TextEffects"] ||
           [clsName containsString:@"EditingOverlay"] ||
           [clsName containsString:@"_UI"];
}

static BOOL isKeyboardOrSystemWindowView(UIView *v) {
    if (!v) return NO;
    if (v.window) {
        if (v.window.windowLevel >= 10.0) return YES;
        NSString *wCls = NSStringFromClass([v.window class]);
        if ([wCls containsString:@"Keyboard"] ||
            [wCls containsString:@"TextEffects"] ||
            [wCls containsString:@"Remote"] ||
            [wCls containsString:@"Input"]) {
            return YES;
        }
    }
    UIView *cur = v;
    for (int i = 0; i < 8 && cur; i++) {
        NSString *cls = NSStringFromClass([cur class]);
        if ([cls hasPrefix:@"UIKB"] ||
            [cls hasPrefix:@"UIKeyboard"] ||
            [cls hasPrefix:@"UIInput"] ||
            [cls hasPrefix:@"TUI"] ||
            [cls hasPrefix:@"_UIKeyboard"] ||
            [cls hasPrefix:@"_UIRemoteKeyboard"] ||
            [cls containsString:@"InputSet"]) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static BOOL isInZLGSettings(UIView *view) {
    if (isKeyboardOrSystemWindowView(view)) return YES;
    UIViewController *vc = findOwningViewController(view);
    while (vc) {
        NSString *clsName = NSStringFromClass([vc class]);
        if ([clsName containsString:@"ZLGSettings"] ||
            [clsName containsString:@"PHPicker"] ||
            [clsName containsString:@"UIColorPicker"] ||
            [vc isKindOfClass:[UIAlertController class]]) {
            return YES;
        }
        vc = vc.parentViewController;
    }
    return NO;
}

static BOOL isChatListClassName(NSString *name) {
    return [name localizedCaseInsensitiveContainsString:@"ChatList"] ||
           [name localizedCaseInsensitiveContainsString:@"ConversationList"] ||
           [name localizedCaseInsensitiveContainsString:@"DialogList"] ||
           [name localizedCaseInsensitiveContainsString:@"RecentList"] ||
           [name localizedCaseInsensitiveContainsString:@"Tab"] ||
           [name localizedCaseInsensitiveContainsString:@"Home"] ||
           [name localizedCaseInsensitiveContainsString:@"Main"] ||
           [name localizedCaseInsensitiveContainsString:@"Search"] ||
           [name localizedCaseInsensitiveContainsString:@"Contact"] ||
           [name localizedCaseInsensitiveContainsString:@"Setting"] ||
           [name localizedCaseInsensitiveContainsString:@"Profile"];
}

static BOOL isChatClassName(NSString *name) {
    if ([name localizedCaseInsensitiveContainsString:@"ChatList"] ||
        [name localizedCaseInsensitiveContainsString:@"ConversationList"] ||
        [name localizedCaseInsensitiveContainsString:@"DialogList"] ||
        [name localizedCaseInsensitiveContainsString:@"RecentList"] ||
        [name localizedCaseInsensitiveContainsString:@"Search"] ||
        [name localizedCaseInsensitiveContainsString:@"Setting"]) {
        return NO;
    }
    return [name localizedCaseInsensitiveContainsString:@"Chat"] ||
           [name localizedCaseInsensitiveContainsString:@"Conversation"] ||
           [name localizedCaseInsensitiveContainsString:@"Message"] ||
           [name localizedCaseInsensitiveContainsString:@"Thread"] ||
           [name localizedCaseInsensitiveContainsString:@"Room"] ||
           [name localizedCaseInsensitiveContainsString:@"Talk"] ||
           [name localizedCaseInsensitiveContainsString:@"Dialog"];
}

static BOOL isRootTabChildVC(UIViewController *vc) {
    if (!vc || !vc.tabBarController) return NO;
    UIViewController *navOrRoot = vc.navigationController ?: vc;
    if ([vc.tabBarController.viewControllers containsObject:navOrRoot]) {
        if (!vc.navigationController || vc.navigationController.viewControllers.firstObject == vc) {
            return YES;
        }
    }
    return NO;
}

static BOOL hasBottomChatInputInView(UIView *root, CGFloat rootH, int depth) {
    if (!root || depth > 10 || root.hidden) return NO;
    BOOL isInputControl = [root isKindOfClass:[UITextView class]] || [root isKindOfClass:[UITextField class]];
    BOOL isChatPlaceholder = NO;
    if (!isInputControl && [root isKindOfClass:[UILabel class]]) {
        NSString *txt = ((UILabel *)root).text;
        if ([txt isEqualToString:@"Message"] || [txt isEqualToString:@"Nhắn tin"] ||
            [txt isEqualToString:@"Tin nhắn"]) {
            isChatPlaceholder = YES;
        }
    }
    if ((isInputControl || isChatPlaceholder) && root.bounds.size.width > 40.0) {
        if (!root.window) return isInputControl;
        CGRect r = [root convertRect:root.bounds toView:root.window];
        CGFloat minRatio = isChatPlaceholder ? 0.55 : 0.35;
        if (r.origin.y > root.window.bounds.size.height * minRatio) {
            return YES;
        }
    }
    for (UIView *sub in root.subviews) {
        if (hasBottomChatInputInView(sub, rootH, depth + 1)) return YES;
    }
    return NO;
}

static BOOL isChatViewController(UIViewController *vc) {
    if (!vc || isContainerOrSystemVC(vc)) return NO;
    if (isRootTabChildVC(vc)) return NO;
    NSString *selfCls = NSStringFromClass([vc class]);
    // Explicit chat-list screens are never chat rooms
    if ([selfCls localizedCaseInsensitiveContainsString:@"ChatList"] ||
        [selfCls localizedCaseInsensitiveContainsString:@"ConversationList"] ||
        [selfCls localizedCaseInsensitiveContainsString:@"DialogList"] ||
        [selfCls localizedCaseInsensitiveContainsString:@"RecentList"]) {
        return NO;
    }
    UIViewController *cur = vc;
    for (int i = 0; i < 4 && cur; i++) {
        if (i > 0 && isContainerOrSystemVC(cur)) break;
        NSString *cls = NSStringFromClass([cur class]);
        if (isChatClassName(cls)) return YES;
        cur = cur.parentViewController;
    }
    BOOL isPushedOrChatContainer = vc.hidesBottomBarWhenPushed ||
        (vc.navigationController && vc.navigationController.viewControllers.count > 1) ||
        (vc.presentingViewController != nil);
    if (isPushedOrChatContainer && vc.isViewLoaded && vc.view.window) {
        if (hasBottomChatInputInView(vc.view, vc.view.bounds.size.height, 0)) {
            return YES;
        }
    }
    return NO;
}

static BOOL isSearchViewController(UIViewController *vc) {
    if (!vc) return NO;
    NSString *name = NSStringFromClass([vc class]);
    return [name localizedCaseInsensitiveContainsString:@"Search"];
}

static BOOL isPhotoViewerController(UIViewController *vc) {
    if (!vc) return NO;
    NSString *name = NSStringFromClass([vc class]);
    return [name localizedCaseInsensitiveContainsString:@"Photo"] ||
           [name localizedCaseInsensitiveContainsString:@"Media"] ||
           [name localizedCaseInsensitiveContainsString:@"ImageViewer"] ||
           [name localizedCaseInsensitiveContainsString:@"Preview"] ||
           [name localizedCaseInsensitiveContainsString:@"Browser"] ||
           [name localizedCaseInsensitiveContainsString:@"Gallery"] ||
           [name localizedCaseInsensitiveContainsString:@"Album"] ||
           [name localizedCaseInsensitiveContainsString:@"Asset"] ||
           [name localizedCaseInsensitiveContainsString:@"Picker"] ||
           [name localizedCaseInsensitiveContainsString:@"Camera"] ||
           [name localizedCaseInsensitiveContainsString:@"Picture"] ||
           [name localizedCaseInsensitiveContainsString:@"Viewer"] ||
           [name localizedCaseInsensitiveContainsString:@"Zoom"] ||
           [name localizedCaseInsensitiveContainsString:@"Lightbox"] ||
           [name localizedCaseInsensitiveContainsString:@"FullScreen"];
}

static BOOL isModalPopupOrSheetVC(UIViewController *vc) {
    if (!vc) return NO;
    UIViewController *cur = vc;
    for (int i = 0; i < 4 && cur; i++) {
        NSString *name = NSStringFromClass([cur class]);
        if ([name localizedCaseInsensitiveContainsString:@"Sheet"] ||
            [name localizedCaseInsensitiveContainsString:@"ActionSheet"] ||
            [name localizedCaseInsensitiveContainsString:@"Popup"] ||
            [name localizedCaseInsensitiveContainsString:@"Popover"] ||
            [name localizedCaseInsensitiveContainsString:@"Dialog"] ||
            [name localizedCaseInsensitiveContainsString:@"Alert"] ||
            [name localizedCaseInsensitiveContainsString:@"Reaction"] ||
            [name localizedCaseInsensitiveContainsString:@"Menu"] ||
            [name localizedCaseInsensitiveContainsString:@"Modal"] ||
            [name localizedCaseInsensitiveContainsString:@"Bottom"] ||
            [name localizedCaseInsensitiveContainsString:@"Emoji"] ||
            [name localizedCaseInsensitiveContainsString:@"Sticker"]) {
            return YES;
        }
        if (cur.presentingViewController != nil) {
            UIModalPresentationStyle st = cur.modalPresentationStyle;
            if (st == UIModalPresentationOverFullScreen ||
                st == UIModalPresentationOverCurrentContext ||
                st == UIModalPresentationPopover ||
                st == UIModalPresentationFormSheet ||
                st == UIModalPresentationPageSheet) {
                return YES;
            }
            if (cur.isViewLoaded && cur.view.bounds.size.height > 10.0 &&
                cur.view.bounds.size.height < [UIScreen mainScreen].bounds.size.height * 0.88) {
                return YES;
            }
        }
        cur = cur.parentViewController;
    }
    return NO;
}

static BOOL isInsideSheetOrOverlayView(UIView *v) {
    if (!v) return NO;
    UIWindow *win = v.window ?: activeKeyWindow();
    UIView *rootView = win ? win.rootViewController.view : nil;
    UIView *cur = v;
    for (int i = 0; i < 12 && cur; i++) {
        if (cur == rootView || cur == win) break;
        if (cur.superview == win && rootView && cur != rootView) {
            NSUInteger curIdx = [win.subviews indexOfObject:cur];
            NSUInteger rootIdx = [win.subviews indexOfObject:rootView];
            if (curIdx != NSNotFound && rootIdx != NSNotFound && curIdx > rootIdx) {
                return YES;
            }
        }
        NSString *cls = NSStringFromClass([cur class]);
        if ([cls localizedCaseInsensitiveContainsString:@"ActionSheet"] ||
            [cls localizedCaseInsensitiveContainsString:@"BottomSheet"] ||
            [cls localizedCaseInsensitiveContainsString:@"Popup"] ||
            [cls localizedCaseInsensitiveContainsString:@"Popover"] ||
            [cls localizedCaseInsensitiveContainsString:@"ContextMenu"] ||
            [cls localizedCaseInsensitiveContainsString:@"MessageMenu"] ||
            [cls localizedCaseInsensitiveContainsString:@"Reaction"] ||
            [cls localizedCaseInsensitiveContainsString:@"Emoji"] ||
            [cls localizedCaseInsensitiveContainsString:@"Sticker"] ||
            [cls localizedCaseInsensitiveContainsString:@"Dialog"] ||
            [cls localizedCaseInsensitiveContainsString:@"Modal"]) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static BOOL isDarkColor(UIColor *color) {
    if (!color) return NO;
    CGFloat r = 1.0, g = 1.0, b = 1.0, a = 0.0, w = 1.0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        return (a > 0.75 && r < 0.12 && g < 0.12 && b < 0.12);
    }
    if ([color getWhite:&w alpha:&a]) {
        return (a > 0.75 && w < 0.12);
    }
    return NO;
}

static BOOL isNeutralOpaqueBackground(UIColor *color) {
    if (!color) return NO;
    UIColor *resolved = color;
    if (@available(iOS 13.0, *)) {
        resolved = [color resolvedColorWithTraitCollection:[UITraitCollection currentTraitCollection]];
    }
    CGFloat r = 0, g = 0, b = 0, a = 0, w = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        if (a < 0.75) return NO;
        // Neutral white, gray, or dark background (not blue/accent)
        return (fabs(r - g) < 0.06 && fabs(g - b) < 0.06);
    }
    if ([resolved getWhite:&w alpha:&a]) {
        return (a >= 0.75);
    }
    return NO;
}

static BOOL isDarkNeutralTextColor(UIColor *color, CGFloat *outBrightness) {
    if (!color) return NO;
    UIColor *resolved = color;
    if (@available(iOS 13.0, *)) {
        resolved = [color resolvedColorWithTraitCollection:[UITraitCollection currentTraitCollection]];
    }
    CGFloat r = 0, g = 0, b = 0, a = 0, w = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        if (a < 0.35) return NO;
        if (fabs(r - g) < 0.14 && fabs(g - b) < 0.14) {
            CGFloat lum = (r + g + b) / 3.0;
            if (lum < 0.66) {
                if (outBrightness) *outBrightness = lum;
                return YES;
            }
        }
        return NO;
    }
    if ([resolved getWhite:&w alpha:&a]) {
        if (a >= 0.35 && w < 0.66) {
            if (outBrightness) *outBrightness = w;
            return YES;
        }
    }
    return NO;
}

static BOOL isLightColor(UIColor *bg) {
    if (!bg) return NO;
    UIColor *resolved = bg;
    if (@available(iOS 13.0, *)) {
        resolved = [bg resolvedColorWithTraitCollection:[UITraitCollection currentTraitCollection]];
    }
    CGFloat r = 0, g = 0, b = 0, a = 0, w = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        return (a > 0.65 && r > 0.72 && g > 0.72 && b > 0.72);
    }
    if ([resolved getWhite:&w alpha:&a]) {
        return (a > 0.65 && w > 0.72);
    }
    return NO;
}

static BOOL isInsideOpaqueLightSurface(UIView *v) {
    UIView *cur = v.superview;
    for (int i = 0; i < 10 && cur; i++) {
        if ([cur isKindOfClass:[UIWindow class]] || [cur isKindOfClass:[UITabBar class]]) {
            break;
        }
        if (isLightColor(cur.backgroundColor)) return YES;
        if (cur.layer.backgroundColor && isLightColor([UIColor colorWithCGColor:cur.layer.backgroundColor])) return YES;
        cur = cur.superview;
    }
    return NO;
}

static BOOL isLightNeutralTextColor(UIColor *color, CGFloat *outBrightness) {
    if (!color) return NO;
    UIColor *resolved = color;
    if (@available(iOS 13.0, *)) {
        resolved = [color resolvedColorWithTraitCollection:[UITraitCollection currentTraitCollection]];
    }
    CGFloat r = 0, g = 0, b = 0, a = 0, w = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        if (a < 0.35) return NO;
        if (fabs(r - g) < 0.14 && fabs(g - b) < 0.14) {
            CGFloat lum = (r + g + b) / 3.0;
            if (lum > 0.55) {
                if (outBrightness) *outBrightness = lum;
                return YES;
            }
        }
        return NO;
    }
    if ([resolved getWhite:&w alpha:&a]) {
        if (a >= 0.35 && w > 0.55) {
            if (outBrightness) *outBrightness = w;
            return YES;
        }
    }
    return NO;
}

static BOOL isInsideOpaqueDarkSurface(UIView *v) {
    UIView *cur = v.superview;
    for (int i = 0; i < 6 && cur; i++) {
        if ([cur isKindOfClass:[UITableView class]] ||
            [cur isKindOfClass:[UICollectionView class]] ||
            [cur isKindOfClass:[UITableViewCell class]] ||
            [cur isKindOfClass:[UICollectionViewCell class]] ||
            [cur isKindOfClass:[UITabBar class]]) {
            break;
        }
        UIColor *bg = cur.backgroundColor;
        if (bg) {
            UIColor *resolved = bg;
            if (@available(iOS 13.0, *)) {
                resolved = [bg resolvedColorWithTraitCollection:[UITraitCollection currentTraitCollection]];
            }
            CGFloat r = 0, g = 0, b = 0, a = 0, w = 0;
            if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
                if (a > 0.70 && r < 0.22 && g < 0.22 && b < 0.22) return YES;
            } else if ([resolved getWhite:&w alpha:&a]) {
                if (a > 0.70 && w < 0.22) return YES;
            }
        }
        cur = cur.superview;
    }
    return NO;
}

static UIColor *adaptiveTextColorForView(UIColor *orig, UIView *v) {
    if (!orig || !v || isInZLGSettings(v)) return nil;
    // Keep 100% native iOS/Zalo text colors everywhere; only fix genuine white-on-white inside light popovers
    if (isInsideOpaqueLightSurface(v)) {
        CGFloat lum = 0.0;
        if (isLightNeutralTextColor(orig, &lum) && lum > 0.65) {
            return [UIColor colorWithWhite:0.08 alpha:0.94];
        }
    }
    return nil;
}

static BOOL isZaloBlueColor(UIColor *color) {
    if (!color) return NO;
    UIColor *resolved = color;
    if (@available(iOS 13.0, *)) {
        resolved = [color resolvedColorWithTraitCollection:[UITraitCollection currentTraitCollection]];
    }
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        return (a > 0.65 && b > 0.55 && b > r * 1.75 && r < 0.48 && g < 0.88);
    }
    return NO;
}

static BOOL rectNearlyEqual(CGRect a, CGRect b) {
    return fabs(a.origin.x - b.origin.x) < 0.8 &&
           fabs(a.origin.y - b.origin.y) < 0.8 &&
           fabs(a.size.width - b.size.width) < 0.8 &&
           fabs(a.size.height - b.size.height) < 0.8;
}

#pragma mark - Native iOS 26 UIGlassEffect Factory

static UIVisualEffect *createClearLiquidGlassEffect(BOOL interactive, UIColor *tintColor) {
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    SEL effectSel = @selector(effectWithStyle:);
    if (glassClass && [glassClass respondsToSelector:effectSel]) {
        id effect = ((id (*)(Class, SEL, NSInteger))objc_msgSend)(glassClass, effectSel, 1);
        if (effect) {
            SEL interactiveSel = @selector(setInteractive:);
            if ([effect respondsToSelector:interactiveSel]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(effect, interactiveSel, interactive);
            }
            SEL tintSel = @selector(setTintColor:);
            if ([effect respondsToSelector:tintSel]) {
                ((void (*)(id, SEL, UIColor *))objc_msgSend)(effect, tintSel, tintColor);
            }
            return (UIVisualEffect *)effect;
        }
    }
    return [UIBlurEffect effectWithStyle:(([UITraitCollection currentTraitCollection].userInterfaceStyle == UIUserInterfaceStyleDark) ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight)];
}

#pragma mark - Spring Bounce Target

static void animatePillSpring(UIControl *ctrl, BOOL pressed) {
    if (!ctrl) return;
    UIView *pill = objc_getAssociatedObject(ctrl, kLinkedPillKey);
    if (!pill) return;

    if (pressed) {
        [UIView animateWithDuration:0.15
                              delay:0.0
             usingSpringWithDamping:0.60
              initialSpringVelocity:0.9
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            pill.transform = CGAffineTransformMakeScale(1.10, 1.10);
            ctrl.transform = CGAffineTransformMakeScale(1.06, 1.06);
        } completion:nil];
    } else {
        [UIView animateWithDuration:0.34
                              delay:0.0
             usingSpringWithDamping:0.52
              initialSpringVelocity:0.7
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            pill.transform = CGAffineTransformIdentity;
            ctrl.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

@interface ZLGSpringHelper : NSObject
+ (instancetype)shared;
- (void)onControlTouchDown:(UIControl *)sender;
- (void)onControlTouchUp:(UIControl *)sender;
@end

@implementation ZLGSpringHelper

+ (instancetype)shared {
    static ZLGSpringHelper *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[ZLGSpringHelper alloc] init];
    });
    return inst;
}

- (void)onControlTouchDown:(UIControl *)sender {
    animatePillSpring(sender, YES);
}

- (void)onControlTouchUp:(UIControl *)sender {
    animatePillSpring(sender, NO);
}

@end

#pragma mark - Header Glass Pills

static BOOL zlg_applyNativeIOS26GlassEffect(UIVisualEffectView *pill, BOOL isDark) {
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (!glassCls) return NO;
    UIVisualEffect *eff = nil;
    SEL selStyle = NSSelectorFromString(@"effectWithStyle:");
    if ([glassCls respondsToSelector:selStyle]) {
        // 1 = UIGlassEffectStyleClear (transparent refractive Liquid Glass, never turns solid white over blue headers)
        eff = ((UIVisualEffect *(*)(id, SEL, NSInteger))objc_msgSend)(glassCls, selStyle, (NSInteger)1);
    }
    if (!eff) {
        eff = [[glassCls alloc] init];
    }
    if (!eff) return NO;
    SEL selInteractive = NSSelectorFromString(@"setInteractive:");
    if ([eff respondsToSelector:selInteractive]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(eff, selInteractive, YES);
    }
    SEL selTint = NSSelectorFromString(@"setTintColor:");
    if ([eff respondsToSelector:selTint]) {
        UIColor *tint = isDark ? [UIColor colorWithWhite:1.0 alpha:0.06] : [UIColor colorWithWhite:0.0 alpha:0.12];
        ((void (*)(id, SEL, UIColor *))objc_msgSend)(eff, selTint, tint);
    }
    // Always keep Dark polarity on white-icon headers so icons (<, gear, QR, +, Search) stay crisp & visible
    pill.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    pill.effect = eff;
    pill.alpha = 1.0;
    pill.backgroundColor = [UIColor clearColor];
    pill.layer.borderWidth = 0.0;
    pill.layer.borderColor = [UIColor clearColor].CGColor;
    return YES;
}

static void configureHeaderPillAppearance(UIVisualEffectView *pill, BOOL isDark) {
    if (!pill) return;
    if (!zlg_applyNativeIOS26GlassEffect(pill, isDark)) {
        pill.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        pill.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        pill.alpha = 0.55;
        pill.backgroundColor = [UIColor clearColor];
        pill.layer.borderWidth = 0.5;
        pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    }
    objc_setAssociatedObject(pill, kPillDarkModeKey, @(isDark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void removeHeaderGlassPillsInView(UIView *view) {
    if (!view) return;
    for (UIView *sub in [view.subviews copy]) {
        if (sub.tag == kHeaderLeftPillTag || sub.tag == kHeaderRightPillTag) {
            [sub removeFromSuperview];
        } else {
            removeHeaderGlassPillsInView(sub);
        }
    }
}

static BOOL hasExistingGlassEffect(UIView *view) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[UIVisualEffectView class]] && sub.tag != kHeaderLeftPillTag && sub.tag != kHeaderRightPillTag) {
            UIVisualEffect *eff = ((UIVisualEffectView *)sub).effect;
            if (eff && [NSStringFromClass([eff class]) containsString:@"Glass"]) {
                return YES;
            }
        }
    }
    return NO;
}

static BOOL isInsideIgnoredContainer(UIView *view) {
    UIView *cur = view.superview;
    while (cur) {
        if ([cur isKindOfClass:[UITableViewCell class]] ||
            [cur isKindOfClass:[UICollectionViewCell class]] ||
            [cur isKindOfClass:[UISearchBar class]] ||
            [cur isKindOfClass:[UITabBar class]]) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static void collectHeaderControls(UIView *view, UIWindow *win, CGFloat safeTop, NSMutableArray<UIControl *> *outControls, int depth) {
    if (!view || !win || depth > 8 || view.hidden || view.alpha < 0.05) return;
    if ([view isKindOfClass:[UITabBar class]] ||
        [view isKindOfClass:[UITableView class]] ||
        [view isKindOfClass:[UICollectionView class]] ||
        [view isKindOfClass:[UISearchBar class]]) {
        return;
    }

    if ([view isKindOfClass:[UIControl class]]) {
        if ([view isKindOfClass:[UISwitch class]] ||
            [view isKindOfClass:[UITextField class]] ||
            [view isKindOfClass:[UISegmentedControl class]] ||
            [view isKindOfClass:[UISlider class]]) {
            return;
        }
        UIControl *ctrl = (UIControl *)view;
        if ([ctrl isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)ctrl;
            if (btn.currentTitle.length > 0) return;
        }
        if (isInsideIgnoredContainer(ctrl) || hasExistingGlassEffect(ctrl) || (ctrl.superview && hasExistingGlassEffect(ctrl.superview))) return;

        CGRect r = [ctrl convertRect:ctrl.bounds toView:win];
        if (r.origin.y >= (safeTop - 18.0) && r.origin.y <= (safeTop + 56.0) &&
            r.size.width >= 22.0 && r.size.width <= 66.0 &&
            r.size.height >= 22.0 && r.size.height <= 54.0) {
            [outControls addObject:ctrl];
            return;
        }
    }

    for (UIView *sub in view.subviews) {
        collectHeaderControls(sub, win, safeTop, outControls, depth + 1);
    }
}

static UIView *anchorChildInHost(UIView *control, UIView *host) {
    UIView *cur = control;
    while (cur && cur.superview != host) {
        cur = cur.superview;
    }
    return cur;
}

static UIView *nonStackHostForView(UIView *v) {
    UIView *host = v.superview;
    while (host && [host isKindOfClass:[UIStackView class]]) {
        host = host.superview;
    }
    return host;
}

static void zlg_removeOtherPillsWithTag(UIView *root, NSInteger tag, UIView *keepHost) {
    if (!root) return;
    for (UIView *sub in [root.subviews copy]) {
        if (sub.tag == tag && sub.superview != keepHost) {
            [sub removeFromSuperview];
        } else {
            zlg_removeOtherPillsWithTag(sub, tag, keepHost);
        }
    }
}

static UIView *ensurePillInHost(UIView *host, NSInteger tag, CGRect frame, NSArray<UIControl *> *controls, BOOL isDark) {
    if (!host || controls.count == 0) return nil;
    UIView *anchor = anchorChildInHost(controls.firstObject, host);
    if (!anchor) return nil;
    if (host.window) zlg_removeOtherPillsWithTag(host.window, tag, host);

    UIVisualEffectView *pill = (UIVisualEffectView *)[host viewWithTag:tag];
    NSInteger minIdx = [host.subviews indexOfObject:anchor];
    for (UIControl *c in controls) {
        UIView *a = anchorChildInHost(c, host);
        if (a) {
            NSInteger idx = [host.subviews indexOfObject:a];
            if (idx != NSNotFound && (minIdx == NSNotFound || idx < minIdx)) {
                minIdx = idx;
                anchor = a;
            }
        }
    }

    if (!pill) {
        pill = [[UIVisualEffectView alloc] initWithEffect:nil];
        pill.tag = tag;
        pill.userInteractionEnabled = NO;
        pill.clipsToBounds = YES;
        pill.frame = frame;
        pill.layer.cornerRadius = frame.size.height / 2.0;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        pill.layer.zPosition = -1.0;
        configureHeaderPillAppearance(pill, isDark);
        [host insertSubview:pill belowSubview:anchor];
    } else {
        NSNumber *prevDark = objc_getAssociatedObject(pill, kPillDarkModeKey);
        if (!prevDark || prevDark.boolValue != isDark) {
            configureHeaderPillAppearance(pill, isDark);
        }
        if (CGAffineTransformIsIdentity(pill.transform) && !rectNearlyEqual(pill.frame, frame)) {
            pill.frame = frame;
            pill.layer.cornerRadius = frame.size.height / 2.0;
        }
        pill.layer.zPosition = -1.0;
        NSInteger pIdx = [host.subviews indexOfObject:pill];
        NSInteger aIdx = [host.subviews indexOfObject:anchor];
        if (pIdx != NSNotFound && aIdx != NSNotFound && pIdx > aIdx) {
            [host insertSubview:pill belowSubview:anchor];
        }
        if (pill.hidden) pill.hidden = NO;
        BOOL hasNativeGlass = (pill.effect && [NSStringFromClass([pill.effect class]) containsString:@"Glass"]);
        CGFloat targetAlpha = hasNativeGlass ? 1.0 : 0.55;
        if (fabs(pill.alpha - targetAlpha) > 0.02) pill.alpha = targetAlpha;
    }

    if (anchor.layer.zPosition < 10.0) anchor.layer.zPosition = 10.0;
    for (UIControl *c in controls) {
        UIView *a = anchorChildInHost(c, host);
        if (a && a.layer.zPosition < 10.0) a.layer.zPosition = 10.0;
        if (c.layer.zPosition < 10.0) c.layer.zPosition = 10.0;
        objc_setAssociatedObject(c, kLinkedPillKey, pill, OBJC_ASSOCIATION_ASSIGN);
        if (!objc_getAssociatedObject(c, kSpringHookedKey)) {
            objc_setAssociatedObject(c, kSpringHookedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [c addTarget:[ZLGSpringHelper shared] action:@selector(onControlTouchDown:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
            [c addTarget:[ZLGSpringHelper shared] action:@selector(onControlTouchUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        }
    }
    return pill;
}

static void updateHeaderGlassPillsForVC(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded || !vc.view.window) return;
    if (isContainerOrSystemVC(vc)) return;
    if (vc.view.bounds.size.width < 200.0 || vc.view.bounds.size.height < 200.0) return;

    UIView *navBar = vc.navigationController.navigationBar;

    if (prefDisableLiquidGlass() || !prefGlassNavBar() || isPhotoViewerController(vc)) {
        removeHeaderGlassPillsInView(vc.view);
        if (navBar) removeHeaderGlassPillsInView(navBar);
        return;
    }

    UIWindow *win = vc.view.window;
    CGFloat screenW = win.bounds.size.width;
    CGFloat safeTop = 48.0;
    if (@available(iOS 11.0, *)) {
        if (win.safeAreaInsets.top > 20.0) safeTop = win.safeAreaInsets.top;
    }

    NSMutableArray<UIControl *> *controls = [NSMutableArray array];
    collectHeaderControls(vc.view, win, safeTop, controls, 0);
    if (navBar && !navBar.hidden && navBar.alpha > 0.05) {
        collectHeaderControls(navBar, win, safeTop, controls, 0);
    }
    if (controls.count == 0) return;

    BOOL isDark = (vc.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) ||
                  isDarkColor(vc.view.backgroundColor);

    NSMutableArray<UIControl *> *leftControls = [NSMutableArray array];
    NSMutableArray<UIControl *> *rightControls = [NSMutableArray array];

    for (UIControl *c in controls) {
        CGRect r = [c convertRect:c.bounds toView:win];
        CGFloat cx = CGRectGetMidX(r);
        if (cx < screenW * 0.25) {
            [leftControls addObject:c];
        } else if (cx > screenW * 0.52) {
            [rightControls addObject:c];
        }
    }

    if (leftControls.count == 1) {
        UIControl *c = leftControls.firstObject;
        UIView *host = nonStackHostForView(c);
        if (host) {
            CGRect rInHost = [c convertRect:c.bounds toView:host];
            CGFloat side = MAX(36.0, MIN(42.0, MAX(rInHost.size.width, rInHost.size.height) + 4.0));
            CGFloat cx = CGRectGetMidX(rInHost);
            CGFloat cy = CGRectGetMidY(rInHost);
            CGRect f = CGRectMake(cx - side / 2.0, cy - side / 2.0, side, side);
            ensurePillInHost(host, kHeaderLeftPillTag, f, @[c], isDark);
        }
    } else {
        zlg_removeOtherPillsWithTag(win, kHeaderLeftPillTag, nil);
    }

    if (rightControls.count == 1) {
        UIControl *c = rightControls.firstObject;
        UIView *host = nonStackHostForView(c);
        if (host) {
            CGRect rInHost = [c convertRect:c.bounds toView:host];
            CGFloat side = MAX(36.0, MIN(42.0, MAX(rInHost.size.width, rInHost.size.height) + 4.0));
            CGFloat cx = CGRectGetMidX(rInHost);
            CGFloat cy = CGRectGetMidY(rInHost);
            CGRect f = CGRectMake(cx - side / 2.0, cy - side / 2.0, side, side);
            ensurePillInHost(host, kHeaderRightPillTag, f, @[c], isDark);
        }
    } else if (rightControls.count >= 2 && rightControls.count <= 4) {
        UIView *commonHost = nonStackHostForView(rightControls.firstObject);
        if (commonHost) {
            CGRect unionRect = CGRectNull;
            for (UIControl *c in rightControls) {
                CGRect rInHost = [c convertRect:c.bounds toView:commonHost];
                unionRect = CGRectIsNull(unionRect) ? rInHost : CGRectUnion(unionRect, rInHost);
            }
            if (!CGRectIsNull(unionRect) && unionRect.size.height <= 54.0) {
                CGFloat pillH = MAX(36.0, MIN(42.0, unionRect.size.height + 4.0));
                CGFloat cy = CGRectGetMidY(unionRect);
                CGRect f = CGRectMake(unionRect.origin.x - 6.0, cy - pillH / 2.0, unionRect.size.width + 12.0, pillH);
                ensurePillInHost(commonHost, kHeaderRightPillTag, f, rightControls, isDark);
            }
        }
    }
}

static void scheduleHeaderPillRefresh(UIViewController *vc) {
    if (!vc || isContainerOrSystemVC(vc)) return;
    __weak UIViewController *weakVC = vc;
    updateHeaderGlassPillsForVC(vc);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weakVC) updateHeaderGlassPillsForVC(weakVC);
    });
}

#pragma mark - Wallpaper Storage & Window-Level Engine

static NSString *wallpaperPath(BOOL isChat) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:(isChat ? @"ZLG_ChatWallpaper.jpg" : @"ZLG_AppWallpaper.jpg")];
}

static void invalidateWallpaperCache(BOOL isChat) {
    if (isChat) {
        gCachedChatWallpaper = nil;
        gChatWallpaperChecked = NO;
    } else {
        gCachedAppWallpaper = nil;
        gAppWallpaperChecked = NO;
    }
}

static BOOL computeImageIsLight(UIImage *img) {
    if (!img) return NO;
    const int size = 16;
    unsigned char buf[16 * 16 * 4] = {0};
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, size, size, 8, size * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, size, size), img.CGImage);
    CGContextRelease(ctx);
    double totalLum = 0.0;
    for (int i = 0; i < size * size; i++) {
        double r = buf[i * 4 + 0] / 255.0;
        double g = buf[i * 4 + 1] / 255.0;
        double b = buf[i * 4 + 2] / 255.0;
        totalLum += (0.299 * r + 0.587 * g + 0.114 * b);
    }
    double avg = totalLum / (double)(size * size);
    return (avg >= 0.48);
}

static UIImage *zlg_decodeDownsampledWallpaper(NSData *d) {
    if (!d) return nil;
    UIImage *raw = [UIImage imageWithData:d];
    if (!raw || !raw.CGImage) return raw;
    UIScreen *scr = [UIScreen mainScreen];
    CGFloat maxPx = MAX(scr.bounds.size.width, scr.bounds.size.height) * scr.scale;
    if (maxPx < 600.0) maxPx = 1200.0;
    CGFloat w = (CGFloat)CGImageGetWidth(raw.CGImage);
    CGFloat h = (CGFloat)CGImageGetHeight(raw.CGImage);
    CGFloat curMax = MAX(w, h);
    if (curMax <= maxPx * 1.15) return raw;
    CGFloat ratio = maxPx / curMax;
    CGSize target = CGSizeMake(floor(w * ratio), floor(h * ratio));
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *ren = [[UIGraphicsImageRenderer alloc] initWithSize:target format:fmt];
    return [ren imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [raw drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
}

static UIImage *loadWallpaperImage(BOOL isChat) {
    if (isChat) {
        if (!gChatWallpaperChecked) {
            gChatWallpaperChecked = YES;
            NSData *d = [NSData dataWithContentsOfFile:wallpaperPath(YES)];
            if (d) {
                gCachedChatWallpaper = zlg_decodeDownsampledWallpaper(d);
                gChatWallpaperIsLight = computeImageIsLight(gCachedChatWallpaper);
            } else {
                gChatWallpaperIsLight = NO;
            }
        }
        return gCachedChatWallpaper;
    } else {
        if (!gAppWallpaperChecked) {
            gAppWallpaperChecked = YES;
            NSData *d = [NSData dataWithContentsOfFile:wallpaperPath(NO)];
            if (d) {
                gCachedAppWallpaper = zlg_decodeDownsampledWallpaper(d);
                gAppWallpaperIsLight = computeImageIsLight(gCachedAppWallpaper);
            } else {
                gAppWallpaperIsLight = NO;
            }
        }
        return gCachedAppWallpaper;
    }
}

static BOOL isCurrentWallpaperLight(BOOL isChat) {
    if (isChat && loadWallpaperImage(YES) != nil) return gChatWallpaperIsLight;
    if (loadWallpaperImage(NO) != nil) return gAppWallpaperIsLight;
    return ([UITraitCollection currentTraitCollection].userInterfaceStyle != UIUserInterfaceStyleDark);
}

static BOOL hasWallpaperConfigured(BOOL isChat) {
    return [[NSFileManager defaultManager] fileExistsAtPath:wallpaperPath(isChat)];
}

static UIImage *downscaleWallpaperImage(UIImage *img, CGFloat maxDimension) {
    if (!img) return nil;
    CGFloat w = img.size.width;
    CGFloat h = img.size.height;
    if (w <= maxDimension && h <= maxDimension) return img;
    CGFloat scale = maxDimension / MAX(w, h);
    CGSize target = CGSizeMake(round(w * scale), round(h * scale));
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        [img drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
}

static void applyAppWallpaperToWindow(void) {
    UIWindow *win = activeKeyWindow();
    if (!win) return;

    UIImage *appImg = loadWallpaperImage(NO);
    UIImageView *bg = (UIImageView *)[win viewWithTag:kAppWallpaperWindowTag];
    if (!appImg) {
        if (bg) [bg removeFromSuperview];
        return;
    }

    if (!bg) {
        bg = [[UIImageView alloc] initWithFrame:win.bounds];
        bg.tag = kAppWallpaperWindowTag;
        bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        bg.contentMode = UIViewContentModeScaleAspectFill;
        bg.clipsToBounds = YES;
        bg.userInteractionEnabled = NO;
        [win insertSubview:bg atIndex:0];
    }
    if (bg.image != appImg) bg.image = appImg;
    if (!rectNearlyEqual(bg.frame, win.bounds)) bg.frame = win.bounds;
    if ([win.subviews indexOfObject:bg] != 0) {
        [win sendSubviewToBack:bg];
    }
    if (win.rootViewController.view) {
        win.rootViewController.view.backgroundColor = [UIColor clearColor];
    }

    UIVisualEffectView *dimView = (UIVisualEffectView *)[bg viewWithTag:kWallpaperDimTag];
    if (prefWallpaperBlur()) {
        BOOL isDarkUI = ([UITraitCollection currentTraitCollection].userInterfaceStyle == UIUserInterfaceStyleDark);
        UIBlurEffectStyle bStyle = isDarkUI ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight;
        if (!dimView) {
            dimView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:bStyle]];
            dimView.tag = kWallpaperDimTag;
            dimView.frame = bg.bounds;
            dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            dimView.userInteractionEnabled = NO;
            [bg addSubview:dimView];
        }
        dimView.effect = [UIBlurEffect effectWithStyle:bStyle];
        dimView.alpha = 0.72;
        dimView.backgroundColor = isDarkUI ? [UIColor colorWithWhite:0.0 alpha:0.12] : [UIColor colorWithWhite:1.0 alpha:0.12];
        dimView.hidden = NO;
    } else if (dimView) {
        dimView.hidden = YES;
    }
}

static void saveWallpaperImageAsync(UIImage *img, BOOL isChat, void (^completion)(void)) {
    NSString *path = wallpaperPath(isChat);
    if (!img) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        invalidateWallpaperCache(isChat);
        if (!isChat) applyAppWallpaperToWindow();
        if (completion) completion();
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *scaled = downscaleWallpaperImage(img, 1440.0);
        NSData *data = UIImageJPEGRepresentation(scaled, 0.85);
        [data writeToFile:path atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            invalidateWallpaperCache(isChat);
            if (!isChat) applyAppWallpaperToWindow();
            if (completion) completion();
        });
    });
}

static UIImage *generateGradientWallpaper(UIColor *topColor, UIColor *bottomColor) {
    CGSize sz = CGSizeMake(900.0, 1950.0);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext * _Nonnull ctx) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = @[(__bridge id)topColor.CGColor, (__bridge id)bottomColor.CGColor];
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(ctx.CGContext, grad, CGPointMake(0, 0), CGPointMake(sz.width * 0.4, sz.height), 0);
        CGGradientRelease(grad);
        CGColorSpaceRelease(cs);
    }];
}

static BOOL isSmallDecorativeOrControlView(UIView *v) {
    if (!v) return YES;
    if (v.tag == kBubbleGlassTag || v.tag == kChatInputGlassTag ||
        v.tag == kHeaderLeftPillTag || v.tag == kHeaderRightPillTag ||
        v.tag == kChatWallpaperTag || v.tag == kAppWallpaperWindowTag) return YES;
    if ([v isKindOfClass:[UISwitch class]] ||
        [v isKindOfClass:[UISlider class]] ||
        [v isKindOfClass:[UISegmentedControl class]] ||
        [v isKindOfClass:[UITextField class]] ||
        [v isKindOfClass:[UITextView class]] ||
        [v isKindOfClass:[UIVisualEffectView class]]) {
        return YES;
    }
    CGFloat w = v.bounds.size.width;
    CGFloat h = v.bounds.size.height;
    if (w > 0.1 && h > 0.1 && (h <= 2.5 || (w <= 68.0 && h <= 68.0))) {
        return YES;
    }
    return NO;
}

static BOOL isInsideCell(UIView *v) {
    UIView *cur = v.superview;
    for (int i = 0; i < 6 && cur; i++) {
        if ([cur isKindOfClass:[UITableViewCell class]] ||
            [cur isKindOfClass:[UICollectionViewCell class]] ||
            [cur isKindOfClass:[UITableViewHeaderFooterView class]]) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static void clearInputSublayers(CALayer *layer) {
    if (!layer) return;
    layer.backgroundColor = [UIColor clearColor].CGColor;
    layer.contents = nil;
    layer.borderWidth = 0.0;
    layer.borderColor = nil;
    for (CALayer *sl in layer.sublayers) {
        if ([sl isKindOfClass:[CAShapeLayer class]] || [sl isKindOfClass:[CAGradientLayer class]]) {
            sl.hidden = YES;
            sl.opacity = 0.0f;
        } else if (![sl isKindOfClass:[CATextLayer class]]) {
            sl.backgroundColor = [UIColor clearColor].CGColor;
            sl.contents = nil;
            sl.borderWidth = 0.0;
        }
    }
}

static void applyGlassToChatInputBar(UIView *bar, BOOL isDark) {
    if (!bar) return;
    // Restore original chat input bar appearance: remove injected input glass & do not strip subviews/text
    UIView *oldGlass = [bar viewWithTag:kChatInputGlassTag];
    while (oldGlass) {
        [oldGlass removeFromSuperview];
        oldGlass = [bar viewWithTag:kChatInputGlassTag];
    }
    return;
    UIVisualEffectView *existingGlass = (UIVisualEffectView *)[bar viewWithTag:kChatInputGlassTag];
    if (existingGlass && existingGlass.superview == bar && rectNearlyEqual(existingGlass.frame, bar.bounds)) {
        return;
    }
    bar.backgroundColor = [UIColor clearColor];
    bar.opaque = NO;
    clearInputSublayers(bar.layer);
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    int steps = 0;
    while (queue.count > 0 && steps < 300) {
        steps++;
        UIView *cur = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (cur.tag == kChatInputGlassTag) continue;
        if ([cur isKindOfClass:[UIVisualEffectView class]]) {
            UIVisualEffectView *vev = (UIVisualEffectView *)cur;
            vev.effect = nil;
            vev.backgroundColor = [UIColor clearColor];
            vev.contentView.backgroundColor = [UIColor clearColor];
            vev.hidden = YES;
            vev.alpha = 0.0;
            continue;
        }
        if ([cur isKindOfClass:[UILabel class]]) {
            cur.backgroundColor = [UIColor clearColor];
            cur.layer.backgroundColor = [UIColor clearColor].CGColor;
            cur.opaque = NO;
        } else if ([cur isKindOfClass:[UITextView class]] || [cur isKindOfClass:[UITextField class]]) {
            cur.backgroundColor = [UIColor clearColor];
            cur.opaque = NO;
            clearInputSublayers(cur.layer);
        } else if ([cur isKindOfClass:[UIImageView class]]) {
            if (cur.bounds.size.width >= 60.0 && cur.bounds.size.height >= 18.0) {
                ((UIImageView *)cur).image = nil;
                cur.backgroundColor = [UIColor clearColor];
                cur.opaque = NO;
                clearInputSublayers(cur.layer);
            }
        } else if ([cur isKindOfClass:[UIControl class]]) {
            if (cur.bounds.size.width >= 60.0 && cur.bounds.size.height >= 18.0) {
                cur.backgroundColor = [UIColor clearColor];
                cur.opaque = NO;
                clearInputSublayers(cur.layer);
                if ([cur isKindOfClass:[UIButton class]]) {
                    UIButton *btn = (UIButton *)cur;
                    [btn setBackgroundImage:nil forState:UIControlStateNormal];
                    [btn setBackgroundImage:nil forState:UIControlStateHighlighted];
                    [btn setBackgroundImage:nil forState:UIControlStateSelected];
                }
            }
        } else {
            cur.backgroundColor = [UIColor clearColor];
            cur.opaque = NO;
            clearInputSublayers(cur.layer);
        }
        if (cur.subviews.count > 0) {
            [queue addObjectsFromArray:cur.subviews];
        }
    }
    CGRect target = UIEdgeInsetsInsetRect(bar.bounds, UIEdgeInsetsMake(4.0, 10.0, 4.0, 10.0));
    if (target.size.height > 60.0) {
        target.size.height = 48.0;
    }
    UIVisualEffectView *glass = (UIVisualEffectView *)[bar viewWithTag:kChatInputGlassTag];
    UIColor *tint = [UIColor colorWithWhite:1.0 alpha:(isDark ? 0.08 : 0.14)];
    if (!glass) {
        glass = [[UIVisualEffectView alloc] initWithEffect:createClearLiquidGlassEffect(YES, tint)];
        glass.tag = kChatInputGlassTag;
        glass.userInteractionEnabled = NO;
        glass.clipsToBounds = YES;
        glass.frame = target;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
        glass.layer.cornerRadius = MIN(22.0, target.size.height / 2.0);
        glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.layer.borderWidth = 0.70;
        glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:(isDark ? 0.36 : 0.58)].CGColor;
        [bar insertSubview:glass atIndex:0];
    } else {
        if (!rectNearlyEqual(glass.frame, target)) glass.frame = target;
        glass.layer.cornerRadius = MIN(22.0, target.size.height / 2.0);
        if ([bar.subviews indexOfObject:glass] != 0) [bar sendSubviewToBack:glass];
    }
}

static void clearContainerBackgroundsForWallpaper(UIView *view, CGSize rootSize, BOOL isChat, int depth) {
    if (!view || depth > 12) return;
    if (view.tag == kChatWallpaperTag || view.tag == kAppWallpaperWindowTag ||
        view.tag == kHeaderLeftPillTag || view.tag == kHeaderRightPillTag ||
        view.tag == kChatInputGlassTag) return;
    if ([view isKindOfClass:[UITabBar class]] ||
        [view isKindOfClass:[UINavigationBar class]]) {
        return;
    }
    if ([view isKindOfClass:[UIVisualEffectView class]]) {
        if (!isChat) return;
        for (UIView *sub in view.subviews) {
            clearContainerBackgroundsForWallpaper(sub, rootSize, isChat, depth + 1);
        }
        return;
    }

    if ([view isKindOfClass:[UITableView class]] || [view isKindOfClass:[UICollectionView class]]) {
        view.backgroundColor = [UIColor clearColor];
        view.opaque = NO;
        for (UIView *sub in view.subviews) {
            if (![sub isKindOfClass:[UITableViewCell class]] &&
                ![sub isKindOfClass:[UICollectionViewCell class]] &&
                ![sub isKindOfClass:[UIImageView class]] &&
                sub.bounds.size.width >= rootSize.width * 0.65 &&
                sub.bounds.size.height >= 4.0 && sub.bounds.size.height <= 64.0) {
                sub.backgroundColor = [UIColor clearColor];
                sub.layer.backgroundColor = [UIColor clearColor].CGColor;
                sub.opaque = NO;
            }
        }
        if (!isChat && view.superview) {
            UIViewController *owner = findOwningViewController(view);
            if (!isSearchViewController(owner) && !isModalPopupOrSheetVC(owner)) {
                NSArray *siblings = view.superview.subviews;
                NSUInteger myIdx = [siblings indexOfObject:view];
                BOOL coveredBySibling = NO;
                for (NSUInteger i = myIdx + 1; i < siblings.count; i++) {
                    UIView *sib = siblings[i];
                    if (!sib.hidden && sib.alpha > 0.1 && sib.subviews.count > 0 &&
                        ([sib isKindOfClass:[UITableView class]] || [sib isKindOfClass:[UICollectionView class]])) {
                        CGRect inter = CGRectIntersection(view.frame, sib.frame);
                        if (!CGRectIsNull(inter) && inter.size.width >= view.bounds.size.width * 0.7 && inter.size.height >= view.bounds.size.height * 0.7) {
                            coveredBySibling = YES;
                            break;
                        }
                    }
                }
                view.alpha = coveredBySibling ? 0.0 : 1.0;
            }
        }

        return;
    }



    BOOL isTopHeaderBar = view.frame.origin.y <= 10.0 &&
                          view.bounds.size.width >= rootSize.width * 0.88 &&
                          view.bounds.size.height >= 40.0 &&
                          view.bounds.size.height <= 140.0;

    if (isTopHeaderBar) {
        view.backgroundColor = [UIColor clearColor];
        view.layer.backgroundColor = [UIColor clearColor].CGColor;
        view.opaque = NO;
        UIView *oldHb = [view viewWithTag:kPinnedGlassTag];
        if (oldHb) [oldHb removeFromSuperview];
        for (CALayer *subL in view.layer.sublayers) {
            if ([subL isKindOfClass:[CAGradientLayer class]]) {
                subL.hidden = YES;
                subL.opacity = 0.0f;
            }
        }
        for (UIView *sub in view.subviews) {
            if ([sub isKindOfClass:[UIImageView class]] && sub.bounds.size.width >= rootSize.width * 0.80) {
                sub.alpha = 0.0;
            } else if ([sub isKindOfClass:[UIVisualEffectView class]] &&
                       sub.tag != kHeaderLeftPillTag && sub.tag != kHeaderRightPillTag &&
                       sub.bounds.size.width >= rootSize.width * 0.70) {
                sub.hidden = YES;
                sub.alpha = 0.0;
            }
        }
    } else if (isChat && !prefDisableLiquidGlass() &&
               view.bounds.size.width >= rootSize.width * 0.70 &&
               view.bounds.size.height >= 34.0 &&
               view.bounds.size.height <= 140.0 &&
               ![view isKindOfClass:[UIControl class]] &&
               hasBottomChatInputInView(view, rootSize.height, 0)) {
        BOOL isDark = (view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        applyGlassToChatInputBar(view, isDark);
        return;
    } else if (isChat && view.frame.origin.y > 60.0 && view.frame.origin.y < 190.0 &&
               view.bounds.size.height >= 28.0 && view.bounds.size.height <= 115.0 && view.bounds.size.width >= rootSize.width * 0.50) {
        if (![view viewWithTag:kPinnedGlassTag]) {
            UIVisualEffectView *pg = [[UIVisualEffectView alloc] initWithEffect:createClearLiquidGlassEffect(NO, [UIColor colorWithWhite:(isCurrentWallpaperLight(YES) ? 1.0 : 0.1) alpha:0.25])];
            pg.tag = kPinnedGlassTag;
            pg.frame = view.bounds;
            pg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            pg.userInteractionEnabled = NO;
            pg.layer.cornerRadius = 14.0;
            pg.clipsToBounds = YES;
            [view insertSubview:pg atIndex:0];
        }
        view.backgroundColor = [UIColor clearColor];
        return;
    } else if (!isChat && !prefDisableLiquidGlass() &&
               ![view isKindOfClass:[UIImageView class]] &&
               ![view isKindOfClass:[UILabel class]] &&
               view.bounds.size.width >= 44.0 && view.bounds.size.width < rootSize.width * 0.92 &&
               view.bounds.size.height >= 28.0 && view.bounds.size.height <= 95.0 &&
               (view.layer.cornerRadius >= 10.0 || (view.bounds.size.width <= 68.0 && fabs(view.bounds.size.width - view.bounds.size.height) < 4.0)) &&
               (isNeutralOpaqueBackground(view.backgroundColor) || (view.layer.backgroundColor && isNeutralOpaqueBackground([UIColor colorWithCGColor:view.layer.backgroundColor])))) {
        if (![view viewWithTag:kPinnedGlassTag]) {
            UIVisualEffectView *cg = [[UIVisualEffectView alloc] initWithEffect:createClearLiquidGlassEffect(YES, nil)];
            cg.tag = kPinnedGlassTag;
            cg.frame = view.bounds;
            cg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            cg.userInteractionEnabled = NO;
            cg.layer.cornerRadius = MAX(14.0, view.layer.cornerRadius);
            cg.layer.cornerCurve = kCACornerCurveContinuous;
            cg.clipsToBounds = YES;
            [view insertSubview:cg atIndex:0];
        }
        view.backgroundColor = [UIColor clearColor];
        view.layer.backgroundColor = [UIColor clearColor].CGColor;
        view.opaque = NO;
        return;
    } else if (![view isKindOfClass:[UIImageView class]] &&
               ![view isKindOfClass:[UIControl class]] &&
               ![view isKindOfClass:[UILabel class]] &&
               view.bounds.size.width >= rootSize.width * 0.65 &&
               view.bounds.size.height >= 8.0 &&
               (isNeutralOpaqueBackground(view.backgroundColor) || (view.layer.backgroundColor && isNeutralOpaqueBackground([UIColor colorWithCGColor:view.layer.backgroundColor])) || view.bounds.size.height >= rootSize.height * 0.35)) {
        view.backgroundColor = [UIColor clearColor];
        view.layer.backgroundColor = [UIColor clearColor].CGColor;
        view.opaque = NO;
        view.clearsContextBeforeDrawing = NO;

    }

    for (UIView *sub in view.subviews) {
        clearContainerBackgroundsForWallpaper(sub, rootSize, isChat, depth + 1);
    }
}

static void brightenTextAndIconsInView(UIView *view, int depth) {
    if (!view || depth > 7 || view.hidden) return;
    if (isInZLGSettings(view)) return;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        UIColor *bright = adaptiveTextColorForView(lbl.textColor, lbl);
        if (bright) lbl.textColor = bright;
        return;
    }
    if ([view isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)view;
        if (iv.image && iv.image.renderingMode == UIImageRenderingModeAlwaysTemplate) {
            UIColor *bright = adaptiveTextColorForView(iv.tintColor, iv);
            if (bright) iv.tintColor = bright;
        }
        return;
    }
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)view;
        UIColor *tc = [btn titleColorForState:UIControlStateNormal];
        UIColor *bright = adaptiveTextColorForView(tc, btn);
        if (bright) [btn setTitleColor:bright forState:UIControlStateNormal];
    }
    for (UIView *sub in view.subviews) {
        brightenTextAndIconsInView(sub, depth + 1);
    }
}

static void makeCellTransparentRecursive(UIView *view, CGSize cellSize, int depth) {
    if (!view || depth > 7) return;
    if (view.tag == kBubbleGlassTag || view.tag == kChatInputGlassTag) return;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        UIColor *bright = adaptiveTextColorForView(lbl.textColor, lbl);
        if (bright) lbl.textColor = bright;
        return;
    }
    if (([view isKindOfClass:[UIControl class]] && view.bounds.size.width < cellSize.width * 0.65) ||
        [view isKindOfClass:[UIVisualEffectView class]] ||
        [view isKindOfClass:[UITextView class]] ||
        [view isKindOfClass:[UITextField class]]) {
        return;
    }
    if (view.bounds.size.height <= 2.5) return;

    if ([view isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)view;
        if (iv.bounds.size.width >= cellSize.width * 0.65 && iv.bounds.size.height >= cellSize.height * 0.65) {
            BOOL isStretchBg = (iv.image && (!UIEdgeInsetsEqualToEdgeInsets(iv.image.capInsets, UIEdgeInsetsZero) ||
                                             (iv.image.size.width <= 44.0 && iv.image.size.height <= 44.0)));
            if (isStretchBg) {
                iv.image = nil;
            }
            iv.backgroundColor = [UIColor clearColor];
            iv.layer.backgroundColor = [UIColor clearColor].CGColor;
            iv.opaque = NO;
        }
        return;
    }

    if ((view.bounds.size.width >= cellSize.width * 0.45 && view.bounds.size.height >= cellSize.height * 0.45) ||
        (view.bounds.size.width >= 120.0 && view.bounds.size.height >= 20.0 && isNeutralOpaqueBackground(view.backgroundColor))) {
        view.backgroundColor = [UIColor clearColor];
        view.layer.backgroundColor = [UIColor clearColor].CGColor;
        view.opaque = NO;
        view.clearsContextBeforeDrawing = NO;
        for (CALayer *subL in view.layer.sublayers) {
            if (![subL isKindOfClass:[CATextLayer class]]) {
                if (subL.backgroundColor && isNeutralOpaqueBackground([UIColor colorWithCGColor:subL.backgroundColor])) {
                    subL.backgroundColor = [UIColor clearColor].CGColor;
                }
                if ([subL isKindOfClass:[CAShapeLayer class]]) {
                    CAShapeLayer *sl = (CAShapeLayer *)subL;
                    if (sl.fillColor && isNeutralOpaqueBackground([UIColor colorWithCGColor:sl.fillColor])) {
                        sl.fillColor = [UIColor clearColor].CGColor;
                    }
                }
            }
        }
    }
    for (UIView *sub in view.subviews) {
        makeCellTransparentRecursive(sub, cellSize, depth + 1);
    }
}

static void makeCellTransparentForWallpaper(UIView *cell, UIView *contentView) {
    cell.backgroundColor = [UIColor clearColor];
    cell.layer.backgroundColor = [UIColor clearColor].CGColor;
    cell.opaque = NO;
    cell.clearsContextBeforeDrawing = NO;
    contentView.backgroundColor = [UIColor clearColor];
    contentView.layer.backgroundColor = [UIColor clearColor].CGColor;
    contentView.opaque = NO;
    contentView.clearsContextBeforeDrawing = NO;
    if ([cell isKindOfClass:[UITableViewCell class]]) {
        UITableViewCell *tc = (UITableViewCell *)cell;
        if (tc.backgroundView != nil) tc.backgroundView = nil;
        if (tc.selectedBackgroundView != nil) tc.selectedBackgroundView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    }
    for (UIView *sub in cell.subviews) {
        if (sub == contentView) continue;
        NSString *sCls = NSStringFromClass([sub class]);
        if ([sCls containsString:@"Background"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
            sub.backgroundColor = [UIColor clearColor];
        } else if (sub.bounds.size.width >= cell.bounds.size.width * 0.5 && isNeutralOpaqueBackground(sub.backgroundColor)) {
            sub.backgroundColor = [UIColor clearColor];
            sub.layer.backgroundColor = [UIColor clearColor].CGColor;
            sub.opaque = NO;
        }
    }
    makeCellTransparentRecursive(contentView, cell.bounds.size, 0);
}

static void applyWallpaperToVC(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded) return;
    if (isSearchViewController(vc) && loadWallpaperImage(NO) != nil) {
        UIImage *appImg = loadWallpaperImage(NO);
        UIView *oldBlur = [vc.view viewWithTag:kSearchBackdropTag];
        if (oldBlur && ![oldBlur isKindOfClass:[UIImageView class]]) {
            [oldBlur removeFromSuperview];
            oldBlur = nil;
        }
        UIImageView *sb = (UIImageView *)oldBlur;
        if (!sb) {
            sb = [[UIImageView alloc] initWithFrame:vc.view.bounds];
            sb.tag = kSearchBackdropTag;
            sb.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            sb.contentMode = UIViewContentModeScaleAspectFill;
            sb.clipsToBounds = YES;
            sb.userInteractionEnabled = NO;
            [vc.view insertSubview:sb atIndex:0];
        }
        if (sb.image != appImg) sb.image = appImg;
        if (!rectNearlyEqual(sb.frame, vc.view.bounds)) sb.frame = vc.view.bounds;
        if ([vc.view.subviews indexOfObject:sb] != 0) [vc.view sendSubviewToBack:sb];

        UIVisualEffectView *dimView = (UIVisualEffectView *)[sb viewWithTag:kWallpaperDimTag];
        if (prefWallpaperBlur()) {
            BOOL isDarkUI = (vc.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            if (!dimView) {
                dimView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:(isDarkUI ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight)]];
                dimView.tag = kWallpaperDimTag;
                dimView.frame = sb.bounds;
                dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                dimView.userInteractionEnabled = NO;
                dimView.alpha = 0.62;
                dimView.backgroundColor = isDarkUI ? [UIColor colorWithWhite:0.0 alpha:0.50] : [UIColor colorWithWhite:1.0 alpha:0.46];
                [sb addSubview:dimView];
            }
            dimView.hidden = NO;
        } else if (dimView) {
            dimView.hidden = YES;
        }

        vc.view.backgroundColor = [UIColor clearColor];
        clearContainerBackgroundsForWallpaper(vc.view, vc.view.bounds.size, NO, 0);
        __weak UIViewController *weakSearchVC = vc;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *sv = weakSearchVC;
            if (!sv || !sv.isViewLoaded) return;
            clearContainerBackgroundsForWallpaper(sv.view, sv.view.bounds.size, NO, 0);
        });
        return;
    }
    if (isContainerOrSystemVC(vc) || isPhotoViewerController(vc) || isModalPopupOrSheetVC(vc)) return;
    if (vc.view.window && vc.view.window != activeKeyWindow()) return;
    if (isKeyboardOrSystemWindowView(vc.view)) return;
    CGSize vcSize = vc.view.bounds.size;
    if (vcSize.width < 100.0 || vcSize.height < 100.0) {
        vcSize = [UIScreen mainScreen].bounds.size;
    }

    applyAppWallpaperToWindow();

    BOOL isChat = isChatViewController(vc);
    BOOL hasAppWall = (loadWallpaperImage(NO) != nil);
    UIImage *chatImg = isChat ? loadWallpaperImage(YES) : nil;

    if (isChat && chatImg) {
        // Only insert into non-UIScrollView VC root
        if (![vc.view isKindOfClass:[UIScrollView class]]) {
            UIImageView *bg = (UIImageView *)[vc.view viewWithTag:kChatWallpaperTag];
            if (!bg) {
                bg = [[UIImageView alloc] initWithFrame:vc.view.bounds];
                bg.tag = kChatWallpaperTag;
                bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                bg.contentMode = UIViewContentModeScaleAspectFill;
                bg.clipsToBounds = YES;
                bg.userInteractionEnabled = NO;
                [vc.view insertSubview:bg atIndex:0];
            }
            if (bg.image != chatImg) bg.image = chatImg;
            if (!rectNearlyEqual(bg.frame, vc.view.bounds)) bg.frame = vc.view.bounds;

            UIVisualEffectView *dimView = (UIVisualEffectView *)[bg viewWithTag:kWallpaperDimTag];
            if (prefWallpaperBlur()) {
                BOOL isDarkUI = (vc.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
                UIBlurEffectStyle bStyle = isDarkUI ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight;
                if (!dimView) {
                    dimView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:bStyle]];
                    dimView.tag = kWallpaperDimTag;
                    dimView.frame = bg.bounds;
                    dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                    dimView.userInteractionEnabled = NO;
                    [bg addSubview:dimView];
                }
                dimView.effect = [UIBlurEffect effectWithStyle:bStyle];
                dimView.alpha = 0.72;
                dimView.backgroundColor = isDarkUI ? [UIColor colorWithWhite:0.0 alpha:0.10] : [UIColor colorWithWhite:1.0 alpha:0.10];
                dimView.hidden = NO;
            } else if (dimView) {
                dimView.hidden = YES;
            }
        }
    } else {
        UIView *oldChatBg = [vc.view viewWithTag:kChatWallpaperTag];
        if (oldChatBg) [oldChatBg removeFromSuperview];
    }

    if (hasAppWall || (isChat && chatImg)) {
        vc.view.backgroundColor = [UIColor clearColor];
        clearContainerBackgroundsForWallpaper(vc.view, vcSize, isChat, 0);
        if (hasAppWall && !isChat) {
            brightenTextAndIconsInView(vc.view, 0);
        }
    }
}

#pragma mark - Message Bubble Liquid Glass

static BOOL containsTextSubview(UIView *v, int depth) {
    if (!v || depth > 4) return NO;
    for (CALayer *sl in v.layer.sublayers) {
        if ([sl isKindOfClass:[CATextLayer class]] && !sl.hidden) return YES;
    }
    for (UIView *sub in v.subviews) {
        if (sub.hidden || sub.alpha < 0.05) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([sub isKindOfClass:[UILabel class]] ||
            [sub isKindOfClass:[UITextView class]] ||
            [cls containsString:@"Text"] ||
            [cls containsString:@"Label"] ||
            [cls containsString:@"Message"]) {
            if (sub.bounds.size.width >= 16.0 && sub.bounds.size.height >= 12.0) {
                return YES;
            }
        }
        if (containsTextSubview(sub, depth + 1)) return YES;
    }
    return NO;
}

static BOOL hasOpaqueShapeOrLayerFill(CALayer *layer) {
    if (!layer) return NO;
    if (layer.backgroundColor && CGColorGetAlpha(layer.backgroundColor) > 0.20) return YES;
    for (CALayer *sl in layer.sublayers) {
        if (sl.hidden || sl.opacity < 0.05f) continue;
        if ([sl isKindOfClass:[CAShapeLayer class]]) {
            CAShapeLayer *sh = (CAShapeLayer *)sl;
            if (sh.fillColor && CGColorGetAlpha(sh.fillColor) > 0.20) return YES;
        } else if ([sl isKindOfClass:[CAGradientLayer class]]) {
            return YES;
        } else if (sl.backgroundColor && CGColorGetAlpha(sl.backgroundColor) > 0.20) {
            return YES;
        }
    }
    return NO;
}

static BOOL containsLargeMediaView(UIView *v, int depth) {
    if (!v || depth > 4) return NO;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        if (iv.image && UIEdgeInsetsEqualToEdgeInsets(iv.image.capInsets, UIEdgeInsetsZero) &&
            iv.bounds.size.width >= 72.0 && iv.bounds.size.height >= 72.0) {
            return YES;
        }
    }
    for (CALayer *sl in v.layer.sublayers) {
        if ([NSStringFromClass([sl class]) containsString:@"AVPlayerLayer"] &&
            sl.bounds.size.width >= 72.0 && sl.bounds.size.height >= 72.0) {
            return YES;
        }
    }
    for (UIView *sub in v.subviews) {
        if (!sub.hidden && containsLargeMediaView(sub, depth + 1)) return YES;
    }
    return NO;
}

static BOOL hasSiblingLargeMediaView(UIView *v) {
    if (!v || !v.superview) return NO;
    for (UIView *sib in v.superview.subviews) {
        if (sib == v || sib.hidden) continue;
        if (containsLargeMediaView(sib, 0)) {
            CGRect inter = CGRectIntersection(v.frame, sib.frame);
            if (!CGRectIsNull(inter) && inter.size.width >= 60.0 && inter.size.height >= 60.0) {
                return YES;
            }
        }
    }
    return NO;
}

static BOOL looksLikeMessageBubbleView(UIView *v, UIView *cellContent) {
    if (!v || v.hidden || v.alpha < 0.05) return NO;
    if (v.tag == kBubbleGlassTag || v.tag == kChatWallpaperTag) return NO;
    if ([v isKindOfClass:[UILabel class]] ||
        [v isKindOfClass:[UITextView class]] ||
        [v isKindOfClass:[UIButton class]] ||
        [v isKindOfClass:[UISwitch class]] ||
        [v isKindOfClass:[UISlider class]] ||
        [v isKindOfClass:[UITextField class]] ||
        [v isKindOfClass:[UIVisualEffectView class]] ||
        [v isKindOfClass:[UIScrollView class]] ||
        [v isKindOfClass:[UIActivityIndicatorView class]]) {
        return NO;
    }

    CGFloat w = v.bounds.size.width;
    CGFloat h = v.bounds.size.height;
    CGFloat maxW = cellContent.bounds.size.width * 0.95;
    if (w < 44.0 || h < 28.0 || w > maxW || h > 950.0) return NO;
    if (containsLargeMediaView(v, 0) || hasSiblingLargeMediaView(v)) return NO;

    CGFloat cr = v.layer.cornerRadius;
    if (fabs(w - h) < 4.0 && w <= 84.0 && cr >= w * 0.38) return NO;
    if (cellContent.bounds.size.width <= 130.0 && cellContent.bounds.size.height <= 130.0) return NO;

    NSString *clsName = NSStringFromClass([v class]);
    if ([clsName localizedCaseInsensitiveContainsString:@"Bubble"]) {
        return YES;
    }

    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        UIImage *savedImg = objc_getAssociatedObject(iv, kSavedBubbleImgKey);
        UIImage *img = savedImg ?: iv.image;
        if (!img) return NO;
        BOOL isNinePatch = !UIEdgeInsetsEqualToEdgeInsets(img.capInsets, UIEdgeInsetsZero);
        BOOL isTinyStretch = (img.size.width <= 44.0 && img.size.height <= 44.0);
        return (isNinePatch || isTinyStretch);
    }

    UIColor *savedBg = objc_getAssociatedObject(v, kSavedBubbleBgKey);
    UIColor *bg = savedBg ?: v.backgroundColor;
    BOOL hasFill = (bg && CGColorGetAlpha(bg.CGColor) > 0.20) || hasOpaqueShapeOrLayerFill(v.layer) || (v.layer.contents != nil);
    BOOL hasText = containsTextSubview(v, 0);
    if (hasFill && hasText) return YES;
    if (hasText && w <= cellContent.bounds.size.width * 0.84 && (cr >= 8.0 || v.layer.mask != nil)) {
        BOOL childHasBubble = NO;
        for (UIView *sub in v.subviews) {
            if (sub.bounds.size.width >= 44.0 && sub.bounds.size.height >= 28.0 &&
                (sub.layer.cornerRadius >= 8.0 || (sub.backgroundColor && CGColorGetAlpha(sub.backgroundColor.CGColor) > 0.20))) {
                childHasBubble = YES;
                break;
            }
        }
        if (!childHasBubble) return YES;
    }

    return hasFill && (cr >= 8.0 || v.layer.mask != nil || v.clipsToBounds);
}

static UIVisualEffectView *zlg_directBubbleGlass(UIView *v) {
    if (!v) return nil;
    for (UIView *sub in v.subviews) {
        if (sub.tag == kBubbleGlassTag && [sub isKindOfClass:[UIVisualEffectView class]]) {
            return (UIVisualEffectView *)sub;
        }
    }
    return nil;
}

static void zlg_removeDescendantBubbleGlass(UIView *v, UIView *keepDirectHost) {
    if (!v) return;
    NSArray<UIView *> *subs = [v.subviews copy];
    for (UIView *sub in subs) {
        if (sub.tag == kBubbleGlassTag && [sub isKindOfClass:[UIVisualEffectView class]]) {
            if (v != keepDirectHost) {
                [sub removeFromSuperview];
            }
            continue;
        }
        zlg_removeDescendantBubbleGlass(sub, keepDirectHost);
    }
}

static void zlg_collectCellBubbleGlasses(UIView *root, NSMutableArray<UIVisualEffectView *> *outList) {
    if (!root) return;
    for (UIView *sub in root.subviews) {
        if (sub.tag == kBubbleGlassTag && [sub isKindOfClass:[UIVisualEffectView class]]) {
            [outList addObject:(UIVisualEffectView *)sub];
        } else if (sub.subviews.count > 0) {
            zlg_collectCellBubbleGlasses(sub, outList);
        }
    }
}

static CGFloat zlg_overlapRatioOfSmaller(CGRect a, CGRect b) {
    CGRect inter = CGRectIntersection(a, b);
    if (CGRectIsNull(inter) || inter.size.width <= 0.0 || inter.size.height <= 0.0) return 0.0;
    CGFloat minArea = MIN(a.size.width * a.size.height, b.size.width * b.size.height);
    if (minArea <= 1.0) return 0.0;
    return (inter.size.width * inter.size.height) / minArea;
}

static void applyGlassToCellHierarchy(UIView *view, UIView *cellContent, BOOL enable, BOOL isDark, int depth) {
    if (!view || depth > 14) return;

    if (looksLikeMessageBubbleView(view, cellContent)) {
        UIVisualEffectView *glass = zlg_directBubbleGlass(view);
        if (glass && rectNearlyEqual(glass.frame, view.bounds)) {
            zlg_removeDescendantBubbleGlass(view, view);
            return;
        }
        if (!enable) {
            if (glass) [glass removeFromSuperview];
            UIColor *savedBg = objc_getAssociatedObject(view, kSavedBubbleBgKey);
            if (savedBg) {
                view.backgroundColor = savedBg;
                objc_setAssociatedObject(view, kSavedBubbleBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if ([view isKindOfClass:[UIImageView class]]) {
                UIImage *savedImg = objc_getAssociatedObject(view, kSavedBubbleImgKey);
                if (savedImg) {
                    ((UIImageView *)view).image = savedImg;
                    objc_setAssociatedObject(view, kSavedBubbleImgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
            return;
        }

        if (!objc_getAssociatedObject(view, kSavedBubbleBgKey) && view.backgroundColor) {
            objc_setAssociatedObject(view, kSavedBubbleBgKey, view.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIColor *origBg = objc_getAssociatedObject(view, kSavedBubbleBgKey) ?: view.backgroundColor;

        // Skip small sender-name header pills in group chats (height < 30pt without media/controls)
        if (view.bounds.size.height < 30.0) {
            if (glass) [glass removeFromSuperview];
            return;
        }

        UIView *hostView = view;
        if ([view isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)view;
            if (iv.image && !objc_getAssociatedObject(iv, kSavedBubbleImgKey)) {
                objc_setAssociatedObject(iv, kSavedBubbleImgKey, iv.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            iv.image = nil;

        }

        // Never apply a second bubble glass inside an already-glassed bubble subtree (direct subview check)
        UIView *anc = hostView.superview;
        while (anc && anc != cellContent) {
            if (zlg_directBubbleGlass(anc) != nil) {
                if (glass) [glass removeFromSuperview];
                return;
            }
            anc = anc.superview;
        }

        // Prevent sibling/overlapping double liquid glass (e.g. quote/reply preview box inside a bubble)
        CGRect hostFrameInCell = [hostView convertRect:hostView.bounds toView:cellContent];
        CGFloat hostArea = hostFrameInCell.size.width * hostFrameInCell.size.height;
        NSMutableArray<UIVisualEffectView *> *existingGlasses = [NSMutableArray array];
        zlg_collectCellBubbleGlasses(cellContent, existingGlasses);
        for (UIVisualEffectView *eg in existingGlasses) {
            if (eg == glass || !eg.superview) continue;
            CGRect egFrame = [eg convertRect:eg.bounds toView:cellContent];
            if (zlg_overlapRatioOfSmaller(hostFrameInCell, egFrame) >= 0.35) {
                CGFloat egArea = egFrame.size.width * egFrame.size.height;
                if (hostArea > egArea * 1.05) {
                    // This hostView is strictly the outer bubble -> remove the smaller inner/stacked glass
                    [eg removeFromSuperview];
                } else {
                    // Outer (or same-size) bubble already has glass -> keep existing to prevent stacking/flicker
                    if (glass) [glass removeFromSuperview];
                    return;
                }
            }
        }
        zlg_removeDescendantBubbleGlass(hostView, hostView);

        // Recursively strip Zalo bubble backgrounds, borders, CAShapeLayers, and 9-patch images inside hostView
        NSMutableArray<UIView *> *bq = [NSMutableArray arrayWithObject:hostView];
        NSUInteger bIdx = 0;
        while (bIdx < bq.count && bIdx < 64) {
            UIView *bv = bq[bIdx++];
            if (bv.tag == kBubbleGlassTag) continue;
            if ([bv isKindOfClass:[UILabel class]] || [bv isKindOfClass:[UITextView class]]) continue;
            if ([bv isKindOfClass:[UIControl class]] && bv.bounds.size.width < hostView.bounds.size.width * 0.55) continue;
            if ([bv isKindOfClass:[UIImageView class]]) {
                UIImageView *siv = (UIImageView *)bv;
                UIImage *simg = siv.image;
                BOOL isBubbleBg = simg && (!UIEdgeInsetsEqualToEdgeInsets(simg.capInsets, UIEdgeInsetsZero) ||
                                           (simg.size.width <= 44.0 && simg.size.height <= 44.0));
                if (isBubbleBg) {
                    if (!objc_getAssociatedObject(siv, kSavedBubbleImgKey)) {
                        objc_setAssociatedObject(siv, kSavedBubbleImgKey, simg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    siv.image = nil;
                }
                if (siv.bounds.size.width >= hostView.bounds.size.width * 0.60 &&
                    siv.bounds.size.height >= hostView.bounds.size.height * 0.60) {
                    siv.backgroundColor = [UIColor clearColor];
                    siv.layer.backgroundColor = [UIColor clearColor].CGColor;
                    siv.layer.borderWidth = 0.0;
                    siv.layer.borderColor = nil;
                    siv.opaque = NO;
                }
                continue;
            }
            if (bv == hostView ||
                (bv.bounds.size.width >= hostView.bounds.size.width * 0.55 &&
                 bv.bounds.size.height >= hostView.bounds.size.height * 0.55)) {
                bv.opaque = NO;
                bv.clearsContextBeforeDrawing = NO;
                bv.backgroundColor = [UIColor clearColor];
                bv.layer.backgroundColor = [UIColor clearColor].CGColor;
                if (bv.subviews.count > 0) bv.layer.contents = nil;
                bv.layer.borderWidth = 0.0;
                bv.layer.borderColor = nil;
                for (CALayer *subL in bv.layer.sublayers) {
                    if ([subL isKindOfClass:[CAShapeLayer class]] || [subL isKindOfClass:[CAGradientLayer class]]) {
                        subL.hidden = YES;
                        subL.opacity = 0.0f;
                    } else if (![subL isKindOfClass:[CATextLayer class]]) {
                        if (subL.backgroundColor && isNeutralOpaqueBackground([UIColor colorWithCGColor:subL.backgroundColor])) {
                            subL.backgroundColor = [UIColor clearColor].CGColor;
                        }
                        subL.borderWidth = 0.0;
                        subL.borderColor = nil;
                    }
                }
            }
            if (bv.subviews.count > 0) [bq addObjectsFromArray:bv.subviews];
        }

        brightenTextAndIconsInView(hostView, 0);

        CGRect frameInCell = [hostView convertRect:hostView.bounds toView:cellContent];
        BOOL isOutgoing = isZaloBlueColor(origBg) || (CGRectGetMidX(frameInCell) > cellContent.bounds.size.width * 0.52);
        UIColor *accent = prefAccentColor() ?: [UIColor colorWithRed:0.00 green:0.48 blue:1.00 alpha:1.0];
        UIColor *tint = isOutgoing ? [accent colorWithAlphaComponent:0.14] : nil;

        if (!glass) {
            glass = [[UIVisualEffectView alloc] initWithEffect:createClearLiquidGlassEffect(NO, tint)];
            glass.tag = kBubbleGlassTag;
            glass.userInteractionEnabled = NO;
            glass.clipsToBounds = YES;
            glass.alpha = 1.0;
            glass.frame = hostView.bounds;
            glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            glass.layer.cornerRadius = MAX(18.0, hostView.layer.cornerRadius);
            glass.layer.cornerCurve = kCACornerCurveContinuous;
            glass.layer.borderWidth = 0.0;
            glass.layer.borderColor = nil;
            [hostView insertSubview:glass atIndex:0];
        } else {
            if (!rectNearlyEqual(glass.frame, hostView.bounds)) {
                glass.frame = hostView.bounds;
            }
            CGFloat wantR = MAX(18.0, hostView.layer.cornerRadius);
            if (fabs(glass.layer.cornerRadius - wantR) > 0.5) {
                glass.layer.cornerRadius = wantR;
            }
            if ([hostView.subviews indexOfObject:glass] != 0) {
                [hostView sendSubviewToBack:glass];
            }
        }
        return;
    }

    if (depth < 14) {
        for (UIView *sub in view.subviews) {
            applyGlassToCellHierarchy(sub, cellContent, enable, isDark, depth + 1);
        }
    }
}

static void processCellGlassAndWallpaper(UIView *cell, UIView *contentView) {
    if (isInZLGSettings(cell)) return;
    UIViewController *vc = findOwningViewController(cell);
    if (isPhotoViewerController(vc) || isModalPopupOrSheetVC(vc) || isInsideSheetOrOverlayView(cell)) return;
    if (contentView && cell.window) {
        zlg_loadRecalledMsgIDsIfNeeded();
        BOOL isRecalledCell = NO;
        if (prefAntiRecall() && gRecalledMsgIDs.count > 0) {
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            NSNumber *cachedEpoch = objc_getAssociatedObject(cell, kCellRecallEpochKey);
            NSNumber *cachedTime = objc_getAssociatedObject(cell, kCellRecallTimeKey);
            if (cachedEpoch && [cachedEpoch unsignedLongLongValue] == gZLGRecallEpoch &&
                cachedTime && (now - [cachedTime doubleValue]) < 0.35) {
                isRecalledCell = [objc_getAssociatedObject(cell, kCellRecallResultKey) boolValue];
            } else {
                isRecalledCell = zlg_isObjectRecalled(cell, 0);
                objc_setAssociatedObject(cell, kCellRecallEpochKey, @(gZLGRecallEpoch), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(cell, kCellRecallTimeKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(cell, kCellRecallResultKey, @(isRecalledCell), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        if (isRecalledCell) {
            CGFloat targetAlpha = prefRecallOpacity();
            if (fabs(contentView.alpha - targetAlpha) > 0.01) contentView.alpha = targetAlpha;
            UIImageView *trash = (UIImageView *)[contentView viewWithTag:kRecallTrashTag];
            if (!trash) {
                UIImage *tImg = [UIImage systemImageNamed:@"trash.fill"];
                trash = [[UIImageView alloc] initWithImage:tImg];
                trash.tag = kRecallTrashTag;
                trash.tintColor = [UIColor systemRedColor];
                trash.alpha = 0.85;
                trash.contentMode = UIViewContentModeScaleAspectFit;
                trash.userInteractionEnabled = NO;
                [contentView addSubview:trash];
            }
            CGFloat cw = contentView.bounds.size.width;
            CGFloat ch = contentView.bounds.size.height;
            if (cw > 40.0 && ch > 20.0) {
                CGRect tf = CGRectMake(cw - 22.0, 6.0, 14.0, 14.0);
                if (!rectNearlyEqual(trash.frame, tf)) trash.frame = tf;
                if (contentView.subviews.lastObject != trash) [contentView bringSubviewToFront:trash];
            }
        } else {
            if (contentView.alpha != 1.0) contentView.alpha = 1.0;
            UIView *oldTrash = [contentView viewWithTag:kRecallTrashTag];
            if (oldTrash) [oldTrash removeFromSuperview];
        }
    }
    BOOL isChat = isChatViewController(vc);
    if (!isChat && !isRootTabChildVC(vc) && !isSearchViewController(vc) && cell) {
        NSString *cellCls = NSStringFromClass([cell class]);
        if (([cellCls localizedCaseInsensitiveContainsString:@"Message"] ||
             [cellCls localizedCaseInsensitiveContainsString:@"Msg"] ||
             [cellCls localizedCaseInsensitiveContainsString:@"Bubble"] ||
             [cellCls localizedCaseInsensitiveContainsString:@"Chat"]) &&
            ![cellCls localizedCaseInsensitiveContainsString:@"List"] &&
            ![cellCls localizedCaseInsensitiveContainsString:@"Thread"] &&
            ![cellCls localizedCaseInsensitiveContainsString:@"Conversation"]) {
            isChat = YES;
        }
    }
    BOOL hasAppWall = (loadWallpaperImage(NO) != nil);
    BOOL hasChatWall = (loadWallpaperImage(YES) != nil) || hasAppWall;

    if ((isChat && hasChatWall) || (!isChat && hasAppWall)) {
        makeCellTransparentForWallpaper(cell, contentView);
    }

    if (isChat) {
        BOOL enableGlass = prefGlassBubbles() && !prefDisableLiquidGlass();
        BOOL isDark = (vc.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        applyGlassToCellHierarchy(contentView, contentView, enableGlass, isDark, 0);
    }
}

#pragma mark - RAM Overlay & Safe Background-Only Privacy Blur

static double currentMemoryUsageMB(void) {
    task_vm_info_data_t vmInfo;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    kern_return_t kr = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vmInfo, &count);
    if (kr == KERN_SUCCESS) {
        return (double)vmInfo.phys_footprint / (1024.0 * 1024.0);
    }
    return 0.0;
}

static BOOL prefAutoBackup(void);
@interface ZLGStatsHelper : NSObject
+ (instancetype)shared;
- (void)onAppDidEnterBackground:(NSNotification *)note;
- (void)onAppWillEnterForeground:(NSNotification *)note;
- (void)onAppDidBecomeActive:(NSNotification *)note;
- (void)onTapDynamicIslandPill;
@end

static void zlg_presentDynamicIslandInfoCard(void) {
    UIViewController *topVC = topMostViewController();
    if (!topVC || [topVC isKindOfClass:[UIAlertController class]]) return;
    NSString *zaloVer = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *gName = [ud stringForKey:kPrefGoogleUserName];
    NSString *gEmail = [ud stringForKey:kPrefGoogleUserEmail];
    NSString *acct = (gEmail.length > 0) ? [NSString stringWithFormat:@"%@ (%@)", gName.length > 0 ? gName : @"Google", gEmail] : @"Chưa đăng nhập Google Drive";
    NSString *bk = gBackupStatusBanner.length > 0 ? gBackupStatusBanner : (prefAutoBackup() ? @"Sẵn sàng sao lưu nền" : @"Đang tắt tự động backup");
    NSString *msg = [NSString stringWithFormat:@"Zalo: v%@ (Tweak 9.1.0)\nRAM đang dùng: %.0f MB\nTài khoản: %@\nSao lưu: %@", zaloVer, currentMemoryUsageMB(), acct, bk];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Thông số Zalo & Sao lưu" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [topVC presentViewController:ac animated:YES completion:nil];
}

static void updateStatsOverlay(void) {
    UIWindow *win = activeKeyWindow();
    if (!win) return;

    BOOL showRAM = prefShowRAM();
    BOOL hasBanner = (gBackupStatusBanner.length > 0);
    UILabel *statsLabel = (UILabel *)[win viewWithTag:kStatsOverlayTag];

    if (!showRAM && !hasBanner) {
        if (statsLabel) [statsLabel removeFromSuperview];
        return;
    }

    CGFloat topY = 44.0;
    if (@available(iOS 11.0, *)) {
        if (win.safeAreaInsets.top > 20.0) {
            topY = win.safeAreaInsets.top - 10.0;
        }
    }
    CGFloat wantW = hasBanner ? MAX(160.0, win.bounds.size.width - 28.0) : 120.0;
    CGRect targetFrame = CGRectMake(14.0, topY, wantW, 14.0);

    if (!statsLabel) {
        statsLabel = [[UILabel alloc] initWithFrame:targetFrame];
        statsLabel.tag = kStatsOverlayTag;
        statsLabel.font = [UIFont monospacedDigitSystemFontOfSize:9.5 weight:UIFontWeightBold];
        statsLabel.textColor = [UIColor whiteColor];
        statsLabel.backgroundColor = [UIColor clearColor];
        statsLabel.textAlignment = NSTextAlignmentLeft;
        statsLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        statsLabel.userInteractionEnabled = YES;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[ZLGStatsHelper shared] action:@selector(onTapDynamicIslandPill)];
        [statsLabel addGestureRecognizer:tap];
        [win addSubview:statsLabel];
    } else if (!rectNearlyEqual(statsLabel.frame, targetFrame)) {
        statsLabel.frame = targetFrame;
    }

    [win bringSubviewToFront:statsLabel];
    if (showRAM && hasBanner) {
        statsLabel.text = [NSString stringWithFormat:@"%.0f MB • %@", currentMemoryUsageMB(), gBackupStatusBanner];
    } else if (hasBanner) {
        statsLabel.text = gBackupStatusBanner;
    } else {
        statsLabel.text = [NSString stringWithFormat:@"%.0f MB", currentMemoryUsageMB()];
    }
}

static void zlg_postBackgroundBackupNotification(NSString *title, NSString *body) {
    if (@available(iOS 10.0, *)) {
        UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound) completionHandler:^(BOOL granted, NSError * _Nullable error) {
            if (!granted) return;
            UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
            content.title = title ?: @"ZaloLiquidGlass Backup";
            content.body = body ?: @"";
            UNNotificationRequest *req = [UNNotificationRequest requestWithIdentifier:@"zlg_bg_backup" content:content trigger:nil];
            [center addNotificationRequest:req withCompletionHandler:nil];
        }];
    }
}

static void zlg_setBackupStatusBanner(NSString *msg, NSTimeInterval autoClearSec) {
    dispatch_async(dispatch_get_main_queue(), ^{
        gBackupStatusBanner = [msg copy];
        updateStatsOverlay();
        if (autoClearSec > 0 && msg.length > 0) {
            NSString *captured = [msg copy];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(autoClearSec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if ([gBackupStatusBanner isEqualToString:captured]) {
                    gBackupStatusBanner = nil;
                    updateStatsOverlay();
                }
            });
        }
    });
}

static void removeAllPrivacyBlurs(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                for (UIView *sub in [w.subviews copy]) {
                    if (sub.tag == kPrivacyBlurTag) {
                        [sub removeFromSuperview];
                    }
                }
            }
        }
    }
}

@implementation ZLGStatsHelper

- (void)onTapDynamicIslandPill {
    zlg_presentDynamicIslandInfoCard();
}

+ (instancetype)shared {
    static ZLGStatsHelper *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[ZLGStatsHelper alloc] init];
    });
    return inst;
}

- (void)onAppDidEnterBackground:(NSNotification *)note {
    if (!prefBlurSwitcher()) return;
    UIWindow *win = activeKeyWindow();
    if (!win || [win viewWithTag:kPrivacyBlurTag]) return;

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    blur.tag = kPrivacyBlurTag;
    blur.frame = win.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blur.userInteractionEnabled = NO;

    UIImageView *lockIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.shield.fill"]];
    lockIcon.tintColor = prefAccentColor() ?: [UIColor systemBlueColor];
    lockIcon.contentMode = UIViewContentModeScaleAspectFit;
    lockIcon.frame = CGRectMake((win.bounds.size.width - 48.0) / 2.0, (win.bounds.size.height - 48.0) / 2.0, 48.0, 48.0);
    lockIcon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [blur.contentView addSubview:lockIcon];

    [win addSubview:blur];
    [win bringSubviewToFront:blur];
}

- (void)onAppWillEnterForeground:(NSNotification *)note {
    removeAllPrivacyBlurs();
}

- (void)onAppDidBecomeActive:(NSNotification *)note {
    removeAllPrivacyBlurs();
}

@end

static void ensureStatsMonitorsRunning(void) {
    if (prefShowRAM()) {
        if (!gStatsTimer) {
            gStatsTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
                updateStatsOverlay();
            }];
            gStatsTimer.tolerance = 0.4;
        }
    } else {
        if (gStatsTimer) {
            [gStatsTimer invalidate];
            gStatsTimer = nil;
        }
    }
    updateStatsOverlay();
}

#pragma mark - Accent Color Engine

static void recolorLayerHierarchy(CALayer *layer, UIColor *accent, int depth) {
    if (!layer || !accent || depth > 8) return;
    if ([layer isKindOfClass:[CAGradientLayer class]]) {
        CAGradientLayer *grad = (CAGradientLayer *)layer;
        if (grad.colors.count > 0) {
            CGColorRef first = (__bridge CGColorRef)grad.colors.firstObject;
            if (first && isZaloBlueColor([UIColor colorWithCGColor:first])) {
                grad.colors = @[(__bridge id)accent.CGColor, (__bridge id)[accent colorWithAlphaComponent:0.92].CGColor];
            }
        }
    }
    if (layer.backgroundColor && isZaloBlueColor([UIColor colorWithCGColor:layer.backgroundColor])) {
        layer.backgroundColor = accent.CGColor;
    }
    for (CALayer *sub in layer.sublayers) {
        recolorLayerHierarchy(sub, accent, depth + 1);
    }
}

static void recolorZaloBlueHierarchy(UIView *view, UIColor *accent, int depth) {
    if (!view || !accent || depth > 10) return;

    if (isZaloBlueColor(view.backgroundColor)) {
        view.backgroundColor = accent;
    }
    if (isZaloBlueColor(view.tintColor)) {
        view.tintColor = accent;
    }
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (isZaloBlueColor(lbl.textColor)) {
            lbl.textColor = accent;
        }
    }
    if ([view isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)view;
        if (isZaloBlueColor(iv.tintColor)) {
            iv.tintColor = accent;
        }
    }
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)view;
        UIColor *tc = [btn titleColorForState:UIControlStateNormal];
        if (isZaloBlueColor(tc)) {
            [btn setTitleColor:accent forState:UIControlStateNormal];
        }
        UIColor *sc = [btn titleColorForState:UIControlStateSelected];
        if (isZaloBlueColor(sc)) {
            [btn setTitleColor:accent forState:UIControlStateSelected];
        }
    }
    if ([view isKindOfClass:[UISwitch class]]) {
        ((UISwitch *)view).onTintColor = accent;
    }
    recolorLayerHierarchy(view.layer, accent, 0);

    for (UIView *sub in view.subviews) {
        recolorZaloBlueHierarchy(sub, accent, depth + 1);
    }
}

static void applyAccentColorToTabBar(UITabBar *tabBar, UIColor *accent) {
    if (!tabBar || !accent) return;
    tabBar.tintColor = accent;
    if (@available(iOS 15.0, *)) {
        UITabBarAppearance *app = tabBar.standardAppearance ? [tabBar.standardAppearance copy] : [[UITabBarAppearance alloc] init];
        app.stackedLayoutAppearance.selected.iconColor = accent;
        app.stackedLayoutAppearance.selected.titleTextAttributes = @{NSForegroundColorAttributeName: accent};
        app.inlineLayoutAppearance.selected.iconColor = accent;
        app.inlineLayoutAppearance.selected.titleTextAttributes = @{NSForegroundColorAttributeName: accent};
        app.compactInlineLayoutAppearance.selected.iconColor = accent;
        app.compactInlineLayoutAppearance.selected.titleTextAttributes = @{NSForegroundColorAttributeName: accent};
        tabBar.standardAppearance = app;
        tabBar.scrollEdgeAppearance = app;
    }
}

static void applyAccentColorGlobally(void) {
    UIColor *accent = prefAccentColor();
    if (!accent) return;

    [UITabBar appearance].tintColor = accent;
    [UINavigationBar appearance].tintColor = accent;
    [UISwitch appearance].onTintColor = accent;

    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                w.tintColor = accent;
                recolorZaloBlueHierarchy(w, accent, 0);
            }
        }
    }
    if (gCurrentTabBar) {
        applyAccentColorToTabBar(gCurrentTabBar, accent);
    }
}

#pragma mark - Tab Filtering Engine

static void applyFilteredTabsToController(UITabBarController *tbc) {
    if (!tbc) return;
    NSArray<UIViewController *> *origVCs = objc_getAssociatedObject(tbc, kOriginalVCsKey);
    if (!origVCs) return;
    for (UIViewController *vc in origVCs) {
        if (!objc_getAssociatedObject(vc, kSavedTabImageKey)) return;
    }

    NSMutableArray<UIViewController *> *filtered = [NSMutableArray array];
    for (NSUInteger i = 0; i < origVCs.count; i++) {
        if (!isTabIndexHidden((NSInteger)i)) {
            [filtered addObject:origVCs[i]];
        }
    }

    if (filtered.count >= 1 && ![tbc.viewControllers isEqualToArray:filtered]) {
        if (origTBCSetVCs) {
            ((void (*)(id, SEL, NSArray *, BOOL))origTBCSetVCs)(tbc, @selector(setViewControllers:animated:), filtered, NO);
        }
    }
}

#pragma mark - Backup, ZIP (Store) & Google Drive Sync

static uint32_t zlg_crc32(uint32_t crc, const uint8_t *buf, size_t len) {
    static uint32_t table[256];
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) {
                c = (c & 1) ? (0xEDB88320U ^ (c >> 1)) : (c >> 1);
            }
            table[i] = c;
        }
    });
    crc = crc ^ 0xFFFFFFFFU;
    for (size_t i = 0; i < len; i++) {
        crc = table[(crc ^ buf[i]) & 0xFFU] ^ (crc >> 8);
    }
    return crc ^ 0xFFFFFFFFU;
}

static void zlg_appendU16(NSMutableData *d, uint16_t v) {
    uint8_t b[2] = { (uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF) };
    [d appendBytes:b length:2];
}

static void zlg_appendU32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = { (uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF), (uint8_t)((v >> 16) & 0xFF), (uint8_t)((v >> 24) & 0xFF) };
    [d appendBytes:b length:4];
}

static uint16_t zlg_readU16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t zlg_readU32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static BOOL zlg_shouldSkipBackupRelPath(NSString *relPath) {
    if (relPath.length == 0) return YES;
    NSString *lower = relPath.lowercaseString;
    if ([lower hasPrefix:@"library/caches/"]) return YES;
    if ([lower isEqualToString:@"library/caches"]) return YES;
    if ([lower hasPrefix:@"library/splashboard/"]) return YES;
    if ([lower hasPrefix:@"library/webkit/"]) return YES;
    if ([lower hasPrefix:@"library/saved application state/"]) return YES;
    if ([lower hasPrefix:@"library/cookies/"]) return YES;
    if ([lower hasPrefix:@"library/httpstorages/"]) return YES;
    if ([lower hasPrefix:@"library/logs/"]) return YES;
    if ([lower hasPrefix:@"documents/logs/"]) return YES;
    if ([lower hasPrefix:@"documents/caches/"]) return YES;
    if ([lower hasPrefix:@"documents/temp/"] || [lower hasPrefix:@"documents/tmp/"]) return YES;
    if ([lower containsString:@"/crashreporter/"]) return YES;
    if ([lower containsString:@"/firebase/"]) return YES;
    if ([lower containsString:@"/google/"]) return YES;
    if ([lower containsString:@"/sentry/"]) return YES;
    if ([lower containsString:@"/gpucache/"]) return YES;
    if ([lower containsString:@"/zlgbackup_"] || [lower hasSuffix:@".zlgtemp"]) return YES;
    return NO;
}

static NSURL *zlg_createFullZaloBackupZipWithProgress(void (^progress)(NSInteger done, NSInteger total, uint64_t bytesWritten), NSError **outError) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = NSHomeDirectory();
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *zipName = [NSString stringWithFormat:@"ZaloBackup_%@.zip", [df stringFromDate:[NSDate date]]];
    NSURL *zipURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:zipName]];
    [fm removeItemAtURL:zipURL error:nil];
    [fm createFileAtPath:zipURL.path contents:nil attributes:nil];

    NSFileHandle *outHandle = [NSFileHandle fileHandleForWritingToURL:zipURL error:outError];
    if (!outHandle) return nil;

    NSMutableData *centralDir = [NSMutableData data];
    uint16_t entryCount = 0;
    NSArray<NSString *> *roots = @[@"Documents", @"Library"];
    const NSUInteger kZipReadChunkSize = 512 * 1024; // 512 KB low-RAM streaming buffer

    NSMutableArray<NSArray *> *itemsToZip = [NSMutableArray array];
    for (NSString *root in roots) {
        NSString *rootFull = [home stringByAppendingPathComponent:root];
        if (![fm fileExistsAtPath:rootFull]) continue;
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:rootFull];
        NSString *sub = nil;
        while ((sub = [en nextObject])) {
            NSString *relPath = [root stringByAppendingPathComponent:sub];
            if (zlg_shouldSkipBackupRelPath(relPath)) continue;
            NSString *fullPath = [rootFull stringByAppendingPathComponent:sub];
            NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:nil];
            if (!attrs || ![attrs[NSFileType] isEqualToString:NSFileTypeRegular]) continue;
            [itemsToZip addObject:@[relPath, fullPath, attrs[NSFileSize] ?: @(0)]];
        }
    }
    NSInteger totalItems = (NSInteger)itemsToZip.count;
    NSInteger processedItems = 0;
    uint64_t totalBytesWritten = 0;
    CFAbsoluteTime lastReportTime = 0;

    @try {
        for (NSArray *item in itemsToZip) {
            @autoreleasepool {
                NSString *relPath = item[0];
                NSString *fullPath = item[1];
                uint64_t fileSize64 = [item[2] unsignedLongLongValue];

                NSFileHandle *inHandle = [NSFileHandle fileHandleForReadingAtPath:fullPath];
                if (!inHandle) continue;
                if (fileSize64 > 0xFFFFFFFEULL) {
                    [inHandle closeFile];
                    continue;
                }
                uint32_t fileSize = (uint32_t)fileSize64;
                uint32_t localOffset = (uint32_t)[outHandle offsetInFile];

                NSData *nameData = [relPath dataUsingEncoding:NSUTF8StringEncoding];
                if (nameData.length > 65535) {
                    [inHandle closeFile];
                    continue;
                }

                // Write placeholder local header (30 + nameLen)
                NSMutableData *lh = [NSMutableData dataWithCapacity:30 + nameData.length];
                zlg_appendU32(lh, 0x04034b50U);
                zlg_appendU16(lh, 20);
                zlg_appendU16(lh, 0x0800); // UTF-8
                zlg_appendU16(lh, 0);      // STORE
                zlg_appendU16(lh, 0);
                zlg_appendU16(lh, 0);
                zlg_appendU32(lh, 0);      // CRC placeholder
                zlg_appendU32(lh, fileSize);
                zlg_appendU32(lh, fileSize);
                zlg_appendU16(lh, (uint16_t)nameData.length);
                zlg_appendU16(lh, 0);
                [lh appendData:nameData];
                [outHandle writeData:lh];

                uint32_t crc = 0;
                uint32_t written = 0;
                while (true) {
                    NSUInteger gotLen = 0;
                    @autoreleasepool {
                        NSData *chunk = [inHandle readDataOfLength:kZipReadChunkSize];
                        gotLen = chunk.length;
                        if (gotLen > 0) {
                            crc = (uint32_t)crc32((uLong)crc, (const Bytef *)chunk.bytes, (uInt)gotLen);
                            [outHandle writeData:chunk];
                            written += (uint32_t)gotLen;
                        }
                    }
                    if (gotLen == 0) break;
                }
                [inHandle closeFile];

                // Patch CRC & size in local header
                uint64_t endPos = [outHandle offsetInFile];
                [outHandle seekToFileOffset:localOffset + 14];
                NSMutableData *patch = [NSMutableData dataWithCapacity:12];
                zlg_appendU32(patch, crc);
                zlg_appendU32(patch, written);
                zlg_appendU32(patch, written);
                [outHandle writeData:patch];
                [outHandle seekToFileOffset:endPos];

                // Append Central Directory record
                zlg_appendU32(centralDir, 0x02014b50U);
                zlg_appendU16(centralDir, 20);
                zlg_appendU16(centralDir, 20);
                zlg_appendU16(centralDir, 0x0800);
                zlg_appendU16(centralDir, 0);
                zlg_appendU16(centralDir, 0);
                zlg_appendU16(centralDir, 0);
                zlg_appendU32(centralDir, crc);
                zlg_appendU32(centralDir, written);
                zlg_appendU32(centralDir, written);
                zlg_appendU16(centralDir, (uint16_t)nameData.length);
                zlg_appendU16(centralDir, 0);
                zlg_appendU16(centralDir, 0);
                zlg_appendU16(centralDir, 0);
                zlg_appendU16(centralDir, 0);
                zlg_appendU32(centralDir, 0);
                zlg_appendU32(centralDir, localOffset);
                [centralDir appendData:nameData];
                entryCount++;
                processedItems++;
                totalBytesWritten += written;
                CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
                if (progress && (now - lastReportTime >= 0.18 || processedItems == totalItems)) {
                    lastReportTime = now;
                    NSInteger dCopy = processedItems;
                    uint64_t bCopy = totalBytesWritten;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        progress(dCopy, totalItems, bCopy);
                    });
                }
            }
        }

        uint32_t cdOffset = (uint32_t)[outHandle offsetInFile];
        [outHandle writeData:centralDir];
        NSMutableData *eocd = [NSMutableData dataWithCapacity:22];
        zlg_appendU32(eocd, 0x06054b50U);
        zlg_appendU16(eocd, 0);
        zlg_appendU16(eocd, 0);
        zlg_appendU16(eocd, entryCount);
        zlg_appendU16(eocd, entryCount);
        zlg_appendU32(eocd, (uint32_t)centralDir.length);
        zlg_appendU32(eocd, cdOffset);
        zlg_appendU16(eocd, 0);
        [outHandle writeData:eocd];
    } @finally {
        [outHandle closeFile];
    }
    return zipURL;
}

static BOOL zlg_restoreBackupZipAtURLWithProgress(NSURL *zipURL, void (^progress)(NSInteger done, NSInteger total), NSInteger *outRestoredCount, NSError **outError) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSFileHandle *inHandle = [NSFileHandle fileHandleForReadingFromURL:zipURL error:outError];
    if (!inHandle) return NO;

    // Preserve tweak settings & Google tokens across restore
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableDictionary *savedZLG = [NSMutableDictionary dictionary];
    NSDictionary *allPrefs = [ud dictionaryRepresentation];
    for (NSString *k in allPrefs) {
        if ([k hasPrefix:@"ZLG_"]) savedZLG[k] = allPrefs[k];
    }

    NSInteger restored = 0;
    BOOL success = NO;
    @try {
        unsigned long long totalLen = [inHandle seekToEndOfFile];
        if (totalLen < 22) {
            if (outError) *outError = [NSError errorWithDomain:@"ZLGBackup" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"File backup không hợp lệ hoặc bị hỏng."}];
            return NO;
        }
        unsigned long long tailSize = MIN(totalLen, (unsigned long long)66000);
        [inHandle seekToFileOffset:totalLen - tailSize];
        NSData *tail = [inHandle readDataOfLength:(NSUInteger)tailSize];
        const uint8_t *tb = (const uint8_t *)tail.bytes;
        NSInteger eocdIdx = -1;
        for (NSInteger i = (NSInteger)tail.length - 22; i >= 0; i--) {
            if (tb[i] == 0x50 && tb[i+1] == 0x4b && tb[i+2] == 0x05 && tb[i+3] == 0x06) {
                eocdIdx = i;
                break;
            }
        }
        if (eocdIdx < 0) {
            if (outError) *outError = [NSError errorWithDomain:@"ZLGBackup" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"Không tìm thấy cấu trúc ZIP hợp lệ."}];
            return NO;
        }

        uint16_t entries = zlg_readU16(tb + eocdIdx + 10);
        uint32_t cdSize = zlg_readU32(tb + eocdIdx + 12);
        uint32_t cdOffset = zlg_readU32(tb + eocdIdx + 16);
        if ((unsigned long long)cdOffset + cdSize > totalLen) return NO;

        [inHandle seekToFileOffset:cdOffset];
        NSData *cdData = [inHandle readDataOfLength:cdSize];
        const uint8_t *cb = (const uint8_t *)cdData.bytes;
        NSUInteger pos = 0;
        NSString *home = NSHomeDirectory();

        for (uint16_t idx = 0; idx < entries && pos + 46 <= cdData.length; idx++) {
            if (zlg_readU32(cb + pos) != 0x02014b50U) break;
            uint16_t compMethod = zlg_readU16(cb + pos + 10);
            uint32_t compSize = zlg_readU32(cb + pos + 20);
            uint16_t nameLen = zlg_readU16(cb + pos + 28);
            uint16_t extraLen = zlg_readU16(cb + pos + 30);
            uint16_t commentLen = zlg_readU16(cb + pos + 32);
            uint32_t localOffset = zlg_readU32(cb + pos + 42);
            if (pos + 46 + nameLen > cdData.length) break;

            NSString *relPath = [[NSString alloc] initWithBytes:(cb + pos + 46) length:nameLen encoding:NSUTF8StringEncoding];
            pos += 46 + nameLen + extraLen + commentLen;

            if (compMethod != 0 || !relPath || [relPath containsString:@".."] ||
                (![relPath hasPrefix:@"Documents/"] && ![relPath hasPrefix:@"Library/"])) {
                continue;
            }
            NSString *relLower = relPath.lowercaseString;
            if ([relLower hasPrefix:@"library/preferences/"] ||
                [relLower hasPrefix:@"library/cookies/"] ||
                [relLower hasPrefix:@"library/httpstorages/"] ||
                [relLower hasPrefix:@"library/splashboard/"] ||
                [relLower hasPrefix:@"library/saved application state/"] ||
                [relLower hasSuffix:@".db-shm"] ||
                [relLower hasSuffix:@".sqlite-shm"] ||
                [relLower hasSuffix:@".lock"]) {
                continue;
            }

            [inHandle seekToFileOffset:localOffset];
            NSData *lh = [inHandle readDataOfLength:30];
            if (lh.length < 30) continue;
            const uint8_t *lhb = (const uint8_t *)lh.bytes;
            if (zlg_readU32(lhb) != 0x04034b50U) continue;
            uint16_t lNameLen = zlg_readU16(lhb + 26);
            uint16_t lExtraLen = zlg_readU16(lhb + 28);
            [inHandle seekToFileOffset:(unsigned long long)localOffset + 30 + lNameLen + lExtraLen];

            NSString *destPath = [home stringByAppendingPathComponent:relPath];
            [fm createDirectoryAtPath:[destPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
            [fm removeItemAtPath:destPath error:nil];
            [fm createFileAtPath:destPath contents:nil attributes:nil];
            NSFileHandle *destHandle = [NSFileHandle fileHandleForWritingAtPath:destPath];
            if (!destHandle) continue;

            uint32_t remaining = compSize;
            @autoreleasepool {
                while (remaining > 0) {
                    NSUInteger toRead = MIN(remaining, (uint32_t)(2048 * 1024));
                    NSData *chunk = [inHandle readDataOfLength:toRead];
                    if (chunk.length == 0) break;
                    [destHandle writeData:chunk];
                    remaining -= (uint32_t)chunk.length;
                }
            }
            [destHandle closeFile];
            restored++;
            if (progress && (restored % 25 == 0 || idx + 1 == entries)) {
                NSInteger rCopy = restored;
                NSInteger tCopy = (NSInteger)entries;
                dispatch_async(dispatch_get_main_queue(), ^{
                    progress(rCopy, tCopy);
                });
            }
        }
        success = YES;
    } @finally {
        [inHandle closeFile];
        for (NSString *k in savedZLG) {
            [ud setObject:savedZLG[k] forKey:k];
        }
        [ud synchronize];
    }
    if (outRestoredCount) *outRestoredCount = restored;
    return success;
}

static NSString *zlg_activeGoogleClientID(void) {
    if (kZLGDefaultGoogleClientID.length > 0) return kZLGDefaultGoogleClientID;
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefGoogleClientID];
    return saved ?: @"";
}

static NSString *zlg_base64URL(NSData *data) {
    NSString *s = [data base64EncodedStringWithOptions:0];
    s = [s stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    s = [s stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    s = [s stringByReplacingOccurrencesOfString:@"=" withString:@""];
    return s;
}

static NSString *zlg_urlEncode(NSString *s) {
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@":/?#[]@!$&'()*+,;="];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

static NSString *zlg_redirectSchemeForClientID(NSString *clientID) {
    NSString *prefix = clientID;
    NSRange r = [clientID rangeOfString:@".apps.googleusercontent.com"];
    if (r.location != NSNotFound) {
        prefix = [clientID substringToIndex:r.location];
    }
    return [NSString stringWithFormat:@"com.googleusercontent.apps.%@", prefix];
}

static void zlg_ensureValidGoogleAccessToken(void (^completion)(NSString *token, NSString *errMsg)) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *access = [ud stringForKey:kPrefGoogleAccessToken];
    NSString *refresh = [ud stringForKey:kPrefGoogleRefreshToken];
    NSTimeInterval expiry = [ud doubleForKey:kPrefGoogleTokenExpiry];
    NSString *clientID = zlg_activeGoogleClientID();

    if (access.length > 0 && expiry > [[NSDate date] timeIntervalSince1970] + 60.0) {
        completion(access, nil);
        return;
    }
    if (refresh.length == 0 || clientID.length == 0) {
        completion(nil, @"Bạn chưa đăng nhập Google hoặc phiên đã hết hạn.");
        return;
    }

    NSURL *url = [NSURL URLWithString:@"https://oauth2.googleapis.com/token"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    NSString *body = [NSString stringWithFormat:@"client_id=%@&refresh_token=%@&grant_type=refresh_token",
                      zlg_urlEncode(clientID), zlg_urlEncode(refresh)];
    req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || !data) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err.localizedDescription ?: @"Lỗi làm mới token"); });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *newAccess = json[@"access_token"];
        if (newAccess.length > 0) {
            double expiresIn = [json[@"expires_in"] doubleValue] ?: 3600.0;
            [ud setObject:newAccess forKey:kPrefGoogleAccessToken];
            [ud setDouble:[[NSDate date] timeIntervalSince1970] + expiresIn forKey:kPrefGoogleTokenExpiry];
            [ud synchronize];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(newAccess, nil); });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, json[@"error_description"] ?: @"Không làm mới được token Google"); });
        }
    }] resume];
}

static void zlg_fetchGoogleAccountInfo(NSString *accessToken, void (^completion)(BOOL ok, NSString *errMsg)) {
    NSURL *url = [NSURL URLWithString:@"https://www.googleapis.com/drive/v3/about?fields=user(displayName,emailAddress,photoLink),storageQuota(limit,usage)"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || !data) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err.localizedDescription ?: @"Không lấy được thông tin Drive"); });
            return;
        }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSDictionary *user = json[@"user"];
        NSDictionary *quota = json[@"storageQuota"];
        if (!user) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, json[@"error"][@"message"] ?: @"Lỗi phản hồi Google Drive"); });
            return;
        }
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setObject:(user[@"displayName"] ?: @"Google User") forKey:kPrefGoogleUserName];
        [ud setObject:(user[@"emailAddress"] ?: @"") forKey:kPrefGoogleUserEmail];
        NSString *photoURL = user[@"photoLink"];
        if ([photoURL isKindOfClass:[NSString class]] && photoURL.length > 0) {
            [ud setObject:photoURL forKey:kPrefGoogleUserAvatarURL];
            NSURL *pURL = [NSURL URLWithString:photoURL];
            if (pURL) {
                [[[NSURLSession sharedSession] dataTaskWithURL:pURL completionHandler:^(NSData *imgData, NSURLResponse *r, NSError *e) {
                    if (imgData.length > 0) {
                        NSString *cacheDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
                        NSString *avatarPath = [cacheDir stringByAppendingPathComponent:@"zlg_google_avatar.jpg"];
                        [imgData writeToFile:avatarPath atomically:YES];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [[NSNotificationCenter defaultCenter] postNotificationName:@"ZLGGoogleAvatarUpdated" object:nil];
                        });
                    }
                }] resume];
            }
        }
        double limit = [quota[@"limit"] doubleValue];
        double usage = [quota[@"usage"] doubleValue];
        double freeGB = (limit > 0) ? MAX(0.0, (limit - usage) / (1024.0 * 1024.0 * 1024.0)) : 0.0;
        [ud setObject:[NSString stringWithFormat:@"%.2f GB", freeGB] forKey:kPrefGoogleDriveFreeGB];
        [ud synchronize];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(YES, nil); });
    }] resume];
}

static void zlg_findOrCreateDriveBackupFolder(NSString *accessToken, void (^completion)(NSString *folderId, NSString *errMsg)) {
    NSString *q = zlg_urlEncode(@"name='ZaloLiquidGlass_Backup' and mimeType='application/vnd.google-apps.folder' and trashed=false");
    NSString *urlStr = [NSString stringWithFormat:@"https://www.googleapis.com/drive/v3/files?q=%@&fields=files(id,name)", q];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *files = json[@"files"];
        if (files.count > 0 && files[0][@"id"]) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(files[0][@"id"], nil); });
            return;
        }
        NSMutableURLRequest *createReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.googleapis.com/drive/v3/files"]];
        createReq.HTTPMethod = @"POST";
        [createReq setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
        [createReq setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        createReq.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{
            @"name": @"ZaloLiquidGlass_Backup",
            @"mimeType": @"application/vnd.google-apps.folder"
        } options:0 error:nil];
        [[[NSURLSession sharedSession] dataTaskWithRequest:createReq completionHandler:^(NSData *d2, NSURLResponse *r2, NSError *e2) {
            NSDictionary *j2 = d2 ? [NSJSONSerialization JSONObjectWithData:d2 options:0 error:nil] : nil;
            NSString *fid = j2[@"id"];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (fid.length > 0) completion(fid, nil);
                else completion(nil, j2[@"error"][@"message"] ?: e2.localizedDescription ?: @"Không tạo được thư mục backup trên Drive");
            });
        }] resume];
    }] resume];
}

@interface ZLGDriveTransferDelegate : NSObject <NSURLSessionTaskDelegate, NSURLSessionDownloadDelegate>
@property (nonatomic, copy) void (^progressBlock)(int64_t doneBytes, int64_t totalBytes);
@property (nonatomic, copy) void (^uploadDoneBlock)(NSHTTPURLResponse *resp, NSError *err);
@property (nonatomic, copy) void (^downloadDoneBlock)(NSURL *location, NSHTTPURLResponse *resp, NSError *err);
@property (nonatomic, strong) NSURL *downloadedTempURL;
@end

@implementation ZLGDriveTransferDelegate
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didSendBodyData:(int64_t)bytesSent totalBytesSent:(int64_t)totalBytesSent totalBytesExpectedToSend:(int64_t)totalBytesExpectedToSend {
    if (self.progressBlock) self.progressBlock(totalBytesSent, totalBytesExpectedToSend);
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalBytesWritten totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    if (self.progressBlock) self.progressBlock(totalBytesWritten, totalBytesExpectedToWrite);
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didFinishDownloadingToURL:(NSURL *)location {
    NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"zlg_dl_%@.zip", [[NSUUID UUID] UUIDString]]];
    NSURL *dest = [NSURL fileURLWithPath:tmpPath];
    [[NSFileManager defaultManager] removeItemAtURL:dest error:nil];
    [[NSFileManager defaultManager] copyItemAtURL:location toURL:dest error:nil];
    self.downloadedTempURL = dest;
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSHTTPURLResponse *http = [task.response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)task.response : nil;
    if (self.uploadDoneBlock) self.uploadDoneBlock(http, error);
    if (self.downloadDoneBlock) self.downloadDoneBlock(self.downloadedTempURL, http, error);
    [session finishTasksAndInvalidate];
}
@end

@interface ZLGChunkTaskHandler : NSObject
@property (nonatomic, copy) void (^bytesProgress)(int64_t sentInChunk);
@property (nonatomic, copy) void (^doneBlock)(NSInteger statusCode, NSDictionary *respHeaders, NSData *respData, NSError *err);
@property (nonatomic, strong) NSMutableData *buf;
@end
@implementation ZLGChunkTaskHandler
@end

@interface ZLGBackgroundSessionRouter : NSObject <NSURLSessionTaskDelegate, NSURLSessionDataDelegate>
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, ZLGChunkTaskHandler *> *handlers;
@property (nonatomic, strong) NSURLSession *bgSession;
+ (instancetype)shared;
- (void)registerHandler:(ZLGChunkTaskHandler *)h forTask:(NSURLSessionTask *)task;
@end

@implementation ZLGBackgroundSessionRouter
+ (instancetype)shared {
    static ZLGBackgroundSessionRouter *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[ZLGBackgroundSessionRouter alloc] init];
        inst.handlers = [NSMutableDictionary dictionary];
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        if (@available(iOS 11.0, *)) {
            cfg.waitsForConnectivity = YES;
        }
        cfg.timeoutIntervalForRequest = 120.0;
        cfg.timeoutIntervalForResource = 3600.0;
        cfg.HTTPMaximumConnectionsPerHost = 4;
        inst.bgSession = [NSURLSession sessionWithConfiguration:cfg delegate:inst delegateQueue:nil];
    });
    return inst;
}
- (void)registerHandler:(ZLGChunkTaskHandler *)h forTask:(NSURLSessionTask *)task {
    @synchronized(self.handlers) {
        self.handlers[@(task.taskIdentifier)] = h;
    }
}
- (ZLGChunkTaskHandler *)handlerForTask:(NSURLSessionTask *)task {
    @synchronized(self.handlers) {
        return self.handlers[@(task.taskIdentifier)];
    }
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler {
    completionHandler(nil);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didSendBodyData:(int64_t)bytesSent totalBytesSent:(int64_t)totalBytesSent totalBytesExpectedToSend:(int64_t)totalBytesExpectedToSend {
    ZLGChunkTaskHandler *h = [self handlerForTask:task];
    if (h && h.bytesProgress) h.bytesProgress(totalBytesSent);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    ZLGChunkTaskHandler *h = [self handlerForTask:dataTask];
    if (h) {
        if (!h.buf) h.buf = [NSMutableData data];
        [h.buf appendData:data];
    }
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    ZLGChunkTaskHandler *h = [self handlerForTask:task];
    @synchronized(self.handlers) {
        [self.handlers removeObjectForKey:@(task.taskIdentifier)];
    }
    if (h && h.doneBlock) {
        NSHTTPURLResponse *http = [task.response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)task.response : nil;
        h.doneBlock(http ? http.statusCode : 0, http ? http.allHeaderFields : nil, h.buf, error);
    }
}
@end

static void zlg_deleteOldDriveBackupsExcept(NSString *accessToken, NSString *folderId, NSString *keepFileId) {
    if (accessToken.length == 0 || folderId.length == 0 || keepFileId.length == 0) return;
    NSString *q = zlg_urlEncode([NSString stringWithFormat:@"'%@' in parents and trashed=false", folderId]);
    NSString *urlStr = [NSString stringWithFormat:@"https://www.googleapis.com/drive/v3/files?q=%@&fields=files(id,name)", q];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *files = json[@"files"];
        for (NSDictionary *f in files) {
            NSString *fid = f[@"id"];
            if (fid.length > 0 && ![fid isEqualToString:keepFileId]) {
                NSString *delStr = [NSString stringWithFormat:@"https://www.googleapis.com/drive/v3/files/%@", fid];
                NSMutableURLRequest *delReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:delStr]];
                delReq.HTTPMethod = @"DELETE";
                [delReq setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
                [[[NSURLSession sharedSession] dataTaskWithRequest:delReq] resume];
            }
        }
    }] resume];
}

static void zlg_uploadNextChunk(NSURL *zipURL, NSString *uploadURLStr, NSString *accessToken, NSString *folderId, int64_t offset, int64_t totalSize, int retriesLeft, void (^progress)(int64_t sent, int64_t total), void (^completion)(BOOL ok, NSString *errMsg)) {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        const int64_t kDriveChunkSize = 8 * 1024 * 1024; // 8 MB (multiple of 256 KB required by Google Drive)
        int64_t remaining = totalSize - offset;
        if (remaining <= 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (progress) progress(totalSize, totalSize);
                completion(YES, nil);
            });
            return;
        }
        int64_t len = (remaining > kDriveChunkSize) ? kDriveChunkSize : remaining;

        NSURL *fileToSend = zipURL;
        NSURL *chunkURL = nil;
        int64_t copied = len;
        if (offset > 0 || remaining > kDriveChunkSize) {
            chunkURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"zlg_chunk_%lld.tmp", offset]]];
            [[NSFileManager defaultManager] removeItemAtURL:chunkURL error:nil];
            [[NSFileManager defaultManager] createFileAtPath:chunkURL.path contents:nil attributes:nil];
            NSFileHandle *rfh = [NSFileHandle fileHandleForReadingFromURL:zipURL error:nil];
            NSFileHandle *outFh = [NSFileHandle fileHandleForWritingToURL:chunkURL error:nil];
            if (!rfh || !outFh) {
                if (rfh) [rfh closeFile];
                if (outFh) [outFh closeFile];
                dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, @"Không tạo được chunk tạm"); });
                return;
            }
            @try {
                [rfh seekToFileOffset:(unsigned long long)offset];
                copied = 0;
                while (copied < len) {
                    NSUInteger got = 0;
                    @autoreleasepool {
                        NSUInteger toRead = (NSUInteger)MIN((int64_t)(512 * 1024), len - copied);
                        NSData *piece = [rfh readDataOfLength:toRead];
                        got = piece.length;
                        if (got > 0) {
                            [outFh writeData:piece];
                            copied += (int64_t)got;
                        }
                    }
                    if (got == 0) break;
                }
            } @finally {
                [rfh closeFile];
                [outFh closeFile];
            }
            if (copied <= 0) {
                [[NSFileManager defaultManager] removeItemAtURL:chunkURL error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, @"Không đọc được dữ liệu chunk backup"); });
                return;
            }
            fileToSend = chunkURL;
        }

        int64_t endByte = offset + copied - 1;
        NSMutableURLRequest *putReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:uploadURLStr]];
        putReq.HTTPMethod = @"PUT";
        putReq.timeoutInterval = 120.0;
        [putReq setValue:@"application/zip" forHTTPHeaderField:@"Content-Type"];
        [putReq setValue:[NSString stringWithFormat:@"bytes %lld-%lld/%lld", offset, endByte, totalSize] forHTTPHeaderField:@"Content-Range"];

        ZLGChunkTaskHandler *h = [[ZLGChunkTaskHandler alloc] init];
        h.bytesProgress = ^(int64_t sentInChunk) {
            if (progress) {
                int64_t totalDone = MIN(totalSize, offset + sentInChunk);
                dispatch_async(dispatch_get_main_queue(), ^{ progress(totalDone, totalSize); });
            }
        };
        h.doneBlock = ^(NSInteger code, NSDictionary *respHeaders, NSData *respData, NSError *e2) {
            if (chunkURL) [[NSFileManager defaultManager] removeItemAtURL:chunkURL error:nil];
            if (!e2 && (code == 200 || code == 201)) {
                NSDictionary *j = respData ? [NSJSONSerialization JSONObjectWithData:respData options:0 error:nil] : nil;
                NSString *newFileId = j[@"id"];
                zlg_deleteOldDriveBackupsExcept(accessToken, folderId, newFileId);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (progress) progress(totalSize, totalSize);
                    completion(YES, nil);
                });
                return;
            }
            if (!e2 && code == 308) {
                int64_t nextOffset = offset + copied;
                NSString *rangeHdr = respHeaders[@"Range"] ?: respHeaders[@"range"];
                if ([rangeHdr isKindOfClass:[NSString class]]) {
                    NSRange dash = [rangeHdr rangeOfString:@"-"];
                    if (dash.location != NSNotFound && dash.location + 1 < rangeHdr.length) {
                        long long lastByte = [[rangeHdr substringFromIndex:dash.location + 1] longLongValue];
                        if (lastByte >= 0 && lastByte + 1 <= totalSize) {
                            nextOffset = (int64_t)(lastByte + 1);
                        }
                    }
                }
                if (progress) {
                    int64_t doneSnap = MIN(totalSize, nextOffset);
                    dispatch_async(dispatch_get_main_queue(), ^{ progress(doneSnap, totalSize); });
                }
                zlg_uploadNextChunk(zipURL, uploadURLStr, accessToken, folderId, nextOffset, totalSize, 4, progress, completion);
                return;
            }
            BOOL nonRetryable = (!e2 && (code == 401 || code == 403 || code == 404));
            if (!nonRetryable && retriesLeft > 0) {
                NSTimeInterval delay = (NSTimeInterval)(1.5 * (5 - retriesLeft));
                if (delay < 1.0) delay = 1.0;
                if (delay > 5.0) delay = 5.0;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
                    zlg_uploadNextChunk(zipURL, uploadURLStr, accessToken, folderId, offset, totalSize, retriesLeft - 1, progress, completion);
                });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, e2.localizedDescription ?: [NSString stringWithFormat:@"Lỗi upload Drive (%ld)", (long)code]);
            });
        };

        ZLGBackgroundSessionRouter *router = [ZLGBackgroundSessionRouter shared];
        NSURLSessionUploadTask *task = [router.bgSession uploadTaskWithRequest:putReq fromFile:fileToSend];
        [router registerHandler:h forTask:task];
        [task resume];
    });
}

static void zlg_uploadBackupZipToDrive(NSURL *zipURL, NSString *accessToken, NSString *folderId, void (^progress)(int64_t sent, int64_t total), void (^completion)(BOOL ok, NSString *errMsg)) {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:zipURL.path error:nil];
    int64_t totalSize = [attrs[NSFileSize] longLongValue];
    if (totalSize <= 0) {
        completion(NO, @"File backup trống hoặc không tồn tại.");
        return;
    }

    NSMutableURLRequest *initReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable"]];
    initReq.HTTPMethod = @"POST";
    initReq.timeoutInterval = 60.0;
    [initReq setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
    [initReq setValue:@"application/json; charset=UTF-8" forHTTPHeaderField:@"Content-Type"];
    [initReq setValue:@"application/zip" forHTTPHeaderField:@"X-Upload-Content-Type"];
    [initReq setValue:[NSString stringWithFormat:@"%lld", totalSize] forHTTPHeaderField:@"X-Upload-Content-Length"];
    initReq.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{
        @"name": zipURL.lastPathComponent,
        @"parents": @[folderId]
    } options:0 error:nil];

    [[[NSURLSession sharedSession] dataTaskWithRequest:initReq completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
        NSString *uploadURLStr = http.allHeaderFields[@"Location"] ?: http.allHeaderFields[@"location"];
        if (!uploadURLStr) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, err.localizedDescription ?: @"Không khởi tạo được phiên upload Drive"); });
            return;
        }
        __block int64_t maxSent = 0;
        __block CFAbsoluteTime lastUpTime = 0;
        void (^monoProgress)(int64_t, int64_t) = ^(int64_t sent, int64_t total) {
            if (sent < maxSent) sent = maxSent;
            else maxSent = sent;
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (progress && (now - lastUpTime >= 0.25 || sent >= total)) {
                lastUpTime = now;
                progress(sent, total);
            }
        };
        zlg_uploadNextChunk(zipURL, uploadURLStr, accessToken, folderId, 0, totalSize, 3, monoProgress, completion);
    }] resume];
}

static void zlg_downloadLatestBackupFromDrive(NSString *accessToken, NSString *folderId, void (^progress)(int64_t written, int64_t total, NSString *fileName), void (^completion)(NSURL *zipURL, NSString *fileName, NSString *errMsg)) {
    NSString *q = zlg_urlEncode([NSString stringWithFormat:@"'%@' in parents and trashed=false", folderId]);
    NSString *urlStr = [NSString stringWithFormat:@"https://www.googleapis.com/drive/v3/files?q=%@&orderBy=createdTime%%20desc&pageSize=1&fields=files(id,name,size,createdTime)", q];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    [req setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *files = json[@"files"];
        if (files.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, nil, @"Chưa có bản sao lưu nào trong thư mục ZaloLiquidGlass_Backup trên Drive."); });
            return;
        }
        NSString *fileId = files[0][@"id"];
        NSString *fileName = files[0][@"name"] ?: @"backup.zip";
        NSString *dlStr = [NSString stringWithFormat:@"https://www.googleapis.com/drive/v3/files/%@?alt=media", fileId];
        NSMutableURLRequest *dlReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:dlStr]];
        [dlReq setValue:[NSString stringWithFormat:@"Bearer %@", accessToken] forHTTPHeaderField:@"Authorization"];
        NSNumber *expectedSizeObj = files[0][@"size"];
        int64_t expectedSize = expectedSizeObj ? [expectedSizeObj longLongValue] : 0;
        ZLGDriveTransferDelegate *del = [[ZLGDriveTransferDelegate alloc] init];
        del.progressBlock = ^(int64_t written, int64_t total) {
            int64_t t = (total > 0) ? total : expectedSize;
            if (progress) progress(written, t, fileName);
        };
        del.downloadDoneBlock = ^(NSURL *tmpZip, NSHTTPURLResponse *r2, NSError *e2) {
            if (e2 || !tmpZip) {
                completion(nil, nil, e2.localizedDescription ?: @"Tải file backup thất bại");
                return;
            }
            completion(tmpZip, fileName, nil);
        };
        NSURLSession *sess = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration] delegate:del delegateQueue:[NSOperationQueue mainQueue]];
        [[sess downloadTaskWithRequest:dlReq] resume];
    }] resume];
}

#pragma mark - Full Native Settings Menu ("Chỉnh UI")

static BOOL prefAutoBackup(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kPrefAutoBackup];
}

static BOOL prefBackgroundLocation(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kPrefBackgroundLocation] == nil) return YES;
    return [ud boolForKey:kPrefBackgroundLocation];
}

@interface ZLGLocationKeepAlive : NSObject <CLLocationManagerDelegate>
@property (nonatomic, strong) CLLocationManager *locMgr;
+ (instancetype)shared;
- (void)requestPermissionIfNeeded;
- (void)beginKeepAlive;
- (void)endKeepAlive;
@end

@implementation ZLGLocationKeepAlive
+ (instancetype)shared {
    static ZLGLocationKeepAlive *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[ZLGLocationKeepAlive alloc] init];
    });
    return inst;
}
- (CLLocationManager *)ensureManager {
    if (!self.locMgr) {
        self.locMgr = [[CLLocationManager alloc] init];
        self.locMgr.delegate = self;
        self.locMgr.desiredAccuracy = kCLLocationAccuracyThreeKilometers;
        self.locMgr.distanceFilter = 99999.0;
        self.locMgr.pausesLocationUpdatesAutomatically = NO;
    }
    return self.locMgr;
}
- (void)requestPermissionIfNeeded {
    dispatch_async(dispatch_get_main_queue(), ^{
        CLLocationManager *m = [self ensureManager];
        if ([m respondsToSelector:@selector(requestAlwaysAuthorization)]) {
            [m requestAlwaysAuthorization];
        }
    });
}
- (void)beginKeepAlive {
    if (!prefBackgroundLocation()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        CLLocationManager *m = [self ensureManager];
        @try {
            m.allowsBackgroundLocationUpdates = YES;
        } @catch (NSException *ex) {
        }
        [m startUpdatingLocation];
    });
}
- (void)endKeepAlive {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.locMgr) {
            [self.locMgr stopUpdatingLocation];
        }
    });
}
- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {}
- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {}
@end

static BOOL gZLGChatTextWasNonEmpty = NO;
static BOOL gZLGAutoCheckBusy = NO;
static BOOL gZLGNeedsAnotherBackup = NO;
static CFAbsoluteTime gZLGLaunchSettleUntil = 0;

static void zlg_collectZaloMessageMetrics(uint64_t *outDbSize, NSInteger *outMediaCount, uint64_t *outMediaSize, NSTimeInterval *outDbMaxMod) {
    uint64_t dbSizeSum = 0;
    uint64_t mediaSizeSum = 0;
    NSInteger mediaCount = 0;
    NSTimeInterval dbMaxMod = 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (docs) {
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:docs];
        NSString *sub = nil;
        while ((sub = [en nextObject])) {
            NSString *lower = sub.lowercaseString;
            if ([lower hasPrefix:@"zlg_"] ||
                [lower containsString:@"logs/"] || [lower containsString:@"/log/"] ||
                [lower containsString:@"caches/"] || [lower containsString:@"/cache/"] ||
                [lower containsString:@"/tmp/"] || [lower containsString:@"/temp/"] ||
                [lower containsString:@"crash"] || [lower containsString:@"firebase"] ||
                [lower containsString:@"google"] || [lower containsString:@"sentry"] ||
                [lower containsString:@"analytics"] || [lower containsString:@"telemetry"] ||
                [lower containsString:@"metric"] || [lower containsString:@"beacon"] ||
                [lower containsString:@"news"] || [lower containsString:@"feed"] ||
                [lower containsString:@"mediabox"] || [lower containsString:@"/oa/"] ||
                [lower containsString:@"sticker"] || [lower containsString:@"emoji"] ||
                [lower containsString:@"avatar"] || [lower containsString:@"thumb"] ||
                [lower containsString:@"/http"] || [lower containsString:@"/web"] ||
                [lower containsString:@"cookie"]) {
                continue;
            }
            if ([lower hasSuffix:@".db-shm"] || [lower hasSuffix:@".sqlite-shm"] || [lower hasSuffix:@".lock"]) continue;

            BOOL isChatDBName = ([lower containsString:@"chat"] || [lower containsString:@"msg"] || [lower containsString:@"message"] || [lower containsString:@"conv"] || [lower containsString:@"thread"] || [lower containsString:@"zalo"]);
            BOOL isIgnoredDB = ([lower containsString:@"contact"] || [lower containsString:@"pref"] || [lower containsString:@"config"] || [lower containsString:@"search"] || [lower containsString:@"sync"] || [lower containsString:@"sticker"] || [lower containsString:@"feed"]);
            BOOL isDB = (isChatDBName && !isIgnoredDB && ([lower hasSuffix:@".db"] || [lower hasSuffix:@".db-wal"] || [lower hasSuffix:@".sqlite"] || [lower hasSuffix:@".sqlite-wal"] || [lower hasSuffix:@".realm"]));
            BOOL isMedia = (!isDB && (
                [lower hasSuffix:@".jpg"] || [lower hasSuffix:@".jpeg"] || [lower hasSuffix:@".png"] ||
                [lower hasSuffix:@".heic"] || [lower hasSuffix:@".webp"] || [lower hasSuffix:@".gif"] ||
                [lower hasSuffix:@".mp4"] || [lower hasSuffix:@".mov"] || [lower hasSuffix:@".m4a"] ||
                [lower hasSuffix:@".aac"] || [lower hasSuffix:@".opus"] || [lower hasSuffix:@".amr"] ||
                [lower hasSuffix:@".pdf"] || [lower hasSuffix:@".doc"] || [lower hasSuffix:@".docx"] ||
                [lower hasSuffix:@".xls"] || [lower hasSuffix:@".xlsx"] || [lower hasSuffix:@".zip"] ||
                [lower hasSuffix:@".rar"]
            ));
            if (!isDB && !isMedia) continue;

            NSString *fp = [docs stringByAppendingPathComponent:sub];
            NSDictionary *a = [fm attributesOfItemAtPath:fp error:nil];
            if (!a || ![a[NSFileType] isEqualToString:NSFileTypeRegular]) continue;
            uint64_t sz = [a[NSFileSize] unsignedLongLongValue];
            if (isDB) {
                dbSizeSum += sz;
                NSDate *md = a[NSFileModificationDate];
                if (md) {
                    NSTimeInterval t = [md timeIntervalSince1970];
                    if (t > dbMaxMod) dbMaxMod = t;
                }
            } else {
                mediaCount++;
                mediaSizeSum += sz;
            }
        }
    }
    if (outDbSize) *outDbSize = dbSizeSum;
    if (outMediaCount) *outMediaCount = mediaCount;
    if (outMediaSize) *outMediaSize = mediaSizeSum;
    if (outDbMaxMod) *outDbMaxMod = dbMaxMod;
}

static NSString *zlg_currentZaloMessageSignature(void) {
    uint64_t dbSizeSum = 0;
    NSInteger mediaCount = 0;
    uint64_t mediaSizeSum = 0;
    NSTimeInterval dbMaxMod = 0;
    zlg_collectZaloMessageMetrics(&dbSizeSum, &mediaCount, &mediaSizeSum, &dbMaxMod);
    return [NSString stringWithFormat:@"%ld|%llu|%llu|%.0f", (long)mediaCount, dbSizeSum, mediaSizeSum, dbMaxMod];
}

static void zlg_syncAutoBackupBaselineAsync(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud stringForKey:kPrefLastAutoBackupSig].length > 0) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        NSString *sig = zlg_currentZaloMessageSignature();
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([ud stringForKey:kPrefLastAutoBackupSig].length == 0) {
                [ud setObject:sig forKey:kPrefLastAutoBackupSig];
                [ud synchronize];
            }
        });
    });
}

static void zlg_triggerAutoBackupIfNeeded(BOOL forceFromAction) {
    if (!prefAutoBackup()) return;
    if (gBackupInProgress) {
        if (forceFromAction) gZLGNeedsAnotherBackup = YES;
        return;
    }
    if (gZLGAutoCheckBusy) return;
    if (!forceFromAction && CFAbsoluteTimeGetCurrent() < gZLGLaunchSettleUntil) return;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud stringForKey:kPrefGoogleRefreshToken].length == 0 && [ud stringForKey:kPrefGoogleAccessToken].length == 0) return;

    gZLGAutoCheckBusy = YES;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        uint64_t dbSize = 0;
        NSInteger mediaCount = 0;
        uint64_t mediaSize = 0;
        NSTimeInterval dbMaxMod = 0;
        zlg_collectZaloMessageMetrics(&dbSize, &mediaCount, &mediaSize, &dbMaxMod);
        NSString *sig = [NSString stringWithFormat:@"%ld|%llu|%llu|%.0f", (long)mediaCount, dbSize, mediaSize, dbMaxMod];

        dispatch_async(dispatch_get_main_queue(), ^{
            gZLGAutoCheckBusy = NO;
            if (!prefAutoBackup()) return;
            if (gBackupInProgress) {
                if (forceFromAction) gZLGNeedsAnotherBackup = YES;
                return;
            }
            if (!forceFromAction && CFAbsoluteTimeGetCurrent() < gZLGLaunchSettleUntil) {
                [ud setObject:sig forKey:kPrefLastAutoBackupSig];
                [ud synchronize];
                return;
            }

            NSString *lastSig = [ud stringForKey:kPrefLastAutoBackupSig];
            if (lastSig.length == 0) {
                [ud setObject:sig forKey:kPrefLastAutoBackupSig];
                [ud synchronize];
                if (!forceFromAction) return;
            }

            BOOL shouldTrigger = forceFromAction;
            if (!shouldTrigger && ![sig isEqualToString:lastSig]) {
                NSArray<NSString *> *parts = [lastSig componentsSeparatedByString:@"|"];
                if (parts.count >= 3) {
                    NSInteger prevMediaCount = [parts[0] integerValue];
                    uint64_t prevDbSize = (uint64_t)[parts[1] longLongValue];
                    uint64_t prevMediaSize = (uint64_t)[parts[2] longLongValue];
                    // Trigger only on actual DB/media growth (avoid WAL timestamp jitter with 0 new messages)
                    if (mediaCount > prevMediaCount || mediaSize > prevMediaSize || dbSize > prevDbSize + 4096) {
                        shouldTrigger = YES;
                    } else {
                        [ud setObject:sig forKey:kPrefLastAutoBackupSig];
                        [ud synchronize];
                    }
                } else {
                    [ud setObject:sig forKey:kPrefLastAutoBackupSig];
                    [ud synchronize];
                }
            }
            if (!shouldTrigger) return;

    gBackupInProgress = YES;
    zlg_setBackupStatusBanner(@"Đã có tin nhắn mới • Tiến hành sao lưu tự động...", 0);
    if (prefBackgroundLocation()) {
        [[ZLGLocationKeepAlive shared] beginKeepAlive];
    }

    __block UIBackgroundTaskIdentifier bgTask = UIBackgroundTaskInvalid;
    bgTask = [[UIApplication sharedApplication] beginBackgroundTaskWithExpirationHandler:^{
        if (bgTask != UIBackgroundTaskInvalid) {
            [[UIApplication sharedApplication] endBackgroundTask:bgTask];
            bgTask = UIBackgroundTaskInvalid;
        }
    }];

    void (^finishCleanup)(void) = ^{
        gBackupInProgress = NO;
        [[ZLGLocationKeepAlive shared] endKeepAlive];
        if (bgTask != UIBackgroundTaskInvalid) {
            [[UIApplication sharedApplication] endBackgroundTask:bgTask];
            bgTask = UIBackgroundTaskInvalid;
        }
        if (gZLGNeedsAnotherBackup) {
            gZLGNeedsAnotherBackup = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                zlg_triggerAutoBackupIfNeeded(YES);
            });
        }
    };

    zlg_ensureValidGoogleAccessToken(^(NSString *token, NSString *errMsg) {
        if (!token) {
            zlg_setBackupStatusBanner(@"Backup lỗi token!", 5.0);
            finishCleanup();
            return;
        }
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            NSURL *zipURL = zlg_createFullZaloBackupZipWithProgress(^(NSInteger done, NSInteger total, uint64_t bytesWritten) {
                int pct = (total > 0) ? (int)((done * 100) / total) : 0;
                zlg_setBackupStatusBanner([NSString stringWithFormat:@"Đang đóng gói backup %d%%...", pct], 0);
            }, nil);
            if (!zipURL) {
                zlg_setBackupStatusBanner(@"Backup lỗi nén!", 5.0);
                finishCleanup();
                return;
            }
            zlg_findOrCreateDriveBackupFolder(token, ^(NSString *folderId, NSString *fErr) {
                if (!folderId) {
                    [[NSFileManager defaultManager] removeItemAtURL:zipURL error:nil];
                    zlg_setBackupStatusBanner(@"Backup lỗi Drive!", 5.0);
                    finishCleanup();
                    return;
                }
                zlg_uploadBackupZipToDrive(zipURL, token, folderId, ^(int64_t sent, int64_t total) {
                    int pct = (total > 0) ? (int)((sent * 100) / total) : 0;
                    double sMB = (double)sent / (1024.0 * 1024.0);
                    double tMB = (double)total / (1024.0 * 1024.0);
                    zlg_setBackupStatusBanner([NSString stringWithFormat:@"Đang backup %d%% (%.1f/%.1f MB)", pct, sMB, tMB], 0);
                }, ^(BOOL ok, NSString *uErr) {
                    [[NSFileManager defaultManager] removeItemAtURL:zipURL error:nil];
                    if (ok) {
                        [ud setObject:zlg_currentZaloMessageSignature() forKey:kPrefLastAutoBackupSig];
                        [ud setDouble:[[NSDate date] timeIntervalSince1970] forKey:kPrefLastAutoBackupRunTime];
                        [ud synchronize];
                        zlg_setBackupStatusBanner(@"Backup xong ✓", 5.0);
                        if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
                            zlg_postBackgroundBackupNotification(@"Sao lưu nền hoàn tất ✓", @"Đã tải xong bản sao lưu Zalo lên Google Drive.");
                        }
                    } else {
                        zlg_log(@"BACKUP_ERR: %@", uErr ?: @"unknown");
                        NSString *shortErr = (uErr.length > 36) ? [[uErr substringToIndex:36] stringByAppendingString:@"..."] : uErr;
                        zlg_setBackupStatusBanner(shortErr.length > 0 ? [NSString stringWithFormat:@"Backup lỗi: %@", shortErr] : @"Backup thất bại!", 6.0);
                    }
                    finishCleanup();
                });
            });
        });
    });
        });
    });
}

static void ensureAutoBackupMonitorRunning(void) {
    static BOOL observersAdded = NO;
    if (!observersAdded) {
        observersAdded = YES;
        gZLGLaunchSettleUntil = CFAbsoluteTimeGetCurrent() + 3.5;
        zlg_syncAutoBackupBaselineAsync();

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
            if (gBackupInProgress) {
                if (prefBackgroundLocation()) [[ZLGLocationKeepAlive shared] beginKeepAlive];
                zlg_postBackgroundBackupNotification(@"Đang sao lưu nền Zalo", gBackupStatusBanner ?: @"Đang tiếp tục tải bản sao lưu lên Google Drive...");
            }
            zlg_triggerAutoBackupIfNeeded(NO);
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
            gZLGLaunchSettleUntil = CFAbsoluteTimeGetCurrent() + 2.0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!gBackupInProgress) {
                    zlg_triggerAutoBackupIfNeeded(NO);
                }
            });
        }];
    }
    if (prefAutoBackup()) {
        if (!gAutoBackupTimer) {
            gAutoBackupTimer = [NSTimer scheduledTimerWithTimeInterval:30.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
                zlg_triggerAutoBackupIfNeeded(NO);
            }];
            gAutoBackupTimer.tolerance = 5.0;
        }
    } else if (gAutoBackupTimer) {
        [gAutoBackupTimer invalidate];
        gAutoBackupTimer = nil;
    }
}


// ============================================================
// ZLG Call Recorder & Recordings Browser (v9.1.3)
// ============================================================

static NSString *zlg_callRecordingsDir(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"ZaloRecordCall"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

static NSUInteger zlg_callRecordingsCount(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:zlg_callRecordingsDir() error:nil];
    NSUInteger c = 0;
    for (NSString *n in items) {
        if ([n.lowercaseString hasSuffix:@".wav"]) c++;
    }
    return c;
}

static size_t zx_resample_i16(const int16_t *src, size_t srcLen, double srcRate, double dstRate, int16_t *dst, size_t dstCap) {
    if (!src || !dst || srcLen == 0 || dstCap == 0 || srcRate <= 0.0 || dstRate <= 0.0) return 0;
    if (fabs(srcRate - dstRate) < 1.0) {
        size_t n = (srcLen < dstCap) ? srcLen : dstCap;
        memcpy(dst, src, n * sizeof(int16_t));
        return n;
    }
    double ratio = srcRate / dstRate;
    size_t outLen = (size_t)((double)srcLen / ratio);
    if (outLen > dstCap) outLen = dstCap;
    for (size_t i = 0; i < outLen; i++) {
        double pos = (double)i * ratio;
        size_t idx = (size_t)pos;
        if (idx >= srcLen - 1) {
            dst[i] = src[srcLen - 1];
        } else {
            double frac = pos - (double)idx;
            double s = (1.0 - frac) * (double)src[idx] + frac * (double)src[idx + 1];
            if (s > 32767.0) s = 32767.0;
            if (s < -32768.0) s = -32768.0;
            dst[i] = (int16_t)s;
        }
    }
    return outLen;
}

static void zx_interleave_stereo(const int16_t *left, const int16_t *right, size_t count, int16_t *out) {
    if (!out || count == 0) return;
    for (size_t i = 0; i < count; i++) {
        out[i * 2] = left ? left[i] : 0;
        out[i * 2 + 1] = right ? right[i] : 0;
    }
}

typedef struct {
    int16_t *buf;
    size_t cap;
    size_t count;
    double sampleRate;
} ZLGPCMBuffer;

static const size_t kZLGMaxPCMSamples = 48000 * 60 * 5;  // 5 min @ 48 kHz (low-RAM safe)
static const size_t kZLGPreRollSamples = 48000 * 1;      // 1s pre-roll while call active

static pthread_mutex_t gCRLock = PTHREAD_MUTEX_INITIALIZER;
static ZLGPCMBuffer gRemotePCM = { NULL, 0, 0, 48000.0 };
static ZLGPCMBuffer gRemoteTapPCM = { NULL, 0, 0, 48000.0 };
static ZLGPCMBuffer gLocalPCM = { NULL, 0, 0, 48000.0 };

static volatile BOOL gCRIsRecording = NO;
static volatile BOOL gCRInCall = NO;
static volatile BOOL gCRCallKitActive = NO;
static AudioUnit gNotifiedUnits[512];
static int gNotifiedCount = 0;

static OSStatus (*orig_AudioUnitSetProperty)(AudioUnit, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, const void *, UInt32) = NULL;
static OSStatus (*orig_AudioUnitInitialize)(AudioUnit) = NULL;
static OSStatus (*orig_AudioUnitRender)(AudioUnit, AudioUnitRenderActionFlags *, const AudioTimeStamp *, UInt32, UInt32, AudioBufferList *) = NULL;

static void zlg_pcmAppendLocked(ZLGPCMBuffer *b, const int16_t *samples, size_t n, double sr, BOOL preRollOnly) {
    if (!samples || n == 0) return;
    size_t maxCap = preRollOnly ? kZLGPreRollSamples : kZLGMaxPCMSamples;
    if (b->buf && b->cap < maxCap) {
        size_t newCap = (maxCap > kZLGPreRollSamples) ? kZLGMaxPCMSamples : kZLGPreRollSamples;
        int16_t *nb = (int16_t *)realloc(b->buf, newCap * sizeof(int16_t));
        if (nb) { b->buf = nb; b->cap = newCap; }
    }
    if (!b->buf) {
        size_t initCap = maxCap;
        b->buf = (int16_t *)malloc(initCap * sizeof(int16_t));
        if (!b->buf) return;
        b->cap = initCap;
        b->count = 0;
    }
    if (sr > 8000.0 && sr <= 96000.0) b->sampleRate = sr;
    if (preRollOnly) {
        if (n >= b->cap) {
            memcpy(b->buf, samples + (n - b->cap), b->cap * sizeof(int16_t));
            b->count = b->cap;
        } else {
            if (b->count + n > b->cap) {
                size_t drop = (b->count + n) - b->cap;
                memmove(b->buf, b->buf + drop, (b->count - drop) * sizeof(int16_t));
                b->count -= drop;
            }
            memcpy(b->buf + b->count, samples, n * sizeof(int16_t));
            b->count += n;
        }
    } else {
        size_t avail = (b->count < b->cap) ? (b->cap - b->count) : 0;
        if (avail == 0) return;
        size_t cp = (n < avail) ? n : avail;
        memcpy(b->buf + b->count, samples, cp * sizeof(int16_t));
        b->count += cp;
    }
}

static void zlg_captureAudioBufferList(const AudioBufferList *ioData, UInt32 inNumberFrames, BOOL isRemote, BOOL isTapFallback) {
    if (!ioData || ioData->mNumberBuffers == 0 || inNumberFrames == 0) return;
    if (!gCRIsRecording && !gCRInCall && !gCRCallKitActive) return;
    if (!prefCallRecord()) return;

    const AudioBuffer *ab0 = &ioData->mBuffers[0];
    if (!ab0->mData || ab0->mDataByteSize == 0) return;

    UInt32 nBufs = ioData->mNumberBuffers;
    UInt32 channels = ab0->mNumberChannels > 0 ? ab0->mNumberChannels : 1;
    size_t bytesPerFrame = ab0->mDataByteSize / inNumberFrames;
    int16_t tmpStack[2048];
    int16_t *mono = (inNumberFrames <= 2048) ? tmpStack : (int16_t *)malloc(inNumberFrames * sizeof(int16_t));
    if (!mono) return;

    if (nBufs >= 2 && channels == 1 && (bytesPerFrame == 2 || bytesPerFrame == 4)) {
        // Non-interleaved multi-channel PCM (common on iOS VoiceProcessingIO / WebRTC)
        if (bytesPerFrame == 2) {
            for (UInt32 i = 0; i < inNumberFrames; i++) {
                int32_t acc = 0;
                UInt32 valid = 0;
                for (UInt32 b = 0; b < nBufs; b++) {
                    const AudioBuffer *ab = &ioData->mBuffers[b];
                    if (ab->mData && ab->mDataByteSize >= (i + 1) * 2) {
                        acc += ((const int16_t *)ab->mData)[i];
                        valid++;
                    }
                }
                mono[i] = valid ? (int16_t)(acc / (int32_t)valid) : 0;
            }
        } else {
            for (UInt32 i = 0; i < inNumberFrames; i++) {
                float acc = 0.0f;
                UInt32 valid = 0;
                for (UInt32 b = 0; b < nBufs; b++) {
                    const AudioBuffer *ab = &ioData->mBuffers[b];
                    if (ab->mData && ab->mDataByteSize >= (i + 1) * 4) {
                        acc += ((const float *)ab->mData)[i];
                        valid++;
                    }
                }
                float v = valid ? ((acc / (float)valid) * 32767.0f) : 0.0f;
                if (v > 32767.0f) v = 32767.0f;
                if (v < -32768.0f) v = -32768.0f;
                mono[i] = (int16_t)v;
            }
        }
    } else if (bytesPerFrame == 2 * channels) {
        const int16_t *src = (const int16_t *)ab0->mData;
        for (UInt32 i = 0; i < inNumberFrames; i++) {
            int32_t acc = 0;
            for (UInt32 c = 0; c < channels; c++) acc += src[i * channels + c];
            mono[i] = (int16_t)(acc / (int32_t)channels);
        }
    } else if (bytesPerFrame == 4 * channels) {
        const float *src = (const float *)ab0->mData;
        for (UInt32 i = 0; i < inNumberFrames; i++) {
            float acc = 0.0f;
            for (UInt32 c = 0; c < channels; c++) acc += src[i * channels + c];
            float v = (acc / (float)channels) * 32767.0f;
            if (v > 32767.0f) v = 32767.0f;
            if (v < -32768.0f) v = -32768.0f;
            mono[i] = (int16_t)v;
        }
    } else {
        if (mono != tmpStack) free(mono);
        return;
    }

    double sr = 48000.0;
    @try {
        double hwSR = [AVAudioSession sharedInstance].sampleRate;
        if (hwSR >= 8000.0 && hwSR <= 96000.0) sr = hwSR;
    } @catch (NSException *e) {}

    pthread_mutex_lock(&gCRLock);
    BOOL preRoll = (!gCRIsRecording && (gCRInCall || gCRCallKitActive));
    if (isRemote) {
        if (isTapFallback) {
            zlg_pcmAppendLocked(&gRemoteTapPCM, mono, inNumberFrames, sr, preRoll);
        } else {
            zlg_pcmAppendLocked(&gRemotePCM, mono, inNumberFrames, sr, preRoll);
        }
    } else {
        zlg_pcmAppendLocked(&gLocalPCM, mono, inNumberFrames, sr, preRoll);
    }
    pthread_mutex_unlock(&gCRLock);

    if (mono != tmpStack) free(mono);
}

static OSStatus zlg_audioUnitRenderNotify(void *inRefCon, AudioUnitRenderActionFlags *ioActionFlags,
                                          const AudioTimeStamp *inTimeStamp, UInt32 inBusNumber,
                                          UInt32 inNumberFrames, AudioBufferList *ioData) {
    if (ioActionFlags && (*ioActionFlags & kAudioUnitRenderAction_PostRender) && ioData) {
        if (inBusNumber == 0) {
            zlg_captureAudioBufferList(ioData, inNumberFrames, YES, NO);
        }
    }
    return noErr;
}

static void zlg_attachRenderNotifyIfNeeded(AudioUnit unit) {
    if (!unit) return;
    pthread_mutex_lock(&gCRLock);
    for (int i = 0; i < gNotifiedCount; i++) {
        if (gNotifiedUnits[i] == unit) { pthread_mutex_unlock(&gCRLock); return; }
    }
    if (gNotifiedCount < 512) {
        gNotifiedUnits[gNotifiedCount++] = unit;
    }
    pthread_mutex_unlock(&gCRLock);
    AudioUnitAddRenderNotify(unit, zlg_audioUnitRenderNotify, NULL);
}

typedef struct {
    AURenderCallback origProc;
    void *origRefCon;
    BOOL isRemote;
} ZLGCallbackWrap;

static ZLGCallbackWrap gCallbackWraps[64];
static int gCallbackWrapCount = 0;

static OSStatus zlg_wrappedInputCallback(void *inRefCon, AudioUnitRenderActionFlags *ioActionFlags,
                                         const AudioTimeStamp *inTimeStamp, UInt32 inBusNumber,
                                         UInt32 inNumberFrames, AudioBufferList *ioData) {
    ZLGCallbackWrap *w = (ZLGCallbackWrap *)inRefCon;
    if (!w || !w->origProc) return noErr;
    OSStatus st = w->origProc(w->origRefCon, ioActionFlags, inTimeStamp, inBusNumber, inNumberFrames, ioData);
    if (st == noErr && ioData) {
        zlg_captureAudioBufferList(ioData, inNumberFrames, w->isRemote, w->isRemote);
    }
    return st;
}

static OSStatus hooked_AudioUnitSetProperty(AudioUnit inUnit, AudioUnitPropertyID inID,
                                            AudioUnitScope inScope, AudioUnitElement inElement,
                                            const void *inData, UInt32 inDataSize) {
    if (inID == kAudioUnitProperty_SetRenderCallback && inScope == kAudioUnitScope_Input && inData && inDataSize >= sizeof(AURenderCallbackStruct)) {
        const AURenderCallbackStruct *orig = (const AURenderCallbackStruct *)inData;
        if (orig->inputProc && orig->inputProc != zlg_wrappedInputCallback) {
            pthread_mutex_lock(&gCRLock);
            if (gCallbackWrapCount < 64) {
                ZLGCallbackWrap *w = &gCallbackWraps[gCallbackWrapCount++];
                w->origProc = orig->inputProc;
                w->origRefCon = orig->inputProcRefCon;
                w->isRemote = YES;
                AURenderCallbackStruct wrapped = { zlg_wrappedInputCallback, w };
                pthread_mutex_unlock(&gCRLock);
                zlg_attachRenderNotifyIfNeeded(inUnit);
                return orig_AudioUnitSetProperty(inUnit, inID, inScope, inElement, &wrapped, sizeof(wrapped));
            }
            pthread_mutex_unlock(&gCRLock);
        }
    } else if (inID == kAudioOutputUnitProperty_SetInputCallback && inData && inDataSize >= sizeof(AURenderCallbackStruct)) {
        const AURenderCallbackStruct *orig = (const AURenderCallbackStruct *)inData;
        if (orig->inputProc && orig->inputProc != zlg_wrappedInputCallback) {
            pthread_mutex_lock(&gCRLock);
            if (gCallbackWrapCount < 64) {
                ZLGCallbackWrap *w = &gCallbackWraps[gCallbackWrapCount++];
                w->origProc = orig->inputProc;
                w->origRefCon = orig->inputProcRefCon;
                w->isRemote = NO;
                AURenderCallbackStruct wrapped = { zlg_wrappedInputCallback, w };
                pthread_mutex_unlock(&gCRLock);
                return orig_AudioUnitSetProperty(inUnit, inID, inScope, inElement, &wrapped, sizeof(wrapped));
            }
            pthread_mutex_unlock(&gCRLock);
        }
    }
    if (orig_AudioUnitSetProperty) {
        return orig_AudioUnitSetProperty(inUnit, inID, inScope, inElement, inData, inDataSize);
    }
    return noErr;
}

static OSStatus hooked_AudioUnitInitialize(AudioUnit inUnit) {
    zlg_attachRenderNotifyIfNeeded(inUnit);
    if (orig_AudioUnitInitialize) return orig_AudioUnitInitialize(inUnit);
    return noErr;
}

static OSStatus hooked_AudioUnitRender(AudioUnit inUnit, AudioUnitRenderActionFlags *ioActionFlags,
                                       const AudioTimeStamp *inTimeStamp, UInt32 inOutputBusNumber,
                                       UInt32 inNumberFrames, AudioBufferList *ioData) {
    OSStatus st = orig_AudioUnitRender
        ? orig_AudioUnitRender(inUnit, ioActionFlags, inTimeStamp, inOutputBusNumber, inNumberFrames, ioData)
        : noErr;
    if (st == noErr && ioData && inNumberFrames > 0) {
        if (inOutputBusNumber == 1) {
            // Microphone input bus (VoiceProcessingIO / RemoteIO): ioData is filled inside AudioUnitRender
            zlg_captureAudioBufferList(ioData, inNumberFrames, NO, NO);
        } else if (inOutputBusNumber == 0) {
            // Output / remote audio fallback
            zlg_captureAudioBufferList(ioData, inNumberFrames, YES, YES);
        }
    }
    return st;
}

// Minimal 64-bit fishhook for AudioUnitSetProperty & AudioUnitInitialize
typedef struct {
    const char *name;
    void *replacement;
    void **replaced;
} ZLGRebinding;

static void zlg_performRebindingWithSection(const struct section_64 *section, intptr_t slide,
                                            struct nlist_64 *symtab, uint32_t nsyms,
                                            char *strtab, uint32_t strsize,
                                            uint32_t *indirect_symtab, uint32_t nindirectsyms,
                                            ZLGRebinding *rebindings, size_t rebindings_count) {
    if (!section || !symtab || !strtab || !indirect_symtab) return;
    uint64_t count = section->size / sizeof(void *);
    if (section->reserved1 >= nindirectsyms || (uint64_t)section->reserved1 + count > nindirectsyms) return;
    uint32_t *indirect_symbol_indices = indirect_symtab + section->reserved1;
    void **indirect_symbol_bindings = (void **)((uintptr_t)slide + section->addr);
    for (uint64_t i = 0; i < count; i++) {
        uint32_t symtab_index = indirect_symbol_indices[i];
        if (symtab_index == INDIRECT_SYMBOL_ABS || symtab_index == INDIRECT_SYMBOL_LOCAL ||
            symtab_index == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) {
            continue;
        }
        if (symtab_index >= nsyms) continue;
        uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
        if (strtab_offset >= strsize) continue;
        char *symbol_name = strtab + strtab_offset;
        if (!symbol_name || symbol_name[0] == '\0' || symbol_name[1] == '\0') continue;
        for (size_t j = 0; j < rebindings_count; j++) {
            if (strcmp(symbol_name + 1, rebindings[j].name) == 0) {
                if (rebindings[j].replaced && *rebindings[j].replaced == NULL &&
                    indirect_symbol_bindings[i] != rebindings[j].replacement) {
                    *rebindings[j].replaced = indirect_symbol_bindings[i];
                }
                indirect_symbol_bindings[i] = rebindings[j].replacement;
                break;
            }
        }
    }
}

static void zlg_rebindImage(const struct mach_header *header, intptr_t slide) {
    if (!header || header->magic != MH_MAGIC_64) return;
    // Never touch system / shared-cache images or our own dylib (prevents EXC_BAD_ACCESS on __DATA_CONST)
    Dl_info info;
    memset(&info, 0, sizeof(info));
    if (!dladdr(header, &info) || !info.dli_fname) return;
    const char *path = info.dli_fname;
    if (strstr(path, ".app/") == NULL) return;
    if (strstr(path, "ZaloLiquidGlass") != NULL) return;

    const struct mach_header_64 *mh = (const struct mach_header_64 *)header;
    const struct segment_command_64 *linkedit_cmd = NULL;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;
    uintptr_t cur = (uintptr_t)mh + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cur;
        if (lc->cmdsize < sizeof(struct load_command)) return;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) linkedit_cmd = seg;
        } else if (lc->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)lc;
        } else if (lc->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)lc;
        }
        cur += lc->cmdsize;
    }
    if (!linkedit_cmd || !symtab_cmd || !dysymtab_cmd || !dysymtab_cmd->nindirectsyms) return;
    uintptr_t linkedit_base = (uintptr_t)slide + linkedit_cmd->vmaddr - linkedit_cmd->fileoff;
    struct nlist_64 *symtab = (struct nlist_64 *)(linkedit_base + symtab_cmd->symoff);
    char *strtab = (char *)(linkedit_base + symtab_cmd->stroff);
    uint32_t *indirect_symtab = (uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    ZLGRebinding rebs[2] = {
        { "AudioUnitSetProperty", (void *)hooked_AudioUnitSetProperty, (void **)&orig_AudioUnitSetProperty },
        { "AudioUnitInitialize", (void *)hooked_AudioUnitInitialize, (void **)&orig_AudioUnitInitialize }
    };

    cur = (uintptr_t)mh + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cur;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            // ONLY touch writable SEG_DATA (never read-only __DATA_CONST / __got!)
            if (strcmp(seg->segname, SEG_DATA) != 0 || !(seg->initprot & VM_PROT_WRITE)) {
                cur += lc->cmdsize;
                continue;
            }
            const struct section_64 *sec = (const struct section_64 *)(cur + sizeof(struct segment_command_64));
            for (uint32_t s = 0; s < seg->nsects; s++) {
                uint8_t type = sec[s].flags & SECTION_TYPE;
                if (type == S_LAZY_SYMBOL_POINTERS || type == S_NON_LAZY_SYMBOL_POINTERS) {
                    if (strcmp(sec[s].sectname, "__la_symbol_ptr") == 0) {
                        zlg_performRebindingWithSection(&sec[s], slide,
                                                        symtab, symtab_cmd->nsyms,
                                                        strtab, symtab_cmd->strsize,
                                                        indirect_symtab, dysymtab_cmd->nindirectsyms,
                                                        rebs, 2);
                    }
                }
            }
        }
        cur += lc->cmdsize;
    }
}

static void zlg_writeCallRecordingWAVAndNotify(void (^completion)(NSString * _Nullable savedPath)) {
    pthread_mutex_lock(&gCRLock);
    gCRIsRecording = NO;
    ZLGPCMBuffer *remSrc = (gRemotePCM.count > 0) ? &gRemotePCM : &gRemoteTapPCM;
    size_t remCount = remSrc->count;
    double remSR = remSrc->sampleRate > 0 ? remSrc->sampleRate : 48000.0;
    int16_t *remCopy = NULL;
    if (remCount > 0 && remSrc->buf) {
        remCopy = (int16_t *)malloc(remCount * sizeof(int16_t));
        if (remCopy) memcpy(remCopy, remSrc->buf, remCount * sizeof(int16_t));
    }

    size_t locCount = gLocalPCM.count;
    double locSR = gLocalPCM.sampleRate > 0 ? gLocalPCM.sampleRate : 48000.0;
    int16_t *locCopy = NULL;
    if (locCount > 0 && gLocalPCM.buf) {
        locCopy = (int16_t *)malloc(locCount * sizeof(int16_t));
        if (locCopy) memcpy(locCopy, gLocalPCM.buf, locCount * sizeof(int16_t));
    }
    if (gRemotePCM.buf) { free(gRemotePCM.buf); gRemotePCM.buf = NULL; gRemotePCM.cap = 0; }
    if (gRemoteTapPCM.buf) { free(gRemoteTapPCM.buf); gRemoteTapPCM.buf = NULL; gRemoteTapPCM.cap = 0; }
    if (gLocalPCM.buf) { free(gLocalPCM.buf); gLocalPCM.buf = NULL; gLocalPCM.cap = 0; }
    gRemotePCM.count = 0;
    gRemoteTapPCM.count = 0;
    gLocalPCM.count = 0;
    pthread_mutex_unlock(&gCRLock);

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const double outSR = 48000.0;
        size_t remOutCap = (remCount > 0) ? (size_t)ceil((double)remCount * (outSR / remSR)) + 16 : 0;
        size_t locOutCap = (locCount > 0) ? (size_t)ceil((double)locCount * (outSR / locSR)) + 16 : 0;
        int16_t *remOut = remOutCap ? (int16_t *)calloc(remOutCap, sizeof(int16_t)) : NULL;
        int16_t *locOut = locOutCap ? (int16_t *)calloc(locOutCap, sizeof(int16_t)) : NULL;
        size_t remLen = (remCopy && remOut) ? zx_resample_i16(remCopy, remCount, remSR, outSR, remOut, remOutCap) : 0;
        size_t locLen = (locCopy && locOut) ? zx_resample_i16(locCopy, locCount, locSR, outSR, locOut, locOutCap) : 0;
        if (remCopy) free(remCopy);
        if (locCopy) free(locCopy);

        int remMaxAmp = 0, locMaxAmp = 0;
        for (size_t i = 0; i < remLen; i++) { int a = abs((int)remOut[i]); if (a > remMaxAmp) remMaxAmp = a; }
        for (size_t i = 0; i < locLen; i++) { int a = abs((int)locOut[i]); if (a > locMaxAmp) locMaxAmp = a; }
        zlg_log(@"CALLREC_SAVE: rem=%zu(amp=%d) loc=%zu(amp=%d) sr=%.0f", remLen, remMaxAmp, locLen, locMaxAmp, outSR);

        size_t totalFrames = (remLen > locLen) ? remLen : locLen;
        if (totalFrames == 0) {
            // Write a short 0.5s silent stereo WAV so pressing Record & hanging up always saves a valid entry
            totalFrames = (size_t)(outSR * 0.5);
        }

        // Pad shorter channel with zeros
        int16_t *leftPad = (int16_t *)calloc(totalFrames, sizeof(int16_t));
        int16_t *rightPad = (int16_t *)calloc(totalFrames, sizeof(int16_t));
        int16_t *stereo = (int16_t *)malloc(totalFrames * 2 * sizeof(int16_t));
        if (!leftPad || !rightPad || !stereo) {
            if (remOut) free(remOut);
            if (locOut) free(locOut);
            if (leftPad) free(leftPad);
            if (rightPad) free(rightPad);
            if (stereo) free(stereo);
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil); });
            return;
        }
        if (remOut && remLen > 0) memcpy(leftPad, remOut, remLen * sizeof(int16_t));
        if (locOut && locLen > 0) memcpy(rightPad, locOut, locLen * sizeof(int16_t));
        zx_interleave_stereo(leftPad, rightPad, totalFrames, stereo);
        free(leftPad);
        free(rightPad);
        if (remOut) free(remOut);
        if (locOut) free(locOut);

        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"yyyyMMdd_HHmmss";
        NSString *fn = [NSString stringWithFormat:@"call_%@.wav", [df stringFromDate:[NSDate date]]];
        NSString *path = [zlg_callRecordingsDir() stringByAppendingPathComponent:fn];

        uint32_t dataSize = (uint32_t)(totalFrames * 2 * sizeof(int16_t));
        uint32_t riffSize = 36 + dataSize;
        uint32_t fmtSize = 16;
        uint16_t audioFmt = 1, numCh = 2, bits = 16, blockAlign = 4;
        uint32_t sr32 = (uint32_t)outSR, byteRate = sr32 * blockAlign;
        uint8_t header[44];
        memcpy(header + 0, "RIFF", 4);
        memcpy(header + 4, &riffSize, 4);
        memcpy(header + 8, "WAVE", 4);
        memcpy(header + 12, "fmt ", 4);
        memcpy(header + 16, &fmtSize, 4);
        memcpy(header + 20, &audioFmt, 2);
        memcpy(header + 22, &numCh, 2);
        memcpy(header + 24, &sr32, 4);
        memcpy(header + 28, &byteRate, 4);
        memcpy(header + 32, &blockAlign, 2);
        memcpy(header + 34, &bits, 2);
        memcpy(header + 36, "data", 4);
        memcpy(header + 40, &dataSize, 4);

        int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        BOOL ok = NO;
        if (fd >= 0) {
            write(fd, header, 44);
            const uint8_t *p = (const uint8_t *)stereo;
            size_t left = dataSize;
            while (left > 0) {
                size_t chunk = (left > 1048576) ? 1048576 : left;
                ssize_t w = write(fd, p, chunk);
                if (w <= 0) break;
                p += w;
                left -= (size_t)w;
            }
            close(fd);
            ok = (left == 0);
        }
        free(stereo);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok ? path : nil);
        });
    });
}

@interface ZLGCallKitObserver : NSObject <CXCallObserverDelegate>
@property (nonatomic, strong) CXCallObserver *observer;
@end

@implementation ZLGCallKitObserver
- (instancetype)init {
    self = [super init];
    if (self) {
        _observer = [[CXCallObserver alloc] init];
        [_observer setDelegate:self queue:dispatch_get_main_queue()];
    }
    return self;
}
- (void)callObserver:(CXCallObserver *)callObserver callChanged:(CXCall *)call {
    BOOL active = NO;
    for (CXCall *c in callObserver.calls) {
        if (!c.hasEnded) { active = YES; break; }
    }
    gCRCallKitActive = active;
}
@end

@interface ZLGCallRecorder : NSObject
@property (nonatomic, strong) ZLGCallKitObserver *ckObserver;
@property (nonatomic, strong) UIWindow *btnWindow;
@property (nonatomic, strong) UIButton *recButton;
@property (nonatomic, strong) UILabel *recLabel;
@property (nonatomic, strong) UIVisualEffectView *recGlassView;
@property (nonatomic, strong) NSTimer *pollTimer;
+ (instancetype)shared;
+ (void)install;
- (void)refreshVisibilityNow;
@end

@implementation ZLGCallRecorder

+ (instancetype)shared {
    static ZLGCallRecorder *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[ZLGCallRecorder alloc] init]; });
    return s;
}

+ (void)install {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!orig_AudioUnitSetProperty) {
            orig_AudioUnitSetProperty = (OSStatus (*)(AudioUnit, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, const void *, UInt32))dlsym(RTLD_DEFAULT, "AudioUnitSetProperty");
        }
        if (!orig_AudioUnitInitialize) {
            orig_AudioUnitInitialize = (OSStatus (*)(AudioUnit))dlsym(RTLD_DEFAULT, "AudioUnitInitialize");
        }
        if (!orig_AudioUnitRender) {
            orig_AudioUnitRender = (OSStatus (*)(AudioUnit, AudioUnitRenderActionFlags *, const AudioTimeStamp *, UInt32, UInt32, AudioBufferList *))dlsym(RTLD_DEFAULT, "AudioUnitRender");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            struct rebinding auRebs[3] = {
                { "AudioUnitSetProperty", (void *)hooked_AudioUnitSetProperty, (void **)&orig_AudioUnitSetProperty },
                { "AudioUnitInitialize", (void *)hooked_AudioUnitInitialize, (void **)&orig_AudioUnitInitialize },
                { "AudioUnitRender", (void *)hooked_AudioUnitRender, (void **)&orig_AudioUnitRender }
            };
            int rbRes = rebind_symbols(auRebs, 3);
            zlg_log(@"CALLREC_INSTALL: rebind=%d setProp=%d init=%d render=%d", rbRes, orig_AudioUnitSetProperty != NULL, orig_AudioUnitInitialize != NULL, orig_AudioUnitRender != NULL);
            ZLGCallRecorder *r = [ZLGCallRecorder shared];
            r.ckObserver = [[ZLGCallKitObserver alloc] init];
            r.pollTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 target:r selector:@selector(pollCallState) userInfo:nil repeats:YES];
        });
    });
}

- (BOOL)detectCallUIActive {
    if (gCRCallKitActive) return YES;
    UIWindow *kw = activeKeyWindow();
    if (kw) {
        NSString *wCls = NSStringFromClass([kw class]).lowercaseString;
        if ([wCls containsString:@"call"] && ![wCls containsString:@"recall"] && ![wCls containsString:@"callback"]) {
            return YES;
        }
    }
    UIViewController *top = topMostViewController();
    if (top) {
        NSString *vcCls = NSStringFromClass([top class]).lowercaseString;
        if ([vcCls containsString:@"call"] && ![vcCls containsString:@"recall"] && ![vcCls containsString:@"callback"]) {
            return YES;
        }
    }
    return NO;
}

- (void)ensureButtonWindow {
    if (self.btnWindow) return;
    UIWindowScene *scene = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene *)s;
                break;
            }
        }
    }
    CGRect sb = [UIScreen mainScreen].bounds;
    UIWindow *mainWin = activeKeyWindow();
    CGFloat safeBottom = 34.0;
    if (@available(iOS 11.0, *)) {
        if (mainWin && mainWin.safeAreaInsets.bottom > 0) safeBottom = mainWin.safeAreaInsets.bottom;
    }
    // Place cleanly right above/beside the 3 bottom call buttons (Speaker / End / Mic)
    CGFloat winW = 74.0;
    CGFloat winH = 92.0;
    CGFloat posX = sb.size.width - winW - 18.0;
    CGFloat posY = sb.size.height - safeBottom - 238.0;

    UIWindow *w = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:sb];
    w.tag = 997701; // Excluded from activeKeyWindow() so RAM label always stays in top-left corner!
    w.frame = CGRectMake(posX, posY, winW, winH);
    w.windowLevel = UIWindowLevelAlert + 50.0;
    w.backgroundColor = [UIColor clearColor];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    w.rootViewController = root;

    CGFloat btnSize = 62.0;
    CGFloat btnX = (winW - btnSize) * 0.5;
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:nil];
    glass.frame = CGRectMake(btnX, 0, btnSize, btnSize);
    glass.layer.cornerRadius = btnSize * 0.5;
    glass.layer.masksToBounds = YES;
    glass.userInteractionEnabled = NO;
    configureHeaderPillAppearance(glass, YES);
    [root.view addSubview:glass];
    self.recGlassView = glass;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(btnX, 0, btnSize, btnSize);
    btn.layer.cornerRadius = btnSize * 0.5;
    btn.layer.masksToBounds = YES;
    btn.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.14];
    btn.tintColor = [UIColor whiteColor];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:23 weight:UIImageSymbolWeightMedium];
    [btn setImage:[UIImage systemImageNamed:@"record.circle" withConfiguration:cfg] forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(onTapRecordButton) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanRecordButton:)];
    [btn addGestureRecognizer:pan];
    [root.view addSubview:btn];
    self.recButton = btn;

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(0, btnSize + 6.0, winW, 18.0)];
    lbl.text = @"Ghi âm";
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.shadowColor = [[UIColor blackColor] colorWithAlphaComponent:0.35];
    lbl.shadowOffset = CGSizeMake(0, 1);
    [root.view addSubview:lbl];
    self.recLabel = lbl;

    self.btnWindow = w;
}

- (void)updateButtonAppearance {
    if (!self.recButton) return;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:23 weight:UIImageSymbolWeightMedium];
    if (gCRIsRecording) {
        self.recButton.backgroundColor = [[UIColor systemRedColor] colorWithAlphaComponent:0.88];
        [self.recButton setImage:[UIImage systemImageNamed:@"stop.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        if (self.recLabel) self.recLabel.text = @"Đang ghi";
    } else {
        self.recButton.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.14];
        [self.recButton setImage:[UIImage systemImageNamed:@"record.circle" withConfiguration:cfg] forState:UIControlStateNormal];
        if (self.recLabel) self.recLabel.text = @"Ghi âm";
    }
}

- (void)onPanRecordButton:(UIPanGestureRecognizer *)pan {
    if (!self.btnWindow) return;
    CGPoint tr = [pan translationInView:self.btnWindow];
    [pan setTranslation:CGPointZero inView:self.btnWindow];
    CGRect sb = [UIScreen mainScreen].bounds;
    CGRect f = self.btnWindow.frame;
    f.origin.x = MAX(8.0, MIN(sb.size.width - f.size.width - 8.0, f.origin.x + tr.x));
    f.origin.y = MAX(56.0, MIN(sb.size.height - f.size.height - 56.0, f.origin.y + tr.y));
    self.btnWindow.frame = f;
}

- (void)onTapRecordButton {
    if (!gCRIsRecording) {
        gCRIsRecording = YES;
        [self updateButtonAppearance];
        zlg_log(@"CALLREC: start");
    } else {
        [self stopAndSaveWithAlert:YES];
    }
}

- (void)stopAndSaveWithAlert:(BOOL)showToast {
    if (!gCRIsRecording) return;
    zlg_writeCallRecordingWAVAndNotify(^(NSString * _Nullable savedPath) {
        [self updateButtonAppearance];
        if (savedPath) {
            zlg_log(@"CALLREC: saved %@", savedPath.lastPathComponent);
            if (showToast) {
                UIViewController *top = topMostViewController();
                if (top && ![top isKindOfClass:[UIAlertController class]]) {
                    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Đã lưu ghi âm"
                                                                                message:[NSString stringWithFormat:@"%@\nXem trong Menu Tweak → Bản ghi cuộc gọi", savedPath.lastPathComponent]
                                                                         preferredStyle:UIAlertControllerStyleAlert];
                    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                    [top presentViewController:ac animated:YES completion:nil];
                }
            }
        }
    });
}

- (void)refreshVisibilityNow {
    [self pollCallState];
}

- (void)pollCallState {
    if (!prefCallRecord()) {
        if (gCRIsRecording) [self stopAndSaveWithAlert:YES];
        gCRInCall = NO;
        if (self.btnWindow) self.btnWindow.hidden = YES;
        return;
    }
    BOOL active = [self detectCallUIActive];
    if (active) {
        gCRInCall = YES;
        [self ensureButtonWindow];
        [self updateButtonAppearance];
        self.btnWindow.hidden = NO;
    } else {
        if (gCRIsRecording) {
            [self stopAndSaveWithAlert:YES];
        }
        gCRInCall = NO;
        if (self.btnWindow) self.btnWindow.hidden = YES;
    }
}

@end

@interface ZLGCallRecordingsViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSString *> *files;
@property (nonatomic, strong) AVAudioPlayer *player;
@property (nonatomic, copy) NSString *playingFile;
@end

@implementation ZLGCallRecordingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Bản ghi cuộc gọi";
    [self reloadFiles];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.player) {
        [self.player stop];
        self.player = nil;
        self.playingFile = nil;
    }
}

- (void)reloadFiles {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = zlg_callRecordingsDir();
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray<NSString *> *wavs = [NSMutableArray array];
    for (NSString *n in items) {
        if ([n.lowercaseString hasSuffix:@".wav"]) [wavs addObject:n];
    }
    [wavs sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [b compare:a];
    }];
    self.files = wavs;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.files.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZLGRecCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ZLGRecCell"];
    if (self.files.count == 0) {
        cell.textLabel.text = @"Chưa có bản ghi cuộc gọi";
        cell.detailTextLabel.text = @"Khi gọi, nhấn nút micro nổi để bắt đầu ghi âm";
        cell.imageView.image = [UIImage systemImageNamed:@"waveform"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    NSString *fn = self.files[indexPath.row];
    NSString *path = [zlg_callRecordingsDir() stringByAppendingPathComponent:fn];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    unsigned long long sz = [attrs[NSFileSize] unsignedLongLongValue];
    NSString *szStr = [NSString stringWithFormat:@"%.1f KB", (double)sz / 1024.0];
    if (sz >= 1024ULL * 1024ULL) szStr = [NSString stringWithFormat:@"%.2f MB", (double)sz / (1024.0 * 1024.0)];
    BOOL isPlaying = (self.playingFile && [self.playingFile isEqualToString:fn] && self.player.isPlaying);
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.textLabel.text = fn;
    cell.detailTextLabel.text = isPlaying ? [NSString stringWithFormat:@"Đang phát • %@", szStr] : [NSString stringWithFormat:@"%@ • Nhấn để nghe", szStr];
    cell.imageView.image = [UIImage systemImageNamed:isPlaying ? @"pause.circle.fill" : @"play.circle.fill"];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.files.count == 0) return;
    NSString *fn = self.files[indexPath.row];
    NSString *path = [zlg_callRecordingsDir() stringByAppendingPathComponent:fn];
    if (self.playingFile && [self.playingFile isEqualToString:fn] && self.player.isPlaying) {
        [self.player stop];
        self.playingFile = nil;
        [self.tableView reloadData];
        return;
    }
    @try {
        AVAudioSession *sess = [AVAudioSession sharedInstance];
        [sess setCategory:AVAudioSessionCategoryPlayback error:nil];
        [sess setActive:YES error:nil];
        if (self.player) { [self.player stop]; self.player = nil; }
        self.player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
        [self.player prepareToPlay];
        [self.player play];
        self.playingFile = fn;
    } @catch (NSException *e) {}
    [self.tableView reloadData];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.files.count == 0) return nil;
    NSString *fn = self.files[indexPath.row];
    NSString *path = [zlg_callRecordingsDir() stringByAppendingPathComponent:fn];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Xóa" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        if (self.playingFile && [self.playingFile isEqualToString:fn]) { [self.player stop]; self.playingFile = nil; }
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        [self reloadFiles];
        done(YES);
    }];
    UIContextualAction *share = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Chia sẻ" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
        [self presentViewController:avc animated:YES completion:nil];
        done(YES);
    }];
    share.backgroundColor = [UIColor systemBlueColor];
    return [UISwipeActionsConfiguration configurationWithActions:@[del, share]];
}

@end


#pragma mark - Credit Modal View Controller

@interface ZLGCreditViewController : UITableViewController
@end

@implementation ZLGCreditViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Credit";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Xong"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(closeCredit)];
}

- (void)closeCredit {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return 2;
    return 4;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return nil;
    if (section == 1) return @"Liên hệ & Cộng đồng";
    return @"Gồm có";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"ZLGCreditCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    }
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.numberOfLines = 0;
    cell.imageView.image = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;

    if (indexPath.section == 0) {
        cell.textLabel.text = @"Cảm ơn";
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
        cell.detailTextLabel.text = @"Cảm ơn mọi người đã ủng hộ và đồng hành cùng dự án.";
        cell.detailTextLabel.textAlignment = NSTextAlignmentCenter;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 1) {
        cell.textLabel.textAlignment = NSTextAlignmentNatural;
        cell.detailTextLabel.textAlignment = NSTextAlignmentNatural;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Liên hệ tôi";
            cell.detailTextLabel.text = nil;
            cell.imageView.image = [UIImage systemImageNamed:@"paperplane.fill"];
        } else {
            cell.textLabel.text = @"Tham gia group tele LSNguyen";
            cell.detailTextLabel.text = nil;
            cell.imageView.image = [UIImage systemImageNamed:@"person.3.fill"];
        }
    } else {
        cell.textLabel.textAlignment = NSTextAlignmentNatural;
        cell.detailTextLabel.textAlignment = NSTextAlignmentNatural;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"LSNguyen";
            cell.detailTextLabel.text = @"Người làm dự án";
            cell.imageView.image = [UIImage systemImageNamed:@"hammer.fill"];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Vịt Zời";
            cell.detailTextLabel.text = @"Hỗ trợ, test app";
            cell.imageView.image = [UIImage systemImageNamed:@"checkmark.seal.fill"];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"FadedRK";
            cell.detailTextLabel.text = @"Fix lỗi \"You've got new message\"";
            cell.imageView.image = [UIImage systemImageNamed:@"bell.badge.fill"];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.text = @"Cộng đồng LSNguyen";
            cell.detailTextLabel.text = @"Hỗ trợ";
            cell.imageView.image = [UIImage systemImageNamed:@"person.2.fill"];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *urlStr = nil;
    if (indexPath.section == 1) {
        if (indexPath.row == 0) urlStr = @"https://t.me/lsnguyyniu";
        else if (indexPath.row == 1) urlStr = @"https://t.me/lsnguyengr";
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) urlStr = @"https://github.com/nguyenls3005-cell";
        else if (indexPath.row == 2) urlStr = @"https://github.com/FadedRK";
        else if (indexPath.row == 3) urlStr = @"https://t.me/lsnguyengr";
    }
    if (urlStr.length > 0) {
        NSURL *url = [NSURL URLWithString:urlStr];
        if (url) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
    }
}

@end

@interface ZLGSettingsViewController : UITableViewController <UIColorPickerViewControllerDelegate, PHPickerViewControllerDelegate, ASWebAuthenticationPresentationContextProviding, UIDocumentPickerDelegate>
@property (nonatomic, assign) BOOL pickingChatWallpaper;
@property (nonatomic, strong) ASWebAuthenticationSession *authSession;
@property (nonatomic, assign) BOOL isExportingBackup;
@property (nonatomic, assign) NSInteger pickingSoundKind;
@end

@implementation ZLGSettingsViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Menu Tweak";
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onGoogleAvatarUpdated) name:@"ZLGGoogleAvatarUpdated" object:nil];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Xong"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(closeMenu)];
    UIView *creditContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 36, 36)];
    creditContainer.layer.cornerRadius = 18.0;
    creditContainer.layer.cornerCurve = kCACornerCurveContinuous;
    creditContainer.clipsToBounds = YES;
    UIVisualEffectView *creditGlass = [[UIVisualEffectView alloc] initWithEffect:createClearLiquidGlassEffect(YES, nil)];
    creditGlass.frame = creditContainer.bounds;
    creditGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    creditGlass.userInteractionEnabled = NO;
    creditGlass.layer.cornerRadius = 18.0;
    creditGlass.layer.cornerCurve = kCACornerCurveContinuous;
    creditGlass.clipsToBounds = YES;
    [creditContainer addSubview:creditGlass];
    UIButton *creditBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    creditBtn.frame = creditContainer.bounds;
    creditBtn.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    [creditBtn setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:cfg] forState:UIControlStateNormal];
    creditBtn.tintColor = [UIColor labelColor];
    [creditBtn addTarget:self action:@selector(openCreditModal) forControlEvents:UIControlEventTouchUpInside];
    [creditContainer addSubview:creditBtn];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:creditContainer];
}

- (void)openCreditModal {
    ZLGCreditViewController *creditVC = [[ZLGCreditViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:creditVC];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        if (sheet) {
            sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
            sheet.prefersGrabberVisible = YES;
        }
    }
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onGoogleAvatarUpdated {
    [self.tableView reloadData];
}

- (void)closeMenu {
    [self dismissViewControllerAnimated:YES completion:^{
        zlg_refreshVisibleChatCells();
    }];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 6;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 5;
    if (section == 1) return 3;
    if (section == 2) return 3;
    if (section == 3) return 10;
    if (section == 4) return 7;
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"Giao diện & Liquid Glass";
    if (section == 1) return @"Hình nền (Background)";
    if (section == 2) return @"Ẩn bớt Tab trên Dock";
    if (section == 3) return @"Tiện ích & Riêng tư";
    if (section == 4) return @"Sao lưu & Khôi phục (Google Drive / Tệp)";
    return @"Thông số góc trên trái";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 4) {
        return @"Hỗ trợ sao lưu toàn bộ tin nhắn, ảnh, video lên Google Drive hoặc xuất/nhập file trực tiếp (không cần Drive) để khôi phục lại sau khi xóa và cài lại Zalo.";
    }
    if (section == 5) {
        return @"Mẹo: Nhấn giữ thanh Dock bất kỳ lúc nào để mở nhanh Menu Tweak.";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"ZLGCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ZLGCell"];
    }
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.imageView.image = nil;

    if (indexPath.section == 1 && (indexPath.row == 0 || indexPath.row == 1)) {
        BOOL isChat = (indexPath.row == 0);
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.textLabel.text = isChat ? @"Hình nền khung Chat" : @"Hình nền toàn App";
        cell.detailTextLabel.text = hasWallpaperConfigured(isChat) ? @"Đang bật hình nền tùy chỉnh" : @"Mặc định (Không dùng)";
        return cell;
    }

    UISwitch *sw = [[UISwitch alloc] init];
    sw.thumbTintColor = [UIColor whiteColor];
    sw.tag = indexPath.section * 10 + indexPath.row;
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Hiện tên trên Dock";
            cell.detailTextLabel.text = @"Tắt đi để chỉ hiện icon zin gọn trên Dock";
            sw.on = prefShowDockLabels();
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Cụm nút kính Header iOS 26";
            cell.detailTextLabel.text = @"Kính trong suốt, giữ icon nổi rõ không bị che";
            sw.on = prefGlassNavBar();
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Tin nhắn Liquid Glass";
            cell.detailTextLabel.text = @"Biến bong bóng chat thành kính trong suốt iOS 26";
            sw.on = prefGlassBubbles();
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Tắt Liquid Glass";
            cell.detailTextLabel.text = @"Quay về giao diện gốc (cần mở lại app)";
            sw.on = prefDisableLiquidGlass();
        } else {
            NSString *fDisp = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomFontDisplay];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.text = @"Đổi font chữ (Nhập từ ngoài)";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Hiện tại: %@", (fDisp && fDisp.length > 0) ? fDisp : @"Mặc định (Hệ thống)"];
            return cell;
        }
    } else if (indexPath.section == 1) {
        cell.textLabel.text = @"Làm mờ nhẹ hình nền";
        cell.detailTextLabel.text = @"Giúp chữ và tin nhắn dễ đọc hơn trên nền ảnh";
        sw.on = prefWallpaperBlur();
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Ẩn tab Danh bạ (Contacts)";
            cell.detailTextLabel.text = @"Gọn thanh Dock hơn";
            sw.on = isTabIndexHidden(1);
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Ẩn tab Khám phá (Discovery)";
            cell.detailTextLabel.text = @"Ẩn các mục mini app / dịch vụ";
            sw.on = isTabIndexHidden(2);
        } else {
            cell.textLabel.text = @"Ẩn tab Nhật ký (Newsfeed)";
            cell.detailTextLabel.text = @"Ẩn bảng tin nhật ký";
            sw.on = isTabIndexHidden(3);
        }
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Làm mờ khi ra đa nhiệm";
            cell.detailTextLabel.text = @"Che màn hình chat khi vuốt App Switcher";
            sw.on = prefBlurSwitcher();
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Xác nhận trước khi gọi";
            cell.detailTextLabel.text = @"Hỏi lại trước khi bấm nút gọi thoại / video trong chat";
            sw.on = prefCallConfirm();
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Xem tin nhắn thu hồi";
            cell.detailTextLabel.text = @"Giữ lại tin nhắn đối phương đã thu hồi (Anti-Recall)";
            sw.on = prefAntiRecall();
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Chế độ Ghost Mode";
            cell.detailTextLabel.text = @"Ẩn Đã xem, Đang nhập và Trạng thái Online";
            sw.on = prefGhostMode();
        } else if (indexPath.row == 4) {
            CGFloat op = prefRecallOpacity();
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.text = @"Độ mờ tin nhắn thu hồi";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Độ rõ hiện tại: %d%% (Nhấn để chọn)", (int)round(op * 100.0)];
            return cell;
        } else if (indexPath.row == 5) {
            NSString *n = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomNotifSoundName] ?: @"Mặc định (Zalo)";
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.text = @"Âm thanh thông báo";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Hiện tại: %@", n];
            return cell;
        } else if (indexPath.row == 6) {
            NSString *r = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomRingtoneName] ?: @"Mặc định (Zalo)";
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.text = @"Nhạc chuông cuộc gọi";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Hiện tại: %@", r];
            return cell;
        } else if (indexPath.row == 7) {
            cell.textLabel.text = @"Mở khóa Full zCloud";
            cell.detailTextLabel.text = @"Ảnh/video chất lượng gốc & mở khóa tính năng zCloud";
            sw.on = prefZCloudUnlock();
        } else if (indexPath.row == 8) {
            cell.textLabel.text = @"Ghi âm cuộc gọi";
            cell.detailTextLabel.text = @"Hiện nút micro nổi khi đang gọi để ghi âm 2 chiều";
            sw.on = prefCallRecord();
        } else {
            NSUInteger recCount = zlg_callRecordingsCount();
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.text = @"Bản ghi cuộc gọi";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu bản ghi (Nhấn để nghe, chia sẻ hoặc xóa)", (unsigned long)recCount];
            return cell;
        }
    } else if (indexPath.section == 4) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.imageView.image = nil;
        cell.imageView.layer.cornerRadius = 0;
        cell.imageView.clipsToBounds = NO;
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSString *gEmail = [ud stringForKey:kPrefGoogleUserEmail];
        NSString *gName = [ud stringForKey:kPrefGoogleUserName];
        NSString *gFree = [ud stringForKey:kPrefGoogleDriveFreeGB];
        if (indexPath.row == 0) {
            if (gEmail.length > 0) {
                cell.textLabel.text = gName.length > 0 ? gName : @"Đã đăng nhập Google";
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ • Còn trống %@ trên Drive", gEmail, gFree ?: @"--"];
                NSString *cacheDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
                NSString *avatarPath = [cacheDir stringByAppendingPathComponent:@"zlg_google_avatar.jpg"];
                UIImage *avImg = [UIImage imageWithContentsOfFile:avatarPath];
                if (avImg) {
                    UIGraphicsBeginImageContextWithOptions(CGSizeMake(38, 38), NO, 0.0);
                    UIBezierPath *clip = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 38, 38)];
                    [clip addClip];
                    [avImg drawInRect:CGRectMake(0, 0, 38, 38)];
                    UIImage *roundImg = UIGraphicsGetImageFromCurrentImageContext();
                    UIGraphicsEndImageContext();
                    cell.imageView.image = roundImg ?: avImg;
                } else {
                    cell.imageView.image = [UIImage systemImageNamed:@"person.crop.circle.fill"];
                }
            } else {
                cell.textLabel.text = @"Đăng nhập vào Google";
                cell.detailTextLabel.text = @"Chọn tài khoản Google để xem dung lượng Drive & sao lưu";
                cell.imageView.image = [UIImage systemImageNamed:@"person.crop.circle.badge.plus"];
            }
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Sao lưu ngay (Lên Google Drive)";
            cell.detailTextLabel.text = @"Nén full tin nhắn, ảnh, video và thay thế bản cũ trên Drive";
        } else if (indexPath.row == 2) {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"Sao lưu liên tục (Tự động)";
            cell.detailTextLabel.text = @"Tự backup ngầm khi có tin mới và xóa bản cũ trên Drive";
            UISwitch *asw = [[UISwitch alloc] init];
            asw.thumbTintColor = [UIColor whiteColor];
            asw.tag = 42;
            asw.on = prefAutoBackup();
            [asw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = asw;
        } else if (indexPath.row == 3) {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.accessoryType = UITableViewCellAccessoryNone;
            cell.textLabel.text = @"Chạy nền (Location Service)";
            cell.detailTextLabel.text = @"Giữ sao lưu tiếp tục chạy ngầm khi bạn thoát ra ngoài app";
            UISwitch *bsw = [[UISwitch alloc] init];
            bsw.thumbTintColor = [UIColor whiteColor];
            bsw.tag = 43;
            bsw.on = prefBackgroundLocation();
            [bsw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = bsw;
        } else if (indexPath.row == 4) {
            cell.textLabel.text = @"Khôi phục sao lưu (Từ Google Drive)";
            cell.detailTextLabel.text = @"Tự lấy bản backup mới nhất trên Drive và khôi phục";
        } else if (indexPath.row == 5) {
            cell.textLabel.text = @"Xuất file backup ra máy (Không cần Drive)";
            cell.detailTextLabel.text = @"Nén toàn bộ tin nhắn, ảnh, video thành file .zip lưu vào Tệp";
        } else {
            cell.textLabel.text = @"Nhập file backup từ máy (Không cần Drive)";
            cell.detailTextLabel.text = @"Chọn file .zip đã xuất để khôi phục lại toàn bộ dữ liệu cũ";
        }
        return cell;
    } else {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Hiện RAM";
            cell.detailTextLabel.text = @"Hiển thị MB RAM đang dùng ở góc trên trái";
            sw.on = prefShowRAM();
        } else {
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.text = @"Sao chép Log Debug";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu dòng log (Bấm để xem & copy gửi sửa lỗi)", (unsigned long)gZLGDebugLogs.count];
            return cell;
        }
    }

    cell.accessoryView = sw;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 4) {
        [self presentFontPickerMenu];
        return;
    }
    if (indexPath.section == 1 && (indexPath.row == 0 || indexPath.row == 1)) {
        [self presentWallpaperMenuForChat:(indexPath.row == 0)];
    } else if (indexPath.section == 3 && indexPath.row == 4) {
        [self presentRecallOpacityMenu];
    } else if (indexPath.section == 3 && indexPath.row == 5) {
        [self presentSoundPickerMenuForRingtone:NO];
    } else if (indexPath.section == 3 && indexPath.row == 6) {
        [self presentSoundPickerMenuForRingtone:YES];
    } else if (indexPath.section == 3 && indexPath.row == 9) {
        ZLGCallRecordingsViewController *vc = [[ZLGCallRecordingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:vc animated:YES];
    } else if (indexPath.section == 5 && indexPath.row == 1) {
        NSString *txt = gZLGDebugLogs.count > 0 ? [gZLGDebugLogs componentsJoinedByString:@"\n"] : @"(Chưa có log)";
        [UIPasteboard generalPasteboard].string = txt;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Đã sao chép Log" message:txt preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    } else if (indexPath.section == 4) {
        if (indexPath.row == 0) [self handleGoogleSignInTapped];
        else if (indexPath.row == 1) [self handleDriveBackupNow];
        else if (indexPath.row == 4) [self handleDriveRestoreLatest];
        else if (indexPath.row == 5) [self handleExportBackupOffline];
        else if (indexPath.row == 6) [self handleImportBackupOffline];
    }
}

- (ASPresentationAnchor)presentationAnchorForWebAuthenticationSession:(ASWebAuthenticationSession *)session {
    return self.view.window ?: activeKeyWindow();
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)msg restartPrompt:(BOOL)askRestart {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    if (askRestart) {
        [ac addAction:[UIAlertAction actionWithTitle:@"Khởi động lại Zalo ngay" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) { exit(0); }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Để sau" style:UIAlertActionStyleCancel handler:nil]];
    } else {
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (UIAlertController *)presentProgressAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:ac animated:YES completion:nil];
    return ac;
}

- (void)promptGoogleClientIDAndContinue:(void (^)(void))onSaved {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Google OAuth Client ID"
                                                                   message:@"Dán iOS Client ID từ Google Cloud Console (dạng xxxx.apps.googleusercontent.com) để bật đăng nhập Google:"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"123456789-xxxx.apps.googleusercontent.com";
        tf.text = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefGoogleClientID];
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        NSString *val = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (val.length > 0) {
            [[NSUserDefaults standardUserDefaults] setObject:val forKey:kPrefGoogleClientID];
            [[NSUserDefaults standardUserDefaults] synchronize];
            [self.tableView reloadData];
            if (onSaved) onSaved();
        }
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)handleGoogleSignInTapped {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud stringForKey:kPrefGoogleUserEmail].length > 0) {
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[ud stringForKey:kPrefGoogleUserName]
                                                                       message:[NSString stringWithFormat:@"%@\nCòn trống %@ trên Drive", [ud stringForKey:kPrefGoogleUserEmail], [ud stringForKey:kPrefGoogleDriveFreeGB] ?: @"--"]
                                                                preferredStyle:UIAlertControllerStyleActionSheet];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Làm mới dung lượng Drive" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            zlg_ensureValidGoogleAccessToken(^(NSString *token, NSString *errMsg) {
                if (!token) { [self showAlertTitle:@"Lỗi" message:errMsg restartPrompt:NO]; return; }
                zlg_fetchGoogleAccountInfo(token, ^(BOOL ok, NSString *e2) {
                    [self.tableView reloadData];
                    if (!ok) [self showAlertTitle:@"Lỗi" message:e2 restartPrompt:NO];
                });
            });
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Đổi tài khoản Google" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [self startGoogleOAuthLogin];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Đăng xuất Google" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) {
            [ud removeObjectForKey:kPrefGoogleAccessToken];
            [ud removeObjectForKey:kPrefGoogleRefreshToken];
            [ud removeObjectForKey:kPrefGoogleTokenExpiry];
            [ud removeObjectForKey:kPrefGoogleUserName];
            [ud removeObjectForKey:kPrefGoogleUserEmail];
            [ud removeObjectForKey:kPrefGoogleDriveFreeGB];
            [ud removeObjectForKey:kPrefGoogleUserAvatarURL];
            NSString *cacheDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
            [[NSFileManager defaultManager] removeItemAtPath:[cacheDir stringByAppendingPathComponent:@"zlg_google_avatar.jpg"] error:nil];
            [ud synchronize];
            [self.tableView reloadData];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:sheet animated:YES completion:nil];
        return;
    }
    [self startGoogleOAuthLogin];
}

- (void)startGoogleOAuthLogin {
    NSString *clientID = zlg_activeGoogleClientID();
    if (clientID.length == 0) {
        [self promptGoogleClientIDAndContinue:^{
            [self startGoogleOAuthLogin];
        }];
        return;
    }

    uint8_t rnd[32];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(rnd), rnd) != errSecSuccess) { arc4random_buf(rnd, sizeof(rnd)); }
    NSString *verifier = zlg_base64URL([NSData dataWithBytes:rnd length:sizeof(rnd)]);
    NSData *vData = [verifier dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(vData.bytes, (CC_LONG)vData.length, hash);
    NSString *challenge = zlg_base64URL([NSData dataWithBytes:hash length:CC_SHA256_DIGEST_LENGTH]);

    NSString *scheme = zlg_redirectSchemeForClientID(clientID);
    NSString *redirectURI = [NSString stringWithFormat:@"%@:/oauth2redirect", scheme];
    NSString *authURLStr = [NSString stringWithFormat:
        @"https://accounts.google.com/o/oauth2/v2/auth?client_id=%@&redirect_uri=%@&response_type=code&scope=%@&code_challenge=%@&code_challenge_method=S256&access_type=offline&prompt=select_account%%20consent",
        zlg_urlEncode(clientID), zlg_urlEncode(redirectURI),
        zlg_urlEncode(@"https://www.googleapis.com/auth/drive.file"), zlg_urlEncode(challenge)];

    NSURL *authURL = [NSURL URLWithString:authURLStr];
    self.authSession = [[ASWebAuthenticationSession alloc] initWithURL:authURL callbackURLScheme:scheme completionHandler:^(NSURL * _Nullable callbackURL, NSError * _Nullable error) {
        if (error || !callbackURL) {
            if (error.code != ASWebAuthenticationSessionErrorCodeCanceledLogin) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showAlertTitle:@"Đăng nhập thất bại" message:error.localizedDescription ?: @"Không hoàn tất xác thực Google" restartPrompt:NO];
                });
            }
            return;
        }
        NSURLComponents *comp = [NSURLComponents componentsWithURL:callbackURL resolvingAgainstBaseURL:NO];
        NSString *code = nil;
        for (NSURLQueryItem *item in comp.queryItems) {
            if ([item.name isEqualToString:@"code"]) { code = item.value; break; }
        }
        if (code.length == 0) return;

        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://oauth2.googleapis.com/token"]];
        req.HTTPMethod = @"POST";
        [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
        NSString *body = [NSString stringWithFormat:@"client_id=%@&code=%@&code_verifier=%@&redirect_uri=%@&grant_type=authorization_code",
                          zlg_urlEncode(clientID), zlg_urlEncode(code), zlg_urlEncode(verifier), zlg_urlEncode(redirectURI)];
        req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
        [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *e2) {
            NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSString *access = json[@"access_token"];
            if (access.length == 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showAlertTitle:@"Lỗi Google Token" message:json[@"error_description"] ?: e2.localizedDescription ?: @"Không đổi được token" restartPrompt:NO];
                });
                return;
            }
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            double expiresIn = [json[@"expires_in"] doubleValue] ?: 3600.0;
            [ud setObject:access forKey:kPrefGoogleAccessToken];
            if (json[@"refresh_token"]) [ud setObject:json[@"refresh_token"] forKey:kPrefGoogleRefreshToken];
            [ud setDouble:[[NSDate date] timeIntervalSince1970] + expiresIn forKey:kPrefGoogleTokenExpiry];
            [ud synchronize];
            zlg_fetchGoogleAccountInfo(access, ^(BOOL ok, NSString *e3) {
                [self.tableView reloadData];
                if (ok) {
                    NSString *msg = [NSString stringWithFormat:@"Tài khoản: %@ (%@)\nDung lượng Drive còn trống: %@",
                                     [ud stringForKey:kPrefGoogleUserName], [ud stringForKey:kPrefGoogleUserEmail], [ud stringForKey:kPrefGoogleDriveFreeGB]];
                    [self showAlertTitle:@"Đã đăng nhập Google" message:msg restartPrompt:NO];
                } else {
                    [self showAlertTitle:@"Lỗi" message:e3 restartPrompt:NO];
                }
            });
        }] resume];
    }];
    self.authSession.presentationContextProvider = self;
    [self.authSession start];
}

- (void)handleDriveBackupNow {
    zlg_ensureValidGoogleAccessToken(^(NSString *token, NSString *errMsg) {
        if (!token) { [self showAlertTitle:@"Chưa đăng nhập Google" message:errMsg restartPrompt:NO]; return; }
        gBackupInProgress = YES;
        if (prefBackgroundLocation()) [[ZLGLocationKeepAlive shared] beginKeepAlive];
        __block UIBackgroundTaskIdentifier bgTask = [[UIApplication sharedApplication] beginBackgroundTaskWithExpirationHandler:^{
            if (bgTask != UIBackgroundTaskInvalid) { [[UIApplication sharedApplication] endBackgroundTask:bgTask]; bgTask = UIBackgroundTaskInvalid; }
        }];
        UIAlertController *prog = [self presentProgressAlert:@"Đang sao lưu lên Drive" message:@"Đang quét tin nhắn, ảnh và video..."];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSError *zipErr = nil;
            NSURL *zipURL = zlg_createFullZaloBackupZipWithProgress(^(NSInteger done, NSInteger total, uint64_t bytesWritten) {
                int pct = (total > 0) ? (int)((done * 100) / total) : 0;
                double mb = (double)bytesWritten / (1024.0 * 1024.0);
                prog.message = [NSString stringWithFormat:@"Bước 1/2: Đang đóng gói %d%% (%ld/%ld tệp • %.1f MB)...", pct, (long)done, (long)total, mb];
            }, &zipErr);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!zipURL) {
                    [prog dismissViewControllerAnimated:YES completion:^{
                        [self showAlertTitle:@"Lỗi nén dữ liệu" message:zipErr.localizedDescription ?: @"Không tạo được file backup" restartPrompt:NO];
                    }];
                    return;
                }
                prog.message = @"Bước 2/2: Đang kết nối thư mục ZaloLiquidGlass_Backup trên Drive...";
                zlg_findOrCreateDriveBackupFolder(token, ^(NSString *folderId, NSString *fErr) {
                    if (!folderId) {
                        [[NSFileManager defaultManager] removeItemAtURL:zipURL error:nil];
                        [prog dismissViewControllerAnimated:YES completion:^{
                            [self showAlertTitle:@"Lỗi Google Drive" message:fErr restartPrompt:NO];
                        }];
                        return;
                    }
                    zlg_uploadBackupZipToDrive(zipURL, token, folderId, ^(int64_t sent, int64_t total) {
                        double sMB = (double)sent / (1024.0 * 1024.0);
                        double tMB = (double)total / (1024.0 * 1024.0);
                        int pct = (total > 0) ? (int)((sent * 100) / total) : 0;
                        prog.message = [NSString stringWithFormat:@"Bước 2/2: Đang tải lên Drive %d%% (%.1f / %.1f MB)...", pct, sMB, tMB];
                        zlg_setBackupStatusBanner([NSString stringWithFormat:@"Đang backup %d%% (%.1f/%.1f MB)", pct, sMB, tMB], 0);
                    }, ^(BOOL ok, NSString *uErr) {
                        [[NSFileManager defaultManager] removeItemAtURL:zipURL error:nil];
                        gBackupInProgress = NO;
                        [[ZLGLocationKeepAlive shared] endKeepAlive];
                        if (bgTask != UIBackgroundTaskInvalid) { [[UIApplication sharedApplication] endBackgroundTask:bgTask]; bgTask = UIBackgroundTaskInvalid; }
                        if (ok) {
                            [[NSUserDefaults standardUserDefaults] setObject:zlg_currentZaloMessageSignature() forKey:kPrefLastAutoBackupSig];
                            [[NSUserDefaults standardUserDefaults] setDouble:[[NSDate date] timeIntervalSince1970] forKey:kPrefLastAutoBackupRunTime];
                            [[NSUserDefaults standardUserDefaults] synchronize];
                            zlg_setBackupStatusBanner(@"Backup xong ✓", 5.0);
                        }
                        else zlg_setBackupStatusBanner(@"Backup thất bại!", 5.0);
                        [prog dismissViewControllerAnimated:YES completion:^{
                            if (ok) {
                                zlg_fetchGoogleAccountInfo(token, ^(BOOL a, NSString *b) { [self.tableView reloadData]; });
                                [self showAlertTitle:@"Sao lưu thành công" message:@"Đã tải bản sao lưu tin nhắn, ảnh và video lên thư mục ZaloLiquidGlass_Backup trên Google Drive." restartPrompt:NO];
                            } else {
                                [self showAlertTitle:@"Tải lên thất bại" message:uErr restartPrompt:NO];
                            }
                        }];
                    });
                });
            });
        });
    });
}

- (void)handleDriveRestoreLatest {
    zlg_ensureValidGoogleAccessToken(^(NSString *token, NSString *errMsg) {
        if (!token) { [self showAlertTitle:@"Chưa đăng nhập Google" message:errMsg restartPrompt:NO]; return; }
        UIAlertController *prog = [self presentProgressAlert:@"Đang khôi phục từ Drive" message:@"Đang tìm bản sao lưu mới nhất..."];
        zlg_findOrCreateDriveBackupFolder(token, ^(NSString *folderId, NSString *fErr) {
            if (!folderId) {
                [prog dismissViewControllerAnimated:YES completion:^{ [self showAlertTitle:@"Lỗi" message:fErr restartPrompt:NO]; }];
                return;
            }
            zlg_downloadLatestBackupFromDrive(token, folderId, ^(int64_t written, int64_t total, NSString *fileName) {
                double wMB = (double)written / (1024.0 * 1024.0);
                if (total > 0) {
                    double tMB = (double)total / (1024.0 * 1024.0);
                    int pct = (int)((written * 100) / total);
                    prog.message = [NSString stringWithFormat:@"Bước 1/2: Đang tải %@ (%d%% • %.1f / %.1f MB)...", fileName, pct, wMB, tMB];
                } else {
                    prog.message = [NSString stringWithFormat:@"Bước 1/2: Đang tải %@ (%.1f MB)...", fileName, wMB];
                }
            }, ^(NSURL *zipURL, NSString *fileName, NSString *dErr) {
                if (!zipURL) {
                    [prog dismissViewControllerAnimated:YES completion:^{ [self showAlertTitle:@"Không tìm thấy bản sao lưu" message:dErr restartPrompt:NO]; }];
                    return;
                }
                prog.message = [NSString stringWithFormat:@"Bước 2/2: Đang giải nén %@...", fileName];
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    NSInteger count = 0;
                    NSError *rErr = nil;
                    BOOL ok = zlg_restoreBackupZipAtURLWithProgress(zipURL, ^(NSInteger done, NSInteger total) {
                        int pct = (total > 0) ? (int)((done * 100) / total) : 0;
                        prog.message = [NSString stringWithFormat:@"Bước 2/2: Đang khôi phục %d%% (%ld/%ld tệp)...", pct, (long)done, (long)total];
                    }, &count, &rErr);
                    [[NSFileManager defaultManager] removeItemAtURL:zipURL error:nil];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [prog dismissViewControllerAnimated:YES completion:^{
                            if (ok) {
                                [self showAlertTitle:@"Khôi phục thành công"
                                             message:[NSString stringWithFormat:@"Đã khôi phục %ld tệp từ %@. Khởi động lại Zalo để hiện lại toàn bộ tin nhắn, ảnh và video cũ.", (long)count, fileName]
                                       restartPrompt:YES];
                            } else {
                                [self showAlertTitle:@"Khôi phục thất bại" message:rErr.localizedDescription ?: @"Không giải nén được bản backup" restartPrompt:NO];
                            }
                        }];
                    });
                });
            });
        });
    });
}

- (void)handleExportBackupOffline {
    UIAlertController *prog = [self presentProgressAlert:@"Đang tạo file backup" message:@"Đang gom tin nhắn, ảnh, video thành file .zip..."];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *zipErr = nil;
        NSURL *zipURL = zlg_createFullZaloBackupZipWithProgress(^(NSInteger done, NSInteger total, uint64_t bytesWritten) {
            int pct = (total > 0) ? (int)((done * 100) / total) : 0;
            double mb = (double)bytesWritten / (1024.0 * 1024.0);
            prog.message = [NSString stringWithFormat:@"Đang đóng gói %d%% (%ld/%ld tệp • %.1f MB)...", pct, (long)done, (long)total, mb];
        }, &zipErr);
        dispatch_async(dispatch_get_main_queue(), ^{
            [prog dismissViewControllerAnimated:YES completion:^{
                if (!zipURL) {
                    [self showAlertTitle:@"Lỗi tạo file backup" message:zipErr.localizedDescription ?: @"Không thể nén dữ liệu" restartPrompt:NO];
                    return;
                }
                self.isExportingBackup = YES;
                UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[zipURL] asCopy:YES];
                picker.delegate = self;
                [self presentViewController:picker animated:YES completion:nil];
            }];
        });
    });
}

- (void)handleImportBackupOffline {
    self.isExportingBackup = NO;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeZIP] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *picked = urls.firstObject;
    if (!picked) return;
    if (self.pickingSoundKind == 5) {
        self.pickingSoundKind = 0;
        BOOL scoped = [picked startAccessingSecurityScopedResource];
        NSString *ext = picked.pathExtension.lowercaseString;
        if (ext.length == 0) ext = @"ttf";
        NSString *destName = [NSString stringWithFormat:@"font_%lld.%@", (long long)([[NSDate date] timeIntervalSince1970] * 1000.0), ext];
        NSString *destPath = [zlg_fontsDir() stringByAppendingPathComponent:destName];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm removeItemAtPath:destPath error:nil];
        NSError *copyErr = nil;
        BOOL copied = [fm copyItemAtURL:picked toURL:[NSURL fileURLWithPath:destPath] error:&copyErr];
        if (scoped) [picked stopAccessingSecurityScopedResource];
        if (!copied) {
            [self showAlertTitle:@"Lỗi nhập font" message:(copyErr.localizedDescription ?: @"Không chép được file font đã chọn.") restartPrompt:NO];
            return;
        }
        NSString *psName = nil;
        NSString *regErr = nil;
        BOOL ok = zlg_registerFontFileAtURL([NSURL fileURLWithPath:destPath], &psName, &regErr);
        if (!ok || !psName || psName.length == 0) {
            [fm removeItemAtPath:destPath error:nil];
            [self showAlertTitle:@"File font không hợp lệ" message:(regErr ?: @"Chỉ hỗ trợ file .ttf, .otf hoặc .ttc.") restartPrompt:NO];
            return;
        }
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud setObject:psName forKey:kPrefCustomFontName];
        [ud setObject:destName forKey:kPrefCustomFontFile];
        [ud setObject:(picked.lastPathComponent ?: destName) forKey:kPrefCustomFontDisplay];
        [ud synchronize];
        gZLGActiveCustomFontPSName = psName;
        [self.tableView reloadData];
        [self showAlertTitle:@"Đã đổi font chữ"
                     message:[NSString stringWithFormat:@"Font: %@\n(%@)\n\nKhởi động lại Zalo để áp dụng toàn bộ giao diện.", picked.lastPathComponent ?: destName, psName]
               restartPrompt:YES];
        return;
    }
    if (self.pickingSoundKind == 1 || self.pickingSoundKind == 2) {
        BOOL isRing = (self.pickingSoundKind == 2);
        self.pickingSoundKind = 0;
        BOOL scoped = [picked startAccessingSecurityScopedResource];
        NSString *ext = picked.pathExtension.lowercaseString;
        if (ext.length == 0) ext = @"m4a";
        BOOL isVideoFile = ([ext isEqualToString:@"mp4"] || [ext isEqualToString:@"mov"] || [ext isEqualToString:@"m4v"]);
        if (isVideoFile) {
            NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"zlg_tmp_vid_%lld.%@", (long long)([[NSDate date] timeIntervalSince1970] * 1000.0), ext]];
            NSFileManager *fm = [NSFileManager defaultManager];
            [fm removeItemAtPath:tmpPath error:nil];
            BOOL copiedTmp = [fm copyItemAtURL:picked toURL:[NSURL fileURLWithPath:tmpPath] error:nil];
            if (scoped) [picked stopAccessingSecurityScopedResource];
            if (!copiedTmp) {
                [self showAlertTitle:@"Lỗi" message:@"Không đọc được file video đã chọn." restartPrompt:NO];
                return;
            }
            NSString *dName = picked.lastPathComponent;
            zlg_extractAudioFromVideoToLibrarySounds([NSURL fileURLWithPath:tmpPath], isRing, dName, ^(BOOL ok2, NSString *outP, NSString *errM) {
                [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
                if (ok2) {
                    [self.tableView reloadData];
                } else {
                    [self showAlertTitle:@"Lỗi tách âm thanh" message:(errM ?: @"Không thể xử lý video.") restartPrompt:NO];
                }
            });
            return;
        }
        NSString *prefix = isRing ? @"zlg_ring_" : @"zlg_notif_";
        zlg_cleanupOldSoundsWithPrefix(prefix);
        NSString *destName = zlg_uniqueSoundFileName(isRing, ext);
        NSString *destPath = [zlg_librarySoundsDir() stringByAppendingPathComponent:destName];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm removeItemAtPath:destPath error:nil];
        NSError *cpErr = nil;
        BOOL ok = [fm copyItemAtURL:picked toURL:[NSURL fileURLWithPath:destPath] error:&cpErr];
        if (scoped) [picked stopAccessingSecurityScopedResource];
        if (ok) {
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            [ud setObject:picked.lastPathComponent forKey:(isRing ? kPrefCustomRingtoneName : kPrefCustomNotifSoundName)];
            [ud setObject:destName forKey:(isRing ? kPrefCustomRingtoneFile : kPrefCustomNotifSoundFile)];
            [ud synchronize];
            zlg_playPreviewSoundAtPath(destPath);
            [self.tableView reloadData];
        } else {
            [self showAlertTitle:@"Lỗi chọn âm thanh" message:cpErr.localizedDescription ?: @"Không sao chép được file âm thanh" restartPrompt:NO];
        }
        return;
    }
    if (self.isExportingBackup) {
        [self showAlertTitle:@"Đã xuất file backup" message:@"Bạn có thể giữ file .zip này để nhập lại sau khi xóa và cài lại Zalo." restartPrompt:NO];
        return;
    }
    UIAlertController *prog = [self presentProgressAlert:@"Đang khôi phục từ file" message:@"Đang giải nén tin nhắn, ảnh, video..."];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        BOOL scoped = [picked startAccessingSecurityScopedResource];
        NSInteger count = 0;
        NSError *rErr = nil;
        BOOL ok = zlg_restoreBackupZipAtURLWithProgress(picked, ^(NSInteger done, NSInteger total) {
            int pct = (total > 0) ? (int)((done * 100) / total) : 0;
            prog.message = [NSString stringWithFormat:@"Đang khôi phục %d%% (%ld/%ld tệp)...", pct, (long)done, (long)total];
        }, &count, &rErr);
        if (scoped) [picked stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{
            [prog dismissViewControllerAnimated:YES completion:^{
                if (ok) {
                    [self showAlertTitle:@"Khôi phục thành công"
                                 message:[NSString stringWithFormat:@"Đã khôi phục %ld tệp từ file %@. Khởi động lại Zalo để hiện lại toàn bộ tin nhắn và dữ liệu cũ.", (long)count, picked.lastPathComponent]
                           restartPrompt:YES];
                } else {
                    [self showAlertTitle:@"Khôi phục thất bại" message:rErr.localizedDescription ?: @"File backup không hợp lệ" restartPrompt:NO];
                }
            }];
        });
    });
}

- (void)presentWallpaperMenuForChat:(BOOL)isChat {
    self.pickingChatWallpaper = isChat;
    NSString *title = isChat ? @"Hình nền khung Chat" : @"Hình nền toàn App";
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
                                                                   message:@"Chọn ảnh từ Thư viện hoặc mẫu có sẵn"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chọn ảnh từ Thư viện..." style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
        cfg.selectionLimit = 1;
        cfg.filter = [PHPickerFilter imagesFilter];
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:cfg];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Mẫu: Midnight Ocean" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIImage *img = generateGradientWallpaper([UIColor colorWithRed:0.05 green:0.12 blue:0.28 alpha:1.0],
                                                 [UIColor colorWithRed:0.02 green:0.04 blue:0.10 alpha:1.0]);
        saveWallpaperImageAsync(img, isChat, ^{ [self.tableView reloadData]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Mẫu: Aurora Glass" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIImage *img = generateGradientWallpaper([UIColor colorWithRed:0.08 green:0.28 blue:0.42 alpha:1.0],
                                                 [UIColor colorWithRed:0.28 green:0.12 blue:0.38 alpha:1.0]);
        saveWallpaperImageAsync(img, isChat, ^{ [self.tableView reloadData]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Mẫu: Sunset Pink" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIImage *img = generateGradientWallpaper([UIColor colorWithRed:0.95 green:0.45 blue:0.55 alpha:1.0],
                                                 [UIColor colorWithRed:0.35 green:0.20 blue:0.55 alpha:1.0]);
        saveWallpaperImageAsync(img, isChat, ^{ [self.tableView reloadData]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Xóa hình nền (Về mặc định)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        saveWallpaperImageAsync(nil, isChat, ^{ [self.tableView reloadData]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    if (!res) return;
    if (self.pickingSoundKind == 3 || self.pickingSoundKind == 4) {
        BOOL isRing = (self.pickingSoundKind == 4);
        self.pickingSoundKind = 0;
        NSString *typeId = UTTypeMovie.identifier;
        if ([res.itemProvider hasItemConformingToTypeIdentifier:typeId]) {
            [res.itemProvider loadFileRepresentationForTypeIdentifier:typeId completionHandler:^(NSURL * _Nullable url, NSError * _Nullable error) {
                if (!url) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self showAlertTitle:@"Lỗi" message:(error.localizedDescription ?: @"Không đọc được video từ Thư viện Ảnh.") restartPrompt:NO];
                    });
                    return;
                }
                NSString *ext = url.pathExtension.length > 0 ? url.pathExtension.lowercaseString : @"mov";
                NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"zlg_ph_vid_%lld.%@", (long long)([[NSDate date] timeIntervalSince1970] * 1000.0), ext]];
                [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
                BOOL copied = [[NSFileManager defaultManager] copyItemAtURL:url toURL:[NSURL fileURLWithPath:tmpPath] error:nil];
                if (!copied) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self showAlertTitle:@"Lỗi" message:@"Không sao chép được video tạm." restartPrompt:NO];
                    });
                    return;
                }
                NSString *label = res.itemProvider.suggestedName ?: @"Video từ Ảnh";
                zlg_extractAudioFromVideoToLibrarySounds([NSURL fileURLWithPath:tmpPath], isRing, label, ^(BOOL ok2, NSString *outP, NSString *errM) {
                    [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
                    if (ok2) {
                        [self.tableView reloadData];
                    } else {
                        [self showAlertTitle:@"Lỗi tách âm thanh" message:(errM ?: @"Không thể tách âm thanh từ video.") restartPrompt:NO];
                    }
                });
            }];
        } else {
            [self showAlertTitle:@"Lỗi" message:@"Mục đã chọn không phải video." restartPrompt:NO];
        }
        return;
    }
    BOOL isChat = self.pickingChatWallpaper;
    if ([res.itemProvider canLoadObjectOfClass:[UIImage class]]) {
        [res.itemProvider loadObjectOfClass:[UIImage class] completionHandler:^(__kindof id<NSItemProviderReading> _Nullable object, NSError * _Nullable error) {
            UIImage *img = (UIImage *)object;
            if (img) {
                saveWallpaperImageAsync(img, isChat, ^{
                    [self.tableView reloadData];
                });
            }
        }];
    }
}

- (void)presentAccentMenu {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Chọn Accent Color"
                                                                   message:@"Đổi màu nhấn cho toàn bộ ứng dụng"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *presets = @[
        @[@"Mặc định (Xanh Zalo)", @""],
        @[@"Tím (Purple)", @"8E44AD"],
        @[@"Hồng (Pink)", @"E91E63"],
        @[@"Cam (Orange)", @"F97316"],
        @[@"Xanh lá (Emerald)", @"10B981"],
        @[@"Đỏ (Crimson)", @"EF4444"],
        @[@"Đen tối giản (Graphite)", @"1F2937"]
    ];
    for (NSArray *p in presets) {
        [sheet addAction:[UIAlertAction actionWithTitle:p[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [self applySelectedHex:p[1]];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chọn màu tùy ý (Bảng màu)..." style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
        picker.delegate = self;
        picker.selectedColor = prefAccentColor() ?: [UIColor systemBlueColor];
        picker.supportsAlpha = NO;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)applySelectedHex:(NSString *)hex {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if (hex.length == 0) {
        [ud removeObjectForKey:kPrefAccentHex];
        [ud synchronize];
        UIAlertController *restart = [UIAlertController alertControllerWithTitle:@"Đã về màu mặc định"
                                                                         message:@"Mở lại Zalo để khôi phục hoàn toàn màu xanh gốc."
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [restart addAction:[UIAlertAction actionWithTitle:@"Thoát Zalo ngay" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) { exit(0); }]];
        [restart addAction:[UIAlertAction actionWithTitle:@"Để sau" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:restart animated:YES completion:nil];
    } else {
        [ud setObject:hex forKey:kPrefAccentHex];
        [ud synchronize];
        applyAccentColorGlobally();
    }
    [self.tableView reloadData];
}

- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    NSString *hex = hexFromColor(viewController.selectedColor);
    if (hex.length == 6) {
        [[NSUserDefaults standardUserDefaults] setObject:hex forKey:kPrefAccentHex];
        [[NSUserDefaults standardUserDefaults] synchronize];
        applyAccentColorGlobally();
        [self.tableView reloadData];
    }
}

- (void)presentFontPickerMenu {
    NSString *cur = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomFontDisplay] ?: @"Mặc định (Hệ thống)";
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Đổi font chữ"
                                                                   message:[NSString stringWithFormat:@"Đang dùng: %@", cur]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chọn file font từ Tệp (.ttf / .otf / .ttc)..." style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        self.isExportingBackup = NO;
        self.pickingSoundKind = 5;
        UIDocumentPickerViewController *dp = nil;
        if (@available(iOS 14.0, *)) {
            dp = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFont] asCopy:YES];
        } else {
            dp = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.font"] inMode:UIDocumentPickerModeImport];
        }
        dp.delegate = self;
        [self presentViewController:dp animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Khôi phục font mặc định" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSString *oldFile = [ud stringForKey:kPrefCustomFontFile];
        if (oldFile && oldFile.length > 0) {
            [[NSFileManager defaultManager] removeItemAtPath:[zlg_fontsDir() stringByAppendingPathComponent:oldFile] error:nil];
        }
        [ud removeObjectForKey:kPrefCustomFontName];
        [ud removeObjectForKey:kPrefCustomFontFile];
        [ud removeObjectForKey:kPrefCustomFontDisplay];
        [ud synchronize];
        gZLGActiveCustomFontPSName = nil;
        [self.tableView reloadData];
        [self showAlertTitle:@"Đã khôi phục font" message:@"Khởi động lại Zalo để quay về font mặc định." restartPrompt:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width * 0.5, self.view.bounds.size.height * 0.5, 1, 1);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentSoundPickerMenuForRingtone:(BOOL)isRingtone {
    NSString *title = isRingtone ? @"Nhạc chuông cuộc gọi" : @"Âm thanh thông báo";
    NSString *nameKey = isRingtone ? kPrefCustomRingtoneName : kPrefCustomNotifSoundName;
    NSString *fileKey = isRingtone ? kPrefCustomRingtoneFile : kPrefCustomNotifSoundFile;
    NSString *prefix = isRingtone ? @"zlg_ring_" : @"zlg_notif_";

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
                                                                   message:@"Chọn âm có sẵn, video từ Ảnh hoặc file nhạc/video từ Tệp (.mp3, .m4a, .wav, .mp4, .mov)"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    NSArray *presets = isRingtone
        ? @[@[@"Classic Ring", @"ring_classic"], @[@"Marimba", @"ring_marimba"], @[@"Silk Bell", @"ring_silk"], @[@"Reflection", @"ring_reflection"]]
        : @[@[@"Glass Chime", @"notif_glass"], @[@"Crystal Ding", @"notif_crystal"], @[@"Soft Pop", @"notif_pop"], @[@"Tri-Tone", @"notif_tritone"]];

    for (NSArray *p in presets) {
        [sheet addAction:[UIAlertAction actionWithTitle:p[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            zlg_cleanupOldSoundsWithPrefix(prefix);
            NSString *destFile = zlg_uniqueSoundFileName(isRingtone, @"wav");
            NSString *outPath = zlg_writePresetWavToLibrarySounds(p[1], destFile);
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            [ud setObject:p[0] forKey:nameKey];
            [ud setObject:destFile forKey:fileKey];
            [ud synchronize];
            zlg_playPreviewSoundAtPath(outPath);
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chọn video từ Thư viện Ảnh..." style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        if (@available(iOS 14.0, *)) {
            self.isExportingBackup = NO;
            self.pickingSoundKind = isRingtone ? 4 : 3;
            PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
            cfg.selectionLimit = 1;
            cfg.filter = [PHPickerFilter videosFilter];
            PHPickerViewController *pp = [[PHPickerViewController alloc] initWithConfiguration:cfg];
            pp.delegate = self;
            [self presentViewController:pp animated:YES completion:nil];
        }
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Chọn từ Tệp (Nhạc / Video .mp4/.mov)..." style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        self.isExportingBackup = NO;
        self.pickingSoundKind = isRingtone ? 2 : 1;
        UIDocumentPickerViewController *dp = nil;
        if (@available(iOS 14.0, *)) {
            dp = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio, UTTypeMovie, UTTypeMPEG4Movie, UTTypeQuickTimeMovie] asCopy:YES];
        } else {
            dp = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.audio", @"public.movie"] inMode:UIDocumentPickerModeImport];
        }
        dp.delegate = self;
        [self presentViewController:dp animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Khôi phục mặc định Zalo" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud removeObjectForKey:nameKey];
        [ud removeObjectForKey:fileKey];
        [ud synchronize];
        [self.tableView reloadData];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width * 0.5, self.view.bounds.size.height * 0.5, 1, 1);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentRecallOpacityMenu {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Độ mờ tin nhắn thu hồi"
                                                                 message:@"Chọn độ rõ của bong bóng tin nhắn sau khi bị đối phương thu hồi"
                                                          preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *opts = @[
        @{@"t": @"25% (Rất mờ)", @"v": @(0.25)},
        @{@"t": @"40% (Mờ nhiều)", @"v": @(0.40)},
        @{@"t": @"60% (Mờ vừa - Mặc định)", @"v": @(0.60)},
        @{@"t": @"80% (Mờ nhẹ)", @"v": @(0.80)},
        @{@"t": @"100% (Rõ hoàn toàn)", @"v": @(1.00)}
    ];
    for (NSDictionary *o in opts) {
        [sheet addAction:[UIAlertAction actionWithTitle:o[@"t"] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            [ud setFloat:[o[@"v"] floatValue] forKey:kPrefRecallOpacity];
            [ud synchronize];
            [self.tableView reloadData];
            zlg_refreshVisibleChatCells();
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)switchChanged:(UISwitch *)sender {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger tag = sender.tag;

    if (tag == 0) {
        [ud setBool:sender.isOn forKey:kPrefShowDockLabels];
        [ud synchronize];
        if (gCurrentTabBar) {
            [gCurrentTabBar setNeedsLayout];
            [gCurrentTabBar layoutIfNeeded];
        }
    } else if (tag == 1) {
        [ud setBool:sender.isOn forKey:kPrefGlassNavBar];
        [ud synchronize];
    } else if (tag == 2) {
        [ud setBool:sender.isOn forKey:kPrefGlassBubbles];
        [ud synchronize];
    } else if (tag == 3) {
        BOOL disable = sender.isOn;
        [ud setBool:disable forKey:kPrefDisableLiquidGlass];
        [ud synchronize];

        CFBooleanRef val = disable ? kCFBooleanFalse : kCFBooleanTrue;
        CFPreferencesSetAppValue(CFSTR("com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck"), val, kCFPreferencesCurrentApplication);
        CFPreferencesSetAppValue(CFSTR("com.apple.SwiftUI.IgnoreSolariumOptOut"), val, kCFPreferencesCurrentApplication);
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);

        UIAlertController *restart = [UIAlertController alertControllerWithTitle:@"Cần mở lại Zalo"
                                                                         message:@"Khởi động lại Zalo để áp dụng chế độ Liquid Glass mới."
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [restart addAction:[UIAlertAction actionWithTitle:@"Thoát Zalo ngay" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) { exit(0); }]];
        [restart addAction:[UIAlertAction actionWithTitle:@"Để sau" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:restart animated:YES completion:nil];
    } else if (tag == 12) {
        [ud setBool:sender.isOn forKey:kPrefWallpaperBlur];
        [ud synchronize];
        applyAppWallpaperToWindow();
    } else if (tag == 20 || tag == 21 || tag == 22) {
        NSString *key = (tag == 20) ? kPrefHideTabContacts : ((tag == 21) ? kPrefHideTabDiscovery : kPrefHideTabNewsfeed);
        [ud setBool:sender.isOn forKey:key];
        [ud synchronize];
        if (gCurrentTabBarController) {
            applyFilteredTabsToController(gCurrentTabBarController);
        }
    } else if (tag == 30) {
        [ud setBool:sender.isOn forKey:kPrefBlurSwitcher];
        [ud synchronize];
        if (!sender.isOn) removeAllPrivacyBlurs();
    } else if (tag == 31) {
        [ud setBool:sender.isOn forKey:kPrefCallConfirm];
        [ud synchronize];
    } else if (tag == 32) {
        [ud setBool:sender.isOn forKey:kPrefAntiRecall];
        [ud synchronize];
        zlg_installZaloBehaviorHooks();
    } else if (tag == 33) {
        [ud setBool:sender.isOn forKey:kPrefGhostMode];
        [ud synchronize];
        zlg_installZaloBehaviorHooks();
    } else if (tag == 37) {
        [ud setBool:sender.isOn forKey:kPrefZCloudUnlock];
        [ud synchronize];
        zlg_installZaloBehaviorHooks();
    } else if (tag == 38) {
        [ud setBool:sender.isOn forKey:kPrefCallRecord];
        [ud synchronize];
        [[ZLGCallRecorder shared] refreshVisibilityNow];
    } else if (tag == 42) {
        [ud setBool:sender.isOn forKey:kPrefAutoBackup];
        [ud synchronize];
        ensureAutoBackupMonitorRunning();
        if (sender.isOn) {
            zlg_triggerAutoBackupIfNeeded(NO);
        }
    } else if (tag == 43) {
        [ud setBool:sender.isOn forKey:kPrefBackgroundLocation];
        [ud synchronize];
        if (sender.isOn) {
            [[ZLGLocationKeepAlive shared] requestPermissionIfNeeded];
        } else {
            [[ZLGLocationKeepAlive shared] endKeepAlive];
        }
    } else if (tag == 50) {
        [ud setBool:sender.isOn forKey:kPrefShowRAM];
        [ud synchronize];
        ensureStatsMonitorsRunning();
    }
}

@end

@interface ZLGSettingsPresenter : NSObject
+ (instancetype)shared;
- (void)handleOpenButtonTap:(id)sender;
@end

@implementation ZLGSettingsPresenter

+ (instancetype)shared {
    static ZLGSettingsPresenter *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[ZLGSettingsPresenter alloc] init];
    });
    return inst;
}

- (void)handleOpenButtonTap:(id)sender {
    if ([sender isKindOfClass:[UILongPressGestureRecognizer class]]) {
        if (((UILongPressGestureRecognizer *)sender).state != UIGestureRecognizerStateBegan) {
            return;
        }
    }

    UIViewController *topVC = topMostViewController();
    if (!topVC || ([topVC isKindOfClass:[UINavigationController class]] && [((UINavigationController *)topVC).topViewController isKindOfClass:[ZLGSettingsViewController class]])) {
        return;
    }

    ZLGSettingsViewController *settingsVC = [[ZLGSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settingsVC];
    [topVC presentViewController:nav animated:YES completion:nil];
}

@end

static BOOL isSettingsViewController(UIViewController *vc) {
    if (!vc || isContainerOrSystemVC(vc)) return NO;
    NSString *name = NSStringFromClass([vc class]);
    NSString *title = vc.title ?: vc.navigationItem.title ?: @"";
    return [name localizedCaseInsensitiveContainsString:@"Setting"] ||
           [title localizedCaseInsensitiveContainsString:@"Cài đặt"] ||
           [title localizedCaseInsensitiveContainsString:@"Setting"];
}

#pragma mark - Color Setter Hooks

static void enforceWallpaperTransparencyAndBrightness(UIView *v) {
    if (!v || !v.window || v.window != activeKeyWindow() || (loadWallpaperImage(NO) == nil && loadWallpaperImage(YES) == nil)) return;
    if (isInZLGSettings(v)) return;

    UIViewController *vc = findOwningViewController(v);
    if (isPhotoViewerController(vc) || isModalPopupOrSheetVC(vc)) return;
    if (isInsideSheetOrOverlayView(v)) return;
    BOOL isChat = isChatViewController(vc);

    BOOL isMsgPlaceholderLabel = isChat && [v isKindOfClass:[UILabel class]] &&
        ([((UILabel *)v).text isEqualToString:@"Message"] || [((UILabel *)v).text isEqualToString:@"Nhắn tin"]);
    if (isChat && (isMsgPlaceholderLabel || [v isKindOfClass:[UITextView class]] || [v isKindOfClass:[UITextField class]]) &&
        v.bounds.size.width >= 50.0 && v.bounds.size.height >= 16.0 && v.bounds.size.height <= 120.0) {
        UIView *cur = v.superview;
        for (int i = 0; i < 4 && cur; i++) {
            if (cur.bounds.size.width >= 260.0 && cur.bounds.size.height >= 36.0 && cur.bounds.size.height <= 140.0) {
                if (!prefDisableLiquidGlass()) {
                    BOOL isDark = (cur.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
                    applyGlassToChatInputBar(cur, isDark);
                }
                break;
            }
            cur = cur.superview;
        }
        return;
    }

    if (isSmallDecorativeOrControlView(v)) return;

    if ([v isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)v;
        UIColor *bright = adaptiveTextColorForView(lbl.textColor, lbl);
        if (bright) lbl.textColor = bright;
        return;
    }

    if ([v isKindOfClass:[UITableView class]] ||
        [v isKindOfClass:[UICollectionView class]] ||
        [v isKindOfClass:[UITableViewCell class]] ||
        [v isKindOfClass:[UICollectionViewCell class]] ||
        [v isKindOfClass:[UITableViewHeaderFooterView class]]) {
        if (isNeutralOpaqueBackground(v.backgroundColor)) {
            v.backgroundColor = [UIColor clearColor];
            v.layer.backgroundColor = [UIColor clearColor].CGColor;
            v.opaque = NO;
            v.clearsContextBeforeDrawing = NO;
            if ([v isKindOfClass:[UITableViewHeaderFooterView class]]) {
                UITableViewHeaderFooterView *hf = (UITableViewHeaderFooterView *)v;
                hf.contentView.backgroundColor = [UIColor clearColor];
                if (hf.backgroundView) hf.backgroundView.backgroundColor = [UIColor clearColor];
            }
        }
        return;
    }

    if (!isChat && isInsideCell(v) && ![v isKindOfClass:[UIControl class]] && ![v isKindOfClass:[UIImageView class]]) {
        if ((v.bounds.size.width == 0.0 || v.bounds.size.width >= 140.0) &&
            isNeutralOpaqueBackground(v.backgroundColor)) {
            v.backgroundColor = [UIColor clearColor];
            v.layer.backgroundColor = [UIColor clearColor].CGColor;
            v.opaque = NO;
            v.clearsContextBeforeDrawing = NO;
            if ([v isKindOfClass:[UITableViewHeaderFooterView class]]) {
                UITableViewHeaderFooterView *hf = (UITableViewHeaderFooterView *)v;
                hf.contentView.backgroundColor = [UIColor clearColor];
                if (hf.backgroundView) hf.backgroundView.backgroundColor = [UIColor clearColor];
            }
        }
        return;
    }

    NSString *vCls = NSStringFromClass([v class]);
    BOOL isReactionOrMenu = ([vCls localizedCaseInsensitiveContainsString:@"Reaction"] ||
                             [vCls localizedCaseInsensitiveContainsString:@"ContextMenu"] ||
                             [vCls localizedCaseInsensitiveContainsString:@"MessageMenu"] ||
                             [vCls localizedCaseInsensitiveContainsString:@"ActionMenu"] ||
                             [vCls localizedCaseInsensitiveContainsString:@"QuickAction"] ||
                             [vCls localizedCaseInsensitiveContainsString:@"MenuGrid"] ||
                             [vCls localizedCaseInsensitiveContainsString:@"EmojiBar"]);
    if (isReactionOrMenu && v.bounds.size.width >= 160.0 && v.bounds.size.height >= 36.0 && !prefDisableLiquidGlass()) {
        if (![v viewWithTag:kPinnedGlassTag]) {
            BOOL isDark = (v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            UIBlurEffectStyle mStyle = isDark ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight;
            UIVisualEffectView *mg = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:mStyle]];
            mg.tag = kPinnedGlassTag;
            mg.frame = v.bounds;
            mg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            mg.userInteractionEnabled = NO;
            mg.alpha = 0.80;
            mg.layer.cornerRadius = 22.0;
            mg.layer.cornerCurve = kCACornerCurveContinuous;
            mg.layer.borderWidth = 0.70;
            mg.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:(isDark ? 0.30 : 0.50)].CGColor;
            mg.clipsToBounds = YES;
            [v insertSubview:mg atIndex:0];
        }
        v.backgroundColor = [UIColor clearColor];
        v.layer.backgroundColor = [UIColor clearColor].CGColor;
        v.opaque = NO;
        return;
    }
}

static void hooked_viewDidMoveToWindow(id self, SEL _cmd) {
    if (![NSThread isMainThread]) {
        if (origViewDidMoveToWindow) ((void (*)(id, SEL))origViewDidMoveToWindow)(self, _cmd);
        return;
    }
    if (origViewDidMoveToWindow) {
        ((void (*)(id, SEL))origViewDidMoveToWindow)(self, _cmd);
    }
    UIView *v = (UIView *)self;
    if (v.window) {
        if (([v isKindOfClass:[UITableViewCell class]] || [v isKindOfClass:[UICollectionViewCell class]]) &&
            v.window == activeKeyWindow() && !isKeyboardOrSystemWindowView(v)) {
            UIView *cv = [v isKindOfClass:[UITableViewCell class]] ? ((UITableViewCell *)v).contentView : ((UICollectionViewCell *)v).contentView;
            processCellGlassAndWallpaper(v, cv);
        }
        NSString *mCls = NSStringFromClass([v class]);
        if (!prefDisableLiquidGlass() &&
            ([mCls localizedCaseInsensitiveContainsString:@"Reaction"] ||
             [mCls localizedCaseInsensitiveContainsString:@"EmojiBar"] ||
             [mCls localizedCaseInsensitiveContainsString:@"ContextMenu"] ||
             [mCls localizedCaseInsensitiveContainsString:@"MessageMenu"]) &&
            v.bounds.size.width >= 160.0 && v.bounds.size.height >= 36.0 && ![v viewWithTag:kPinnedGlassTag]) {
            BOOL isDark = (v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            UIVisualEffectView *mg = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:(isDark ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemThinMaterialLight)]];
            mg.tag = kPinnedGlassTag;
            mg.frame = v.bounds;
            mg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            mg.userInteractionEnabled = NO;
            mg.alpha = 0.78;
            mg.layer.cornerRadius = 22.0;
            mg.layer.cornerCurve = kCACornerCurveContinuous;
            mg.clipsToBounds = YES;
            [v insertSubview:mg atIndex:0];
            v.backgroundColor = [UIColor clearColor];
            v.opaque = NO;
        }
        enforceWallpaperTransparencyAndBrightness(v);
    }
}

static void hooked_tableCellSetBackgroundView(id self, SEL _cmd, UIView *bgView) {
    if (bgView && loadWallpaperImage(NO) != nil && !isInZLGSettings((UIView *)self)) {
        bgView.backgroundColor = [UIColor clearColor];
        bgView.layer.backgroundColor = [UIColor clearColor].CGColor;
        bgView.opaque = NO;
    }
    if (origTableCellSetBgView) {
        ((void (*)(id, SEL, UIView *))origTableCellSetBgView)(self, _cmd, bgView);
    }
}

static void hooked_tableCellSetBgColor(id self, SEL _cmd, UIColor *color) {
    if (loadWallpaperImage(NO) != nil && isNeutralOpaqueBackground(color) && !isInZLGSettings((UIView *)self)) {
        color = [UIColor clearColor];
    }
    if (origTableCellSetBgColor) {
        ((void (*)(id, SEL, UIColor *))origTableCellSetBgColor)(self, _cmd, color);
    }
}

static BOOL isInsideChatInputCluster(UIView *v) {
    UIView *cur = v;
    for (int i = 0; i < 6 && cur; i++) {
        if ([cur viewWithTag:kChatInputGlassTag] != nil) return YES;
        if (cur.bounds.size.width >= 220.0 && cur.bounds.size.height >= 34.0 && cur.bounds.size.height <= 140.0 &&
            hasBottomChatInputInView(cur, 900.0, 0)) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static void hooked_viewSetBgColor(id self, SEL _cmd, UIColor *color) {
    if (![NSThread isMainThread]) {
        if (origViewSetBgColor) ((void (*)(id, SEL, UIColor *))origViewSetBgColor)(self, _cmd, color);
        return;
    }
    UIColor *accent = prefAccentColor();
    if (accent && isZaloBlueColor(color)) {
        color = accent;
    } else if ((loadWallpaperImage(NO) != nil || loadWallpaperImage(YES) != nil) && isNeutralOpaqueBackground(color)) {
        UIView *v = (UIView *)self;
        if (zlg_directBubbleGlass(v) != nil) {
            color = [UIColor clearColor];
            v.opaque = NO;
        } else {
        BOOL safeWindow = (!v.window || v.window == activeKeyWindow());
        if (safeWindow && !isInZLGSettings(v) && !isSmallDecorativeOrControlView(v)) {
            BOOL isListOrCell = [v isKindOfClass:[UITableView class]] ||
                                [v isKindOfClass:[UICollectionView class]] ||
                                [v isKindOfClass:[UITableViewCell class]] ||
                                [v isKindOfClass:[UICollectionViewCell class]] ||
                                [v isKindOfClass:[UITableViewHeaderFooterView class]];
            UIViewController *vc = findOwningViewController(v);
            BOOL isBlockedVC = isPhotoViewerController(vc) || isModalPopupOrSheetVC(vc) || isInsideSheetOrOverlayView(v);
            BOOL isChat = isChatViewController(vc);
            BOOL isNestedCellBg = !isChat && !isBlockedVC && isInsideCell(v) &&
                                  (v.bounds.size.width == 0.0 || v.bounds.size.width >= 140.0);
            NSString *bgCls = NSStringFromClass([v class]);
            BOOL isPopupOrRecorder = ([bgCls localizedCaseInsensitiveContainsString:@"Popup"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Popover"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Sheet"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Menu"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Reaction"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Record"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Voice"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Audio"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Wave"] ||
                                      [bgCls localizedCaseInsensitiveContainsString:@"Alert"]);
            BOOL isLargeContainer = !isChat && !isBlockedVC && !isPopupOrRecorder &&
                                    ![v isKindOfClass:[UIControl class]] &&
                                    ![v isKindOfClass:[UIImageView class]] &&
                                    v.bounds.size.width >= 280.0 && v.bounds.size.height >= 160.0;
            BOOL isChatInputPart = NO && isChat && !isPopupOrRecorder &&
                                   isInsideChatInputCluster(v) &&
                                   (([v isKindOfClass:[UITextView class]] || [v isKindOfClass:[UITextField class]]) ||
                                    ([v isKindOfClass:[UIImageView class]] && v.bounds.size.width >= 100.0 && v.bounds.size.height >= 24.0 && v.bounds.size.height <= 100.0) ||
                                    ([v isKindOfClass:[UIControl class]] && v.bounds.size.width >= 100.0 && v.bounds.size.height >= 24.0 && v.bounds.size.height <= 100.0) ||
                                    (![v isKindOfClass:[UIImageView class]] && v.bounds.size.height >= 24.0 && v.bounds.size.height <= 140.0 && v.bounds.size.width >= 100.0));
            BOOL allowBeforeWindow = (v.window != nil) || [v isKindOfClass:[UITableViewCell class]] || [v isKindOfClass:[UICollectionViewCell class]] || [v isKindOfClass:[UITableViewHeaderFooterView class]];
            if (!isBlockedVC && allowBeforeWindow && (isListOrCell || isNestedCellBg || isLargeContainer || isChatInputPart)) {
                color = [UIColor clearColor];
                v.opaque = NO;
                v.clearsContextBeforeDrawing = NO;
            }
        }
        }
    }
    if (origViewSetBgColor) {
        ((void (*)(id, SEL, UIColor *))origViewSetBgColor)(self, _cmd, color);
    }
}

static void hooked_viewSetTintColor(id self, SEL _cmd, UIColor *color) {
    if (!color || ![NSThread isMainThread]) {
        if (origViewSetTintColor) ((void (*)(id, SEL, UIColor *))origViewSetTintColor)(self, _cmd, color);
        return;
    }
    UIColor *accent = prefAccentColor();
    if (accent && isZaloBlueColor(color)) {
        color = accent;
    }
    if (origViewSetTintColor) {
        ((void (*)(id, SEL, UIColor *))origViewSetTintColor)(self, _cmd, color);
    }
}

static void hooked_labelSetTextColor(id self, SEL _cmd, UIColor *color) {
    if (![NSThread isMainThread]) {
        if (origLabelSetTextColor) ((void (*)(id, SEL, UIColor *))origLabelSetTextColor)(self, _cmd, color);
        return;
    }
    UIColor *accent = prefAccentColor();
    if (accent && isZaloBlueColor(color)) {
        color = accent;
    } else if (loadWallpaperImage(NO) != nil) {
        UILabel *lbl = (UILabel *)self;
        if (lbl.window && !isInZLGSettings(lbl)) {
            UIColor *bright = adaptiveTextColorForView(color, (UIView *)self);
            if (bright) color = bright;
        }
    }
    if (origLabelSetTextColor) {
        ((void (*)(id, SEL, UIColor *))origLabelSetTextColor)(self, _cmd, color);
    }
}

static void hooked_imageViewSetTintColor(id self, SEL _cmd, UIColor *color) {
    if (![NSThread isMainThread]) {
        if (origImageViewSetTintColor) ((void (*)(id, SEL, UIColor *))origImageViewSetTintColor)(self, _cmd, color);
        return;
    }
    UIColor *accent = prefAccentColor();
    if (accent && isZaloBlueColor(color)) {
        color = accent;
    } else if (loadWallpaperImage(NO) != nil) {
        UIImageView *iv = (UIImageView *)self;
        if (iv.window && !isInZLGSettings(iv)) {
            UIColor *bright = adaptiveTextColorForView(color, (UIView *)self);
            if (bright) color = bright;
        }
    }
    if (origImageViewSetTintColor) {
        ((void (*)(id, SEL, UIColor *))origImageViewSetTintColor)(self, _cmd, color);
    }
}

static void hooked_gradSetColors(id self, SEL _cmd, NSArray *colors) {
    if (![NSThread isMainThread]) {
        if (origGradSetColors) ((void (*)(id, SEL, NSArray *))origGradSetColors)(self, _cmd, colors);
        return;
    }
    UIColor *accent = prefAccentColor();
    if (accent && colors.count > 0) {
        CGColorRef first = (__bridge CGColorRef)colors.firstObject;
        if (first && isZaloBlueColor([UIColor colorWithCGColor:first])) {
            colors = @[(__bridge id)accent.CGColor, (__bridge id)[accent colorWithAlphaComponent:0.92].CGColor];
        }
    }
    if (origGradSetColors) {
        ((void (*)(id, SEL, NSArray *))origGradSetColors)(self, _cmd, colors);
    }
}

#pragma mark - Core Hooks

static id hooked_objectForInfoDictionaryKey(id self, SEL _cmd, NSString *key) {
    if (self == [NSBundle mainBundle] && [key isEqualToString:@"UIBackgroundModes"] && prefBackgroundLocation()) {
        id orig = nil;
        if (origObjectForInfoKey) {
            orig = ((id (*)(id, SEL, NSString *))origObjectForInfoKey)(self, _cmd, key);
        }
        NSMutableArray *modes = [orig isKindOfClass:[NSArray class]] ? [orig mutableCopy] : [NSMutableArray array];
        if (![modes containsObject:@"location"]) [modes addObject:@"location"];
        return modes;
    }
    if (self == [NSBundle mainBundle] && [key isEqualToString:kCompatibilityKey]) {
        return prefDisableLiquidGlass() ? @YES : @NO;
    }
    if (origObjectForInfoKey) {
        return ((id (*)(id, SEL, NSString *))origObjectForInfoKey)(self, _cmd, key);
    }
    return nil;
}

static void disableEdgeEffectIfPresent(id scrollView, SEL sel) {
    if ([scrollView respondsToSelector:sel]) {
        id edgeEffect = ((id (*)(id, SEL))objc_msgSend)(scrollView, sel);
        if (edgeEffect && [edgeEffect respondsToSelector:@selector(setHidden:)]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(edgeEffect, @selector(setHidden:), YES);
        }
    }
}

static BOOL hasListDescendant(UIView *v, int depth) {
    if (!v || depth > 3) return NO;
    if ([v isKindOfClass:[UITableView class]] || [v isKindOfClass:[UICollectionView class]]) return YES;
    for (UIView *sub in v.subviews) {
        if (hasListDescendant(sub, depth + 1)) return YES;
    }
    return NO;
}

static void hideOverlappingContactLists(UIView *listView) {
    UIView *host = listView.superview;
    for (int h = 0; h < 3 && host; h++) {
        if ([host isKindOfClass:[UIWindow class]]) break;
        if (host.subviews.count >= 2) {
            UIView *topList = nil;
            for (NSInteger idx = (NSInteger)host.subviews.count - 1; idx >= 0; idx--) {
                UIView *sib = host.subviews[idx];
                if (!sib.hidden && sib.bounds.size.width >= 240.0 && sib.bounds.size.height >= 260.0 &&
                    hasListDescendant(sib, 0)) {
                    topList = sib;
                    break;
                }
            }
            if (topList) {
                for (UIView *sib in host.subviews) {
                    if (sib != topList && sib.bounds.size.width >= 240.0 && sib.bounds.size.height >= 260.0 &&
                        hasListDescendant(sib, 0)) {
                        CGRect inter = CGRectIntersection(sib.frame, topList.frame);
                        if (!CGRectIsNull(inter) && inter.size.width >= sib.bounds.size.width * 0.65 && inter.size.height >= sib.bounds.size.height * 0.65) {
                            sib.alpha = 0.0;
                        }
                    }
                }
                topList.alpha = 1.0;
            }
        }
        host = host.superview;
    }
}

static void clearListSupplementaryView(UIView *sub, CGFloat listWidth) {
    if (!sub || sub.hidden) return;
    if ([sub isKindOfClass:[UITableViewCell class]] || [sub isKindOfClass:[UICollectionViewCell class]]) return;
    NSString *cls = NSStringFromClass([sub class]);
    if ([cls containsString:@"TableViewIndex"] || [cls containsString:@"SectionIndex"]) {
        sub.backgroundColor = [UIColor clearColor];
        sub.layer.backgroundColor = [UIColor clearColor].CGColor;
        sub.opaque = NO;
        return;
    }
    if ([sub isKindOfClass:[UIImageView class]] && sub.bounds.size.width <= 16.0) return;
    if (sub.bounds.size.width >= listWidth * 0.55 && sub.bounds.size.height >= 4.0 && sub.bounds.size.height <= 68.0) {
        sub.backgroundColor = [UIColor clearColor];
        sub.layer.backgroundColor = [UIColor clearColor].CGColor;
        sub.opaque = NO;
        if ([sub isKindOfClass:[UITableViewHeaderFooterView class]]) {
            UITableViewHeaderFooterView *hf = (UITableViewHeaderFooterView *)sub;
            hf.contentView.backgroundColor = [UIColor clearColor];
            hf.contentView.layer.backgroundColor = [UIColor clearColor].CGColor;
            if (hf.backgroundView) {
                hf.backgroundView.backgroundColor = [UIColor clearColor];
                hf.backgroundView.hidden = YES;
            }
        }
        for (UIView *child in sub.subviews) {
            NSString *cCls = NSStringFromClass([child class]);
            if ([cCls containsString:@"Background"]) {
                child.hidden = YES;
                child.alpha = 0.0;
            }
            if (![child isKindOfClass:[UILabel class]] && ![child isKindOfClass:[UIImageView class]]) {
                child.backgroundColor = [UIColor clearColor];
                child.layer.backgroundColor = [UIColor clearColor].CGColor;
                child.opaque = NO;
            }
        }
    }
}

static void hooked_scrollViewLayoutSubviews(id self, SEL _cmd) {
    if (origScrollLayout) {
        ((void (*)(id, SEL))origScrollLayout)(self, _cmd);
    }
    if (prefDisableLiquidGlass()) return;
    disableEdgeEffectIfPresent(self, NSSelectorFromString(@"topEdgeEffect"));
    disableEdgeEffectIfPresent(self, NSSelectorFromString(@"bottomEdgeEffect"));
    BOOL hasWall = (loadWallpaperImage(NO) != nil || loadWallpaperImage(YES) != nil);
    if ([self isKindOfClass:[UITableView class]]) {
        UITableView *tv = (UITableView *)self;
        if ((!tv.window || tv.window == activeKeyWindow()) && !isInZLGSettings(tv) && !isInsideSheetOrOverlayView(tv)) {
            if (hasWall) {
                tv.backgroundColor = [UIColor clearColor];
                tv.opaque = NO;
                for (UIView *sub in tv.subviews) {
                    clearListSupplementaryView(sub, tv.bounds.size.width);
                }
                UIViewController *owner = findOwningViewController(tv);
                if (owner && [NSStringFromClass([owner class]) localizedCaseInsensitiveContainsString:@"Contact"] && tv.superview) {
                    hideOverlappingContactLists(tv);
                }
            }
            for (UITableViewCell *tc in tv.visibleCells) {
                processCellGlassAndWallpaper(tc, tc.contentView);
            }
        }
    } else if ([self isKindOfClass:[UICollectionView class]]) {
        UICollectionView *cv = (UICollectionView *)self;
        if ((!cv.window || cv.window == activeKeyWindow()) && !isInZLGSettings(cv) && !isInsideSheetOrOverlayView(cv)) {
            if (hasWall) {
                cv.backgroundColor = [UIColor clearColor];
                cv.opaque = NO;
                for (UIView *sub in cv.subviews) {
                    clearListSupplementaryView(sub, cv.bounds.size.width);
                }
                UIViewController *owner = findOwningViewController(cv);
                if (owner && [NSStringFromClass([owner class]) localizedCaseInsensitiveContainsString:@"Contact"] && cv.superview) {
                    hideOverlappingContactLists(cv);
                }
            }
            for (UICollectionViewCell *cc in cv.visibleCells) {
                processCellGlassAndWallpaper(cc, cc.contentView);
            }
        }
    }
}

static void hooked_visualEffectLayoutSubviews(id self, SEL _cmd) {
    if (origVisualEffectLayout) {
        ((void (*)(id, SEL))origVisualEffectLayout)(self, _cmd);
    }
    if (prefDisableLiquidGlass()) return;

    UIVisualEffectView *vev = (UIVisualEffectView *)self;
    if (isKeyboardOrSystemWindowView(vev) || isInZLGSettings(vev)) return;
    if (vev.tag == kHeaderLeftPillTag ||
        vev.tag == kHeaderRightPillTag ||
        vev.tag == kPrivacyBlurTag ||
        vev.tag == kBubbleGlassTag ||
        vev.tag == kWallpaperDimTag) return;

    if (vev.tag == kChatInputGlassTag || vev.tag == kPinnedGlassTag || vev.tag == kSearchBackdropTag) return;
    if (!isInsideSheetOrOverlayView(vev) && (loadWallpaperImage(NO) != nil || loadWallpaperImage(YES) != nil)) {
        UIViewController *vc = findOwningViewController(vev);
        if (!isInZLGSettings(vev) && !isPhotoViewerController(vc) && !isModalPopupOrSheetVC(vc)) {
            if (vev.bounds.size.width >= 260.0 && vev.bounds.size.height >= 36.0 && vev.bounds.size.height <= 160.0) {
                CGRect r = vev.window ? [vev convertRect:vev.bounds toView:vev.window] : vev.frame;
                if (r.origin.y <= 200.0) {
                    vev.hidden = YES;
                    vev.alpha = 0.0;
                    return;
                }
            }
        }
    }
    if (vev.bounds.size.height > 260.0 && vev.bounds.size.width > 260.0) {
        UIViewController *vc = findOwningViewController(vev);
        if (isChatViewController(vc) && vev.alpha != 0.0) {
            if (vev.effect && [NSStringFromClass([vev.effect class]) containsString:@"Glass"]) {
                vev.alpha = 0.0;
            }
        }
    }
}

static void hooked_headerFooterLayoutSubviews(id self, SEL _cmd) {
    if (origHeaderFooterLayout) {
        ((void (*)(id, SEL))origHeaderFooterLayout)(self, _cmd);
    }
    if (![NSThread isMainThread]) return;
    UITableViewHeaderFooterView *hf = (UITableViewHeaderFooterView *)self;
    if (hf.window && loadWallpaperImage(NO) != nil && !isInZLGSettings(hf)) {
        hf.backgroundColor = [UIColor clearColor];
        hf.layer.backgroundColor = [UIColor clearColor].CGColor;
        hf.opaque = NO;
        hf.contentView.backgroundColor = [UIColor clearColor];
        hf.contentView.layer.backgroundColor = [UIColor clearColor].CGColor;
        if (hf.backgroundView) {
            hf.backgroundView.backgroundColor = [UIColor clearColor];
            hf.backgroundView.hidden = YES;
        }
        for (UIView *sub in hf.subviews) {
            if (sub == hf.contentView) continue;
            NSString *sCls = NSStringFromClass([sub class]);
            if ([sCls containsString:@"Background"]) {
                sub.hidden = YES;
                sub.alpha = 0.0;
            }
            sub.backgroundColor = [UIColor clearColor];
            sub.layer.backgroundColor = [UIColor clearColor].CGColor;
        }
    }
}

static void zlg_refreshVisibleChatCellsOnce(void) {
    UIWindow *win = activeKeyWindow();
    if (!win) return;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:win];
    NSUInteger qIdx = 0;
    while (qIdx < q.count && qIdx < 1200) {
        UIView *cur = q[qIdx++];
        if ([cur isKindOfClass:[UITableView class]]) {
            for (UITableViewCell *tc in ((UITableView *)cur).visibleCells) {
                processCellGlassAndWallpaper(tc, tc.contentView);
            }
        } else if ([cur isKindOfClass:[UICollectionView class]]) {
            for (UICollectionViewCell *cc in ((UICollectionView *)cur).visibleCells) {
                processCellGlassAndWallpaper(cc, cc.contentView);
            }
        } else if (cur.subviews.count > 0) {
            [q addObjectsFromArray:cur.subviews];
        }
    }
}

static void zlg_refreshVisibleChatCells(void) {
    gZLGRecallEpoch++;
    dispatch_async(dispatch_get_main_queue(), ^{
        zlg_refreshVisibleChatCellsOnce();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        zlg_refreshVisibleChatCellsOnce();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.50 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        zlg_refreshVisibleChatCellsOnce();
    });
}

static void hooked_tableCellPrepareForReuse(id self, SEL _cmd) {
    if (origTableCellPrepareForReuse) {
        ((void (*)(id, SEL))origTableCellPrepareForReuse)(self, _cmd);
    }
    objc_setAssociatedObject(self, kCellRecallEpochKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, kCellRecallResultKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void hooked_collCellPrepareForReuse(id self, SEL _cmd) {
    if (origCollCellPrepareForReuse) {
        ((void (*)(id, SEL))origCollCellPrepareForReuse)(self, _cmd);
    }
    objc_setAssociatedObject(self, kCellRecallEpochKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, kCellRecallResultKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void hooked_tableCellLayoutSubviews(id self, SEL _cmd) {
    if (origTableCellLayout) {
        ((void (*)(id, SEL))origTableCellLayout)(self, _cmd);
    }
    @try {
        UITableViewCell *cell = (UITableViewCell *)self;
        if (cell && cell.contentView && (!cell.window || cell.window == activeKeyWindow()) && !isKeyboardOrSystemWindowView(cell)) {
            processCellGlassAndWallpaper(cell, cell.contentView);
        }
    } @catch (NSException *e) {}
}

static void hooked_collCellLayoutSubviews(id self, SEL _cmd) {
    if (origCollCellLayout) {
        ((void (*)(id, SEL))origCollCellLayout)(self, _cmd);
    }
    @try {
        UICollectionViewCell *cell = (UICollectionViewCell *)self;
        if (cell && cell.contentView && (!cell.window || cell.window == activeKeyWindow()) && !isKeyboardOrSystemWindowView(cell)) {
            processCellGlassAndWallpaper(cell, cell.contentView);
        }
    } @catch (NSException *e) {}
}

static void hooked_collReusableLayoutSubviews(id self, SEL _cmd) {
    if (origCollReusableLayout) {
        ((void (*)(id, SEL))origCollReusableLayout)(self, _cmd);
    }
    if (![NSThread isMainThread]) return;
    if ([self isKindOfClass:[UICollectionViewCell class]]) return;
    UIView *rv = (UIView *)self;
    if ((!rv.window || rv.window == activeKeyWindow()) &&
        (loadWallpaperImage(NO) != nil || loadWallpaperImage(YES) != nil) &&
        !isInZLGSettings(rv) && !isKeyboardOrSystemWindowView(rv)) {
        rv.backgroundColor = [UIColor clearColor];
        rv.layer.backgroundColor = [UIColor clearColor].CGColor;
        rv.opaque = NO;
        for (UIView *sub in rv.subviews) {
            if (![sub isKindOfClass:[UILabel class]] && ![sub isKindOfClass:[UIImageView class]]) {
                sub.backgroundColor = [UIColor clearColor];
                sub.layer.backgroundColor = [UIColor clearColor].CGColor;
                sub.opaque = NO;
            }
        }
    }
}

static void processTabBarHierarchy(UITabBar *tabBar, UIView *view, BOOL showLabels, int depth) {
    if (!view || depth > 7) return;
    NSString *clsName = NSStringFromClass([view class]);

    if ([clsName containsString:@"Badge"] && !view.hidden && view.alpha > 0.1) {
        CGRect rectInBar = [view convertRect:view.bounds toView:tabBar];
        BOOL isSmallBadge = (rectInBar.size.width >= 6.0 && rectInBar.size.width <= 36.0 &&
                             rectInBar.size.height >= 6.0 && rectInBar.size.height <= 28.0);
        BOOL isMessagesTab = (rectInBar.origin.x < tabBar.bounds.size.width * 0.28);

        if (isSmallBadge && isMessagesTab) {
            UILabel *existingLbl = nil;
            for (UIView *bSub in view.subviews) {
                if ([bSub isKindOfClass:[UILabel class]]) {
                    existingLbl = (UILabel *)bSub;
                    break;
                }
            }
            NSInteger appBadge = [UIApplication sharedApplication].applicationIconBadgeNumber;
            NSString *itemBadge = (tabBar.items.count > 0) ? tabBar.items[0].badgeValue : nil;
            NSString *countText = nil;
            if (itemBadge.length > 0 && ![itemBadge isEqualToString:@"0"] && ![itemBadge isEqualToString:@" "]) {
                countText = itemBadge;
            } else if (existingLbl && existingLbl.text.length > 0 && ![existingLbl.text isEqualToString:@" "]) {
                countText = existingLbl.text;
            } else if (appBadge > 0) {
                countText = appBadge > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)appBadge];
            }

            if (countText.length > 0) {
                UILabel *lbl = existingLbl ?: (UILabel *)[view viewWithTag:kInjectedBadgeLabelTag];
                if (!lbl) {
                    lbl = [[UILabel alloc] initWithFrame:view.bounds];
                    lbl.tag = kInjectedBadgeLabelTag;
                    lbl.textAlignment = NSTextAlignmentCenter;
                    [view addSubview:lbl];
                }
                lbl.frame = view.bounds;
                lbl.hidden = NO;
                lbl.alpha = 1.0;
                lbl.textColor = [UIColor whiteColor];
                lbl.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightBold];
                lbl.adjustsFontSizeToFitWidth = YES;
                lbl.minimumScaleFactor = 0.65;
                lbl.text = countText;
                [view bringSubviewToFront:lbl];
            }
        }
        return;
    }

    if ([view isKindOfClass:[UILabel class]] || [clsName containsString:@"TabBarButtonLabel"]) {
        view.hidden = !showLabels;
        view.alpha = showLabels ? 1.0 : 0.0;
    }

    for (UIView *sub in view.subviews) {
        processTabBarHierarchy(tabBar, sub, showLabels, depth + 1);
    }
}

static void hooked_tabBarLayoutSubviews(id self, SEL _cmd) {
    UITabBar *tabBar = (UITabBar *)self;
    gCurrentTabBar = tabBar;

    UIColor *accent = prefAccentColor();
    if (accent) {
        applyAccentColorToTabBar(tabBar, accent);
    }

    if (gCurrentTabBarController) {
        for (UIViewController *vc in gCurrentTabBarController.viewControllers) {
            UIImage *sImg = objc_getAssociatedObject(vc, kSavedTabImageKey);
            UIImage *sSel = objc_getAssociatedObject(vc, kSavedTabSelImageKey);
            NSString *sTit = objc_getAssociatedObject(vc, kSavedVCTabTitleKey);
            if (sImg && vc.tabBarItem.image != sImg) vc.tabBarItem.image = sImg;
            if (sSel && vc.tabBarItem.selectedImage != sSel) vc.tabBarItem.selectedImage = sSel;
            if (sTit && prefShowDockLabels() && ![vc.tabBarItem.title isEqualToString:sTit]) vc.tabBarItem.title = sTit;
        }
    }

    if (!prefDisableLiquidGlass()) {
        BOOL showLabels = prefShowDockLabels();
        for (UITabBarItem *item in tabBar.items) {
            NSString *saved = objc_getAssociatedObject(item, kSavedTabTitleKey);
            if (!saved && item.title.length > 0) {
                objc_setAssociatedObject(item, kSavedTabTitleKey, item.title, OBJC_ASSOCIATION_COPY_NONATOMIC);
                saved = item.title;
            }
            if (!showLabels) {
                if (item.title != nil) item.title = nil;
            } else {
                if (saved && ![item.title isEqualToString:saved]) {
                    item.title = saved;
                }
            }
        }
    }

    if (origTabBarLayout) {
        ((void (*)(id, SEL))origTabBarLayout)(self, _cmd);
    }

    if (tabBar.gestureRecognizers.count == 0) {
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:[ZLGSettingsPresenter shared] action:@selector(handleOpenButtonTap:)];
        lp.minimumPressDuration = 0.6;
        [tabBar addGestureRecognizer:lp];
    }

    if (prefDisableLiquidGlass()) return;

    processTabBarHierarchy(tabBar, tabBar, prefShowDockLabels(), 0);
}

static void hooked_tbcSetViewControllers(id self, SEL _cmd, NSArray<UIViewController *> *viewControllers, BOOL animated) {
    UITabBarController *tbc = (UITabBarController *)self;
    gCurrentTabBarController = tbc;

    if (viewControllers.count >= 4) {
        objc_setAssociatedObject(tbc, kOriginalVCsKey, viewControllers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (UIViewController *vc in viewControllers) {
            if (vc.tabBarItem) {
                if (vc.tabBarItem.image && !objc_getAssociatedObject(vc, kSavedTabImageKey)) {
                    objc_setAssociatedObject(vc, kSavedTabImageKey, vc.tabBarItem.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (vc.tabBarItem.selectedImage && !objc_getAssociatedObject(vc, kSavedTabSelImageKey)) {
                    objc_setAssociatedObject(vc, kSavedTabSelImageKey, vc.tabBarItem.selectedImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (vc.tabBarItem.title.length > 0 && !objc_getAssociatedObject(vc, kSavedVCTabTitleKey)) {
                    objc_setAssociatedObject(vc, kSavedVCTabTitleKey, vc.tabBarItem.title, OBJC_ASSOCIATION_COPY_NONATOMIC);
                }
            }
        }
    }

    BOOL allHaveIcons = (viewControllers.count >= 4);
    for (UIViewController *vc in viewControllers) {
        if (!vc.tabBarItem || !vc.tabBarItem.image) {
            allHaveIcons = NO;
            break;
        }
    }
    NSArray<UIViewController *> *finalList = viewControllers;
    if (allHaveIcons) {
        NSArray<UIViewController *> *origVCs = objc_getAssociatedObject(tbc, kOriginalVCsKey) ?: viewControllers;
        NSMutableArray<UIViewController *> *filtered = [NSMutableArray array];
        for (NSUInteger i = 0; i < origVCs.count; i++) {
            if (!isTabIndexHidden((NSInteger)i)) {
                [filtered addObject:origVCs[i]];
            }
        }
        if (filtered.count >= 1) finalList = filtered;
    }

    if (origTBCSetVCs) {
        ((void (*)(id, SEL, NSArray *, BOOL))origTBCSetVCs)(self, _cmd, finalList, animated);
    }
}

static void hooked_tbcViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (origTBCViewWillAppear) {
        ((void (*)(id, SEL, BOOL))origTBCViewWillAppear)(self, _cmd, animated);
    }
    UITabBarController *tbc = (UITabBarController *)self;
    gCurrentTabBarController = tbc;
    if (tbc.viewControllers.count >= 4) {
        if (!objc_getAssociatedObject(tbc, kOriginalVCsKey)) {
            objc_setAssociatedObject(tbc, kOriginalVCsKey, tbc.viewControllers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        BOOL ready = YES;
        for (UIViewController *vc in tbc.viewControllers) {
            if (vc.tabBarItem) {
                if (vc.tabBarItem.image && !objc_getAssociatedObject(vc, kSavedTabImageKey)) {
                    objc_setAssociatedObject(vc, kSavedTabImageKey, vc.tabBarItem.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (vc.tabBarItem.selectedImage && !objc_getAssociatedObject(vc, kSavedTabSelImageKey)) {
                    objc_setAssociatedObject(vc, kSavedTabSelImageKey, vc.tabBarItem.selectedImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (vc.tabBarItem.title.length > 0 && !objc_getAssociatedObject(vc, kSavedVCTabTitleKey)) {
                    objc_setAssociatedObject(vc, kSavedVCTabTitleKey, vc.tabBarItem.title, OBJC_ASSOCIATION_COPY_NONATOMIC);
                }
            }
            if (!objc_getAssociatedObject(vc, kSavedTabImageKey)) ready = NO;
        }
        if (ready) applyFilteredTabsToController(tbc);
    } else {
        applyFilteredTabsToController(tbc);
    }
    __weak UITabBarController *weakTBC = tbc;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UITabBarController *stbc = weakTBC;
        if (!stbc) return;
        for (UIViewController *vc in stbc.viewControllers) {
            if (vc.tabBarItem) {
                if (vc.tabBarItem.image && !objc_getAssociatedObject(vc, kSavedTabImageKey)) {
                    objc_setAssociatedObject(vc, kSavedTabImageKey, vc.tabBarItem.image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (vc.tabBarItem.selectedImage && !objc_getAssociatedObject(vc, kSavedTabSelImageKey)) {
                    objc_setAssociatedObject(vc, kSavedTabSelImageKey, vc.tabBarItem.selectedImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (vc.tabBarItem.title.length > 0 && !objc_getAssociatedObject(vc, kSavedVCTabTitleKey)) {
                    objc_setAssociatedObject(vc, kSavedVCTabTitleKey, vc.tabBarItem.title, OBJC_ASSOCIATION_COPY_NONATOMIC);
                }
            }
        }
        applyFilteredTabsToController(stbc);
    });
}

static void hooked_tbcSetSelectedVC(id self, SEL _cmd, UIViewController *selectedVC) {
    if (origTBCSetSelectedVC) {
        ((void (*)(id, SEL, UIViewController *))origTBCSetSelectedVC)(self, _cmd, selectedVC);
    }
    UIViewController *target = selectedVC;
    if ([selectedVC isKindOfClass:[UINavigationController class]]) {
        target = ((UINavigationController *)selectedVC).topViewController;
    }
    scheduleHeaderPillRefresh(target);
}

static void hooked_tbcSetSelectedIndex(id self, SEL _cmd, NSUInteger idx) {
    if (origTBCSetSelectedIndex) {
        ((void (*)(id, SEL, NSUInteger))origTBCSetSelectedIndex)(self, _cmd, idx);
    }
    UITabBarController *tbc = (UITabBarController *)self;
    UIViewController *target = tbc.selectedViewController;
    if ([target isKindOfClass:[UINavigationController class]]) {
        target = ((UINavigationController *)target).topViewController;
    }
    if (target) {
        applyWallpaperToVC(target);
        __weak UIViewController *weakT = target;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakT) applyWallpaperToVC(weakT);
        });
    }
    scheduleHeaderPillRefresh(target);
}

static void hooked_navBarLayoutSubviews(id self, SEL _cmd) {
    if (origNavBarLayout) {
        ((void (*)(id, SEL))origNavBarLayout)(self, _cmd);
    }
    if (prefDisableLiquidGlass()) return;

    UINavigationBar *navBar = (UINavigationBar *)self;
    if (!navBar.window) return;

    UIViewController *vc = findOwningViewController(navBar);

    if (isPhotoViewerController(vc) && ((vc.view && isDarkColor(vc.view.backgroundColor)) || (navBar.superview && isDarkColor(navBar.superview.backgroundColor)))) {
        for (UIView *sub in navBar.subviews) {
            NSString *cls = NSStringFromClass([sub class]);
            if ([cls containsString:@"ButtonBar"] || [cls containsString:@"ContentView"]) {
                for (UIView *child in sub.subviews) {
                    CGRect r = [child convertRect:child.bounds toView:navBar.window];
                    if (r.origin.x < 90.0) {
                        child.hidden = YES;
                        child.alpha = 0.0;
                    }
                }
            }
        }
        return;
    }

    if (prefGlassNavBar()) {
        if (@available(iOS 15.0, *)) {
        if (!objc_getAssociatedObject(navBar, kNavGlassAppliedKey)) {
            objc_setAssociatedObject(navBar, kNavGlassAppliedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UINavigationBarAppearance *app = [[UINavigationBarAppearance alloc] init];
            [app configureWithTransparentBackground];
            app.shadowColor = [UIColor clearColor];
            navBar.standardAppearance = app;
            navBar.scrollEdgeAppearance = app;
            navBar.compactAppearance = app;
            navBar.backgroundColor = [UIColor clearColor];
        }
        }
    }
}

static void hooked_vcViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (origVCViewWillAppear) {
        ((void (*)(id, SEL, BOOL))origVCViewWillAppear)(self, _cmd, animated);
    }
    UIViewController *vc = (UIViewController *)self;
    applyWallpaperToVC(vc);
    updateHeaderGlassPillsForVC(vc);
    if ((loadWallpaperImage(NO) != nil || loadWallpaperImage(YES) != nil) && vc.isViewLoaded && !isContainerOrSystemVC(vc) && !isPhotoViewerController(vc) && !isModalPopupOrSheetVC(vc)) {
        vc.view.backgroundColor = [UIColor clearColor];
        vc.view.opaque = NO;
    }
    if ((loadWallpaperImage(NO) != nil || loadWallpaperImage(YES) != nil || prefGlassBubbles()) && vc.isViewLoaded && !isContainerOrSystemVC(vc) && !isPhotoViewerController(vc) && !isModalPopupOrSheetVC(vc)) {
        NSMutableArray<UIView *> *cq = [NSMutableArray arrayWithObject:vc.view];
        NSUInteger cIdx = 0;
        while (cIdx < cq.count && cIdx < 120) {
            UIView *cur = cq[cIdx++];
            if ([cur isKindOfClass:[UITableView class]]) {
                for (UITableViewCell *tc in ((UITableView *)cur).visibleCells) {
                    processCellGlassAndWallpaper(tc, tc.contentView);
                }
            } else if ([cur isKindOfClass:[UICollectionView class]]) {
                for (UICollectionViewCell *cc in ((UICollectionView *)cur).visibleCells) {
                    processCellGlassAndWallpaper(cc, cc.contentView);
                }
            } else if (cur.subviews.count > 0) {
                [cq addObjectsFromArray:cur.subviews];
            }
        }
    }
    scheduleHeaderPillRefresh(vc);
}

static BOOL gInVCLayoutPass = NO;
static void hooked_vcViewDidLayoutSubviews(id self, SEL _cmd) {
    if (origVCViewDidLayoutSubviews) {
        ((void (*)(id, SEL))origVCViewDidLayoutSubviews)(self, _cmd);
    }
    if (gInVCLayoutPass) return;
    gInVCLayoutPass = YES;
    UIViewController *vc = (UIViewController *)self;
    if (vc.isViewLoaded && !isContainerOrSystemVC(vc)) {
        UIView *bg = [vc.view viewWithTag:kChatWallpaperTag];
        if (bg && !rectNearlyEqual(bg.frame, vc.view.bounds)) {
            bg.frame = vc.view.bounds;
        }
    }

    if (NO && !prefDisableLiquidGlass() &&
        vc.isViewLoaded && (!vc.view.window || vc.view.window == activeKeyWindow()) &&
        !isKeyboardOrSystemWindowView(vc.view) && isChatViewController(vc) &&
        [vc.view viewWithTag:kChatInputGlassTag] == nil) {
        BOOL isDark = (vc.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        UIView *coordView = vc.view.window ?: vc.view;
        CGFloat coordH = coordView.bounds.size.height > 100.0 ? coordView.bounds.size.height : [UIScreen mainScreen].bounds.size.height;
        CGFloat coordW = coordView.bounds.size.width > 100.0 ? coordView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:vc.view];
        NSUInteger qIdx = 0;
        while (qIdx < q.count && qIdx < 800) {
            UIView *cur = q[qIdx++];
            if (cur.hidden || cur.tag == kChatWallpaperTag || cur.tag == kBubbleGlassTag || cur.tag == kChatInputGlassTag) continue;
            if ([cur isKindOfClass:[UITableView class]] || [cur isKindOfClass:[UICollectionView class]]) continue;
            BOOL isInput = ([cur isKindOfClass:[UITextView class]] || [cur isKindOfClass:[UITextField class]]) ||
                           ([cur isKindOfClass:[UILabel class]] &&
                            ([((UILabel *)cur).text isEqualToString:@"Message"] || [((UILabel *)cur).text isEqualToString:@"Nhắn tin"]));
            if (isInput && cur.bounds.size.width >= 40.0 && cur.bounds.size.height >= 14.0 && cur.bounds.size.height <= 120.0) {
                CGRect r = [cur convertRect:cur.bounds toView:coordView];
                if (r.origin.y > coordH * 0.42) {
                    UIView *p = cur.superview;
                    for (int k = 0; k < 7 && p; k++) {
                        if (p.bounds.size.height <= 160.0) {
                            p.backgroundColor = [UIColor clearColor];
                            p.opaque = NO;
                            clearInputSublayers(p.layer);
                        }
                        if (p.bounds.size.width >= coordW * 0.70 && p.bounds.size.height >= 36.0 && p.bounds.size.height <= 150.0) {
                            applyGlassToChatInputBar(p, isDark);
                            break;
                        }
                        p = p.superview;
                    }
                    break;
                }
            }
            if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
        }
    }
    updateHeaderGlassPillsForVC(vc);
    gInVCLayoutPass = NO;
}

static void hooked_vcViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (origVCViewDidAppear) {
        ((void (*)(id, SEL, BOOL))origVCViewDidAppear)(self, _cmd, animated);
    }

    ensureStatsMonitorsRunning();
            ensureAutoBackupMonitorRunning();

    UIViewController *vc = (UIViewController *)self;
    applyWallpaperToVC(vc);
    scheduleHeaderPillRefresh(vc);

    UIColor *accent = prefAccentColor();
    if (accent && vc.view) {
        if (vc.view.window) vc.view.window.tintColor = accent;
        if (vc.navigationController.navigationBar) vc.navigationController.navigationBar.tintColor = accent;
        recolorZaloBlueHierarchy(vc.view, accent, 0);
    }

    if (isSettingsViewController(vc)) {
        BOOL hasBtn = NO;
        for (UIBarButtonItem *item in vc.navigationItem.rightBarButtonItems) {
            if (item.tag == kSettingsButtonTag) {
                hasBtn = YES;
                break;
            }
        }
        if (!hasBtn) {
            UIBarButtonItem *btn = [[UIBarButtonItem alloc] initWithTitle:@"Menu Tweak"
                                                                    style:UIBarButtonItemStylePlain
                                                                   target:[ZLGSettingsPresenter shared]
                                                                   action:@selector(handleOpenButtonTap:)];
            btn.tag = kSettingsButtonTag;
            NSMutableArray *items = vc.navigationItem.rightBarButtonItems ? [vc.navigationItem.rightBarButtonItems mutableCopy] : [NSMutableArray array];
            [items insertObject:btn atIndex:0];
            vc.navigationItem.rightBarButtonItems = items;
        }
    }
}


#pragma mark - Anti-Recall, Ghost Mode, Call Confirmation & Document Picker Fix

static IMP orig_ChatUIManager_processUndo = NULL;
static IMP orig_ChatOpProc_processUndo = NULL;
static IMP orig_SendSeen_sendSeenServer = NULL;
static IMP orig_SendSeen_forceSendSeenServer = NULL;
static IMP orig_SendSeen_sendSeenMsg = NULL;
static IMP orig_SendSeen_sendSeenLastMsg = NULL;
static IMP orig_SendSeen_sendSeenEntity = NULL;
static IMP orig_ChatDataMgr_checkCanSendSeen = NULL;
static IMP orig_SocketCmd_sendStatusTyping = NULL;
static IMP orig_FeatureMgr_isEnableTyping = NULL;

static IMP orig_DocPicker_initOpenAsCopy = NULL;
static IMP orig_DocPicker_initOpen = NULL;
static IMP orig_DocPicker_initDocTypesMode = NULL;

static void hooked_ChatUIManager_processUndo(id self, SEL _cmd, id entity) {
    zlg_log(@"UNDO_UI: %@", zlg_dumpObjectSummary(entity, 12));
    if (prefAntiRecall()) {
        zlg_addRecalledIDsFromObject(entity, 0);
        zlg_refreshVisibleChatCells();
        return;
    }
    if (orig_ChatUIManager_processUndo) {
        ((void (*)(id, SEL, id))orig_ChatUIManager_processUndo)(self, _cmd, entity);
    }
}

static void hooked_ChatOpProc_processUndo(id self, SEL _cmd, id item) {
    static int undoLogCount = 0;
    if (undoLogCount < 3) {
        undoLogCount++;
        zlg_log(@"UNDO_OP: %@", zlg_dumpObjectSummary(item, 12));
        @try {
            if ([item respondsToSelector:@selector(messageID)]) {
                id midObj = [item valueForKey:@"messageID"];
                if (midObj) zlg_log(@"MSG_ID_OBJ: %@", zlg_dumpObjectSummary(midObj, 12));
            }
        } @catch (NSException *e) {}
    }
    if (prefAntiRecall()) {
        zlg_addRecalledIDsFromObject(item, 0);
        zlg_refreshVisibleChatCells();
        return;
    }
    if (orig_ChatOpProc_processUndo) {
        ((void (*)(id, SEL, id))orig_ChatOpProc_processUndo)(self, _cmd, item);
    }
}

static intptr_t hooked_SendSeen_sendSeenServer(id self, SEL _cmd) {
    if (prefGhostMode()) return 0;
    if (orig_SendSeen_sendSeenServer) {
        return ((intptr_t (*)(id, SEL))orig_SendSeen_sendSeenServer)(self, _cmd);
    }
    return 0;
}

static intptr_t hooked_SendSeen_forceSendSeenServer(id self, SEL _cmd) {
    if (prefGhostMode()) return 0;
    if (orig_SendSeen_forceSendSeenServer) {
        return ((intptr_t (*)(id, SEL))orig_SendSeen_forceSendSeenServer)(self, _cmd);
    }
    return 0;
}

static intptr_t hooked_SendSeen_sendSeenMsg(id self, SEL _cmd, intptr_t a1, intptr_t a2) {
    if (prefGhostMode()) return 0;
    if (orig_SendSeen_sendSeenMsg) {
        return ((intptr_t (*)(id, SEL, intptr_t, intptr_t))orig_SendSeen_sendSeenMsg)(self, _cmd, a1, a2);
    }
    return 0;
}

static intptr_t hooked_SendSeen_sendSeenLastMsg(id self, SEL _cmd, intptr_t a1, intptr_t a2) {
    if (prefGhostMode()) return 0;
    if (orig_SendSeen_sendSeenLastMsg) {
        return ((intptr_t (*)(id, SEL, intptr_t, intptr_t))orig_SendSeen_sendSeenLastMsg)(self, _cmd, a1, a2);
    }
    return 0;
}

static intptr_t hooked_SendSeen_sendSeenEntity(id self, SEL _cmd, intptr_t a1) {
    if (prefGhostMode()) return 0;
    if (orig_SendSeen_sendSeenEntity) {
        return ((intptr_t (*)(id, SEL, intptr_t))orig_SendSeen_sendSeenEntity)(self, _cmd, a1);
    }
    return 0;
}

static intptr_t hooked_ChatDataMgr_checkCanSendSeen(id self, SEL _cmd, intptr_t a1, intptr_t a2, intptr_t a3) {
    if (prefGhostMode()) return 0;
    if (orig_ChatDataMgr_checkCanSendSeen) {
        return ((intptr_t (*)(id, SEL, intptr_t, intptr_t, intptr_t))orig_ChatDataMgr_checkCanSendSeen)(self, _cmd, a1, a2, a3);
    }
    return 0;
}

static intptr_t hooked_SocketCmd_sendStatusTyping(id self, SEL _cmd, intptr_t a1, intptr_t a2, intptr_t a3, intptr_t a4, intptr_t a5) {
    if (prefGhostMode()) return 0;
    if (orig_SocketCmd_sendStatusTyping) {
        return ((intptr_t (*)(id, SEL, intptr_t, intptr_t, intptr_t, intptr_t, intptr_t))orig_SocketCmd_sendStatusTyping)(self, _cmd, a1, a2, a3, a4, a5);
    }
    return 0;
}

static BOOL hooked_FeatureMgr_isEnableTyping(id self, SEL _cmd) {
    if (prefGhostMode()) return NO;
    if (orig_FeatureMgr_isEnableTyping) {
        return ((BOOL (*)(id, SEL))orig_FeatureMgr_isEnableTyping)(self, _cmd);
    }
    return YES;
}

static BOOL zlg_hookInstanceMethod(NSString *clsName, NSString *selName, IMP newImp, IMP *outOrig) {
    if (*outOrig != NULL) return YES;
    Class cls = NSClassFromString(clsName);
    if (!cls) return NO;
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    *outOrig = method_getImplementation(m);
    class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
    return YES;
}

static BOOL zlg_hookClassMethod(NSString *clsName, NSString *selName, IMP newImp, IMP *outOrig) {
    if (*outOrig != NULL) return YES;
    Class cls = NSClassFromString(clsName);
    if (!cls) return NO;
    Class metaCls = object_getClass((id)cls);
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getClassMethod(cls, sel);
    if (!m) return NO;
    *outOrig = method_getImplementation(m);
    class_replaceMethod(metaCls, sel, newImp, method_getTypeEncoding(m));
    return YES;
}

static long long hooked_ZCloudFileSetting_limit(id self, SEL _cmd) {
    if (prefZCloudUnlock()) {
        return 100000000000LL; // 100 GB
    }
    if (orig_ZCloudFileLimit) {
        return ((long long (*)(id, SEL))orig_ZCloudFileLimit)(self, _cmd);
    }
    return 100000000000LL;
}

static void zlg_installFullZCloudHooks(void) {
    static NSMutableDictionary<NSString *, NSValue *> *sZCloudOrigMap = nil;
    if (!sZCloudOrigMap) sZCloudOrigMap = [NSMutableDictionary dictionary];

    BOOL hz = zlg_hookClassMethod(@"ZCloudFoundation.ZCloudFileSetting", @"zCloudFileLimitInBytes", (IMP)hooked_ZCloudFileSetting_limit, &orig_ZCloudFileLimit);

    unsigned int clsCount = 0;
    Class *classes = objc_copyClassList(&clsCount);
    if (!classes) return;

    NSArray *skipPrefixes = @[@"NS", @"UI", @"CF", @"CG", @"CA", @"CK", @"CL", @"CM", @"CN", @"CS", @"CT",
                              @"LS", @"MS", @"OS", @"PK", @"SC", @"SF", @"SK", @"SL", @"SS", @"UN", @"WK",
                              @"AV", @"AX", @"BS", @"FB", @"GT", @"ML", @"MT", @"NW", @"OB", @"PH", @"PL",
                              @"QL", @"RP", @"SA", @"SB", @"SO", @"SP", @"ST", @"SU", @"TI", @"TK", @"TX",
                              @"VC", @"VK", @"VT", @"WB", @"XP", @"ZLG", @"_"];

    int hookedMethods = hz ? 1 : 0;
    int hookedClasses = hz ? 1 : 0;

    for (unsigned int c = 0; c < clsCount; c++) {
        Class cls = classes[c];
        const char *rawName = class_getName(cls);
        if (!rawName || rawName[0] == '\0') continue;
        NSString *clsName = [NSString stringWithUTF8String:rawName];
        if (!clsName || clsName.length < 4) continue;

        BOOL skipped = NO;
        for (NSString *pf in skipPrefixes) {
            if ([clsName hasPrefix:pf]) { skipped = YES; break; }
        }
        if (skipped) continue;

        NSString *lowCls = clsName.lowercaseString;
        BOOL isZCloudCls = ([lowCls containsString:@"zcloud"] ||
                            [lowCls containsString:@"cloudfile"] ||
                            [lowCls containsString:@"cloudquota"] ||
                            [lowCls containsString:@"cloudsetting"] ||
                            [lowCls containsString:@"cloudplan"] ||
                            [lowCls containsString:@"cloudvip"] ||
                            [lowCls containsString:@"cloudpro"] ||
                            [lowCls containsString:@"cloudmedia"] ||
                            [lowCls containsString:@"cloudphoto"] ||
                            /* skip cloudbackup so server backup UI is not broken */
                            [lowCls containsString:@"cloudstorage"] ||
                            [lowCls containsString:@"cloudentitlement"] ||
                            [lowCls containsString:@"cloudfeature"]);
        BOOL isQualityCls = (!isZCloudCls && (
                            [lowCls containsString:@"mediaupload"] ||
                            [lowCls containsString:@"photoupload"] ||
                            [lowCls containsString:@"imageupload"] ||
                            [lowCls containsString:@"photosetting"] ||
                            [lowCls containsString:@"mediasetting"] ||
                            [lowCls containsString:@"imagesetting"] ||
                            [lowCls containsString:@"hdphoto"] ||
                            [lowCls containsString:@"hdimage"] ||
                            [lowCls containsString:@"originalphoto"]));
        if (!isZCloudCls && !isQualityCls) continue;
        if ([lowCls containsString:@"icloud"] || [lowCls containsString:@"cloudkit"] || [lowCls containsString:@"clouddocs"]) continue;

        BOOL anyInClass = NO;
        for (int isMeta = 0; isMeta <= 1; isMeta++) {
            Class targetCls = isMeta ? object_getClass((id)cls) : cls;
            if (!targetCls) continue;
            unsigned int mCount = 0;
            Method *methods = class_copyMethodList(targetCls, &mCount);
            if (!methods) continue;
            for (unsigned int i = 0; i < mCount; i++) {
                Method m = methods[i];
                if (method_getNumberOfArguments(m) != 2) continue; // strictly zero-arg getters only
                SEL sel = method_getName(m);
                NSString *sName = NSStringFromSelector(sel);
                NSString *low = sName.lowercaseString;
                if ([low hasPrefix:@"init"] || [low hasPrefix:@"set"] || [low hasPrefix:@"."] ||
                    [low hasPrefix:@"dealloc"] || [low hasPrefix:@"copy"] || [low hasPrefix:@"mutablecopy"] ||
                    [low isEqualToString:@"hash"] || [low isEqualToString:@"description"] ||
                    [low isEqualToString:@"debugdescription"] || [low isEqualToString:@"class"] ||
                    [low isEqualToString:@"superclass"] || [low isEqualToString:@"count"] ||
                    [low containsString:@"delete"] || [low containsString:@"remove"] ||
                    [low containsString:@"clear"] || [low containsString:@"cancel"] ||
                    [low containsString:@"stop"] || [low containsString:@"reset"] ||
                    [low containsString:@"isloading"] || [low containsString:@"isrunning"] ||
                    [low containsString:@"issyncing"] || [low containsString:@"isuploading"] ||
                    [low containsString:@"isdownloading"] || [low containsString:@"isempty"] ||
                    [low containsString:@"isopen"] || [low containsString:@"isvisible"] ||
                    [low containsString:@"isshowing"] || [low containsString:@"isdebug"] ||
                    [low containsString:@"istest"] || [low containsString:@"shouldshow"] ||
                    [low containsString:@"showalert"] || [low containsString:@"showpopup"] ||
                    [low containsString:@"showbanner"] || [low containsString:@"showtoast"] ||
                    [low containsString:@"paywall"] || [low containsString:@"upsell"] ||
                    [low containsString:@"haserror"] || [low containsString:@"iserror"] ||
                    [low containsString:@"failed"]) {
                    continue;
                }

                char *retType = method_copyReturnType(m);
                if (!retType) continue;
                char rt = retType[0];
                free(retType);

                NSString *key = [NSString stringWithFormat:@"ZC|%@|%d|%@", clsName, isMeta, sName];
                if (sZCloudOrigMap[key]) continue;

                BOOL isBoolType = (rt == 'B' || rt == 'c');
                BOOL isInt64Type = (rt == 'q' || rt == 'Q' || rt == 'l' || rt == 'L');
                BOOL isInt32Type = (rt == 'i' || rt == 'I');
                if (!isBoolType && !isInt64Type && !isInt32Type) continue;

                if (isBoolType) {
                    BOOL forceTrue = NO;
                    BOOL forceFalse = NO;
                    if ([low containsString:@"expired"] || [low containsString:@"limitreached"] ||
                        [low containsString:@"quotaexceeded"] || [low containsString:@"isoverquota"] ||
                        [low containsString:@"isfull"] || [low containsString:@"isquota"] ||
                        [low containsString:@"islocked"] || [low containsString:@"isrestricted"] ||
                        [low containsString:@"isdisabled"] || [low containsString:@"isblocked"] ||
                        [low containsString:@"needupgrade"] || [low containsString:@"requireupgrade"] ||
                        [low containsString:@"needpurchase"] || [low containsString:@"needsupgrade"] ||
                        [low containsString:@"shouldcompress"] || [low containsString:@"mustcompress"]) {
                        forceFalse = YES;
                    } else if ([low containsString:@"original"] || [low containsString:@"fullquality"] ||
                               [low containsString:@"highquality"] || [low containsString:@"fullres"] ||
                               [low containsString:@"lossless"] || [low containsString:@"hdphoto"] ||
                               [low containsString:@"hdimage"] || [low containsString:@"sendhd"] ||
                               [low containsString:@"enablehd"] || [low containsString:@"supportshd"] ||
                               [low containsString:@"allowhd"] || [low containsString:@"canuploadhd"] ||
                               [low containsString:@"canuploadoriginal"] || [low containsString:@"cansendoriginal"]) {
                        forceTrue = YES;
                    } else if (isZCloudCls && (
                               [low containsString:@"haszcloud"] || [low containsString:@"iszcloud"] ||
                               [low containsString:@"enable"] || [low containsString:@"allow"] ||
                               [low containsString:@"support"] || [low containsString:@"can"] ||
                               [low containsString:@"vip"] || [low containsString:@"premium"] ||
                               [low containsString:@"paid"] || [low containsString:@"active"] ||
                               [low containsString:@"unlocked"] || [low containsString:@"unlimited"] ||
                               [low containsString:@"nolimit"] || [low containsString:@"autoupload"])) {
                        if (![low containsString:@"disable"] && ![low containsString:@"deny"] && ![low containsString:@"block"]) {
                            forceTrue = YES;
                        }
                    }
                    if (forceTrue || forceFalse) {
                        IMP origImp = method_getImplementation(m);
                        sZCloudOrigMap[key] = [NSValue valueWithPointer:(void *)origImp];
                        BOOL retVal = forceTrue ? YES : NO;
                        IMP blk = imp_implementationWithBlock(^BOOL(id selfObj) {
                            if (prefZCloudUnlock()) return retVal;
                            NSValue *v = sZCloudOrigMap[key];
                            IMP fn = v ? (IMP)v.pointerValue : NULL;
                            return fn ? ((BOOL (*)(id, SEL))fn)(selfObj, sel) : NO;
                        });
                        class_replaceMethod(targetCls, sel, blk, method_getTypeEncoding(m));
                        hookedMethods++;
                        anyInClass = YES;
                    }
                } else if (isZCloudCls && (isInt64Type || isInt32Type)) {
                    BOOL isByteLimit = ([low containsString:@"byte"] || [low containsString:@"size"] ||
                                        [low containsString:@"quota"] || [low containsString:@"storage"] ||
                                        [low containsString:@"capacity"]);
                    BOOL isCountLimit = ([low containsString:@"maxcount"] || [low containsString:@"maxphoto"] ||
                                         [low containsString:@"maxvideo"] || [low containsString:@"maxitem"] ||
                                         [low containsString:@"limitcount"]);
                    BOOL isLimitWord = ([low containsString:@"limit"] || [low containsString:@"max"]);
                    if ((isByteLimit && isLimitWord) || isCountLimit) {
                        IMP origImp = method_getImplementation(m);
                        sZCloudOrigMap[key] = [NSValue valueWithPointer:(void *)origImp];
                        if (isInt64Type) {
                            long long targetVal = isByteLimit ? 100000000000LL : 999999LL;
                            IMP blk = imp_implementationWithBlock(^long long(id selfObj) {
                                if (prefZCloudUnlock()) return targetVal;
                                NSValue *v = sZCloudOrigMap[key];
                                IMP fn = v ? (IMP)v.pointerValue : NULL;
                                return fn ? ((long long (*)(id, SEL))fn)(selfObj, sel) : 0;
                            });
                            class_replaceMethod(targetCls, sel, blk, method_getTypeEncoding(m));
                        } else {
                            int targetVal = isByteLimit ? (int)1073741824 : 999999;
                            IMP blk = imp_implementationWithBlock(^int(id selfObj) {
                                if (prefZCloudUnlock()) return targetVal;
                                NSValue *v = sZCloudOrigMap[key];
                                IMP fn = v ? (IMP)v.pointerValue : NULL;
                                return fn ? ((int (*)(id, SEL))fn)(selfObj, sel) : 0;
                            });
                            class_replaceMethod(targetCls, sel, blk, method_getTypeEncoding(m));
                        }
                        hookedMethods++;
                        anyInClass = YES;
                    }
                }
            }
            free(methods);
        }
        if (anyInClass) hookedClasses++;
    }
    free(classes);

    static int lastLoggedCount = -1;
    if (hookedMethods != lastLoggedCount) {
        lastLoggedCount = hookedMethods;
        zlg_log(@"ZCLOUD: hooked %d methods across %d classes", hookedMethods, hookedClasses);
    }
}


static void zlg_installZaloBehaviorHooks(void) {
    zlg_installFullZCloudHooks();
    BOOL h1 = zlg_hookClassMethod(@"ChatUIManager", @"processUndoWithSocketChatEntity:", (IMP)hooked_ChatUIManager_processUndo, &orig_ChatUIManager_processUndo);
    BOOL h2 = zlg_hookInstanceMethod(@"ChatOperationProcessor", @"_processUndoMessageWithOperationItem:", (IMP)hooked_ChatOpProc_processUndo, &orig_ChatOpProc_processUndo);
    BOOL h3 = zlg_hookInstanceMethod(@"ChatSendSeenDataManager", @"sendSeenServer", (IMP)hooked_SendSeen_sendSeenServer, &orig_SendSeen_sendSeenServer);
    BOOL h4 = zlg_hookClassMethod(@"ChatSocketCmdHelper", @"sendStatusTyping:withCommand:withSubCommand:withDestType:withGlobalMessageId:", (IMP)hooked_SocketCmd_sendStatusTyping, &orig_SocketCmd_sendStatusTyping);
    static BOOL loggedHooks = NO;
    if (!loggedHooks) { loggedHooks = YES; zlg_log(@"HOOKS: undoUI=%d undoOp=%d seen=%d typing=%d", h1, h2, h3, h4); }

    zlg_hookInstanceMethod(@"ChatSendSeenDataManager", @"sendSeenServer", (IMP)hooked_SendSeen_sendSeenServer, &orig_SendSeen_sendSeenServer);
    zlg_hookInstanceMethod(@"ChatSendSeenDataManager", @"forceSendSeenServer", (IMP)hooked_SendSeen_forceSendSeenServer, &orig_SendSeen_forceSendSeenServer);
    zlg_hookInstanceMethod(@"ChatSendSeenDataManager", @"_sendSeenMessageWithSeenData:messageType:", (IMP)hooked_SendSeen_sendSeenMsg, &orig_SendSeen_sendSeenMsg);
    zlg_hookInstanceMethod(@"ChatSendSeenDataManager", @"sendSeenLastMessageWithThreadIds:withMessageType:", (IMP)hooked_SendSeen_sendSeenLastMsg, &orig_SendSeen_sendSeenLastMsg);
    zlg_hookInstanceMethod(@"ChatSendSeenDataManager", @"sendSeenWithChatEntity:", (IMP)hooked_SendSeen_sendSeenEntity, &orig_SendSeen_sendSeenEntity);
    zlg_hookInstanceMethod(@"ChatDataManager", @"checkCanSendSeenInboxEntity:messageType:withToUserId:", (IMP)hooked_ChatDataMgr_checkCanSendSeen, &orig_ChatDataMgr_checkCanSendSeen);
    zlg_hookClassMethod(@"ChatSocketCmdHelper", @"sendStatusTyping:withCommand:withSubCommand:withDestType:withGlobalMessageId:", (IMP)hooked_SocketCmd_sendStatusTyping, &orig_SocketCmd_sendStatusTyping);
    zlg_hookInstanceMethod(@"FeatureManager", @"isEnableTypingMessage", (IMP)hooked_FeatureMgr_isEnableTyping, &orig_FeatureMgr_isEnableTyping);

    static NSMutableDictionary<NSString *, NSValue *> *sDynOrigMap = nil;
    if (!sDynOrigMap) sDynOrigMap = [NSMutableDictionary dictionary];

    // Dynamic Anti-Recall scan for local UI/DB undo mutations (keeps own recalled messages visible too)
    NSArray *undoClasses = @[@"ChatUIManager", @"ChatOperationProcessor", @"ChatDataManager", @"ChatMessageManager", @"ChatDatabaseManager", @"ChatDBManager"];
    static int undoDynLogCount = 0;
    for (NSString *clsName in undoClasses) {
        Class cls = NSClassFromString(clsName);
        if (!cls) continue;
        for (int isMeta = 0; isMeta <= 1; isMeta++) {
            Class targetCls = isMeta ? object_getClass((id)cls) : cls;
            unsigned int mCount = 0;
            Method *methods = class_copyMethodList(targetCls, &mCount);
            if (!methods) continue;
            for (unsigned int i = 0; i < mCount; i++) {
                SEL sel = method_getName(methods[i]);
                NSString *sName = NSStringFromSelector(sel);
                NSString *low = sName.lowercaseString;
                if (![low containsString:@"undo"] && ![low containsString:@"recall"]) continue;
                if ([low containsString:@"send"] || [low containsString:@"request"] || [low containsString:@"socket"] ||
                    [low containsString:@"cmd"] || [low containsString:@"emit"] || [low containsString:@"can"] ||
                    [low containsString:@"enable"] || [low containsString:@"allow"] || [low containsString:@"alert"] ||
                    [low containsString:@"menu"] || [low containsString:@"sheet"] || [low containsString:@"confirm"] ||
                    [low containsString:@"copy"] || [low containsString:@"button"] || [low containsString:@"title"] ||
                    [low containsString:@"text"] || [low containsString:@"icon"] || [low containsString:@"image"] ||
                    [low containsString:@"nsundo"] || [low containsString:@"manager"] || [low hasPrefix:@"is"]) {
                    continue;
                }
                BOOL isMutator = ([low containsString:@"process"] || [low containsString:@"update"] ||
                                  [low containsString:@"handle"] || [low containsString:@"mark"] ||
                                  [low containsString:@"save"] || [low containsString:@"replace"] ||
                                  [low containsString:@"apply"] || [low containsString:@"didreceive"] ||
                                  [low containsString:@"onundo"] || [low containsString:@"onrecall"]);
                if (!isMutator) continue;
                NSString *key = [NSString stringWithFormat:@"UNDO|%@|%d|%@", clsName, isMeta, sName];
                if (sDynOrigMap[key]) continue;
                IMP origImp = method_getImplementation(methods[i]);
                if (origImp == (IMP)hooked_ChatUIManager_processUndo || origImp == (IMP)hooked_ChatOpProc_processUndo) continue;
                sDynOrigMap[key] = [NSValue valueWithPointer:(void *)origImp];

                unsigned int numArgs = method_getNumberOfArguments(methods[i]);
                BOOL arg2Obj = NO, arg3Obj = NO, arg4Obj = NO;
                if (numArgs > 2) { char *t = method_copyArgumentType(methods[i], 2); if (t) { arg2Obj = (t[0] == '@'); free(t); } }
                if (numArgs > 3) { char *t = method_copyArgumentType(methods[i], 3); if (t) { arg3Obj = (t[0] == '@'); free(t); } }
                if (numArgs > 4) { char *t = method_copyArgumentType(methods[i], 4); if (t) { arg4Obj = (t[0] == '@'); free(t); } }

                IMP blockImp = imp_implementationWithBlock(^intptr_t(id selfObj, intptr_t a1, intptr_t a2, intptr_t a3, intptr_t a4, intptr_t a5) {
                    if (prefAntiRecall()) {
                        if (undoDynLogCount < 15) {
                            undoDynLogCount++;
                            zlg_log(@"UNDO_LOCAL: %@.%@", clsName, sName);
                        }
                        if (arg2Obj && a1) zlg_addRecalledIDsFromObject((__bridge id)(void *)a1, 0);
                        if (arg3Obj && a2) zlg_addRecalledIDsFromObject((__bridge id)(void *)a2, 0);
                        if (arg4Obj && a3) zlg_addRecalledIDsFromObject((__bridge id)(void *)a3, 0);
                        zlg_refreshVisibleChatCells();
                        return 0;
                    }
                    NSValue *v = sDynOrigMap[key];
                    IMP fn = v ? (IMP)v.pointerValue : NULL;
                    if (fn) {
                        return ((intptr_t (*)(id, SEL, intptr_t, intptr_t, intptr_t, intptr_t, intptr_t))fn)(selfObj, sel, a1, a2, a3, a4, a5);
                    }
                    return 0;
                });
                class_replaceMethod(targetCls, sel, blockImp, method_getTypeEncoding(methods[i]));
            }
            free(methods);
        }
    }
    NSArray *targetClasses = @[@"ChatSendSeenDataManager", @"ChatDataManager", @"ChatSocketCmdHelper", @"ChatSocketManager", @"ZaloSocketManager", @"PresenceManager", @"UserOnlineStatusManager", @"ChatPresenceManager", @"UserStatusManager"];
    for (NSString *clsName in targetClasses) {
        Class cls = NSClassFromString(clsName);
        if (!cls) continue;
        for (int isMeta = 0; isMeta <= 1; isMeta++) {
            Class targetCls = isMeta ? object_getClass((id)cls) : cls;
            unsigned int mCount = 0;
            Method *methods = class_copyMethodList(targetCls, &mCount);
            if (!methods) continue;
            for (unsigned int i = 0; i < mCount; i++) {
                SEL sel = method_getName(methods[i]);
                NSString *sName = NSStringFromSelector(sel);
                NSString *low = sName.lowercaseString;
                BOOL isSeen = ([low containsString:@"sendseen"] || [low containsString:@"readreceipt"] || [low containsString:@"markasread"]);
                BOOL isTyping = ([low containsString:@"statustyping"] || [low containsString:@"sendtyping"] || [low containsString:@"typingstatus"]);
                BOOL isOnline = ([low containsString:@"sendonline"] || [low containsString:@"sendpresence"] || [low containsString:@"sendactive"] || [low containsString:@"updateonlinestatus"] || [low containsString:@"senduserstatus"]);
                if (!isSeen && !isTyping && !isOnline) continue;
                NSString *key = [NSString stringWithFormat:@"%@|%d|%@", clsName, isMeta, sName];
                if (sDynOrigMap[key]) continue;
                IMP origImp = method_getImplementation(methods[i]);
                sDynOrigMap[key] = [NSValue valueWithPointer:(void *)origImp];
                IMP blockImp = imp_implementationWithBlock(^intptr_t(id selfObj, intptr_t a1, intptr_t a2, intptr_t a3, intptr_t a4, intptr_t a5) {
                    if (prefGhostMode()) return 0;
                    NSValue *v = sDynOrigMap[key];
                    IMP fn = v ? (IMP)v.pointerValue : NULL;
                    if (fn) {
                        return ((intptr_t (*)(id, SEL, intptr_t, intptr_t, intptr_t, intptr_t, intptr_t))fn)(selfObj, sel, a1, a2, a3, a4, a5);
                    }
                    return 0;
                });
                class_replaceMethod(targetCls, sel, blockImp, method_getTypeEncoding(methods[i]));
            }
            free(methods);
        }
    }
}

static id hooked_DocPicker_initOpenAsCopy(id self, SEL _cmd, id types, BOOL asCopy) {
    if (orig_DocPicker_initOpenAsCopy) {
        return ((id (*)(id, SEL, id, BOOL))orig_DocPicker_initOpenAsCopy)(self, _cmd, types, YES);
    }
    return self;
}

static id hooked_DocPicker_initOpen(id self, SEL _cmd, id types) {
    if ([self respondsToSelector:@selector(initForOpeningContentTypes:asCopy:)] && orig_DocPicker_initOpenAsCopy) {
        return ((id (*)(id, SEL, id, BOOL))orig_DocPicker_initOpenAsCopy)(self, @selector(initForOpeningContentTypes:asCopy:), types, YES);
    }
    if (orig_DocPicker_initOpen) {
        return ((id (*)(id, SEL, id))orig_DocPicker_initOpen)(self, _cmd, types);
    }
    return self;
}

static id hooked_DocPicker_initDocTypesMode(id self, SEL _cmd, id types, NSUInteger mode) {
    NSUInteger fixedMode = (mode == UIDocumentPickerModeOpen) ? UIDocumentPickerModeImport : mode;
    if (orig_DocPicker_initDocTypesMode) {
        return ((id (*)(id, SEL, id, NSUInteger))orig_DocPicker_initDocTypesMode)(self, _cmd, types, fixedMode);
    }
    return self;
}

static BOOL zlg_shouldInterceptCallControl(UIControl *ctrl, SEL action, void (^confirmBlock)(void)) {
    if (!prefCallConfirm() || gZLGAllowCallBypass || ![NSThread isMainThread] || !ctrl || !ctrl.window) return NO;
    if (isInZLGSettings(ctrl) || isKeyboardOrSystemWindowView(ctrl)) return NO;
    UIViewController *vc = findOwningViewController(ctrl);
    UIViewController *chatVC = vc;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        chatVC = ((UINavigationController *)vc).topViewController;
    }
    if (!chatVC || isContainerOrSystemVC(chatVC)) {
        chatVC = zlg_activeLeafViewController();
    }
    if (!chatVC || !isChatViewController(chatVC)) return NO;

    CGFloat screenW = ctrl.window.bounds.size.width > 0 ? ctrl.window.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    CGFloat safeTop = 48.0;
    if (@available(iOS 11.0, *)) {
        if (ctrl.window.safeAreaInsets.top > 20.0) safeTop = ctrl.window.safeAreaInsets.top;
    }
    CGRect r = [ctrl convertRect:ctrl.bounds toView:ctrl.window];
    CGFloat cx = CGRectGetMidX(r);
    if (r.origin.y < safeTop + 68.0 && r.size.width > 10.0 && r.size.width <= 72.0 && r.size.height > 10.0 && r.size.height <= 72.0) {
        NSString *actStr = action ? NSStringFromSelector(action) : @"";
        NSString *btnTitle = @"";
        if ([ctrl isKindOfClass:[UIButton class]]) {
            btnTitle = ((UIButton *)ctrl).currentTitle ?: @"";
        }
        NSString *accStr = [NSString stringWithFormat:@"%@ %@ %@", ctrl.accessibilityLabel ?: @"", ctrl.accessibilityIdentifier ?: @"", btnTitle];
        NSString *combined = [NSString stringWithFormat:@"%@ %@", actStr, accStr];
        BOOL looksLikeCall = ([combined localizedCaseInsensitiveContainsString:@"call"] ||
                              [combined localizedCaseInsensitiveContainsString:@"video"] ||
                              [combined localizedCaseInsensitiveContainsString:@"phone"] ||
                              [combined localizedCaseInsensitiveContainsString:@"gọi"]);
        BOOL excluded = ([combined localizedCaseInsensitiveContainsString:@"recall"] ||
                         [combined localizedCaseInsensitiveContainsString:@"back"] ||
                         [combined localizedCaseInsensitiveContainsString:@"close"] ||
                         [combined localizedCaseInsensitiveContainsString:@"search"] ||
                         [combined localizedCaseInsensitiveContainsString:@"menu"] ||
                         [combined localizedCaseInsensitiveContainsString:@"info"] ||
                         [combined localizedCaseInsensitiveContainsString:@"more"] ||
                         [combined localizedCaseInsensitiveContainsString:@"setting"] ||
                         [combined localizedCaseInsensitiveContainsString:@"list"] ||
                         [combined localizedCaseInsensitiveContainsString:@"save"] ||
                         [combined localizedCaseInsensitiveContainsString:@"lưu"] ||
                         [combined localizedCaseInsensitiveContainsString:@"done"] ||
                         [combined localizedCaseInsensitiveContainsString:@"xong"] ||
                         [combined localizedCaseInsensitiveContainsString:@"cancel"] ||
                         [combined localizedCaseInsensitiveContainsString:@"hủy"] ||
                         [combined localizedCaseInsensitiveContainsString:@"edit"] ||
                         [combined localizedCaseInsensitiveContainsString:@"sửa"] ||
                         [combined localizedCaseInsensitiveContainsString:@"share"] ||
                         [combined localizedCaseInsensitiveContainsString:@"delete"] ||
                         [combined localizedCaseInsensitiveContainsString:@"xóa"] ||
                         [combined localizedCaseInsensitiveContainsString:@"send"] ||
                         [combined localizedCaseInsensitiveContainsString:@"gửi"] ||
                         [combined localizedCaseInsensitiveContainsString:@"add"] ||
                         [combined localizedCaseInsensitiveContainsString:@"thêm"] ||
                         [combined localizedCaseInsensitiveContainsString:@"download"] ||
                         [combined localizedCaseInsensitiveContainsString:@"tải"] ||
                         [combined localizedCaseInsensitiveContainsString:@"copy"] ||
                         [combined localizedCaseInsensitiveContainsString:@"filter"] ||
                         [combined localizedCaseInsensitiveContainsString:@"photo"] ||
                         [combined localizedCaseInsensitiveContainsString:@"image"]);
        BOOL isTopRightCallSlot = (cx > screenW * 0.52 && cx < screenW - 44.0) && (btnTitle.length == 0);
        if ((looksLikeCall || isTopRightCallSlot) && !excluded) {
            UIViewController *presenter = topMostViewController() ?: chatVC;
            if (presenter && ![presenter isKindOfClass:[UIAlertController class]]) {
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Xác nhận cuộc gọi"
                                                                            message:@"Bạn có chắc muốn thực hiện cuộc gọi này không?"
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [ac addAction:[UIAlertAction actionWithTitle:@"Gọi ngay" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
                    gZLGAllowCallBypass = YES;
                    if (confirmBlock) confirmBlock();
                    gZLGAllowCallBypass = NO;
                }]];
                [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
                [presenter presentViewController:ac animated:YES completion:nil];
                return YES;
            }
        }
    }
    return NO;
}

static void hooked_controlSendAction(id self, SEL _cmd, SEL action, id target, UIEvent *event) {
    if ([self isKindOfClass:[UIControl class]]) {
        BOOL intercepted = zlg_shouldInterceptCallControl((UIControl *)self, action, ^{
            if (origControlSendAction) {
                ((void (*)(id, SEL, SEL, id, UIEvent *))origControlSendAction)(self, _cmd, action, target, event);
            }
        });
        if (intercepted) return;
    }
    if (origControlSendAction) {
        ((void (*)(id, SEL, SEL, id, UIEvent *))origControlSendAction)(self, _cmd, action, target, event);
    }
}

static void hooked_controlSendUIAction(id self, SEL _cmd, id uiAction) {
    if ([self isKindOfClass:[UIControl class]]) {
        BOOL intercepted = zlg_shouldInterceptCallControl((UIControl *)self, NULL, ^{
            if (origControlSendUIAction) {
                ((void (*)(id, SEL, id))origControlSendUIAction)(self, _cmd, uiAction);
            }
        });
        if (intercepted) return;
    }
    if (origControlSendUIAction) {
        ((void (*)(id, SEL, id))origControlSendUIAction)(self, _cmd, uiAction);
    }
}

static __weak UIView *gZLGCallTapTargetView = nil;
static BOOL gZLGShowingCallAlert = NO;

static void zlg_triggerCallControlOrGesture(UIView *v) {
    if (!v) return;
    UIView *cur = v;
    for (int i = 0; i < 6 && cur; i++) {
        if ([cur isKindOfClass:[UIControl class]]) {
            UIControl *ctrl = (UIControl *)cur;
            if (ctrl.allTargets.count > 0) {
                [ctrl sendActionsForControlEvents:UIControlEventTouchUpInside];
                return;
            }
        }
        for (UIGestureRecognizer *gr in cur.gestureRecognizers) {
            if ([gr isKindOfClass:[UITapGestureRecognizer class]]) {
                @try {
                    NSArray *targets = [gr valueForKey:@"_targets"];
                    for (id targetPair in targets) {
                        id target = [targetPair valueForKey:@"_target"];
                        SEL action = NULL;
                        Ivar actIvar = class_getInstanceVariable([targetPair class], "_action");
                        if (actIvar) {
                            action = *(SEL *)((const char *)(__bridge const void *)targetPair + ivar_getOffset(actIvar));
                        }
                        if (target && action && [target respondsToSelector:action]) {
                            ((void (*)(id, SEL, id))objc_msgSend)(target, action, gr);
                            return;
                        }
                    }
                } @catch (NSException *e) {}
            }
        }
        cur = cur.superview;
    }
}

static void hooked_windowSendEvent(id self, SEL _cmd, UIEvent *event) {
    if (prefCallConfirm() && !gZLGAllowCallBypass && !gZLGShowingCallAlert &&
        event && event.type == UIEventTypeTouches && [self isKindOfClass:[UIWindow class]]) {
        UIWindow *win = (UIWindow *)self;
        if (win == activeKeyWindow() && event.allTouches.count == 1) {
            UITouch *touch = event.allTouches.anyObject;
            UIViewController *leafVC = zlg_activeLeafViewController();
            UIViewController *topVC = topMostViewController() ?: leafVC;
            BOOL blockedTop = !leafVC || [leafVC isKindOfClass:[UIAlertController class]] ||
                              [leafVC isKindOfClass:[ZLGSettingsViewController class]] ||
                              !isChatViewController(leafVC);
            CGPoint pt = [touch locationInView:win];
            CGFloat screenW = win.bounds.size.width > 0 ? win.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
            CGFloat safeTop = 48.0;
            if (@available(iOS 11.0, *)) {
                if (win.safeAreaInsets.top > 20.0) safeTop = win.safeAreaInsets.top;
            }
            BOOL inCallHeaderZone = (pt.y >= safeTop - 8.0 && pt.y <= safeTop + 62.0 &&
                                     pt.x >= screenW * 0.54 && pt.x <= screenW - 44.0);
            if (!blockedTop && (inCallHeaderZone || gZLGCallTapTargetView != nil)) {
                if (touch.phase == UITouchPhaseBegan && pt.y < safeTop + 70.0 && pt.x > screenW * 0.45) {
                    UIView *dbgHit = [win hitTest:pt withEvent:nil];
                    zlg_log(@"TOP_TAP pt=(%.1f,%.1f) safeTop=%.1f w=%.1f inZone=%d hit=%@", pt.x, pt.y, safeTop, screenW, inCallHeaderZone, dbgHit ? NSStringFromClass([dbgHit class]) : @"nil");
                }
                if (touch.phase == UITouchPhaseBegan && inCallHeaderZone) {
                    UIView *hit = [win hitTest:pt withEvent:nil];
                    if (hit && !isInZLGSettings(hit)) {
                        gZLGCallTapTargetView = hit;
                        return; // Eat touch
                    }
                } else if (gZLGCallTapTargetView && (touch.phase == UITouchPhaseMoved || touch.phase == UITouchPhaseStationary)) {
                    return; // Eat touch
                } else if (gZLGCallTapTargetView && (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled)) {
                    UIView *savedView = gZLGCallTapTargetView;
                    gZLGCallTapTargetView = nil;
                    if (touch.phase == UITouchPhaseEnded && inCallHeaderZone) {
                        gZLGShowingCallAlert = YES;
                        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Xác nhận cuộc gọi"
                                                                                    message:@"Bạn có chắc muốn thực hiện cuộc gọi này không?"
                                                                             preferredStyle:UIAlertControllerStyleAlert];
                        [ac addAction:[UIAlertAction actionWithTitle:@"Gọi ngay" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
                            gZLGShowingCallAlert = NO;
                            gZLGAllowCallBypass = YES;
                            zlg_triggerCallControlOrGesture(savedView);
                            gZLGAllowCallBypass = NO;
                        }]];
                        [ac addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull a) {
                            gZLGShowingCallAlert = NO;
                        }]];
                        [topVC presentViewController:ac animated:YES completion:nil];
                    }
                    return; // Eat touch
                }
            }
        }
    }
    if (origWindowSendEvent) {
        ((void (*)(id, SEL, UIEvent *))origWindowSendEvent)(self, _cmd, event);
    }
}

static void hooked_UNContentSetSound(id self, SEL _cmd, UNNotificationSound *sound) {
    @try {
        NSString *fn = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomNotifSoundFile];
        if (fn.length > 0 && zlg_customSoundPathForKey(kPrefCustomNotifSoundFile)) {
            UNNotificationSound *customSound = [UNNotificationSound soundNamed:fn];
            if (customSound) sound = customSound;
        }
    } @catch (NSException *e) {}
    if (orig_UNContentSetSound) {
        ((void (*)(id, SEL, UNNotificationSound *))orig_UNContentSetSound)(self, _cmd, sound);
    }
}

static id hooked_AVAudioPlayerInitURL(id self, SEL _cmd, NSURL *url, NSError **outError) {
    if (url && url.isFileURL) {
        NSString *low = url.lastPathComponent.lowercaseString;
        BOOL looksRing = ([low containsString:@"ring"] || [low containsString:@"call"] || [low containsString:@"dial"] || [low containsString:@"voip"] || [low containsString:@"incoming"]);
        BOOL looksNotif = (!looksRing && ([low containsString:@"notif"] || [low containsString:@"msg"] || [low containsString:@"message"] || [low containsString:@"alert"] || [low containsString:@"ding"] || [low containsString:@"pop"] || [low containsString:@"receive"] || [low containsString:@"tone"]));
        if (looksRing) {
            NSString *rp = zlg_customSoundPathForKey(kPrefCustomRingtoneFile);
            if (rp) url = [NSURL fileURLWithPath:rp];
        } else if (looksNotif) {
            NSString *np = zlg_customSoundPathForKey(kPrefCustomNotifSoundFile);
            if (np) url = [NSURL fileURLWithPath:np];
        }
    }
    if (orig_AVAudioPlayerInitURL) {
        return ((id (*)(id, SEL, NSURL *, NSError **))orig_AVAudioPlayerInitURL)(self, _cmd, url, outError);
    }
    return self;
}

static void hooked_CXConfigSetRingtone(id self, SEL _cmd, NSString *ringtoneSound) {
    NSString *fn = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomRingtoneFile];
    if (fn.length > 0 && zlg_customSoundPathForKey(kPrefCustomRingtoneFile)) {
        ringtoneSound = fn;
    }
    if (orig_CXConfigSetRingtone) {
        ((void (*)(id, SEL, NSString *))orig_CXConfigSetRingtone)(self, _cmd, ringtoneSound);
    }
}

static id hooked_UNRequestWithID(id self, SEL _cmd, NSString *identifier, UNNotificationContent *content, UNNotificationTrigger *trigger) {
    @try {
        NSString *fn = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomNotifSoundFile];
        if (fn.length > 0 && zlg_customSoundPathForKey(kPrefCustomNotifSoundFile) && content) {
            UNNotificationSound *customSound = [UNNotificationSound soundNamed:fn];
            if (customSound) {
                UNMutableNotificationContent *mc = [content mutableCopy];
                if (mc) {
                    mc.sound = customSound;
                    content = mc;
                }
            }
        }
    } @catch (NSException *e) {}
    if (orig_UNRequestWithID) {
        return ((id (*)(id, SEL, NSString *, UNNotificationContent *, UNNotificationTrigger *))orig_UNRequestWithID)(self, _cmd, identifier, content, trigger);
    }
    return nil;
}

static id hooked_AVAudioPlayerInitURLHint(id self, SEL _cmd, NSURL *url, NSString *utiString, NSError **outError) {
    if (url && url.isFileURL) {
        NSString *low = url.lastPathComponent.lowercaseString;
        BOOL looksRing = ([low containsString:@"ring"] || [low containsString:@"call"] || [low containsString:@"dial"] || [low containsString:@"voip"] || [low containsString:@"incoming"]);
        BOOL looksNotif = (!looksRing && ([low containsString:@"notif"] || [low containsString:@"msg"] || [low containsString:@"message"] || [low containsString:@"alert"] || [low containsString:@"ding"] || [low containsString:@"pop"] || [low containsString:@"receive"] || [low containsString:@"tone"]));
        if (looksRing) {
            NSString *rp = zlg_customSoundPathForKey(kPrefCustomRingtoneFile);
            if (rp) { url = [NSURL fileURLWithPath:rp]; utiString = nil; }
        } else if (looksNotif) {
            NSString *np = zlg_customSoundPathForKey(kPrefCustomNotifSoundFile);
            if (np) { url = [NSURL fileURLWithPath:np]; utiString = nil; }
        }
    }
    if (orig_AVAudioPlayerInitURLHint) {
        return ((id (*)(id, SEL, NSURL *, NSString *, NSError **))orig_AVAudioPlayerInitURLHint)(self, _cmd, url, utiString, outError);
    }
    return self;
}

static NSString *hooked_CXConfigGetRingtone(id self, SEL _cmd) {
    NSString *fn = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomRingtoneFile];
    if (fn.length > 0 && zlg_customSoundPathForKey(kPrefCustomRingtoneFile)) {
        return fn;
    }
    if (orig_CXConfigGetRingtone) {
        return ((NSString *(*)(id, SEL))orig_CXConfigGetRingtone)(self, _cmd);
    }
    return nil;
}

static void hooked_CXReportIncomingCall(id self, SEL _cmd, NSUUID *uuid, id update, id completion) {
    NSString *fn = [[NSUserDefaults standardUserDefaults] stringForKey:kPrefCustomRingtoneFile];
    if (fn.length > 0 && zlg_customSoundPathForKey(kPrefCustomRingtoneFile)) {
        @try {
            CXProviderConfiguration *cfg = [self valueForKey:@"configuration"];
            if (cfg) cfg.ringtoneSound = fn;
        } @catch (NSException *e) {}
    }
    if (orig_CXReportIncomingCall) {
        ((void (*)(id, SEL, NSUUID *, id, id))orig_CXReportIncomingCall)(self, _cmd, uuid, update, completion);
    }
}


static NSInteger (*orig_INPreferences_siriAuthStatus)(id, SEL) = NULL;
static void (*orig_INPreferences_assertSiriEntitlement)(id, SEL) = NULL;
static void (*orig_INPreferences_requestSiriAuth)(id, SEL, void (^)(NSInteger)) = NULL;

static NSInteger hooked_INPreferences_siriAuthStatus(id self, SEL _cmd) {
    // Keep normal Siri behavior if entitlement exists; otherwise safely skip Siri.
    if (orig_INPreferences_siriAuthStatus) {
        @try {
            return orig_INPreferences_siriAuthStatus(self, _cmd);
        } @catch (NSException *e) {
            return 0; // INSiriAuthorizationStatusNotDetermined
        }
    }
    return 0;
}

static void hooked_INPreferences_assertSiriEntitlement(id self, SEL _cmd) {
    if (orig_INPreferences_assertSiriEntitlement) {
        @try {
            orig_INPreferences_assertSiriEntitlement(self, _cmd);
        } @catch (NSException *e) {
            // Missing com.apple.developer.siri entitlement: ignore instead of crashing.
        }
    }
}

static void hooked_INPreferences_throwMissingSiriEntitlement(id self, SEL _cmd) {
    // No-op: prevents SIGABRT when IPA is re-signed without Siri entitlement.
}

static void hooked_INPreferences_requestSiriAuth(id self, SEL _cmd, void (^completion)(NSInteger)) {
    if (orig_INPreferences_requestSiriAuth) {
        @try {
            orig_INPreferences_requestSiriAuth(self, _cmd, completion);
            return;
        } @catch (NSException *e) {
            // Fall through to safe callback
        }
    }
    if (completion) {
        completion(0);
    }
}

static void zlg_installSiriEntitlementCrashGuard(void) {
    static BOOL sInstalled = NO;
    if (sInstalled) return;
    Class cls = NSClassFromString(@"INPreferences");
    if (!cls) return;
    sInstalled = YES;
    Method mThrow = class_getInstanceMethod(cls, NSSelectorFromString(@"_THROW_EXCEPTION_FOR_PROCESS_MISSING_ENTITLEMENT_com_apple_developer_siri"));
    if (mThrow) {
        method_setImplementation(mThrow, (IMP)hooked_INPreferences_throwMissingSiriEntitlement);
    }
    Method mAssert = class_getInstanceMethod(cls, NSSelectorFromString(@"assertThisProcessHasSiriEntitlement"));
    if (mAssert) {
        orig_INPreferences_assertSiriEntitlement = (void (*)(id, SEL))method_getImplementation(mAssert);
        method_setImplementation(mAssert, (IMP)hooked_INPreferences_assertSiriEntitlement);
    }
    Method mStatus = class_getClassMethod(cls, NSSelectorFromString(@"siriAuthorizationStatus"));
    if (mStatus) {
        orig_INPreferences_siriAuthStatus = (NSInteger (*)(id, SEL))method_getImplementation(mStatus);
        method_setImplementation(mStatus, (IMP)hooked_INPreferences_siriAuthStatus);
    }
    Method mReq = class_getClassMethod(cls, NSSelectorFromString(@"requestSiriAuthorization:"));
    if (mReq) {
        orig_INPreferences_requestSiriAuth = (void (*)(id, SEL, void (^)(NSInteger)))method_getImplementation(mReq);
        method_setImplementation(mReq, (IMP)hooked_INPreferences_requestSiriAuth);
    }
}

static void swizzleMethod(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *outOrig = method_getImplementation(m);
    method_setImplementation(m, newImp);
}


#pragma mark - Custom Imported Font

static NSString *zlg_fontsDir(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"ZLGFonts"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

static BOOL zlg_shouldSkipFontName(NSString *name) {
    if (!name || name.length == 0) return YES;
    NSString *low = name.lowercaseString;
    if ([low containsString:@"emoji"] ||
        [low containsString:@"symbol"] ||
        [low containsString:@"awesome"] ||
        [low containsString:@"icomoon"] ||
        [low containsString:@"glyph"] ||
        [low containsString:@"icon"] ||
        [low containsString:@"dingbat"] ||
        [low containsString:@"zapf"] ||
        [low containsString:@"zalo"] ||
        [low containsString:@"zds"] ||
        [low containsString:@"ionicons"] ||
        [low containsString:@"material"]) {
        return YES;
    }
    return NO;
}

static BOOL zlg_registerFontFileAtURL(NSURL *url, NSString **outPSName, NSString **outErr) {
    if (!url) {
        if (outErr) *outErr = @"Đường dẫn file font không hợp lệ.";
        return NO;
    }
    CFArrayRef descs = CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)url);
    NSString *psName = nil;
    if (descs && CFArrayGetCount(descs) > 0) {
        CTFontDescriptorRef d = (CTFontDescriptorRef)CFArrayGetValueAtIndex(descs, 0);
        if (d) {
            CFStringRef cfName = (CFStringRef)CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute);
            if (cfName) {
                psName = [(__bridge NSString *)cfName copy];
                CFRelease(cfName);
            }
        }
    }
    if (descs) CFRelease(descs);
    if (!psName || psName.length == 0) {
        if (outErr) *outErr = @"Không đọc được tên PostScript từ file font (.ttf/.otf/.ttc).";
        return NO;
    }
    CFErrorRef cfErr = NULL;
    BOOL regOK = CTFontManagerRegisterFontsForURL((__bridge CFURLRef)url, kCTFontManagerScopeProcess, &cfErr);
    if (!regOK && cfErr) {
        CFIndex code = CFErrorGetCode(cfErr);
        // kCTFontManagerErrorAlreadyRegistered (105) is fine
        if (code == kCTFontManagerErrorAlreadyRegistered || code == 105) {
            regOK = YES;
        } else {
            if (outErr) *outErr = (__bridge_transfer NSString *)CFErrorCopyDescription(cfErr) ?: @"Đăng ký font thất bại.";
        }
        CFRelease(cfErr);
    }
    if (regOK && outPSName) *outPSName = psName;
    return regOK;
}

static void zlg_loadAndRegisterCustomFont(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *fileName = [ud stringForKey:kPrefCustomFontFile];
    NSString *psName = [ud stringForKey:kPrefCustomFontName];
    if (!fileName || fileName.length == 0 || !psName || psName.length == 0) {
        gZLGActiveCustomFontPSName = nil;
        return;
    }
    NSString *fullPath = [zlg_fontsDir() stringByAppendingPathComponent:fileName];
    if (![[NSFileManager defaultManager] fileExistsAtPath:fullPath]) {
        gZLGActiveCustomFontPSName = nil;
        return;
    }
    NSURL *url = [NSURL fileURLWithPath:fullPath];
    NSString *loadedPS = nil;
    NSString *err = nil;
    if (zlg_registerFontFileAtURL(url, &loadedPS, &err) && loadedPS.length > 0) {
        gZLGActiveCustomFontPSName = loadedPS;
    } else {
        gZLGActiveCustomFontPSName = psName;
    }
}

static __thread BOOL gZLGInFontHook = NO;
static IMP orig_UIFont_systemFontOfSize = NULL;
static IMP orig_UIFont_systemFontOfSizeWeight = NULL;
static IMP orig_UIFont_boldSystemFontOfSize = NULL;
static IMP orig_UIFont_italicSystemFontOfSize = NULL;
static IMP orig_UIFont_fontWithNameSize = NULL;

static UIFont *zlg_makeCustomFont(CGFloat size) {
    NSString *ps = gZLGActiveCustomFontPSName;
    if (!ps || ps.length == 0 || size <= 0) return nil;
    return ((UIFont *(*)(id, SEL, NSString *, CGFloat))orig_UIFont_fontWithNameSize)([UIFont class], @selector(fontWithName:size:), ps, size);
}

static UIFont *hooked_UIFont_systemFontOfSize(id self, SEL _cmd, CGFloat size) {
    if (!gZLGInFontHook && gZLGActiveCustomFontPSName.length > 0) {
        gZLGInFontHook = YES;
        UIFont *cf = zlg_makeCustomFont(size);
        gZLGInFontHook = NO;
        if (cf) return cf;
    }
    return ((UIFont *(*)(id, SEL, CGFloat))orig_UIFont_systemFontOfSize)(self, _cmd, size);
}

static UIFont *hooked_UIFont_systemFontOfSizeWeight(id self, SEL _cmd, CGFloat size, UIFontWeight weight) {
    if (!gZLGInFontHook && gZLGActiveCustomFontPSName.length > 0) {
        gZLGInFontHook = YES;
        UIFont *cf = zlg_makeCustomFont(size);
        gZLGInFontHook = NO;
        if (cf) return cf;
    }
    return ((UIFont *(*)(id, SEL, CGFloat, UIFontWeight))orig_UIFont_systemFontOfSizeWeight)(self, _cmd, size, weight);
}

static UIFont *hooked_UIFont_boldSystemFontOfSize(id self, SEL _cmd, CGFloat size) {
    if (!gZLGInFontHook && gZLGActiveCustomFontPSName.length > 0) {
        gZLGInFontHook = YES;
        UIFont *cf = zlg_makeCustomFont(size);
        gZLGInFontHook = NO;
        if (cf) return cf;
    }
    return ((UIFont *(*)(id, SEL, CGFloat))orig_UIFont_boldSystemFontOfSize)(self, _cmd, size);
}

static UIFont *hooked_UIFont_italicSystemFontOfSize(id self, SEL _cmd, CGFloat size) {
    if (!gZLGInFontHook && gZLGActiveCustomFontPSName.length > 0) {
        gZLGInFontHook = YES;
        UIFont *cf = zlg_makeCustomFont(size);
        gZLGInFontHook = NO;
        if (cf) return cf;
    }
    return ((UIFont *(*)(id, SEL, CGFloat))orig_UIFont_italicSystemFontOfSize)(self, _cmd, size);
}

static UIFont *hooked_UIFont_fontWithNameSize(id self, SEL _cmd, NSString *name, CGFloat size) {
    if (!gZLGInFontHook && gZLGActiveCustomFontPSName.length > 0 && name && !zlg_shouldSkipFontName(name)) {
        if (![name isEqualToString:gZLGActiveCustomFontPSName]) {
            gZLGInFontHook = YES;
            UIFont *cf = zlg_makeCustomFont(size);
            gZLGInFontHook = NO;
            if (cf) return cf;
        }
    }
    return ((UIFont *(*)(id, SEL, NSString *, CGFloat))orig_UIFont_fontWithNameSize)(self, _cmd, name, size);
}

static void zlg_installCustomFontHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m;
        if ((m = class_getClassMethod([UIFont class], @selector(fontWithName:size:)))) {
            orig_UIFont_fontWithNameSize = method_getImplementation(m);
            method_setImplementation(m, (IMP)hooked_UIFont_fontWithNameSize);
        }
        if ((m = class_getClassMethod([UIFont class], @selector(systemFontOfSize:)))) {
            orig_UIFont_systemFontOfSize = method_getImplementation(m);
            method_setImplementation(m, (IMP)hooked_UIFont_systemFontOfSize);
        }
        if ((m = class_getClassMethod([UIFont class], @selector(systemFontOfSize:weight:)))) {
            orig_UIFont_systemFontOfSizeWeight = method_getImplementation(m);
            method_setImplementation(m, (IMP)hooked_UIFont_systemFontOfSizeWeight);
        }
        if ((m = class_getClassMethod([UIFont class], @selector(boldSystemFontOfSize:)))) {
            orig_UIFont_boldSystemFontOfSize = method_getImplementation(m);
            method_setImplementation(m, (IMP)hooked_UIFont_boldSystemFontOfSize);
        }
        if ((m = class_getClassMethod([UIFont class], @selector(italicSystemFontOfSize:)))) {
            orig_UIFont_italicSystemFontOfSize = method_getImplementation(m);
            method_setImplementation(m, (IMP)hooked_UIFont_italicSystemFontOfSize);
        }
    });
}

__attribute__((constructor))
static void ZaloLiquidGlassInit(void) {
    @autoreleasepool {
        NSString *zlgBP = [NSBundle mainBundle].bundlePath;
        if (zlgBP && [zlgBP.pathExtension.lowercaseString isEqualToString:@"appex"]) {
            return;
        }

        BOOL disable = prefDisableLiquidGlass();
        CFBooleanRef val = disable ? kCFBooleanFalse : kCFBooleanTrue;
        CFPreferencesSetAppValue(CFSTR("com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck"), val, kCFPreferencesCurrentApplication);
        CFPreferencesSetAppValue(CFSTR("com.apple.SwiftUI.IgnoreSolariumOptOut"), val, kCFPreferencesCurrentApplication);
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);

        [[NSNotificationCenter defaultCenter] addObserver:[ZLGStatsHelper shared]
                                                 selector:@selector(onAppDidEnterBackground:)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:[ZLGStatsHelper shared]
                                                 selector:@selector(onAppWillEnterForeground:)
                                                     name:UIApplicationWillEnterForegroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:[ZLGStatsHelper shared]
                                                 selector:@selector(onAppDidBecomeActive:)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];

        swizzleMethod([NSBundle class], @selector(objectForInfoDictionaryKey:), (IMP)hooked_objectForInfoDictionaryKey, &origObjectForInfoKey);
        swizzleMethod([UIScrollView class], @selector(layoutSubviews), (IMP)hooked_scrollViewLayoutSubviews, &origScrollLayout);
        swizzleMethod([UIVisualEffectView class], @selector(layoutSubviews), (IMP)hooked_visualEffectLayoutSubviews, &origVisualEffectLayout);
        swizzleMethod([UITableViewCell class], @selector(layoutSubviews), (IMP)hooked_tableCellLayoutSubviews, &origTableCellLayout);
        swizzleMethod([UICollectionViewCell class], @selector(layoutSubviews), (IMP)hooked_collCellLayoutSubviews, &origCollCellLayout);
        swizzleMethod([UITableViewCell class], @selector(prepareForReuse), (IMP)hooked_tableCellPrepareForReuse, &origTableCellPrepareForReuse);
        swizzleMethod([UICollectionViewCell class], @selector(prepareForReuse), (IMP)hooked_collCellPrepareForReuse, &origCollCellPrepareForReuse);
        swizzleMethod([UICollectionReusableView class], @selector(layoutSubviews), (IMP)hooked_collReusableLayoutSubviews, &origCollReusableLayout);
        swizzleMethod([UITabBar class], @selector(layoutSubviews), (IMP)hooked_tabBarLayoutSubviews, &origTabBarLayout);
        swizzleMethod([UITabBarController class], @selector(setViewControllers:animated:), (IMP)hooked_tbcSetViewControllers, &origTBCSetVCs);
        swizzleMethod([UITabBarController class], @selector(viewWillAppear:), (IMP)hooked_tbcViewWillAppear, &origTBCViewWillAppear);
        swizzleMethod([UITabBarController class], @selector(setSelectedViewController:), (IMP)hooked_tbcSetSelectedVC, &origTBCSetSelectedVC);
        swizzleMethod([UITabBarController class], @selector(setSelectedIndex:), (IMP)hooked_tbcSetSelectedIndex, &origTBCSetSelectedIndex);
        swizzleMethod([UINavigationBar class], @selector(layoutSubviews), (IMP)hooked_navBarLayoutSubviews, &origNavBarLayout);
        swizzleMethod([UIViewController class], @selector(viewWillAppear:), (IMP)hooked_vcViewWillAppear, &origVCViewWillAppear);
        swizzleMethod([UIViewController class], @selector(viewDidLayoutSubviews), (IMP)hooked_vcViewDidLayoutSubviews, &origVCViewDidLayoutSubviews);
        swizzleMethod([UIViewController class], @selector(viewDidAppear:), (IMP)hooked_vcViewDidAppear, &origVCViewDidAppear);

        swizzleMethod([UIView class], @selector(setBackgroundColor:), (IMP)hooked_viewSetBgColor, &origViewSetBgColor);
        swizzleMethod([UIView class], @selector(didMoveToWindow), (IMP)hooked_viewDidMoveToWindow, &origViewDidMoveToWindow);
        swizzleMethod([UITableViewCell class], @selector(setBackgroundView:), (IMP)hooked_tableCellSetBackgroundView, &origTableCellSetBgView);
        swizzleMethod([UITableViewCell class], @selector(setBackgroundColor:), (IMP)hooked_tableCellSetBgColor, &origTableCellSetBgColor);
        swizzleMethod([UITableViewHeaderFooterView class], @selector(layoutSubviews), (IMP)hooked_headerFooterLayoutSubviews, &origHeaderFooterLayout);
        swizzleMethod([UIView class], @selector(setTintColor:), (IMP)hooked_viewSetTintColor, &origViewSetTintColor);
        swizzleMethod([UILabel class], @selector(setTextColor:), (IMP)hooked_labelSetTextColor, &origLabelSetTextColor);
        swizzleMethod([UIImageView class], @selector(setTintColor:), (IMP)hooked_imageViewSetTintColor, &origImageViewSetTintColor);
        swizzleMethod([CAGradientLayer class], @selector(setColors:), (IMP)hooked_gradSetColors, &origGradSetColors);
        swizzleMethod([UIControl class], @selector(sendAction:to:forEvent:), (IMP)hooked_controlSendAction, &origControlSendAction);
        swizzleMethod([UIWindow class], @selector(sendEvent:), (IMP)hooked_windowSendEvent, &origWindowSendEvent);
        if (@available(iOS 14.0, *)) {
            swizzleMethod([UIControl class], @selector(sendAction:), (IMP)hooked_controlSendUIAction, &origControlSendUIAction);
        }
        if (@available(iOS 14.0, *)) {
            swizzleMethod([UIDocumentPickerViewController class], @selector(initForOpeningContentTypes:asCopy:), (IMP)hooked_DocPicker_initOpenAsCopy, &orig_DocPicker_initOpenAsCopy);
            swizzleMethod([UIDocumentPickerViewController class], @selector(initForOpeningContentTypes:), (IMP)hooked_DocPicker_initOpen, &orig_DocPicker_initOpen);
        }
        swizzleMethod([UIDocumentPickerViewController class], @selector(initWithDocumentTypes:inMode:), (IMP)hooked_DocPicker_initDocTypesMode, &orig_DocPicker_initDocTypesMode);
        swizzleMethod([UNMutableNotificationContent class], @selector(setSound:), (IMP)hooked_UNContentSetSound, &orig_UNContentSetSound);
        swizzleMethod([AVAudioPlayer class], @selector(initWithContentsOfURL:error:), (IMP)hooked_AVAudioPlayerInitURL, &orig_AVAudioPlayerInitURL);
        swizzleMethod([CXProviderConfiguration class], @selector(setRingtoneSound:), (IMP)hooked_CXConfigSetRingtone, &orig_CXConfigSetRingtone);
        swizzleMethod([CXProvider class], @selector(reportNewIncomingCallWithUUID:update:completion:), (IMP)hooked_CXReportIncomingCall, &orig_CXReportIncomingCall);
        swizzleMethod([AVAudioPlayer class], @selector(initWithContentsOfURL:fileTypeHint:error:), (IMP)hooked_AVAudioPlayerInitURLHint, &orig_AVAudioPlayerInitURLHint);
        swizzleMethod([CXProviderConfiguration class], @selector(ringtoneSound), (IMP)hooked_CXConfigGetRingtone, &orig_CXConfigGetRingtone);
        Method unReqM = class_getClassMethod([UNNotificationRequest class], @selector(requestWithIdentifier:content:trigger:));
        if (unReqM) {
            orig_UNRequestWithID = method_getImplementation(unReqM);
            method_setImplementation(unReqM, (IMP)hooked_UNRequestWithID);
        }
        zlg_loadAndRegisterCustomFont();
        zlg_installCustomFontHooks();
        [ZLGCallRecorder install];

        [[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification * _Nonnull note) {
            zlg_invalidatePrefCache();
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
            if (gZLGDebugLogs) [gZLGDebugLogs removeAllObjects];
            if (gRecalledTexts) [gRecalledTexts removeAllObjects];
        }];
        zlg_installSiriEntitlementCrashGuard();
        zlg_installZaloBehaviorHooks();
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification * _Nonnull note) {
            zlg_installSiriEntitlementCrashGuard();
            zlg_installZaloBehaviorHooks();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                zlg_installZaloBehaviorHooks();
            });
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            applyAccentColorGlobally();
            applyAppWallpaperToWindow();
        });
    }
}
