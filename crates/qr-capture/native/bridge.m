#import "bridge.h"

#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <VideoToolbox/VideoToolbox.h>

#include <stdlib.h>
#include <string.h>

static char *qr_dup_nsstring(NSString *str) {
    if (!str) {
        str = @"";
    }
    const char *utf8 = [str UTF8String];
    if (!utf8) {
        utf8 = "";
    }
    return strdup(utf8);
}

static char *qr_json_string(id obj) {
    if (!obj) {
        return strdup("null");
    }
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:&err];
    if (!data || err) {
        return strdup("null");
    }
    NSString *str = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return qr_dup_nsstring(str);
}

void qr_free_string(char *ptr) {
    if (ptr) {
        free(ptr);
    }
}

static NSDictionary *qr_permissions_dict(void) {
    BOOL screen = CGPreflightScreenCaptureAccess();
    BOOL mic = ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusAuthorized);
    BOOL cam = ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo] == AVAuthorizationStatusAuthorized);
    return @{
        @"screen_recording": [NSNumber numberWithBool:screen],
        @"microphone": [NSNumber numberWithBool:mic],
        @"camera": [NSNumber numberWithBool:cam],
    };
}

char *qr_check_permissions_json(void) {
    @autoreleasepool {
        return qr_json_string(qr_permissions_dict());
    }
}

char *qr_request_permissions_json(void) {
    @autoreleasepool {
        CGRequestScreenCaptureAccess();
        AVAuthorizationStatus audioStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
        if (audioStatus == AVAuthorizationStatusNotDetermined) {
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) {
                (void)granted;
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
        }
        return qr_json_string(qr_permissions_dict());
    }
}

static SCShareableContent *qr_fetch_shareable_content(NSError **outError) {
    if (!CGPreflightScreenCaptureAccess()) {
        if (outError) {
            *outError = [NSError errorWithDomain:@"QuickRecorderRS"
                                            code:1001
                                        userInfo:@{NSLocalizedDescriptionKey: @"Screen Recording permission is not granted."}];
        }
        return nil;
    }
    __block SCShareableContent *result = nil;
    __block NSError *capError = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO
                                              onScreenWindowsOnly:YES
                                                completionHandler:^(SCShareableContent * _Nullable content, NSError * _Nullable error) {
        result = content;
        capError = error;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
    if (outError && capError) {
        *outError = capError;
    }
    return result;
}

static NSString *qr_display_name(CGDirectDisplayID displayID) {
    for (NSScreen *screen in [NSScreen screens]) {
        NSNumber *num = screen.deviceDescription[@"NSScreenNumber"];
        if (num && num.unsignedIntValue == displayID) {
            if (@available(macOS 10.15, *)) {
                if (screen.localizedName.length > 0) {
                    return screen.localizedName;
                }
            }
        }
    }
    return [NSString stringWithFormat:@"Display %u", displayID];
}

static double qr_display_scale(CGDirectDisplayID displayID) {
    for (NSScreen *screen in [NSScreen screens]) {
        NSNumber *num = screen.deviceDescription[@"NSScreenNumber"];
        if (num && num.unsignedIntValue == displayID) {
            return screen.backingScaleFactor > 0 ? screen.backingScaleFactor : 1.0;
        }
    }
    return 1.0;
}

char *qr_list_displays_json(void) {
    @autoreleasepool {
        NSMutableArray *arr = [NSMutableArray array];
        CGDirectDisplayID mainID = CGMainDisplayID();
        CGDirectDisplayID ids[32];
        uint32_t count = 0;
        if (CGGetActiveDisplayList(32, ids, &count) == kCGErrorSuccess && count > 0) {
            for (uint32_t i = 0; i < count; i++) {
                CGDirectDisplayID did = ids[i];
                CGRect bounds = CGDisplayBounds(did);
                double scale = qr_display_scale(did);
                [arr addObject:@{
                    @"display_id": @(did),
                    @"name": qr_display_name(did),
                    @"width": @((uint32_t)CGRectGetWidth(bounds)),
                    @"height": @((uint32_t)CGRectGetHeight(bounds)),
                    @"x": @(bounds.origin.x),
                    @"y": @(bounds.origin.y),
                    @"is_main": [NSNumber numberWithBool:(did == mainID)],
                    @"scale_factor": @(scale),
                }];
            }
        }
        return qr_json_string(arr);
    }
}

char *qr_list_windows_json(void) {
    @autoreleasepool {
        NSMutableArray *arr = [NSMutableArray array];
        NSSet *excludedBundles = [NSSet setWithArray:@[
            @"",
            @"com.apple.dock",
            @"com.apple.screencaptureui",
            @"com.apple.controlcenter",
            @"com.apple.notificationcenterui",
            @"com.apple.systemuiserver",
            @"com.apple.WindowManager",
        ]];

        SCShareableContent *content = qr_fetch_shareable_content(nil);
        if (content) {
            for (SCWindow *win in content.windows) {
                if (!win.isOnScreen) continue;
                CGRect f = win.frame;
                if (f.size.width < 100 || f.size.height < 60) continue;
                NSString *bundle = win.owningApplication.bundleIdentifier ?: @"";
                if ([excludedBundles containsObject:bundle]) continue;
                NSString *appName = win.owningApplication.applicationName ?: @"";
                NSString *title = win.title ?: @"";
                if (title.length == 0 && appName.length == 0) continue;
                [arr addObject:@{
                    @"window_id": @(win.windowID),
                    @"title": title.length > 0 ? title : appName,
                    @"app_name": appName,
                    @"bundle_id": bundle,
                    @"pid": @(win.owningApplication.processID),
                    @"x": @(f.origin.x),
                    @"y": @(f.origin.y),
                    @"width": @(f.size.width),
                    @"height": @(f.size.height),
                    @"is_on_screen": @(YES),
                }];
            }
            return qr_json_string(arr);
        }

        // Fallback via CoreGraphics when Screen Recording permission isn't granted yet.
        CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
        if (list) {
            NSArray *wins = CFBridgingRelease(list);
            for (NSDictionary *info in wins) {
                NSNumber *layer = info[(id)kCGWindowLayer];
                if (layer && layer.intValue != 0) continue;
                NSDictionary *boundsDict = info[(id)kCGWindowBounds];
                CGRect f = CGRectZero;
                CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)boundsDict, &f);
                if (f.size.width < 100 || f.size.height < 60) continue;
                NSString *owner = info[(id)kCGWindowOwnerName] ?: @"";
                NSString *title = info[(id)kCGWindowName] ?: @"";
                NSNumber *wid = info[(id)kCGWindowNumber] ?: @(0);
                NSNumber *pid = info[(id)kCGWindowOwnerPID] ?: @(0);
                [arr addObject:@{
                    @"window_id": wid,
                    @"title": title.length > 0 ? title : owner,
                    @"app_name": owner,
                    @"bundle_id": @"",
                    @"pid": pid,
                    @"x": @(f.origin.x),
                    @"y": @(f.origin.y),
                    @"width": @(f.size.width),
                    @"height": @(f.size.height),
                    @"is_on_screen": @(YES),
                }];
            }
        }
        return qr_json_string(arr);
    }
}

char *qr_list_apps_json(void) {
    @autoreleasepool {
        NSMutableArray *arr = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        for (NSRunningApplication *app in [[NSWorkspace sharedWorkspace] runningApplications]) {
            if (app.activationPolicy != NSApplicationActivationPolicyRegular) continue;
            NSString *bid = app.bundleIdentifier ?: @"";
            if (bid.length == 0 || [seen containsObject:bid]) continue;
            [seen addObject:bid];
            [arr addObject:@{
                @"bundle_id": bid,
                @"name": app.localizedName ?: bid,
                @"pid": @(app.processIdentifier),
            }];
        }
        [arr sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        }];
        return qr_json_string(arr);
    }
}

char *qr_list_audio_devices_json(void) {
    @autoreleasepool {
        NSMutableArray *arr = [NSMutableArray array];
        AVCaptureDevice *defaultMic = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
        NSString *defaultID = defaultMic.uniqueID ?: @"";

        NSMutableArray<AVCaptureDeviceType> *types = [NSMutableArray arrayWithObject:AVCaptureDeviceTypeBuiltInMicrophone];
        if (@available(macOS 14.0, *)) {
            [types addObject:AVCaptureDeviceTypeMicrophone];
            [types addObject:AVCaptureDeviceTypeExternal];
        } else {
            [types addObject:AVCaptureDeviceTypeExternalUnknown];
        }

        AVCaptureDeviceDiscoverySession *session =
            [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:types
                                                                   mediaType:AVMediaTypeAudio
                                                                    position:AVCaptureDevicePositionUnspecified];
        NSMutableSet *seen = [NSMutableSet set];
        for (AVCaptureDevice *dev in session.devices) {
            if ([seen containsObject:dev.uniqueID]) continue;
            [seen addObject:dev.uniqueID];
            [arr addObject:@{
                @"id": dev.uniqueID ?: @"",
                @"name": dev.localizedName ?: @"Audio Input",
                @"is_default": [NSNumber numberWithBool:[dev.uniqueID isEqualToString:defaultID]],
                @"is_input": [NSNumber numberWithBool:YES],
            }];
        }
        return qr_json_string(arr);
    }
}

// ============================================================================
// Screen Recording Engine (ScreenCaptureKit + AVAssetWriter)
// ============================================================================

@interface QRRecorderEngine : NSObject <SCStreamDelegate, SCStreamOutput>

@property (nonatomic, strong) dispatch_queue_t sampleQueue;
@property (nonatomic, strong) SCStream *stream;
@property (nonatomic, strong) AVAssetWriter *writer;
@property (nonatomic, strong) AVAssetWriterInput *videoInput;
@property (nonatomic, strong) AVAssetWriterInput *audioInput;
@property (nonatomic, strong) AVAssetWriterInput *micInput;

@property (nonatomic, copy) NSString *phase;
@property (nonatomic, copy) NSString *outputPath;
@property (nonatomic, copy) NSString *codecName;
@property (nonatomic, copy) NSString *lastError;

@property (nonatomic, assign) BOOL isAudioOnly;
@property (nonatomic, assign) BOOL writerStarted;
@property (nonatomic, assign) BOOL isPaused;
@property (nonatomic, assign) BOOL needsResumeOffset;
@property (nonatomic, assign) BOOL hasLastPTS;
@property (nonatomic, assign) CMTime lastPTS;
@property (nonatomic, assign) CMTime timeOffset;

@property (nonatomic, assign) uint64_t frameCount;
@property (nonatomic, assign) uint64_t audioSampleCount;
@property (nonatomic, assign) uint32_t outWidth;
@property (nonatomic, assign) uint32_t outHeight;
@property (nonatomic, assign) NSTimeInterval startWallTime;
@property (nonatomic, assign) NSTimeInterval pausedAccumulated;
@property (nonatomic, assign) NSTimeInterval pauseStartWallTime;

+ (instancetype)shared;
- (NSString *)startWithParams:(NSDictionary *)params;
- (NSString *)pause;
- (NSString *)resume;
- (NSDictionary *)stop;
- (NSDictionary *)statusDict;

@end

@implementation QRRecorderEngine

+ (instancetype)shared {
    static QRRecorderEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[QRRecorderEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _sampleQueue = dispatch_queue_create("com.dujp.quickrecorder-rs.samples", DISPATCH_QUEUE_SERIAL);
        _phase = @"idle";
        _timeOffset = kCMTimeZero;
        _lastPTS = kCMTimeZero;
    }
    return self;
}

- (void)resetCounters {
    self.writerStarted = NO;
    self.isPaused = NO;
    self.needsResumeOffset = NO;
    self.hasLastPTS = NO;
    self.lastPTS = kCMTimeZero;
    self.timeOffset = kCMTimeZero;
    self.frameCount = 0;
    self.audioSampleCount = 0;
    self.lastError = nil;
    self.pausedAccumulated = 0;
    self.pauseStartWallTime = 0;
}

- (NSDictionary *)videoSettingsForCodec:(NSString *)codec
                                  width:(uint32_t)width
                                 height:(uint32_t)height
                                    fps:(uint32_t)fps
                                bitrate:(uint64_t)bitrate {
    AVVideoCodecType avCodec = AVVideoCodecTypeH264;
    NSMutableDictionary *compression = [NSMutableDictionary dictionary];
    compression[AVVideoAverageBitRateKey] = @(bitrate);
    compression[AVVideoExpectedSourceFrameRateKey] = @(fps);
    compression[AVVideoMaxKeyFrameIntervalKey] = @(fps * 2);

    if ([codec isEqualToString:@"hevc"]) {
        avCodec = AVVideoCodecTypeHEVC;
    } else if ([codec isEqualToString:@"hevc_alpha"]) {
        avCodec = AVVideoCodecTypeHEVCWithAlpha;
        compression[AVVideoQualityKey] = @(0.85);
    } else if ([codec isEqualToString:@"prores422"]) {
        avCodec = AVVideoCodecTypeAppleProRes422;
        compression = nil;
    } else if ([codec isEqualToString:@"prores4444"]) {
        avCodec = AVVideoCodecTypeAppleProRes4444;
        compression = nil;
    } else {
        avCodec = AVVideoCodecTypeH264;
        compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel;
    }

    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    settings[AVVideoCodecKey] = avCodec;
    settings[AVVideoWidthKey] = @(width);
    settings[AVVideoHeightKey] = @(height);
    if (compression) {
        settings[AVVideoCompressionPropertiesKey] = compression;
    }
    return settings;
}

- (NSString *)startWithParams:(NSDictionary *)params {
    if (![self.phase isEqualToString:@"idle"]) {
        return @"A recording session is already active.";
    }
    if (!CGPreflightScreenCaptureAccess()) {
        return @"Screen Recording permission is required. Please enable it in System Settings > Privacy & Security > Screen Recording.";
    }

    NSString *outputPath = params[@"output_path"];
    if (outputPath.length == 0) {
        return @"Missing output_path parameter.";
    }

    NSString *parentDir = [outputPath stringByDeletingLastPathComponent];
    NSError *fsErr = nil;
    [[NSFileManager defaultManager] createDirectoryAtPath:parentDir withIntermediateDirectories:YES attributes:nil error:&fsErr];
    if (fsErr) {
        return [NSString stringWithFormat:@"Failed to create output directory: %@", fsErr.localizedDescription];
    }

    NSError *scErr = nil;
    SCShareableContent *content = qr_fetch_shareable_content(&scErr);
    if (!content || content.displays.count == 0) {
        return scErr.localizedDescription ?: @"No displays available for capture.";
    }

    NSDictionary *target = params[@"target"] ?: @{};
    NSString *targetType = target[@"type"] ?: @"display";
    uint32_t displayID = [target[@"display_id"] unsignedIntValue];
    SCDisplay *display = nil;
    for (SCDisplay *d in content.displays) {
        if (d.displayID == displayID) {
            display = d;
            break;
        }
    }
    if (!display) {
        display = content.displays.firstObject;
    }

    double scale = [params[@"scale_factor"] doubleValue];
    if (scale <= 0) scale = 1.0;
    double nativeScale = qr_display_scale(display.displayID);
    double effectiveScale = scale * nativeScale;

    BOOL isAudioOnly = [targetType isEqualToString:@"audio_only"];
    BOOL captureCursor = params[@"capture_cursor"] ? [params[@"capture_cursor"] boolValue] : YES;
    BOOL captureSysAudio = params[@"capture_system_audio"] ? [params[@"capture_system_audio"] boolValue] : YES;
    BOOL captureMic = params[@"capture_microphone"] ? [params[@"capture_microphone"] boolValue] : NO;
    BOOL hideSelf = params[@"hide_self"] ? [params[@"hide_self"] boolValue] : YES;
    BOOL includeMenuBar = params[@"include_menu_bar"] ? [params[@"include_menu_bar"] boolValue] : YES;
    uint32_t fps = [params[@"fps"] unsignedIntValue];
    if (fps < 10) fps = 60;
    uint64_t bitrate = [params[@"bitrate_bps"] unsignedLongLongValue];
    if (bitrate < 1000000) bitrate = 12000000;
    NSString *codec = params[@"codec"] ?: @"h264";
    NSString *container = params[@"container"] ?: @"mov";

    SCContentFilter *filter = nil;
    CGRect sourceRect = CGRectZero;
    uint32_t width = (uint32_t)(display.width * effectiveScale);
    uint32_t height = (uint32_t)(display.height * effectiveScale);

    NSString *selfBundle = [[NSBundle mainBundle] bundleIdentifier];
    NSMutableArray<SCRunningApplication *> *excludedApps = [NSMutableArray array];
    if (hideSelf && selfBundle.length > 0) {
        for (SCRunningApplication *app in content.applications) {
            if ([app.bundleIdentifier isEqualToString:selfBundle]) {
                [excludedApps addObject:app];
            }
        }
    }

    if ([targetType isEqualToString:@"window"]) {
        uint32_t winID = [target[@"window_id"] unsignedIntValue];
        SCWindow *found = nil;
        for (SCWindow *w in content.windows) {
            if (w.windowID == winID) {
                found = w;
                break;
            }
        }
        if (!found) {
            return [NSString stringWithFormat:@"Window %u not found.", winID];
        }
        filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:found];
        width = (uint32_t)(found.frame.size.width * effectiveScale);
        height = (uint32_t)(found.frame.size.height * effectiveScale);
    } else if ([targetType isEqualToString:@"application"]) {
        NSString *bundleID = target[@"bundle_id"] ?: @"";
        NSMutableArray<SCRunningApplication *> *includedApps = [NSMutableArray array];
        for (SCRunningApplication *app in content.applications) {
            if ([app.bundleIdentifier isEqualToString:bundleID]) {
                [includedApps addObject:app];
            }
        }
        if (includedApps.count == 0) {
            return [NSString stringWithFormat:@"Application %@ not found.", bundleID];
        }
        filter = [[SCContentFilter alloc] initWithDisplay:display
                                     includingApplications:includedApps
                                          exceptingWindows:@[]];
    } else if ([targetType isEqualToString:@"area"]) {
        NSDictionary *rectDict = target[@"rect"] ?: @{};
        double rx = [rectDict[@"x"] doubleValue];
        double ry = [rectDict[@"y"] doubleValue];
        double rw = [rectDict[@"width"] doubleValue];
        double rh = [rectDict[@"height"] doubleValue];
        if (rw < 16 || rh < 16) {
            return @"Selected area is too small.";
        }
        sourceRect = CGRectMake(rx, ry, rw, rh);
        width = (uint32_t)(rw * effectiveScale);
        height = (uint32_t)(rh * effectiveScale);
        filter = [[SCContentFilter alloc] initWithDisplay:display
                                     excludingApplications:excludedApps
                                          exceptingWindows:@[]];
    } else {
        filter = [[SCContentFilter alloc] initWithDisplay:display
                                     excludingApplications:excludedApps
                                          exceptingWindows:@[]];
    }

    if (@available(macOS 14.2, *)) {
        if ([targetType isEqualToString:@"display"] || [targetType isEqualToString:@"area"]) {
            filter.includeMenuBar = includeMenuBar;
        }
    }

    // Ensure even dimensions for H.264/HEVC encoders.
    width = (width / 2) * 2;
    height = (height / 2) * 2;
    if (width < 2) width = 2;
    if (height < 2) height = 2;

    NSURL *fileURL = [NSURL fileURLWithPath:outputPath];
    [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];

    AVFileType fileType = AVFileTypeQuickTimeMovie;
    if (isAudioOnly) {
        fileType = AVFileTypeAppleM4A;
    } else if ([container isEqualToString:@"mp4"] && ![codec isEqualToString:@"hevc_alpha"] && ![codec hasPrefix:@"prores"]) {
        fileType = AVFileTypeMPEG4;
    }

    NSError *writerErr = nil;
    self.writer = [[AVAssetWriter alloc] initWithURL:fileURL fileType:fileType error:&writerErr];
    if (!self.writer || writerErr) {
        return [NSString stringWithFormat:@"Failed to create AVAssetWriter: %@", writerErr.localizedDescription];
    }

    [self resetCounters];
    self.isAudioOnly = isAudioOnly;
    self.outputPath = outputPath;
    self.codecName = isAudioOnly ? @"aac" : codec;
    self.outWidth = isAudioOnly ? 0 : width;
    self.outHeight = isAudioOnly ? 0 : height;

    if (!isAudioOnly) {
        NSDictionary *videoSettings = [self videoSettingsForCodec:codec
                                                            width:width
                                                           height:height
                                                              fps:fps
                                                          bitrate:bitrate];
        self.videoInput = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];
        self.videoInput.expectsMediaDataInRealTime = YES;
        if ([self.writer canAddInput:self.videoInput]) {
            [self.writer addInput:self.videoInput];
        } else {
            return [NSString stringWithFormat:@"Encoder does not support codec '%@' in this container.", codec];
        }
    }

    if (captureSysAudio || isAudioOnly) {
        NSDictionary *audioSettings = @{
            AVFormatIDKey: @(kAudioFormatMPEG4AAC),
            AVSampleRateKey: @(48000),
            AVNumberOfChannelsKey: @(2),
            AVEncoderBitRateKey: @(192000),
        };
        self.audioInput = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:audioSettings];
        self.audioInput.expectsMediaDataInRealTime = YES;
        if ([self.writer canAddInput:self.audioInput]) {
            [self.writer addInput:self.audioInput];
        }
    }

    if (@available(macOS 15.0, *)) {
        if (captureMic) {
            NSDictionary *micSettings = @{
                AVFormatIDKey: @(kAudioFormatMPEG4AAC),
                AVSampleRateKey: @(48000),
                AVNumberOfChannelsKey: @(1),
                AVEncoderBitRateKey: @(128000),
            };
            self.micInput = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:micSettings];
            self.micInput.expectsMediaDataInRealTime = YES;
            if ([self.writer canAddInput:self.micInput]) {
                [self.writer addInput:self.micInput];
            }
        }
    }

    SCStreamConfiguration *cfg = [[SCStreamConfiguration alloc] init];
    cfg.width = isAudioOnly ? 2 : width;
    cfg.height = isAudioOnly ? 2 : height;
    cfg.minimumFrameInterval = CMTimeMake(1, isAudioOnly ? 1 : (int32_t)fps);
    cfg.showsCursor = captureCursor;
    cfg.queueDepth = 5;
    cfg.capturesAudio = (captureSysAudio || isAudioOnly);
    cfg.excludesCurrentProcessAudio = YES;
    cfg.sampleRate = 48000;
    cfg.channelCount = 2;

    if (!CGRectIsEmpty(sourceRect)) {
        cfg.sourceRect = sourceRect;
    }

    if (@available(macOS 15.0, *)) {
        if (captureMic) {
            cfg.captureMicrophone = YES;
            NSString *micID = params[@"microphone_device_id"];
            if (micID.length > 0) {
                cfg.microphoneCaptureDeviceID = micID;
            }
        }
    }

    if (![self.writer startWriting]) {
        return [NSString stringWithFormat:@"AVAssetWriter failed to start: %@", self.writer.error.localizedDescription];
    }

    self.stream = [[SCStream alloc] initWithFilter:filter configuration:cfg delegate:self];
    NSError *addErr = nil;
    if (!isAudioOnly) {
        [self.stream addStreamOutput:self type:SCStreamOutputTypeScreen sampleHandlerQueue:self.sampleQueue error:&addErr];
        if (addErr) {
            return [NSString stringWithFormat:@"Failed to add video stream output: %@", addErr.localizedDescription];
        }
    }
    if (captureSysAudio || isAudioOnly) {
        [self.stream addStreamOutput:self type:SCStreamOutputTypeAudio sampleHandlerQueue:self.sampleQueue error:&addErr];
        if (addErr) {
            return [NSString stringWithFormat:@"Failed to add audio stream output: %@", addErr.localizedDescription];
        }
    }
    if (@available(macOS 15.0, *)) {
        if (captureMic && self.micInput) {
            [self.stream addStreamOutput:self type:SCStreamOutputTypeMicrophone sampleHandlerQueue:self.sampleQueue error:&addErr];
        }
    }

    __block NSError *startErr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [self.stream startCaptureWithCompletionHandler:^(NSError * _Nullable error) {
        startErr = error;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
    if (startErr) {
        [self.writer cancelWriting];
        self.writer = nil;
        self.stream = nil;
        return [NSString stringWithFormat:@"Failed to start SCStream: %@", startErr.localizedDescription];
    }

    self.startWallTime = [[NSDate date] timeIntervalSince1970];
    self.phase = @"recording";
    return nil;
}

- (NSString *)pause {
    if (![self.phase isEqualToString:@"recording"]) {
        return @"Not currently recording.";
    }
    self.isPaused = YES;
    self.pauseStartWallTime = [[NSDate date] timeIntervalSince1970];
    self.phase = @"paused";
    return nil;
}

- (NSString *)resume {
    if (![self.phase isEqualToString:@"paused"]) {
        return @"Recording is not paused.";
    }
    if (self.pauseStartWallTime > 0) {
        self.pausedAccumulated += ([[NSDate date] timeIntervalSince1970] - self.pauseStartWallTime);
        self.pauseStartWallTime = 0;
    }
    self.needsResumeOffset = YES;
    self.isPaused = NO;
    self.phase = @"recording";
    return nil;
}

- (NSDictionary *)stop {
    if ([self.phase isEqualToString:@"idle"]) {
        return [self statusDict];
    }
    self.phase = @"finalizing";

    if (self.stream) {
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [self.stream stopCaptureWithCompletionHandler:^(NSError * _Nullable error) {
            if (error) {
                self.lastError = error.localizedDescription;
            }
            dispatch_semaphore_signal(sem);
        }];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
        self.stream = nil;
    }

    dispatch_sync(self.sampleQueue, ^{
        if (self.videoInput) {
            [self.videoInput markAsFinished];
        }
        if (self.audioInput) {
            [self.audioInput markAsFinished];
        }
        if (self.micInput) {
            [self.micInput markAsFinished];
        }
    });

    if (self.writer && self.writerStarted) {
        dispatch_semaphore_t wsem = dispatch_semaphore_create(0);
        [self.writer finishWritingWithCompletionHandler:^{
            dispatch_semaphore_signal(wsem);
        }];
        dispatch_semaphore_wait(wsem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
        if (self.writer.status == AVAssetWriterStatusFailed && self.writer.error) {
            self.lastError = self.writer.error.localizedDescription;
        }
    } else if (self.writer) {
        [self.writer cancelWriting];
    }

    self.writer = nil;
    self.videoInput = nil;
    self.audioInput = nil;
    self.micInput = nil;
    self.isPaused = NO;
    self.phase = @"idle";

    return [self statusDict];
}

- (NSDictionary *)statusDict {
    double elapsed = 0;
    if ([self.phase isEqualToString:@"recording"]) {
        elapsed = [[NSDate date] timeIntervalSince1970] - self.startWallTime - self.pausedAccumulated;
    } else if ([self.phase isEqualToString:@"paused"] && self.pauseStartWallTime > 0) {
        elapsed = self.pauseStartWallTime - self.startWallTime - self.pausedAccumulated;
    }
    if (elapsed < 0) elapsed = 0;

    uint64_t bytes = 0;
    if (self.outputPath.length > 0) {
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:self.outputPath error:nil];
        bytes = [attrs fileSize];
    }

    return @{
        @"phase": self.phase ?: @"idle",
        @"elapsed_seconds": @(elapsed),
        @"output_path": self.outputPath ?: [NSNull null],
        @"frame_count": @(self.frameCount),
        @"audio_sample_count": @(self.audioSampleCount),
        @"bytes_written": @(bytes),
        @"width": @(self.outWidth),
        @"height": @(self.outHeight),
        @"codec": self.codecName ?: [NSNull null],
        @"last_error": self.lastError ?: [NSNull null],
    };
}

- (CMSampleBufferRef)adjustSampleBuffer:(CMSampleBufferRef)sampleBuffer byOffset:(CMTime)offset {
    CMItemCount count = 0;
    if (CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, 0, nil, &count) != noErr || count == 0) {
        return NULL;
    }
    CMSampleTimingInfo *timing = (CMSampleTimingInfo *)malloc(sizeof(CMSampleTimingInfo) * (size_t)count);
    if (!timing) return NULL;
    if (CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, count, timing, &count) != noErr) {
        free(timing);
        return NULL;
    }
    for (CMItemCount i = 0; i < count; i++) {
        timing[i].presentationTimeStamp = CMTimeSubtract(timing[i].presentationTimeStamp, offset);
        if (CMTIME_IS_VALID(timing[i].decodeTimeStamp)) {
            timing[i].decodeTimeStamp = CMTimeSubtract(timing[i].decodeTimeStamp, offset);
        }
    }
    CMSampleBufferRef adjusted = NULL;
    CMSampleBufferCreateCopyWithNewTiming(kCFAllocatorDefault, sampleBuffer, count, timing, &adjusted);
    free(timing);
    return adjusted;
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer ofType:(SCStreamOutputType)type {
    if (!CMSampleBufferDataIsReady(sampleBuffer) || self.isPaused || !self.writer) {
        return;
    }

    CMTime pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer);

    if (type == SCStreamOutputTypeScreen) {
        if (self.isAudioOnly || !self.videoInput) return;

        CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, NO);
        if (attachments && CFArrayGetCount(attachments) > 0) {
            CFDictionaryRef dict = CFArrayGetValueAtIndex(attachments, 0);
            NSNumber *statusNum = (__bridge NSNumber *)CFDictionaryGetValue(dict, SCStreamFrameInfoStatus);
            if (statusNum && statusNum.integerValue != SCFrameStatusComplete) {
                return;
            }
        }

        if (!self.writerStarted) {
            [self.writer startSessionAtSourceTime:pts];
            self.writerStarted = YES;
        }

        if (self.needsResumeOffset && self.hasLastPTS) {
            CMTime delta = CMTimeSubtract(pts, self.lastPTS);
            self.timeOffset = CMTimeAdd(self.timeOffset, delta);
            self.needsResumeOffset = NO;
        }

        CMSampleBufferRef outBuf = sampleBuffer;
        BOOL shouldRelease = NO;
        if (CMTimeCompare(self.timeOffset, kCMTimeZero) > 0) {
            CMSampleBufferRef adjusted = [self adjustSampleBuffer:sampleBuffer byOffset:self.timeOffset];
            if (adjusted) {
                outBuf = adjusted;
                shouldRelease = YES;
            }
        }

        if (self.videoInput.isReadyForMoreMediaData) {
            if ([self.videoInput appendSampleBuffer:outBuf]) {
                self.frameCount++;
                self.lastPTS = pts;
                self.hasLastPTS = YES;
            }
        }

        if (shouldRelease) {
            CFRelease(outBuf);
        }
        return;
    }

    if (type == SCStreamOutputTypeAudio && self.audioInput) {
        if (!self.writerStarted && self.isAudioOnly) {
            [self.writer startSessionAtSourceTime:pts];
            self.writerStarted = YES;
        }
        if (self.writerStarted && self.audioInput.isReadyForMoreMediaData) {
            if ([self.audioInput appendSampleBuffer:sampleBuffer]) {
                self.audioSampleCount++;
            }
        }
        return;
    }

    if (@available(macOS 15.0, *)) {
        if (type == SCStreamOutputTypeMicrophone && self.micInput) {
            if (self.writerStarted && self.micInput.isReadyForMoreMediaData) {
                if ([self.micInput appendSampleBuffer:sampleBuffer]) {
                    self.audioSampleCount++;
                }
            }
        }
    }
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    if (error) {
        self.lastError = error.localizedDescription;
    }
}

@end

char *qr_start_recording(const char *params_json) {
    @autoreleasepool {
        if (!params_json) {
            return strdup("Missing parameters JSON.");
        }
        NSData *data = [NSData dataWithBytes:params_json length:strlen(params_json)];
        NSError *err = nil;
        NSDictionary *params = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
        if (!params || err || ![params isKindOfClass:[NSDictionary class]]) {
            return strdup("Invalid parameters JSON.");
        }
        NSString *msg = [[QRRecorderEngine shared] startWithParams:params];
        return msg ? qr_dup_nsstring(msg) : NULL;
    }
}

char *qr_pause_recording(void) {
    @autoreleasepool {
        NSString *msg = [[QRRecorderEngine shared] pause];
        return msg ? qr_dup_nsstring(msg) : NULL;
    }
}

char *qr_resume_recording(void) {
    @autoreleasepool {
        NSString *msg = [[QRRecorderEngine shared] resume];
        return msg ? qr_dup_nsstring(msg) : NULL;
    }
}

char *qr_stop_recording_json(void) {
    @autoreleasepool {
        return qr_json_string([[QRRecorderEngine shared] stop]);
    }
}

char *qr_get_status_json(void) {
    @autoreleasepool {
        return qr_json_string([[QRRecorderEngine shared] statusDict]);
    }
}
