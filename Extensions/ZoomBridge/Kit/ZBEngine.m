// Bộ máy Cầu nối Zoom (TZ.7): phần duy nhất dùng ZoomSDK. Nằm trong ZoomBridgeHost.app (thành phần tải riêng); dịch vụ
// XPC TrinhChieuZoomBridge kiểm chữ ký rồi chuyển hẳn tiến trình sang tệp chạy của thành phần (execv). Bài học từ bản thử TZ.5 (docs/ket-qua-ban-thu-zoom-sdk.md):
// không gọi setAudioDeviceVolume hay stopIncomingAudio; nguồn ngoài chỉ gắn sau khi vào phòng.
// Tiếng về (TZ.13a tối thiểu): chỉ nối tiếng khi loa của SDK là một thiết bị ra ảo (loa câm), vì SDK luôn tự phát tiếng
// người dự ra loa đang chọn; micro tắt lúc nối, Cầu nối không gửi tiếng. Không có loa câm thì không nối tiếng.
#import <AppKit/AppKit.h>
#import <ZoomSDK/ZoomSDK.h>
#import "ZBEngine.h"
#import "ZBStream.h"
#import <QuartzCore/QuartzCore.h>
#import <Accelerate/Accelerate.h>
#import <os/lock.h>
#import <CoreAudio/CoreAudio.h>

/// Gói tiếng gửi: 10 ms ở 48 kHz một kênh, PCM 16 bit.
#define kMicPacket ((NSUInteger)960)

@interface ZBEngine () <ZoomSDKAuthDelegate, ZoomSDKMeetingServiceDelegate,
    ZoomSDKMeetingActionControllerDelegate, ZoomSDKMeetingRecordDelegate, ZoomSDKASControllerDelegate,
    ZoomSDKVirtualVideoSourceDelegate, ZoomSDKAudioRawDataDelegate, ZoomSDKVirtualAudioMicDelegate>
@end

@implementation ZBEngine {
    void (^_sink)(NSData *);
    BOOL _sdkReady, _authed, _inMeeting, _rawStarted, _leaving, _rosterPending;
    /// Hệ thống xin tiếng về; đã vào phòng có tiếng; đang nhận tiếng thô.
    BOOL _audioWanted, _audioJoined, _audioSubscribed;
    int _tickCount;
    NSString *_name;
    NSDictionary *_pendingJoin;
    NSString *_lastState;
    /// Luồng Hệ thống muốn nhận (lệnh `subscribe` cuối), áp lại khi có quyền ghi.
    NSArray<NSDictionary *> *_wanted;
    NSMutableDictionary<NSString *, ZBStream *> *_streams;
    dispatch_source_t _tick;
    NSDictionary *_lastRoster, *_lastSpotlight;
    // Gửi hình (TZ.14). `_wantVideo`, `_sourceAttached` chỉ đụng trên luồng chính; phần gửi khung khoá `_sendLock`.
    BOOL _wantVideo, _sourceAttached;
    // Gửi tiếng (TZ.13b): `_wantAudioSend`, `_micAttached` trên luồng chính; bộ gửi và cờ đang gửi khoá `_sendLock`.
    BOOL _wantAudioSend, _micAttached;
    ZoomSDKAudioRawDataSender *_micSender;  // khoá _sendLock
    BOOL _micSending;                        // khoá _sendLock
    uint64_t _sentAudio;
    // Nhịp gửi tiếng: Hệ thống đẩy gói theo từng đợt của vòng thu (2 tới 10 gói dồn một lúc); SDK cần đều 10 ms một gói,
    // dồn cục thì phía Zoom nghe giật (Mac mini 11/12). Gói chờ trong `_micQueue`, đồng hồ riêng nhả đều. Khoá _sendLock.
    NSMutableData *_micQueue;
    BOOL _micPrimed;
    uint64_t _micUnderruns, _micOverflows, _micFailures, _micBusy;
    uint64_t _micPushed;  // byte Hệ thống đưa tới, khoá _sendLock
    // Bật dần chế độ tiếng gốc, mỗi bước đo 15 giây (chỉ đụng trên _micQueueThread): 0 đo nền, 1 đang thử âm thanh gốc,
    // 2 đang thử nhạc chất lượng cao, 3 xong.
    int _soundPhase;
    double _soundPhaseAt;
    uint64_t _soundSentAt, _soundPushedAt;
    // Dò cách gửi SDK nhận đủ (chỉ đụng trên _micQueueThread, trừ _pauseVideo khoá _sendLock): mỗi cách 12 giây.
    int _micMode;  // 0: 48k một kênh, 1: 48k hai kênh, 2: 16k một kênh, 5: 32k một kênh
    double _probeRatio[6];
    BOOL _pauseVideo;
    id _activity;
    ZoomSDKError _micLastError;
    dispatch_source_t _micTimer;  // chỉ đụng trên luồng chính
    dispatch_queue_t _micQueueThread;
    os_unfair_lock _sendLock;
    ZoomSDKRawDataSender *_videoSender;  // khoá _sendLock
    BOOL _sendingVideo;                  // khoá _sendLock
    int _sendWidth, _sendHeight;         // khoá _sendLock
    dispatch_queue_t _sendQueue;
    BOOL _frameBusy;                     // khoá _sendLock: một khung đang đổi màu thì bỏ khung mới
    uint8_t *_i420;                      // chỉ dùng trên _sendQueue
    size_t _i420Size;
    uint8_t *_scaled;                    // BGRA cỡ gửi, khi khung tới khác cỡ
    size_t _scaledSize;
    vImage_ARGBToYpCbCr _toYUV;
    uint64_t _sentFrames;  // chỉ dùng trên _sendQueue
    // Thống kê hình gửi mỗi phút (khoá _sendLock): khung Hệ thống đưa tới, khung bỏ vì khung trước chưa gửi xong.
    uint64_t _framesIn, _framesBusy;
    double _frameStatsAt;
}

@synthesize frameSink = _frameSink;
@synthesize audioSink = _audioSink;

- (instancetype)initWithEventSink:(void (^)(NSData *))sink {
    if ((self = [super init])) {
        _sink = [sink copy];
        _name = @"Oneway Studio";
        _streams = [NSMutableDictionary new];
        _wanted = @[];
        _sendLock = OS_UNFAIR_LOCK_INIT;
        _micQueue = [NSMutableData data];
        _micQueueThread = dispatch_queue_create("app.trinhchieu.zoombridge.mic",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
        _sendQueue = dispatch_queue_create("app.trinhchieu.zoombridge.send", DISPATCH_QUEUE_SERIAL);
        vImage_YpCbCrPixelRange range = {16, 128, 235, 240, 235, 16, 240, 16};
        vImageConvert_ARGBToYpCbCr_GenerateConversion(kvImage_ARGBToYpCbCrMatrix_ITU_R_709_2, &range, &_toYUV,
            kvImageARGB8888, kvImage420Yp8_Cb8_Cr8, kvImageNoFlags);
    }
    return self;
}

// MARK: Gửi sự kiện

- (void)emit:(NSDictionary *)event {
    NSData *data = [NSJSONSerialization dataWithJSONObject:event options:0 error:nil];
    if (data && _sink) _sink(data);
}

- (void)status:(NSString *)state {
    _lastState = state;
    [self emit:@{@"ev": @"status", @"state": state}];
}

- (void)fail:(NSString *)failure code:(NSInteger)code {
    _lastState = @"failed";
    [self emit:@{@"ev": @"status", @"state": @"failed", @"failure": failure, @"code": @(code)}];
}

// MARK: Lệnh

- (void)handleCommand:(NSData *)command {
    NSDictionary *c = [NSJSONSerialization JSONObjectWithData:command options:0 error:nil];
    if (![c isKindOfClass:NSDictionary.class]) return;
    NSString *cmd = c[@"cmd"];
    if ([cmd isEqualToString:@"configure"]) [self configureWithJWT:c[@"jwt"] name:c[@"name"]];
    else if ([cmd isEqualToString:@"join"]) [self joinMeeting:c[@"meeting"] passcode:c[@"passcode"]];
    else if ([cmd isEqualToString:@"leave"]) [self leave];
    else if ([cmd isEqualToString:@"send"]) {
        NSNumber *video = c[@"video"];
        _wantVideo = [video isKindOfClass:NSNumber.class] && video.boolValue;
        NSNumber *audio = c[@"audio"];
        _wantAudioSend = [audio isKindOfClass:NSNumber.class] && audio.boolValue;
        NSLog(@"Cầu nối Zoom: lệnh gửi hình = %d, tiếng = %d (trong phòng %d)", _wantVideo, _wantAudioSend, _inMeeting);
        [self applyAudioSending];
        [self applySending];
    }
    else if ([cmd isEqualToString:@"audio"]) _audioWanted = [c[@"on"] isKindOfClass:NSNumber.class] && [c[@"on"] boolValue];
    else if ([cmd isEqualToString:@"subscribe"]) {
        NSArray *streams = c[@"streams"];
        _wanted = [streams isKindOfClass:NSArray.class] ? streams : @[];
        [self applySubscriptions];
    }
}

- (void)configureWithJWT:(NSString *)jwt name:(NSString *)name {
    if ([name isKindOfClass:NSString.class] && name.length) _name = name;
    if (![jwt isKindOfClass:NSString.class] || !jwt.length) { [self fail:@"invalidCredentials" code:0]; return; }
    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    if (!_sdkReady) {
        ZoomSDKInitParams *params = [ZoomSDKInitParams new];
        params.needCustomizedUI = YES;  // không có cửa sổ họp của Zoom
        params.enableLog = NO;
        params.enableFips = NO;
        params.zoomDomain = @"zoom.us";
        ZoomSDKError e = [sdk initSDKWithParams:params];
        // Mã 2xxx: lỗi khởi tạo SDK, để phân biệt với lỗi xác thực.
        if (e != ZoomSDKError_Success) { [self fail:@"sdk" code:2000 + e]; return; }
        _sdkReady = YES;
    }
    ZoomSDKAuthService *auth = sdk.getAuthService;
    auth.delegate = self;
    ZoomSDKAuthContext *ctx = [ZoomSDKAuthContext new];
    ctx.jwtToken = jwt;
    _authed = NO;
    ZoomSDKError e = [auth sdkAuth:ctx];
    if (e != ZoomSDKError_Success) [self fail:@"sdk" code:e];
}

- (void)onZoomSDKAuthReturn:(ZoomSDKAuthError)result {
    NSLog(@"Cầu nối Zoom: xác thực SDK = %d", result);
    switch (result) {
        case ZoomSDKAuthError_Success:
            _authed = YES;
            if (_pendingJoin) {
                NSDictionary *j = _pendingJoin;
                _pendingJoin = nil;
                [self joinMeeting:j[@"meeting"] passcode:j[@"passcode"]];
            }
            return;
        case ZoomSDKAuthError_KeyOrSecretWrong:
        case ZoomSDKAuthError_KeyOrSecretEmpty:
        case ZoomSDKAuthError_JwtTokenWrong:
        case ZoomSDKAuthError_AccountNotSupport:
        case ZoomSDKAuthError_AccountNotEnableSDK:
            [self fail:@"invalidCredentials" code:result];
            return;
        case ZoomSDKAuthError_Client_Incompatible:
            [self fail:@"sdkOutdated" code:result];
            return;
        default:
            [self fail:@"sdk" code:1000 + result];
    }
}

- (void)onZoomIdentityExpired {
    // JWT hết hạn khi đang ở trong phòng thì không sao; lần nối sau Hệ thống ký mã mới.
}

- (void)joinMeeting:(NSString *)meeting passcode:(NSString *)passcode {
    if (![meeting isKindOfClass:NSString.class]) return;
    if (!_authed) { _pendingJoin = @{@"meeting": meeting, @"passcode": passcode ?: @""}; [self status:@"joining"]; return; }
    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    ZoomSDKMeetingService *ms = sdk.getMeetingService;
    ms.delegate = self;
    ms.getMeetingActionController.delegate = self;
    ms.getRecordController.delegate = self;
    ms.getASController.delegate = self;

    NSString *digits = [[meeting componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet]
        componentsJoinedByString:@""];
    ZoomSDKJoinMeetingElements *el = [ZoomSDKJoinMeetingElements new];
    el.meetingNumber = digits.longLongValue;
    el.password = [passcode isKindOfClass:NSString.class] ? passcode : @"";
    el.displayName = _name;
    el.userType = ZoomSDKUserType_WithoutLogin;
    el.isNoVideo = !_wantVideo;
    _audioJoined = (_audioWanted || _wantAudioSend) && [self selectMuteSpeaker];
    if ((_audioWanted || _wantAudioSend) && !_audioJoined) [self emit:@{@"ev": @"audio", @"state": @"noMuteSpeaker"}];
    // Micro tắt ngay lúc nối tiếng: Cầu nối chỉ nghe, không bao giờ gửi tiếng của máy này lên phòng.
    [sdk.getSettingService.getAudioSetting enableMuteMicJoinVoip:YES];
    [sdk.getSettingService.getAudioSetting enableAutoJoinVoip:_audioJoined];
    el.isNoAudio = !_audioJoined;
    el.audioRawdataSamplingRate = ZoomSDKAudioRawdataSamplingRate_48K;
    _leaving = NO;
    [self status:@"joining"];
    ZoomSDKError e = [ms joinMeeting:el];
    if (e != ZoomSDKError_Success) [self fail:@"sdk" code:e];
}

- (void)leave {
    _pendingJoin = nil;
    if (!_sdkReady) { [self status:@"idle"]; return; }
    _leaving = YES;
    ZoomSDKMeetingService *ms = ZoomSDK.sharedSDK.getMeetingService;
    [self dropStreams];
    [self resetSending];
    [self resetAudioSending];
    [self stopAudio];
    if (_rawStarted) [ms.getRecordController stopRawRecording];
    _rawStarted = NO;
    if (_inMeeting || [ms getMeetingStatus] != ZoomSDKMeetingStatus_Idle) [ms leaveMeetingWithCmd:LeaveMeetingCmd_Leave];
    else [self status:@"idle"];
}

- (void)shutdown {
    _sink = nil;
    _frameSink = nil;
    _audioSink = nil;
    if (_sdkReady) [self leave];
}

// MARK: Trạng thái phòng

- (void)onMeetingStatusChange:(ZoomSDKMeetingStatus)state meetingError:(ZoomSDKMeetingError)error EndReason:(EndMeetingReason)reason {
    NSLog(@"Cầu nối Zoom: trạng thái phòng %d, lỗi %d, lý do %d", state, error, reason);
    switch (state) {
        case ZoomSDKMeetingStatus_Connecting:
            [self status:@"joining"];
            break;
        case ZoomSDKMeetingStatus_WaitingForHost:
        case ZoomSDKMeetingStatus_InWaitingRoom:
            [self status:@"waitingRoom"];
            break;
        case ZoomSDKMeetingStatus_InMeeting:
            [self inMeeting];
            break;
        case ZoomSDKMeetingStatus_Reconnecting:
            [self status:@"reconnecting"];
            break;
        case ZoomSDKMeetingStatus_Failed:
            _inMeeting = NO;
            _rawStarted = NO;
            [self dropStreams];
            [self resetSending];
            [self resetAudioSending];
            [self stopAudio];
            [self failForMeetingError:error];
            break;
        case ZoomSDKMeetingStatus_Ended:
            _inMeeting = NO;
            _rawStarted = NO;
            [self dropStreams];
            [self resetSending];
            [self resetAudioSending];
            [self stopAudio];
            if (_leaving) [self status:@"idle"];
            else [self status:@"ended"];
            [self emitRosterNow];
            break;
        default:
            break;
    }
}

- (void)failForMeetingError:(ZoomSDKMeetingError)error {
    switch (error) {
        case ZoomSDKMeetingError_PasswordError:
            [self fail:@"wrongPasscode" code:error];
            break;
        case ZoomSDKMeetingError_MeetingNotStart:
        case ZoomSDKMeetingError_MeetingNotExist:
        case ZoomSDKMeetingError_vanityNotExist:
            [self fail:@"meetingNotFound" code:error];
            break;
        case ZoomSDKMeetingError_MeetingOver:
            [self status:@"ended"];
            break;
        case ZoomSDKMeetingError_ClientIncompatible:
            [self fail:@"sdkOutdated" code:error];
            break;
        default:
            [self fail:@"sdk" code:error];
    }
}

- (void)inMeeting {
    _inMeeting = YES;
    [self emitRosterNow];
    [self emitSpotlight];
    [self startTick];
    [self applySending];
    [self applyAudioSending];
    [self tryStartRaw];
    if (!_rawStarted) {
        [self status:@"needsPermission"];
        [ZoomSDK.sharedSDK.getMeetingService.getRecordController requestLocalRecordingPrivilege];
    }
}

// MARK: Quyền ghi

- (void)tryStartRaw {
    if (_rawStarted || !_inMeeting) return;
    ZoomSDKMeetingRecordController *rc = ZoomSDK.sharedSDK.getMeetingService.getRecordController;
    if (rc.canStartRawRecording != ZoomSDKError_Success) return;
    if (rc.startRawRecording != ZoomSDKError_Success) return;
    _rawStarted = YES;
    [self status:@"receiving"];
    [self applySubscriptions];
    [self startAudio];
}

- (void)onRecordPrivilegeChange:(BOOL)canRec {
    if (canRec) {
        [self tryStartRaw];
    } else if (_rawStarted) {
        // Zoom yêu cầu dừng nhận ngay khi quyền bị thu hồi.
        [self dropStreams];
        [self stopAudio];
        [ZoomSDK.sharedSDK.getMeetingService.getRecordController stopRawRecording];
        _rawStarted = NO;
        [self status:@"permissionRevoked"];
    }
}

- (void)onLocalRecordingPrivilegeRequestStatus:(ZoomSDKRequestLocalRecordingStatus)status {
    [self tryStartRaw];
}

- (void)onMeetingCoHostChanged:(unsigned int)userID isCoHost:(BOOL)isCoHost {
    [self tryStartRaw];
    [self scheduleRoster];
}

- (void)onLocalRecordStatus:(ZoomSDKRecordingStatus)status userID:(unsigned int)userID {}
- (void)onLocalRecordingPrivilegeRequested:(ZoomSDKRequestLocalRecordingPrivilegeHandler *)handler {}
- (void)onCloudRecordingStatus:(ZoomSDKRecordingStatus)status {}

// MARK: Luồng hình

/// Tạo, đổi cỡ, huỷ bộ nhận cho khớp `_wanted`. Mỗi mục: `{"kind":"participant"|"share","id":N,"res":360}`, theo thứ
/// tự ưu tiên của kế hoạch (TZ.15 mục 4.4).
///
/// Thứ tự áp để không vượt ngân sách giữa chừng: huỷ bộ nhận thừa, hạ cỡ, tạo mới, nâng cỡ sau cùng, mỗi bước theo thứ
/// tự `_wanted`. Lần đầu SDK từ chối một bước tạo mới hay nâng cỡ (`WrongUsage`: hết ngân sách) thì dừng các bước tạo,
/// nâng còn lại: luồng bị từ chối giữ cỡ cũ (hoặc không có), luồng sau nó cũng vậy. Xong phát tin `streams` báo cỡ
/// đang chạy thật của từng luồng, để Hệ thống tự hạ ngân sách và lập lại kế hoạch.
- (void)applySubscriptions {
    if (!_rawStarted) return;
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray new];
    NSMutableSet<NSString *> *keep = [NSMutableSet new];
    for (NSDictionary *w in _wanted) {
        if (![w isKindOfClass:NSDictionary.class]) continue;
        NSString *kind = w[@"kind"];
        NSNumber *target = w[@"id"], *res = w[@"res"];
        if (![kind isKindOfClass:NSString.class] || ![target isKindOfClass:NSNumber.class]) continue;
        BOOL share = [kind isEqualToString:@"share"];
        NSString *key = [NSString stringWithFormat:@"%@:%u", share ? @"s" : @"p", target.unsignedIntValue];
        if ([keep containsObject:key]) continue;
        int resolution = [res isKindOfClass:NSNumber.class] ? res.intValue : 360;
        [keep addObject:key];
        [entries addObject:@{@"key": key, @"id": target, @"share": @(share), @"res": @(resolution)}];
    }

    // 1. Huỷ bộ nhận thừa.
    for (NSString *key in _streams.allKeys) {
        if ([keep containsObject:key]) continue;
        [_streams[key] destroy];
        [_streams removeObjectForKey:key];
    }
    NSMutableDictionary<NSString *, NSNumber *> *errors = [NSMutableDictionary new];
    // 2. Hạ cỡ (hạ luôn được; lỗi thì ghi lại, luồng giữ cỡ cũ).
    for (NSDictionary *e in entries) {
        ZBStream *existing = _streams[e[@"key"]];
        int resolution = [e[@"res"] intValue];
        if (!existing || [e[@"share"] boolValue] || resolution >= existing.resolution) continue;
        ZoomSDKError err = [existing setResolution:resolution];
        if (err != ZoomSDKError_Success) errors[e[@"key"]] = @(err);
    }
    // 3. Tạo mới, 4. nâng cỡ: dừng ở lần từ chối đầu tiên.
    BOOL stopped = NO;
    for (NSDictionary *e in entries) {
        NSString *key = e[@"key"];
        if (_streams[key]) continue;
        if (stopped) {
            errors[key] = @(ZoomSDKError_WrongUsage);
            continue;
        }
        BOOL share = [e[@"share"] boolValue];
        __weak ZBEngine *weakSelf = self;
        ZoomSDKError err = ZoomSDKError_Success;
        ZBStream *stream = [ZBStream streamWithKey:key targetID:[e[@"id"] unsignedIntValue]
            type:share ? ZoomSDKRawDataType_Share : ZoomSDKRawDataType_Video resolution:[e[@"res"] intValue]
            frameSink:^(NSString *k, NSInteger index, NSArray<IOSurface *> *surfaces) {
                ZBEngine *strong = weakSelf;
                if (strong && strong->_frameSink) strong->_frameSink(k, index, surfaces);
            } error:&err];
        if (stream) {
            _streams[key] = stream;
        } else {
            errors[key] = @(err);
            if (err == ZoomSDKError_WrongUsage) stopped = YES;
        }
    }
    for (NSDictionary *e in entries) {
        NSString *key = e[@"key"];
        ZBStream *existing = _streams[key];
        int resolution = [e[@"res"] intValue];
        if (!existing || [e[@"share"] boolValue] || resolution <= existing.resolution) continue;
        if (stopped) {
            errors[key] = @(ZoomSDKError_WrongUsage);
            continue;
        }
        ZoomSDKError err = [existing setResolution:resolution];
        if (err != ZoomSDKError_Success) {
            errors[key] = @(err);
            if (err == ZoomSDKError_WrongUsage) stopped = YES;
        }
    }
    [self emitStreams:entries errors:errors];
    [self startTick];
}

/// Tin `streams` (TZ.15): mỗi luồng Hệ thống xin, cỡ đang chạy thật và `ok`/`failed`; kèm một dòng nhật ký tóm tắt
/// (số luồng mỗi cỡ, luồng bị từ chối với mã lỗi; không có tên người dự).
- (void)emitStreams:(NSArray<NSDictionary *> *)entries errors:(NSDictionary<NSString *, NSNumber *> *)errors {
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:entries.count];
    NSMutableDictionary<NSNumber *, NSNumber *> *counts = [NSMutableDictionary new];
    NSMutableArray<NSString *> *rejected = [NSMutableArray new];
    for (NSDictionary *e in entries) {
        NSString *key = e[@"key"];
        ZBStream *stream = _streams[key];
        if (stream) {
            // Luồng chia sẻ luôn đăng ký 1080p (ZBStream), báo đúng cỡ đó.
            int actual = [e[@"share"] boolValue] ? 1080 : stream.resolution;
            counts[@(actual)] = @(counts[@(actual)].intValue + 1);
            [items addObject:@{@"key": key, @"res": @(actual), @"state": @"ok"}];
        } else {
            [items addObject:@{@"key": key, @"res": @0, @"state": @"failed"}];
        }
        NSNumber *err = errors[key];
        if (err) {
            int wanted = [e[@"res"] intValue];
            [rejected addObject:[NSString stringWithFormat:@"%@@%d=%d", key, wanted, err.intValue]];
        }
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray new];
    for (NSNumber *res in [counts.allKeys sortedArrayUsingSelector:@selector(compare:)].reverseObjectEnumerator) {
        [parts addObject:[NSString stringWithFormat:@"%@x%dp", counts[res], res.intValue]];
    }
    NSLog(@"Cầu nối Zoom: áp %lu luồng xin, đang nhận %@; từ chối %lu%@%@", (unsigned long)entries.count,
        parts.count ? [parts componentsJoinedByString:@" + "] : @"0", (unsigned long)rejected.count,
        rejected.count ? @": " : @"", [rejected componentsJoinedByString:@", "]);
    [self emit:@{@"ev": @"streams", @"streams": items}];
}

- (void)dropStreams {
    for (ZBStream *s in _streams.allValues) [s destroy];
    [_streams removeAllObjects];
}

/// Luồng không có khung quá 6 giây: đăng ký lại (đăng ký lúc người đó chưa bật camera thì SDK không tự gửi khi bật).
- (void)startTick {
    if (_tick) return;
    _tick = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_tick, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 10);
    __weak ZBEngine *weakSelf = self;
    dispatch_source_set_event_handler(_tick, ^{
        ZBEngine *strong = weakSelf;
        if (!strong) return;
        [strong emitRosterNow];
        [strong emitSpotlight];
        if (++strong->_tickCount % 5 == 0) [strong guardSpeaker];
        double now = CACurrentMediaTime();
        ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
        for (ZBStream *s in strong->_streams.allValues) {
            if (now - s.lastActivity <= 6) continue;
            // Người tắt camera thì không có khung là đúng: đăng ký lại vô ích mà gọi SDK trên luồng chính có lúc mất
            // vài giây (làm Hệ thống tưởng Cầu nối treo). Khi họ bật camera, nhịp sau sẽ đăng ký lại.
            if (s.type == ZoomSDKRawDataType_Video && ![ac getUserByUserID:s.targetID].isVideoOn) continue;
            [s resubscribe];
        }
    });
    dispatch_resume(_tick);
}

// MARK: Gửi tiếng (TZ.13b)

/// Micro ảo: tiếng hội trường Hệ thống đẩy lên thay micro của máy. Cần VoIP đã nối (loa câm giữ loa thật im) và đã vào
/// phòng; gắn trước khi vào phòng thì SDK không gọi `onMicStartSend` (bản thử TZ.5 câu 10).
- (void)applyAudioSending {
    if (!_inMeeting || _leaving) return;
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    unsigned int me = ac.getMyself.getUserID;
    if (_wantAudioSend) {
        if (!_audioJoined) {
            if (![self selectMuteSpeaker]) {
                [self emit:@{@"ev": @"sendAudio", @"state": @"noMuteSpeaker"}];
                return;
            }
            _audioJoined = YES;
            [ac actionMeetingWithCmd:ActionMeetingCmd_JoinVoip userID:0 onScreen:ScreenType_First];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(),
                ^{ [self applyAudioSending]; });
            return;
        }
        if (!_micAttached) {
            ZoomSDKRawDataAudioSourceController *as = nil;
            [ZoomSDK.sharedSDK.getRawDataController getRawDataAudioSourceHelper:&as];
            ZoomSDKError e = as ? [as setExternalAudioSource:self] : ZoomSDKError_Failed;
            NSLog(@"Cầu nối Zoom: gắn micro ảo = %d", e);
            if (e != ZoomSDKError_Success) {
                [self emit:@{@"ev": @"sendAudio", @"state": @"failed", @"code": @(e)}];
                return;
            }
            _micAttached = YES;
        }
        [self selectSteadyMic];
        if (me) [ac actionMeetingWithCmd:ActionMeetingCmd_UnMuteAudio userID:me onScreen:ScreenType_First];
        [self emit:@{@"ev": @"sendAudio", @"state": @"waiting"}];
    } else if (_micAttached) {
        if (me) [ac actionMeetingWithCmd:ActionMeetingCmd_MuteAudio userID:me onScreen:ScreenType_First];
        ZoomSDKRawDataAudioSourceController *as = nil;
        [ZoomSDK.sharedSDK.getRawDataController getRawDataAudioSourceHelper:&as];
        [as setExternalAudioSource:nil];
        [self resetAudioSending];
    }
}

/// Tiếng hội trường (nhạc, hát, giảng) đi lên nguyên bản cần "Âm thanh gốc" (không thì Zoom lọc nhạc như tiếng ồn).
/// Đo 11/12 trên Mac mini: bật cả âm thanh gốc lẫn nhạc chất lượng cao một lúc thì SDK chỉ nhận 1/4 lượng tiếng (trước
/// khi bật nhận đủ), nghe giật đều. Vì vậy bật từng bước, mỗi bước đo tỉ lệ SDK nhận trong 15 giây; bước nào làm tỉ lệ
/// tụt thì tắt lại bước đó và ghi nhật ký. Bước 1: âm thanh gốc (kèm tắt tự chỉnh micro). Bước 2: nhạc chất lượng cao.
- (void)setSoundStep:(int)step on:(BOOL)on {
    ZoomSDKAudioSetting *settings = ZoomSDK.sharedSDK.getSettingService.getAudioSetting;
    if (step == 1) {
        ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
        BOOL supported = [ac isSupportUseOriginalSound];
        ZoomSDKError adjust = on ? [settings enableAutoAdjustMic:NO] : ZoomSDKError_Success;
        ZoomSDKError original = supported ? [ac enableUseOriginalSound:on] : ZoomSDKError_UnSupportedFeature;
        NSLog(@"Cầu nối Zoom: âm thanh gốc %@ = %d (hỗ trợ %d, đang %d), tắt tự chỉnh micro = %d",
            on ? @"bật" : @"tắt lại", original, supported, [ac isUseOriginalSoundOn], adjust);
    } else {
        ZoomSDKError music = [settings setHighFideMusicMode:on];
        NSLog(@"Cầu nối Zoom: nhạc chất lượng cao %@ = %d (đang %d)", on ? @"bật" : @"tắt lại", music,
            settings.isHighFideMusicMode);
    }
}

/// Cỡ đệm vào/ra của từng thiết bị tiếng, nhìn từ trong tiến trình Cầu nối (cỡ đệm tính theo tiến trình: SDK tự đặt
/// lớn thì ngoài không thấy). Nghi SDK rút một khung 10 ms tiếng ảo mỗi vòng thiết bị: vòng 2048 khung ở 48 kHz là
/// 23,4 lần mỗi giây, khớp số đo 11/12. `fix`: thiết bị nào đệm trên 512 khung thì đặt về 512.
- (void)logDeviceBuffers:(BOOL)fix {
    AudioObjectPropertyAddress addr = {kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &addr, 0, NULL, &size) != noErr || size == 0) return;
    NSMutableData *ids = [NSMutableData dataWithLength:size];
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr, 0, NULL, &size, ids.mutableBytes) != noErr) return;
    NSMutableArray<NSString *> *parts = [NSMutableArray new];
    for (NSUInteger i = 0; i < size / sizeof(AudioObjectID); i++) {
        AudioObjectID device = ((AudioObjectID *)ids.bytes)[i];
        CFStringRef name = NULL;
        UInt32 n = sizeof name;
        AudioObjectPropertyAddress a = {kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
        AudioObjectGetPropertyData(device, &a, 0, NULL, &n, &name);
        UInt32 frames = 0, running = 0;
        n = sizeof frames;
        a.mSelector = kAudioDevicePropertyBufferFrameSize;
        AudioObjectGetPropertyData(device, &a, 0, NULL, &n, &frames);
        n = sizeof running;
        a.mSelector = kAudioDevicePropertyDeviceIsRunning;
        AudioObjectGetPropertyData(device, &a, 0, NULL, &n, &running);
        NSString *text = [NSString stringWithFormat:@"%@ %u%@", (__bridge NSString *)name ?: @"?", frames, running ? @"*" : @""];
        if (fix && frames > 512) {
            UInt32 wanted = 512;
            a.mSelector = kAudioDevicePropertyBufferFrameSize;
            OSStatus status = AudioObjectSetPropertyData(device, &a, 0, NULL, sizeof wanted, &wanted);
            UInt32 now = 0;
            n = sizeof now;
            AudioObjectGetPropertyData(device, &a, 0, NULL, &n, &now);
            text = [text stringByAppendingFormat:@"→%u(mã %d)", now, (int)status];
        }
        [parts addObject:text];
        if (name) CFRelease(name);
    }
    NSLog(@"Cầu nối Zoom: đệm thiết bị (khung, * là đang chạy trong Cầu nối): %@", [parts componentsJoinedByString:@" | "]);
}

/// Dò cách gửi (đo 11/12 trên Mac mini: SDK chỉ nhận đúng 1/4 lượng tiếng 48 kHz một kênh, bất kể cỡ gói, chế độ
/// tiếng và micro thật). Trên `_micQueueThread`, mỗi nhịp; mỗi cách đo 12 giây rồi ghi tỉ lệ SDK nhận:
/// 0: 48k một kênh · 1: 48k hai kênh · 2: 16k một kênh · 3: 48k một kênh, tạm ngưng gửi hình · 4: 48k một kênh, giữ
/// tiến trình không bị macOS hãm · 5: 32k một kênh. Xong thì dùng định dạng được nhận nhiều nhất và bật âm thanh gốc.
- (void)stepSoundMode:(double)now {
    if (_soundPhase >= 6) return;
    os_unfair_lock_lock(&_sendLock);
    uint64_t sent = _sentAudio * kMicPacket, pushed = _micPushed;
    os_unfair_lock_unlock(&_sendLock);
    if (_soundPhaseAt == 0) {
        _soundPhaseAt = now;
        _soundSentAt = sent;
        _soundPushedAt = pushed;
        return;
    }
    if (now - _soundPhaseAt < 12) return;
    uint64_t pushedDelta = pushed - _soundPushedAt, sentDelta = sent - _soundSentAt;
    _soundPhaseAt = now;
    _soundSentAt = sent;
    _soundPushedAt = pushed;
    // Hệ thống chưa đưa đủ tiếng (dưới 8 giây trong 12 giây): chưa chấm được, đo lại.
    if (pushedDelta < kMicPacket * 800) return;
    int phase = _soundPhase;
    double ratio = (double)sentDelta / (double)pushedDelta;
    _probeRatio[phase] = ratio;
    static NSString *const names[] = {@"48k một kênh", @"sau khi đặt đệm thiết bị 512 khung", @"16k một kênh", @"48k một kênh, ngưng hình",
        @"48k một kênh, không hãm tiến trình", @"32k một kênh"};
    NSLog(@"Cầu nối Zoom: dò tiếng %d (%@): SDK nhận %.0f%%", phase, names[phase], ratio * 100);
    _soundPhase = ++phase;
    // Bản đo đệm thiết bị: sau bước nền thì đặt đệm về 512 khung và đo lại; bỏ các bước dò định dạng (đã đo, không khác).
    if (phase == 1) [self logDeviceBuffers:YES];
    if (phase == 2) phase = _soundPhase = 6;
    BOOL pause = NO;
    os_unfair_lock_lock(&_sendLock);
    _pauseVideo = pause;
    os_unfair_lock_unlock(&_sendLock);
    if (phase == 4 && !_activity) {
        _activity = [NSProcessInfo.processInfo
            beginActivityWithOptions:NSActivityUserInitiated | NSActivityLatencyCritical
                              reason:@"Gửi tiếng và hình lên Zoom"];
    }
    if (phase < 6) {
        _micMode = 0;
        return;
    }
    int best = 0;
    for (int mode = 1; mode < 6; mode++) {
        if ((mode == 1 || mode == 2 || mode == 5) && _probeRatio[mode] > _probeRatio[best] + 0.1) best = mode;
    }
    _micMode = best;
    NSLog(@"Cầu nối Zoom: dò tiếng xong, dùng cách %d (%@)", best, names[best]);
    dispatch_async(dispatch_get_main_queue(), ^{ [self setSoundStep:1 on:YES]; });
}

- (void)resetAudioSending {
    _micAttached = NO;
    [self stopMicTimer];
    _soundPhase = 0;
    _soundPhaseAt = 0;
    _micMode = 0;
    os_unfair_lock_lock(&_sendLock);
    _micSender = nil;
    _micSending = NO;
    _micQueue.length = 0;
    _micPrimed = NO;
    _pauseVideo = NO;
    os_unfair_lock_unlock(&_sendLock);
    [self emit:@{@"ev": @"sendAudio", @"state": @"off"}];
}

- (void)onMicInitialize:(ZoomSDKAudioRawDataSender *)rawdataSender {
    os_unfair_lock_lock(&_sendLock);
    _micSender = rawdataSender;
    os_unfair_lock_unlock(&_sendLock);
}

- (void)onMicStartSend {
    os_unfair_lock_lock(&_sendLock);
    _micSending = YES;
    os_unfair_lock_unlock(&_sendLock);
    NSLog(@"Cầu nối Zoom: micro ảo bắt đầu gửi");
    dispatch_async(dispatch_get_main_queue(), ^{
        // SDK nhớ cài đặt tiếng giữa các lần chạy (đo 11/12: sau khi một bản trước bật nhạc chất lượng cao, bản sau vào
        // phòng đã chỉ nhận 25% ngay từ đầu). Tắt hẳn cả hai trước khi đo nền.
        if (self->_soundPhase == 0) {
            [self setSoundStep:2 on:NO];
            [self setSoundStep:1 on:NO];
        }
        [self startMicTimer];
        [self emit:@{@"ev": @"sendAudio", @"state": @"sending"}];
    });
}

- (void)onMicStopSend {
    os_unfair_lock_lock(&_sendLock);
    _micSending = NO;
    _micQueue.length = 0;
    _micPrimed = NO;
    os_unfair_lock_unlock(&_sendLock);
    dispatch_async(dispatch_get_main_queue(), ^{
        [self stopMicTimer];
        if (self->_micAttached) [self emit:@{@"ev": @"sendAudio", @"state": @"waiting"}];
    });
}

- (void)onMicUninitialized {
    os_unfair_lock_lock(&_sendLock);
    _micSender = nil;
    _micSending = NO;
    os_unfair_lock_unlock(&_sendLock);
}

/// Đệm tối đa 200 ms (quá thì bỏ phần cũ để độ trễ không dồn); bắt đầu nhả khi có 40 ms (đủ đỡ nhịp thu 21 ms).
static const NSUInteger kMicMaxQueue = kMicPacket * 20;
static const NSUInteger kMicPrime = kMicPacket * 4;

- (void)pushAudio:(NSData *)pcm {
    // Nhận tới 40 ms một lần; gói lạ thì bỏ.
    if (pcm.length < 2 || pcm.length > 3840 || pcm.length % 2) return;
    os_unfair_lock_lock(&_sendLock);
    if (_micSending) {
        _micPushed += pcm.length;
        [_micQueue appendData:pcm];
        if (_micQueue.length > kMicMaxQueue) {
            NSUInteger extra = _micQueue.length - kMicMaxQueue;
            extra -= extra % 2;
            [_micQueue replaceBytesInRange:NSMakeRange(0, extra) withBytes:NULL length:0];
            _micOverflows++;
        }
    }
    os_unfair_lock_unlock(&_sendLock);
}

/// Đồng hồ nhả tiếng: mỗi 10 ms gửi phần đang chờ, tối đa 30 ms một lần (đúng khuyến nghị của SDK). SDK trả
/// TooFrequentCall khi đệm của nó còn đầy: không phải lỗi, giữ nguyên phần chờ để nhịp sau gửi, không bỏ.
- (void)startMicTimer {
    if (_micTimer) return;
    _micTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, DISPATCH_TIMER_STRICT, _micQueueThread);
    dispatch_source_set_timer(_micTimer, dispatch_time(DISPATCH_TIME_NOW, 0), 10 * NSEC_PER_MSEC, NSEC_PER_MSEC);
    __block double start = 0;
    __block uint64_t logged = 0;
    __weak ZBEngine *weakSelf = self;
    dispatch_source_set_event_handler(_micTimer, ^{
        ZBEngine *strong = weakSelf;
        if (!strong) return;
        double now = CACurrentMediaTime();
        if (start == 0) start = now;
        [strong sendQueuedMic];
        [strong stepSoundMode:now];
        if (now - start - logged * 60.0 >= 60.0) {
            logged++;
            [strong logMicStats];
            [strong logDeviceBuffers:NO];
        }
    });
    dispatch_resume(_micTimer);
}

- (void)stopMicTimer {
    if (!_micTimer) return;
    dispatch_source_cancel(_micTimer);
    _micTimer = nil;
}

/// Gửi tối đa 30 ms một lần (SDK khuyên 10, 20 hoặc 30 ms; quá 100 ms thì từ chối).
#define kMicMaxSend (kMicPacket * 3)

/// Chạy trên `_micQueueThread`.
- (void)sendQueuedMic {
    static char chunk[kMicMaxSend];
    os_unfair_lock_lock(&_sendLock);
    ZoomSDKAudioRawDataSender *sender = _micSending ? _micSender : nil;
    NSUInteger length = 0;
    if (!_micPrimed && _micQueue.length >= kMicPrime) _micPrimed = YES;
    if (_micPrimed && _micQueue.length >= kMicPacket) {
        length = MIN(_micQueue.length, (NSUInteger)kMicMaxSend);
        length -= length % kMicPacket;
        memcpy(chunk, _micQueue.bytes, length);
    } else if (_micPrimed) {
        // Hết đệm: chờ đầy lại 40 ms rồi mới nhả tiếp (thay vì nhả lắt nhắt từng gói).
        _micPrimed = NO;
        _micUnderruns++;
    }
    os_unfair_lock_unlock(&_sendLock);
    if (!sender || length == 0) return;
    // Đổi sang định dạng đang dò (nguồn luôn là 48 kHz một kênh, 16 bit).
    static int16_t out[kMicMaxSend];  // đủ cho hai kênh
    const int16_t *in = (const int16_t *)chunk;
    NSUInteger frames = length / 2, outBytes = length;
    const char *payload = chunk;
    int rate = 48000;
    ZoomSDKAudioChannel channel = ZoomSDKAudioChannel_Mono;
    if (_micMode == 1) {
        for (NSUInteger i = 0; i < frames; i++) out[2 * i] = out[2 * i + 1] = in[i];
        payload = (const char *)out;
        outBytes = length * 2;
        channel = ZoomSDKAudioChannel_Stereo;
    } else if (_micMode == 2) {
        for (NSUInteger i = 0; i < frames / 3; i++) out[i] = (int16_t)((in[3 * i] + in[3 * i + 1] + in[3 * i + 2]) / 3);
        payload = (const char *)out;
        outBytes = length / 3;
        rate = 16000;
    } else if (_micMode == 5) {
        for (NSUInteger i = 0; i < frames / 3; i++) {
            out[2 * i] = in[3 * i];
            out[2 * i + 1] = (int16_t)((in[3 * i + 1] + in[3 * i + 2]) / 2);
        }
        payload = (const char *)out;
        outBytes = length * 2 / 3;
        rate = 32000;
    }
    ZoomSDKError e = [sender send:(char *)payload dataLength:(unsigned int)outBytes sampleRate:rate channel:channel];
    os_unfair_lock_lock(&_sendLock);
    if (e == ZoomSDKError_TooFrequentCall) {
        _micBusy++;  // giữ phần chờ, lần sau gửi
    } else {
        // Thành công, hoặc lỗi thật (gói hỏng): bỏ phần đã thử để không kẹt mãi.
        if (_micQueue.length >= length) [_micQueue replaceBytesInRange:NSMakeRange(0, length) withBytes:NULL length:0];
        if (e == ZoomSDKError_Success) {
            _sentAudio += length / kMicPacket;
        } else {
            _micFailures++;
            _micLastError = e;
        }
    }
    os_unfair_lock_unlock(&_sendLock);
}

/// Mỗi phút một dòng: đã gửi, hụt đệm (Hệ thống gửi chậm), tràn đệm (gửi dồn), SDK từ chối.
- (void)logMicStats {
    os_unfair_lock_lock(&_sendLock);
    uint64_t sent = _sentAudio, under = _micUnderruns, over = _micOverflows, failed = _micFailures, busy = _micBusy;
    ZoomSDKError last = _micLastError;
    NSUInteger queued = _micQueue.length / kMicPacket;
    os_unfair_lock_unlock(&_sendLock);
    NSLog(@"Cầu nối Zoom: đã gửi %llu gói tiếng 10 ms, SDK bảo chờ %llu lần, hụt đệm %llu, tràn đệm %llu, lỗi %llu (mã %d), "
          @"đang chờ %lu gói", sent, busy, under, over, failed, last, (unsigned long)queued);
}

// MARK: Gửi hình (TZ.14)

/// Khớp nguồn hình ảo với ý muốn. Bài học bản thử (câu 9): `setExternalVideoSource` phải gọi SAU khi vào phòng, gọi
/// trước thì không bao giờ có `onStartSend`; gửi đúng cỡ SDK gợi ý, cỡ khác danh sách thì Zoom bỏ khung.
- (void)applySending {
    if (!_inMeeting) return;
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    unsigned int myID = ac.getMyself.getUserID;
    if (_wantVideo) {
        if (!_sourceAttached) {
            ZoomSDKRawDataVideoSourceController *vs = nil;
            [ZoomSDK.sharedSDK.getRawDataController getRawDataVideoSourceHelper:&vs];
            ZoomSDKError e = vs ? [vs setExternalVideoSource:self videoDataFormat:ZoomSDKFrameDataFormat_I420_Limited]
                                : ZoomSDKError_Failed;
            NSLog(@"Cầu nối Zoom: gắn nguồn hình gửi = %d", e);
            if (e != ZoomSDKError_Success) {
                [self emit:@{@"ev": @"send", @"state": @"failed", @"code": @(e)}];
                return;
            }
            _sourceAttached = YES;
        }
        ZoomSDKError e = [ac actionMeetingWithCmd:ActionMeetingCmd_UnMuteVideo userID:myID onScreen:ScreenType_First];
        NSLog(@"Cầu nối Zoom: bật hình gửi = %d", e);
        [self emitSendState];
    } else if (_sourceAttached) {
        [ac actionMeetingWithCmd:ActionMeetingCmd_MuteVideo userID:myID onScreen:ScreenType_First];
        os_unfair_lock_lock(&_sendLock);
        _sendingVideo = NO;
        os_unfair_lock_unlock(&_sendLock);
        [self emitSendState];
    }
}

- (void)resetSending {
    _sourceAttached = NO;
    os_unfair_lock_lock(&_sendLock);
    _sendingVideo = NO;
    _videoSender = nil;
    os_unfair_lock_unlock(&_sendLock);
    [self emitSendState];
}

- (void)emitSendState {
    os_unfair_lock_lock(&_sendLock);
    BOOL sending = _sendingVideo && _videoSender != nil;
    int w = _sendWidth, h = _sendHeight;
    os_unfair_lock_unlock(&_sendLock);
    if (!_wantVideo) [self emit:@{@"ev": @"send", @"state": @"off"}];
    else if (sending && w > 0 && h > 0) [self emit:@{@"ev": @"send", @"state": @"sending", @"width": @(w), @"height": @(h)}];
    else [self emit:@{@"ev": @"send", @"state": _inMeeting ? @"waiting" : @"off"}];
}

- (void)onInitialize:(ZoomSDKRawDataSender *)sender supportedCapabilityList:(NSArray *)capabilityList
    suggestCapability:(ZoomSDKVideoCapabilityItem *)suggestCap {
    os_unfair_lock_lock(&_sendLock);
    _videoSender = sender;
    _sendWidth = (int)suggestCap.getWidth & ~1;
    _sendHeight = (int)suggestCap.getHeight & ~1;
    os_unfair_lock_unlock(&_sendLock);
    NSLog(@"Cầu nối Zoom: nguồn hình gửi sẵn sàng, gợi ý %ux%u@%u", suggestCap.getWidth, suggestCap.getHeight,
        suggestCap.getFrame);
    dispatch_async(dispatch_get_main_queue(), ^{ [self emitSendState]; });
}

- (void)onPropertyChange:(NSArray *)supportedCapabilityList suggestCapability:(ZoomSDKVideoCapabilityItem *)suggestCap {
    os_unfair_lock_lock(&_sendLock);
    _sendWidth = (int)suggestCap.getWidth & ~1;
    _sendHeight = (int)suggestCap.getHeight & ~1;
    os_unfair_lock_unlock(&_sendLock);
    dispatch_async(dispatch_get_main_queue(), ^{ [self emitSendState]; });
}

- (void)onStartSend {
    os_unfair_lock_lock(&_sendLock);
    _sendingVideo = YES;
    os_unfair_lock_unlock(&_sendLock);
    dispatch_async(dispatch_get_main_queue(), ^{ [self emitSendState]; });
}

- (void)onStopSend {
    os_unfair_lock_lock(&_sendLock);
    _sendingVideo = NO;
    os_unfair_lock_unlock(&_sendLock);
    dispatch_async(dispatch_get_main_queue(), ^{ [self emitSendState]; });
}

- (void)onUninitialize {
    os_unfair_lock_lock(&_sendLock);
    _videoSender = nil;
    _sendingVideo = NO;
    os_unfair_lock_unlock(&_sendLock);
}

- (void)pushFrame:(IOSurface *)surface {
    os_unfair_lock_lock(&_sendLock);
    BOOL ready = _sendingVideo && _videoSender && !_frameBusy && !_pauseVideo && _sendWidth > 0 && _sendHeight > 0;
    if (ready) _frameBusy = YES;
    _framesIn++;
    if (_sendingVideo && _frameBusy && !ready) _framesBusy++;
    double now = CACurrentMediaTime();
    if (_frameStatsAt == 0) _frameStatsAt = now;
    BOOL report = now - _frameStatsAt >= 60;
    uint64_t framesIn = _framesIn, framesBusy = _framesBusy;
    double span = now - _frameStatsAt;
    if (report) {
        _framesIn = 0;
        _framesBusy = 0;
        _frameStatsAt = now;
    }
    os_unfair_lock_unlock(&_sendLock);
    if (report) {
        NSLog(@"Cầu nối Zoom: hình gửi %.1f khung/giây từ Hệ thống, bỏ %llu khung vì đang bận (%dx%d)",
            framesIn / span, framesBusy, _sendWidth, _sendHeight);
    }
    if (!ready) return;
    dispatch_async(_sendQueue, ^{
        [self sendSurface:surface];
        os_unfair_lock_lock(&self->_sendLock);
        self->_frameBusy = NO;
        os_unfair_lock_unlock(&self->_sendLock);
    });
}

/// Trên `_sendQueue`: BGRA (co về cỡ gửi nếu khác) → I420 → `sendRawData`. Khung hỏng, cỡ lạ: bỏ, không sập.
- (void)sendSurface:(IOSurface *)surface {
    os_unfair_lock_lock(&_sendLock);
    ZoomSDKRawDataSender *sender = _videoSender;
    int w = _sendWidth, h = _sendHeight;
    os_unfair_lock_unlock(&_sendLock);
    if (!sender || w < 2 || h < 2 || w > 4096 || h > 4096) return;
    int sw = (int)surface.width, sh = (int)surface.height;
    if (sw < 2 || sh < 2 || surface.pixelFormat != (OSType)'BGRA') return;
    size_t need = (size_t)w * h * 3 / 2;
    if (_i420Size != need) {
        free(_i420);
        _i420 = malloc(need);
        _i420Size = _i420 ? need : 0;
        if (!_i420) return;
    }
    if ([surface lockWithOptions:kIOSurfaceLockReadOnly seed:NULL] != KERN_SUCCESS) return;
    vImage_Buffer src = {surface.baseAddress, (vImagePixelCount)sh, (vImagePixelCount)sw, (size_t)surface.bytesPerRow};
    vImage_Error err = kvImageNoError;
    if (sw != w || sh != h) {
        size_t bytes = (size_t)w * h * 4;
        if (_scaledSize != bytes) {
            free(_scaled);
            _scaled = malloc(bytes);
            _scaledSize = _scaled ? bytes : 0;
        }
        if (!_scaled) { [surface unlockWithOptions:kIOSurfaceLockReadOnly seed:NULL]; return; }
        vImage_Buffer scaled = {_scaled, (vImagePixelCount)h, (vImagePixelCount)w, (size_t)w * 4};
        err = vImageScale_ARGB8888(&src, &scaled, NULL, kvImageNoFlags);
        src = scaled;
    }
    if (err == kvImageNoError) {
        uint8_t *y = _i420, *u = _i420 + (size_t)w * h, *v = u + (size_t)w * h / 4;
        vImage_Buffer yb = {y, (vImagePixelCount)h, (vImagePixelCount)w, (size_t)w};
        vImage_Buffer ub = {u, (vImagePixelCount)h / 2, (vImagePixelCount)w / 2, (size_t)w / 2};
        vImage_Buffer vb = {v, (vImagePixelCount)h / 2, (vImagePixelCount)w / 2, (size_t)w / 2};
        // BGRA trong bộ nhớ → thứ tự ARGB của vImage: A ở 3, R ở 2, G ở 1, B ở 0.
        const uint8_t permute[4] = {3, 2, 1, 0};
        err = vImageConvert_ARGB8888To420Yp8_Cb8_Cr8(&src, &yb, &ub, &vb, &_toYUV, permute, kvImageNoFlags);
    }
    [surface unlockWithOptions:kIOSurfaceLockReadOnly seed:NULL];
    if (err != kvImageNoError) return;
    [sender sendRawData:(char *)_i420 width:w height:h dataLength:(int)need
               rotation:ZoomSDKLOCAL_DEVICE_ROTATION_ACTION_0];
    // Nhật ký thưa (khung đầu, rồi mỗi phút ở 25 khung mỗi giây) để biết khung có thật sự đi lên Zoom.
    if (_sentFrames++ % 1500 == 0) NSLog(@"Cầu nối Zoom: đã gửi %llu khung %dx%d", _sentFrames, w, h);
}
// MARK: Tiếng về

/// Chọn loa của SDK là một thiết bị ra ảo. SDK phát tiếng người dự ra loa đang chọn; loa ảo giữ loa thật im, tiếng thô
/// vẫn tới (bản thử TZ.5 câu 3). Thứ tự ưu tiên: BlackHole, NDI Audio, Loopback, Soundflower.
/// Micro thật của SDK khi gửi tiếng ảo. Đo 11/12 trên Mac mini: SDK nhận đúng 10 ms tiếng mỗi 41,7 ms (24 lần mỗi
/// giây, tức 2000 khung ở 48 kHz) bất kể cỡ gói và chế độ tiếng: SDK rút tiếng ảo theo nhịp micro thật đang chọn, và
/// micro đó chạy nhịp 2000 khung. Ghi danh sách micro, rồi chọn theo khoá `sdkMic` (một phần tên; "-" là giữ nguyên);
/// không có khoá thì chọn thiết bị ảo (BlackHole...) cho nhịp đều. Tiếng thật của micro này không đi lên phòng vì đã
/// thay bằng nguồn ảo.
- (void)selectSteadyMic {
    ZoomSDKAudioSetting *as = ZoomSDK.sharedSDK.getSettingService.getAudioSetting;
    NSArray *devices = [as getAudioDeviceList:YES] ?: @[];
    NSMutableArray<NSString *> *names = [NSMutableArray new];
    for (SDKDeviceInfo *d in devices) {
        NSString *name = d.getDeviceName;
        if (![name isKindOfClass:NSString.class]) continue;
        [names addObject:d.isSelectedDevice ? [name stringByAppendingString:@" (đang chọn)"] : name];
    }
    NSLog(@"Cầu nối Zoom: micro SDK thấy: %@", [names componentsJoinedByString:@" | "]);
    NSString *forced = [NSUserDefaults.standardUserDefaults stringForKey:@"sdkMic"];
    if ([forced isEqualToString:@"-"]) return;
    NSArray<NSString *> *wantedList = forced.length ? @[forced] : @[@"BlackHole", @"NDI Audio", @"Loopback", @"Soundflower"];
    for (NSString *wanted in wantedList) {
        for (SDKDeviceInfo *d in devices) {
            NSString *name = d.getDeviceName;
            if (![name isKindOfClass:NSString.class] || [name rangeOfString:wanted options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
            ZoomSDKError e = d.isSelectedDevice ? ZoomSDKError_Success
                                                : [as selectAudioDevice:YES DeviceID:d.getDeviceID DeviceName:name];
            NSLog(@"Cầu nối Zoom: chọn micro SDK '%@' = %d", name, e);
            return;
        }
    }
    NSLog(@"Cầu nối Zoom: không có micro khớp để chọn");
}

- (BOOL)selectMuteSpeaker {
    ZoomSDKAudioSetting *as = ZoomSDK.sharedSDK.getSettingService.getAudioSetting;
    NSArray *devices = [as getAudioDeviceList:NO] ?: @[];
    for (NSString *wanted in @[@"BlackHole", @"NDI Audio", @"Loopback", @"Soundflower"]) {
        for (SDKDeviceInfo *d in devices) {
            NSString *name = d.getDeviceName;
            if (![name isKindOfClass:NSString.class] || [name rangeOfString:wanted options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
            if (d.isSelectedDevice) return YES;
            if ([as selectAudioDevice:NO DeviceID:d.getDeviceID DeviceName:name] == ZoomSDKError_Success) {
                NSLog(@"Cầu nối Zoom: loa của SDK là '%@' (loa câm)", name);
                return YES;
            }
        }
    }
    NSLog(@"Cầu nối Zoom: không có thiết bị ra ảo làm loa câm, không nối tiếng");
    return NO;
}

/// Mỗi 5 giây: loa câm bị rút hay macOS đổi loa của SDK sang loa thật thì chọn lại; không chọn lại được thì rời tiếng
/// ngay, thà mất tiếng Zoom còn hơn để SDK phát thẳng ra loa hội trường.
- (void)guardSpeaker {
    if (!_audioJoined || !_inMeeting) return;
    if ([self selectMuteSpeaker]) return;
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    [ac actionMeetingWithCmd:ActionMeetingCmd_LeaveVoip userID:0 onScreen:ScreenType_First];
    [self stopAudio];
    _audioJoined = NO;
    [self emit:@{@"ev": @"audio", @"state": @"noMuteSpeaker"}];
}

- (void)startAudio {
    if (!_audioJoined || _audioSubscribed || !_rawStarted) return;
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    unsigned int me = ac.getMyself.getUserID;
    if (me && !_micAttached) [ac actionMeetingWithCmd:ActionMeetingCmd_MuteAudio userID:me onScreen:ScreenType_First];
    ZoomSDKAudioRawDataHelper *helper = nil;
    [ZoomSDK.sharedSDK.getRawDataController getAudioRawDataHelper:&helper];
    ZoomSDKError e = helper ? [helper subscribe:ZoomSDKSessionSource_CurrentSession delegate:self] : ZoomSDKError_Failed;
    _audioSubscribed = e == ZoomSDKError_Success;
    NSLog(@"Cầu nối Zoom: nhận tiếng thô = %d", e);
    [self emit:@{@"ev": @"audio", @"state": _audioSubscribed ? @"receiving" : @"failed"}];
}

- (void)stopAudio {
    if (!_audioSubscribed) return;
    _audioSubscribed = NO;
    ZoomSDKAudioRawDataHelper *helper = nil;
    [ZoomSDK.sharedSDK.getRawDataController getAudioRawDataHelper:&helper];
    [helper unSubscribe:ZoomSDKSessionSource_CurrentSession];
}

/// Luồng tiếng của SDK, 10 ms một lần: chép rồi gửi đi, không làm gì nặng.
- (void)onMixedAudioRawDataReceived:(ZoomSDKAudioRawData *)data {
    void (^sink)(NSData *, int, int) = _audioSink;
    if (!data || !sink) return;
    const char *buffer = data.getBuffer;
    unsigned int length = data.getBufferLen;
    int rate = (int)data.getSampleRate, channels = (int)data.getChannelNum;
    if (!buffer || length < 2 || length > 192000 || rate < 8000 || rate > 96000 || channels < 1 || channels > 2) return;
    sink([NSData dataWithBytes:buffer length:length], rate, channels);
}

- (void)onOneWayAudioRawDataReceived:(ZoomSDKAudioRawData *)data userID:(unsigned int)userID {}
- (void)onShareAudioRawDataReceived:(ZoomSDKAudioRawData *)data userID:(unsigned int)userID {}
- (void)onOneWayInterpreterAudioRawDataReceived:(ZoomSDKAudioRawData *)data strLanguageName:(NSString *)languageName {}

// MARK: Người dự

- (void)scheduleRoster {
    // Gộp các thay đổi dồn dập (nhiều người vào cùng lúc) thành một tin mỗi 200 ms.
    if (_rosterPending) return;
    _rosterPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self->_rosterPending = NO;
        [self emitRosterNow];
    });
}

- (void)emitRosterNow {
    NSMutableArray *people = [NSMutableArray new];
    NSMutableArray *shares = [NSMutableArray new];
    if (_inMeeting) {
        ZoomSDKMeetingService *ms = ZoomSDK.sharedSDK.getMeetingService;
        ZoomSDKMeetingActionController *ac = ms.getMeetingActionController;
        unsigned int myID = ac.getMyself.getUserID;
        for (NSNumber *n in ac.getParticipantsList) {
            ZoomSDKUserInfo *u = [ac getUserByUserID:n.unsignedIntValue];
            if (!u) continue;
            // Cầu nối vừa bị mở lại (treo, crash) chưa kịp rời phòng: Zoom còn giữ phiên cũ cùng tên một lúc. Báo là
            // "me" để Hệ thống không đưa bóng của chính mình lên Sân khấu.
            BOOL ghost = n.unsignedIntValue != myID && [u.getUserName isEqualToString:_name] && !u.isVideoOn;
            [people addObject:@{
                @"id": n,
                @"name": u.getUserName ?: @"",
                @"video": @(u.isVideoOn),
                @"talking": @(u.isTalking),
                @"host": @(u.isHost),
                @"me": (n.unsignedIntValue == myID || ghost) ? @YES : @NO,  // @(a == b) ra số 1, không phải true
            }];
        }
        ZoomSDKASController *as = ms.getASController;
        for (NSNumber *owner in as.getViewableSharingUserList) {
            for (ZoomSDKSharingSourceInfo *info in [as getSharingSourceInfoList:owner.unsignedIntValue]) {
                [shares addObject:@{@"id": @(info.shareSourceID), @"owner": owner}];
            }
        }
    }
    // Chỉ gửi khi đổi (nhịp kiểm mỗi giây gọi lại hàm này: SDK không báo vào phòng cho người đã có sẵn).
    NSDictionary *roster = @{@"ev": @"roster", @"participants": people, @"shares": shares};
    if ([roster isEqual:_lastRoster]) return;
    _lastRoster = roster;
    [self emit:roster];
}

- (void)emitSpotlight {
    NSArray *ids = _inMeeting ? (ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController.getSpotlightedUserList ?: @[]) : @[];
    NSDictionary *spotlight = @{@"ev": @"spotlight", @"ids": ids};
    if ([spotlight isEqual:_lastSpotlight]) return;
    _lastSpotlight = spotlight;
    [self emit:spotlight];
}

- (void)onUserJoin:(NSArray *)array { [self scheduleRoster]; }
- (void)onUserLeft:(NSArray *)array { [self scheduleRoster]; }
- (void)onHostChange:(unsigned int)userID { [self scheduleRoster]; }
- (void)onUserVideoStatusChange:(BOOL)videoOn UserID:(unsigned int)userID { [self scheduleRoster]; }
- (void)onUserActiveAudioChange:(NSArray *)useridArray { [self scheduleRoster]; }
- (void)onUserNameChanged:(NSArray *)userIDList { [self scheduleRoster]; }
- (void)onSpotlightVideoUserChange:(NSArray *)spotlightedUserList { [self emitSpotlight]; }
- (void)onSharingStatusChanged:(ZoomSDKSharingSourceInfo *)shareInfo { [self scheduleRoster]; }

@end
