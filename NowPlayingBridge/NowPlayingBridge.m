// NowPlayingBridge
//
// Since macOS 15.4 the private MediaRemote framework gives "now playing" information only to
// Apple-signed processes. This library is loaded into /usr/bin/perl (Apple-signed)
// with DynaLoader and writes the information to stdout as JSON, line by line.
// Commands are read from stdin:  "cmd <MRCommand>"  |  "seek <seconds>"  |  "full"
// The process exits when stdin closes (when the main app quits).

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <unistd.h>
#include <math.h>

typedef void (^MRInfoBlock)(CFDictionaryRef info);
typedef void (^MRBoolBlock)(Boolean value);
typedef void (^MRClientBlock)(id client);

static void (*MRGetNowPlayingInfo)(dispatch_queue_t, MRInfoBlock);
static void (*MRRegisterForNotifications)(dispatch_queue_t);
static void (*MRGetIsPlaying)(dispatch_queue_t, MRBoolBlock);
static void (*MRGetClient)(dispatch_queue_t, MRClientBlock);
static CFStringRef (*MRClientGetBundleID)(id);
static CFStringRef (*MRClientGetParentBundleID)(id);
static Boolean (*MRSendCommand)(int, CFDictionaryRef);
static void (*MRSetElapsedTime)(double);

// MRMediaRemoteCommand values.
static const int kMRPlay = 0;
static const int kMRPause = 1;
static const int kMRSeekToPlaybackPosition = 24;

static void *mediaRemote;
static NSString *lastLine;
static NSString *lastSentArtworkId;
static BOOL forceFull;
static BOOL emitScheduled;
static NSUInteger seekGeneration;
/// Players seen to ignore the seek command while playing ("parent app|app").
static NSMutableSet<NSString *> *seekIgnoringClients;
static NSMutableString *inputBuffer;
static dispatch_source_t inputSource;

static NSString *MRConstant(const char *name) {
    CFStringRef *pointer = dlsym(mediaRemote, name);
    return pointer ? (__bridge NSString *)*pointer : [NSString stringWithUTF8String:name];
}

static BOOL LoadMediaRemote(void) {
    mediaRemote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!mediaRemote) return NO;
    MRGetNowPlayingInfo = dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingInfo");
    MRRegisterForNotifications = dlsym(mediaRemote, "MRMediaRemoteRegisterForNowPlayingNotifications");
    MRGetIsPlaying = dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    MRGetClient = dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingClient");
    MRClientGetBundleID = dlsym(mediaRemote, "MRNowPlayingClientGetBundleIdentifier");
    MRClientGetParentBundleID = dlsym(mediaRemote, "MRNowPlayingClientGetParentAppBundleIdentifier");
    MRSendCommand = dlsym(mediaRemote, "MRMediaRemoteSendCommand");
    MRSetElapsedTime = dlsym(mediaRemote, "MRMediaRemoteSetElapsedTime");
    return MRGetNowPlayingInfo && MRRegisterForNotifications && MRGetIsPlaying && MRSendCommand;
}

static void WriteJSON(NSDictionary *object) {
    if (![NSJSONSerialization isValidJSONObject:object]) return;
    NSData *data = nil;
    @try {
        data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    } @catch (NSException *exception) {
        return;
    }
    if (!data) return;
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

// Browsers may send NaN or infinity for duration/position during transitions; JSON does not accept these.
static id Value(id value) {
    if (!value) return [NSNull null];
    if ([value isKindOfClass:[NSNumber class]]) {
        double number = [value doubleValue];
        if (isnan(number) || isinf(number)) return [NSNull null];
        return value;
    }
    if ([value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNull class]]) return value;
    return [value description];
}

// 64-bit FNV-1a over the whole artwork data; so different JPEGs with the same header don't get mixed up.
static NSString *ArtworkId(NSData *data) {
    if (data.length == 0) return @"";
    const uint8_t *bytes = data.bytes;
    uint64_t hash = 1469598103934665603ULL;
    for (NSUInteger i = 0; i < data.length; i++) {
        hash ^= bytes[i];
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%016llx-%lu", hash, (unsigned long)data.length];
}

static void Emit(void) {
    dispatch_queue_t queue = dispatch_get_main_queue();
    dispatch_group_t group = dispatch_group_create();
    __block NSDictionary *info = nil;
    __block BOOL playing = NO;
    __block NSString *bundle = nil;
    __block NSString *parentBundle = nil;

    dispatch_group_enter(group);
    MRGetNowPlayingInfo(queue, ^(CFDictionaryRef result) {
        info = result ? [(__bridge NSDictionary *)result copy] : nil;
        dispatch_group_leave(group);
    });
    dispatch_group_enter(group);
    MRGetIsPlaying(queue, ^(Boolean value) {
        playing = value;
        dispatch_group_leave(group);
    });
    if (MRGetClient && MRClientGetBundleID) {
        dispatch_group_enter(group);
        MRGetClient(queue, ^(id client) {
            if (client) {
                bundle = [(__bridge NSString *)MRClientGetBundleID(client) copy];
                if (MRClientGetParentBundleID) {
                    parentBundle = [(__bridge NSString *)MRClientGetParentBundleID(client) copy];
                }
            }
            dispatch_group_leave(group);
        });
    }

    dispatch_group_notify(group, queue, ^{
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        NSDate *timestamp = info[MRConstant("kMRMediaRemoteNowPlayingInfoTimestamp")];
        out[@"hasInfo"] = @(info.count > 0);
        out[@"title"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoTitle")]);
        out[@"artist"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoArtist")]);
        out[@"album"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoAlbum")]);
        out[@"duration"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoDuration")]);
        out[@"elapsed"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoElapsedTime")]);
        out[@"rate"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoPlaybackRate")]);
        out[@"timestamp"] = [timestamp isKindOfClass:[NSDate class]] ? Value(@([timestamp timeIntervalSince1970])) : [NSNull null];
        out[@"shuffle"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoShuffleMode")]);
        out[@"repeat"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoRepeatMode")]);
        out[@"playing"] = @(playing);
        out[@"bundle"] = Value(bundle);
        out[@"parentBundle"] = Value(parentBundle);
        out[@"contentId"] = Value(info[MRConstant("kMRMediaRemoteNowPlayingInfoContentItemIdentifier")]);

        NSData *artwork = info[MRConstant("kMRMediaRemoteNowPlayingInfoArtworkData")];
        NSString *artworkId = ArtworkId(artwork);
        out[@"artworkId"] = artworkId;

        // Don't write the same state again; artwork data is large, so send it only when its ID changes.
        if (![NSJSONSerialization isValidJSONObject:out]) return;
        NSData *probe = [NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingSortedKeys error:nil];
        NSString *line = probe ? [[NSString alloc] initWithData:probe encoding:NSUTF8StringEncoding] : nil;
        BOOL artworkChanged = ![artworkId isEqualToString:lastSentArtworkId ?: @"-"];
        if (!artworkChanged && !forceFull && [line isEqualToString:lastLine]) return;
        lastLine = line;
        if ((artworkChanged || forceFull) && artwork.length > 0) {
            out[@"artwork"] = [artwork base64EncodedStringWithOptions:0];
        }
        lastSentArtworkId = artworkId;
        forceFull = NO;
        WriteJSON(out);
    });
}

static void ScheduleEmit(void) {
    if (emitScheduled) return;
    emitScheduled = YES;
    // Notifications usually arrive back to back; a short coalescing window.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        emitScheduled = NO;
        Emit();
    });
}

static void SendSeek(double target) {
    NSDictionary *options = @{MRConstant("kMRMediaRemoteOptionPlaybackPosition"): @(target)};
    if (!MRSendCommand(kMRSeekToPlaybackPosition, (__bridge CFDictionaryRef)options) && MRSetElapsedTime) {
        MRSetElapsedTime(target);
    }
}

// Pauses and seeks the player that ignores seeking while playing, without making it wait.
// Below 80 ms is unreliable on Kaset (sometimes stays paused or the seek doesn't stick).
static void PauseSeekPlay(double target, NSUInteger generation) {
    dispatch_queue_t queue = dispatch_get_main_queue();
    MRSendCommand(kMRPause, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), queue, ^{
        if (generation == seekGeneration) SendSeek(target);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), queue, ^{
            MRSendCommand(kMRPlay, NULL);
            ScheduleEmit();
        });
    });
}

// Current playback state: player ID, whether it is playing, whether the source reports a position.
static void ReadPlaybackState(void (^completion)(NSString *client, BOOL playing, NSDictionary *info)) {
    dispatch_queue_t queue = dispatch_get_main_queue();
    dispatch_group_t group = dispatch_group_create();
    __block NSString *client = @"";
    __block BOOL playing = NO;
    __block NSDictionary *info = nil;
    if (MRGetClient && MRClientGetBundleID) {
        dispatch_group_enter(group);
        MRGetClient(queue, ^(id value) {
            if (value) {
                NSString *bundle = (__bridge NSString *)MRClientGetBundleID(value) ?: @"";
                NSString *parent = MRClientGetParentBundleID ? (__bridge NSString *)MRClientGetParentBundleID(value) : nil;
                client = [NSString stringWithFormat:@"%@|%@", parent ?: @"", bundle];
            }
            dispatch_group_leave(group);
        });
    }
    dispatch_group_enter(group);
    MRGetIsPlaying(queue, ^(Boolean value) {
        playing = value;
        dispatch_group_leave(group);
    });
    dispatch_group_enter(group);
    MRGetNowPlayingInfo(queue, ^(CFDictionaryRef result) {
        info = result ? [(__bridge NSDictionary *)result copy] : nil;
        dispatch_group_leave(group);
    });
    dispatch_group_notify(group, queue, ^{ completion(client, playing, info); });
}

static void Seek(double target) {
    NSUInteger generation = ++seekGeneration;
    dispatch_queue_t queue = dispatch_get_main_queue();
    ReadPlaybackState(^(NSString *client, BOOL playing, NSDictionary *info) {
        if (generation != seekGeneration) return;
        BOOL reportsPosition = [info[MRConstant("kMRMediaRemoteNowPlayingInfoElapsedTime")] isKindOfClass:[NSNumber class]];
        // A player previously seen to ignore seeking while playing: fast path without waiting.
        if (playing && reportsPosition && [seekIgnoringClients containsObject:client]) {
            PauseSeekPlay(target, generation);
            return;
        }
        SendSeek(target);
        if (!playing || !reportsPosition) return;
        // Some WebKit-based players (Kaset…) ignore the seek command while playing and apply it while paused.
        // If the position hasn't reached the target shortly after, pause → seek → resume and remember this player.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), queue, ^{
            if (generation != seekGeneration) return; // A new seek came in meanwhile.
            ReadPlaybackState(^(NSString *nowClient, BOOL nowPlaying, NSDictionary *nowInfo) {
                if (generation != seekGeneration || !nowPlaying || ![nowClient isEqualToString:client]) return;
                NSNumber *elapsed = nowInfo[MRConstant("kMRMediaRemoteNowPlayingInfoElapsedTime")];
                NSDate *timestamp = nowInfo[MRConstant("kMRMediaRemoteNowPlayingInfoTimestamp")];
                NSNumber *rate = nowInfo[MRConstant("kMRMediaRemoteNowPlayingInfoPlaybackRate")];
                if (![elapsed isKindOfClass:[NSNumber class]]) return;
                double position = elapsed.doubleValue;
                if ([timestamp isKindOfClass:[NSDate class]]) {
                    double speed = [rate isKindOfClass:[NSNumber class]] && rate.doubleValue > 0 ? rate.doubleValue : 1;
                    position += -timestamp.timeIntervalSinceNow * speed;
                }
                if (fabs(position - (target + 0.5)) < 2) return; // The seek stuck.
                [seekIgnoringClients addObject:client];
                PauseSeekPlay(target + 0.5, generation);
            });
        });
    });
}

static void HandleCommand(NSString *line) {
    if ([line isEqualToString:@"full"]) {
        forceFull = YES;
        Emit();
        return;
    }
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    if (parts.count < 2) return;
    if ([parts[0] isEqualToString:@"cmd"]) {
        MRSendCommand(parts[1].intValue, NULL);
    } else if ([parts[0] isEqualToString:@"seek"]) {
        Seek(parts[1].doubleValue);
    }
    ScheduleEmit();
}

static void ListenForCommands(void) {
    inputBuffer = [NSMutableString string];
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0,
                                                      dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, ^{
        char buffer[512];
        ssize_t count = read(STDIN_FILENO, buffer, sizeof(buffer));
        if (count <= 0) exit(0);
        [inputBuffer appendString:[[NSString alloc] initWithBytes:buffer length:count encoding:NSUTF8StringEncoding] ?: @""];
        NSRange newline;
        while ((newline = [inputBuffer rangeOfString:@"\n"]).location != NSNotFound) {
            NSString *line = [inputBuffer substringToIndex:newline.location];
            [inputBuffer deleteCharactersInRange:NSMakeRange(0, newline.location + 1)];
            HandleCommand([line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
        }
    });
    dispatch_resume(source);
    inputSource = source; // So the source is not released.
}

__attribute__((visibility("default")))
void nowplaying_stream(void) {
    @autoreleasepool {
        if (!LoadMediaRemote()) {
            WriteJSON(@{@"error": @"MediaRemote unavailable"});
            exit(2);
        }
        MRRegisterForNotifications(dispatch_get_main_queue());
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        const char *names[] = {
            "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationClientStateDidChange",
        };
        for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
            [center addObserverForName:MRConstant(names[i]) object:nil queue:NSOperationQueue.mainQueue
                            usingBlock:^(NSNotification *note) { ScheduleEmit(); }];
        }
        // Some players don't report every change; also poll occasionally.
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), 1 * NSEC_PER_SEC, NSEC_PER_SEC / 4);
        dispatch_source_set_event_handler(timer, ^{ Emit(); });
        dispatch_resume(timer);

        // Kaset (YouTube Music) ignores seeking coming via WebKit while playing; don't wait on the first seek.
        seekIgnoringClients = [NSMutableSet setWithObject:@"com.sertacozercan.Kaset|com.apple.WebKit.GPU"];
        ListenForCommands();
        Emit();
    }
    CFRunLoopRun();
    exit(0);
}
