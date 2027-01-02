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
#import <objc/message.h>

/// Gói tiếng gửi: 10 ms ở 48 kHz hai kênh xen kẽ (trái, phải), PCM 16 bit. Hệ thống luôn đưa stereo; Zoom không nhận
/// stereo thì Cầu nối trộn về một kênh ngay lúc gửi.
#define kMicPacket ((NSUInteger)1920)

@interface ZBEngine () <ZoomSDKAuthDelegate, ZoomSDKMeetingServiceDelegate,
    ZoomSDKMeetingActionControllerDelegate, ZoomSDKMeetingRecordDelegate, ZoomSDKASControllerDelegate,
    ZoomSDKVirtualVideoSourceDelegate, ZoomSDKAudioRawDataDelegate, ZoomSDKVirtualAudioMicDelegate,
    ZoomSDKReminderControllerDelegate, ZoomSDKNewBreakoutRoomControllerDelegate>
@end

@implementation ZBEngine {
    void (^_sink)(NSData *);
    BOOL _sdkReady, _authed, _inMeeting, _rawStarted, _leaving, _rosterPending;
    /// Hệ thống xin tiếng về; đã vào phòng có tiếng; đang nhận tiếng thô.
    BOOL _audioWanted, _audioJoined, _audioSubscribed;
    int _tickCount;
    /// Số người dự ở lần duyệt cuối: phòng đông thì nhịp mỗi giây duyệt thưa hơn (Z18).
    NSUInteger _rosterSize;
    /// SDK đang hoặc vừa tự nối lại phòng (trạng thái Reconnecting): lần `inMeeting` kế tiếp phải gắn lại mọi thứ.
    BOOL _rejoining;
    NSString *_name;
    NSDictionary *_pendingJoin;
    /// TZ.17: lần vào phòng đang dùng ZAK; Zoom từ chối thì vào lại một lần như khách (không ZAK).
    NSDictionary *_zakJoin;
    /// Lần vào phòng cuối (số phòng, mật khẩu, ZAK): vào lại khi Zoom kết thúc phiên giữa lúc đổi phòng phụ.
    NSDictionary *_lastJoin;
    /// Lệnh vào phòng tới khi SDK chưa ra hẳn phòng cũ: chờ phòng cũ kết thúc rồi mới vào (sự cố 31/12/2026).
    NSDictionary *_joinAfterLeave;
    /// Số lần liền nhau phải ra phiên cũ trước khi vào: quá 2 lần thì thôi, báo lỗi để Hệ thống mở Cầu nối mới.
    int _leaveBeforeJoin;
    /// Tới mốc này (CACurrentMediaTime) Cầu nối đang đổi phòng phụ: phiên kết thúc lúc này là đổi phòng, không phải
    /// phòng kết thúc thật.
    double _roomSwitchUntil;
    /// Đã tự vào lại một lần sau khi đổi phòng phụ làm phiên kết thúc.
    BOOL _roomSwitchRejoined;
    /// Đang ở phòng phụ (hay hậu trường hội thảo): trạng thái 14, 16 bật, 15, 17 tắt.
    BOOL _inBreakout;
    /// Số lần đã thử tự về phòng chính cho lần bị xếp vào phòng phụ này (Phuoc chọn 31/12/2026).
    int _returnAttempts;
    /// Đã dùng cách cuối (rời rồi vào lại phòng chính) cho lần xếp phòng phụ này; vào lại vẫn bị đưa vào phòng phụ thì ở lại.
    BOOL _boRejoinUsed;
    /// Vừa về phòng chính bằng `leaveBO`: thử thật 2/1/2027 sau đó mất quyền ghi cục bộ, không có hình.
    BOOL _returnedByLeaveBO;
    /// Đang chờ quyền ghi cục bộ sau khi xin: kiểm lại mỗi 2 giây, phòng khi SDK không gọi lại delegate.
    int _privilegePolls;
    NSString *_lastState;
    /// Luồng Hệ thống muốn nhận (lệnh `subscribe` cuối), áp lại khi có quyền ghi.
    NSArray<NSDictionary *> *_wanted;
    NSMutableDictionary<NSString *, ZBStream *> *_streams;
    dispatch_source_t _tick;
    NSDictionary *_lastRoster, *_lastSpotlight;
    /// Vai đã báo lần cuối (tin `role`, TZ.20); xoá khi vào phòng để báo lại.
    NSString *_lastRole;
    // Gửi hình (TZ.14). `_wantVideo`, `_sourceAttached` chỉ đụng trên luồng chính; phần gửi khung khoá `_sendLock`.
    BOOL _wantVideo, _sourceAttached;
    // Gửi tiếng (TZ.13b): `_wantAudioSend`, `_micAttached` trên luồng chính; bộ gửi và cờ đang gửi khoá `_sendLock`.
    BOOL _wantAudioSend, _micAttached;
    BOOL _echoCancel;                        // Phuoc 19/12: công tắc Khử vọng ở Cài đặt, mặc định tắt (hi-fi)
    ZoomSDKAudioRawDataSender *_micSender;  // khoá _sendLock
    BOOL _micSending;                        // khoá _sendLock
    uint64_t _sentAudio;
    // Nhịp gửi tiếng: Hệ thống đẩy gói theo từng đợt của vòng thu (2 tới 10 gói dồn một lúc); SDK khuyên gửi đều 10 tới
    // 30 ms một lần. Gói chờ trong `_micQueue`, đồng hồ riêng nhả đều. Khoá _sendLock.
    NSMutableData *_micQueue;
    BOOL _micPrimed;
    int _micEmptyTicks;  // nhịp liền nhau không có gói để nhả, khoá _sendLock
    uint64_t _micUnderruns, _micOverflows, _micFailures, _micBusy;
    ZoomSDKError _micLastError;
    // Canh gửi tiếng (sự cố 16/12 và 17/12/2026): mốc lần cuối SDK nhận gói (khoá _sendLock); phần còn lại trên luồng chính.
    double _micLastSentAt;
    double _micNotSendingSince;  // 0 khi đang gửi hoặc không muốn gửi
    double _micRoomJoinedAt;  // lúc vào hẳn phiên mới sau khi đổi phòng (canh micro chờ ngắn hơn)
    double _micNextRecoverAt;    // chưa tới mốc này thì chưa gắn lại lần nữa
    double _micHealthySince;     // đang gửi đều từ mốc này; đủ lâu thì quên số lần gắn lại
    int _micRecoveries;
    BOOL _micReattachPending;
    dispatch_source_t _micTimer;  // chỉ đụng trên luồng chính
    dispatch_queue_t _micQueueThread;
    os_unfair_lock _sendLock;
    ZoomSDKRawDataSender *_videoSender;  // khoá _sendLock
    BOOL _sendingVideo;                  // khoá _sendLock
    int _sendWidth, _sendHeight;         // khoá _sendLock
    int _sendFps;                        // khoá _sendLock: khung/giây của cỡ đang gửi
    BOOL _micStereo;                     // khoá _sendLock: Zoom đã nhận tiếng stereo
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
    else if ([cmd isEqualToString:@"join"]) [self joinMeeting:c[@"meeting"] passcode:c[@"passcode"] zak:c[@"zak"]];
    else if ([cmd isEqualToString:@"leave"]) [self leave];
    else if ([cmd isEqualToString:@"send"]) {
        NSNumber *video = c[@"video"];
        _wantVideo = [video isKindOfClass:NSNumber.class] && video.boolValue;
        NSNumber *audio = c[@"audio"];
        _wantAudioSend = [audio isKindOfClass:NSNumber.class] && audio.boolValue;
        // Khử vọng theo công tắc của Hệ thống; tin cũ không có khoá thì tắt (hi-fi). Đổi khi đang gửi tiếng thì áp ngay.
        NSNumber *echo = c[@"echo"];
        BOOL wantEcho = [echo isKindOfClass:NSNumber.class] && echo.boolValue;
        BOOL echoChanged = wantEcho != _echoCancel;
        _echoCancel = wantEcho;
        if (echoChanged && _inMeeting && _micAttached) [self enableOriginalSound];
        NSLog(@"Cầu nối Zoom: lệnh gửi hình = %d, tiếng = %d (trong phòng %d)", _wantVideo, _wantAudioSend, _inMeeting);
        [self applyAudioSending];
        [self applySending];
    }
    else if ([cmd isEqualToString:@"audio"]) _audioWanted = [c[@"on"] isKindOfClass:NSNumber.class] && [c[@"on"] boolValue];
    else if ([cmd isEqualToString:@"roomSpotlight"]) [self roomSpotlight:c[@"op"] user:c[@"id"]];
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
                [self joinMeeting:j[@"meeting"] passcode:j[@"passcode"] zak:j[@"zak"]];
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

- (void)joinMeeting:(NSString *)meeting passcode:(NSString *)passcode zak:(NSString *)zak {
    if (![meeting isKindOfClass:NSString.class]) return;
    BOOL hasZak = [zak isKindOfClass:NSString.class] && zak.length > 0;
    if (!_authed) {
        _pendingJoin = @{@"meeting": meeting, @"passcode": passcode ?: @"", @"zak": hasZak ? zak : @""};
        [self status:@"joining"];
        return;
    }
    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    ZoomSDKMeetingService *ms = sdk.getMeetingService;
    ms.delegate = self;
    ms.getMeetingActionController.delegate = self;
    ms.getRecordController.delegate = self;
    ms.getASController.delegate = self;
    // Thử thật 1/1/2027: không có delegate thì SDK tự vẽ bảng nhắc của nó ("Trạng thái hoạt động của bạn đang được chia
    // sẻ với chủ phòng…", nút Rời khỏi phòng) ngay cả khi tự dựng giao diện; bảng loại chặn giữ Cầu nối ở phòng phụ
    // không quyền người dự, không hình. Cầu nối tự nhận (`onReminderNotify`).
    [self attachSessionDelegates:@"vào phòng"];
    if (![self sdkIsOutOfMeeting:ms]) {
        // Sự cố 31/12/2026: bị xếp vào phòng phụ, Rời rồi Vào lại thì không vào được. SDK còn ở phiên cũ (đang ra,
        // đang đổi phòng) thì lệnh vào phòng bị từ chối: ra hẳn phiên cũ, kết thúc xong mới vào (`finishPendingJoin`).
        [self joinAfterLeavingMeeting:meeting passcode:passcode zak:hasZak ? zak : @"" service:ms];
        return;
    }
    _lastJoin = @{@"meeting": meeting, @"passcode": [passcode isKindOfClass:NSString.class] ? passcode : @"",
        @"zak": hasZak ? zak : @""};

    NSString *digits = [[meeting componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet]
        componentsJoinedByString:@""];
    ZoomSDKJoinMeetingElements *el = [ZoomSDKJoinMeetingElements new];
    el.meetingNumber = digits.longLongValue;
    el.password = [passcode isKindOfClass:NSString.class] ? passcode : @"";
    el.displayName = _name;
    el.userType = ZoomSDKUserType_WithoutLogin;
    // TZ.17: có ZAK thì Zoom nhận Cầu nối là người trong tài khoản (qua phòng chờ, tự duyệt quyền ghi theo cài đặt phòng).
    // Không ghi ZAK ra nhật ký.
    if (hasZak) el.zak = zak;
    _zakJoin = hasZak ? @{@"meeting": meeting, @"passcode": el.password ?: @""} : nil;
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
    if (e != ZoomSDKError_Success && hasZak) {
        _zakJoin = nil;
        [self emit:@{@"ev": @"zak", @"state": @"rejected", @"code": @(e)}];
        [self joinMeeting:meeting passcode:passcode zak:nil];
        return;
    }
    if (e != ZoomSDKError_Success) [self fail:@"sdk" code:e];
}

/// SDK đã ra khỏi mọi phiên (lệnh vào phòng mới sẽ được nhận).
- (BOOL)sdkIsOutOfMeeting:(ZoomSDKMeetingService *)ms {
    switch ([ms getMeetingStatus]) {
        case ZoomSDKMeetingStatus_Idle:
        case ZoomSDKMeetingStatus_Ended:
        case ZoomSDKMeetingStatus_Failed:
            return YES;
        default:
            return NO;
    }
}

- (void)joinAfterLeavingMeeting:(NSString *)meeting passcode:(NSString *)passcode zak:(NSString *)zak
                        service:(ZoomSDKMeetingService *)ms {
    NSLog(@"Cầu nối Zoom: SDK còn ở phiên cũ (trạng thái %d), ra hẳn rồi mới vào phòng", (int)[ms getMeetingStatus]);
    if (++_leaveBeforeJoin > 2) {
        _leaveBeforeJoin = 0;
        _joinAfterLeave = nil;
        [self fail:@"sdk" code:3001];
        return;
    }
    _joinAfterLeave = @{@"meeting": meeting, @"passcode": passcode ?: @"", @"zak": zak ?: @""};
    _roomSwitchUntil = 0;
    _leaving = YES;
    [self status:@"joining"];
    [ms leaveMeetingWithCmd:LeaveMeetingCmd_Leave];
    NSDictionary *pending = _joinAfterLeave;
    // SDK không báo kết thúc trong 15 giây: báo lỗi để Hệ thống mở Cầu nối mới (tiến trình mới thì SDK sạch).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_joinAfterLeave != pending) return;
        self->_joinAfterLeave = nil;
        NSLog(@"Cầu nối Zoom: phiên cũ không kết thúc sau 15 giây");
        [self fail:@"sdk" code:3001];
    });
}

/// Phiên cũ đã kết thúc: vào phòng đang chờ (nếu có). Trả YES khi đã vào.
- (BOOL)finishPendingJoin {
    NSDictionary *j = _joinAfterLeave;
    if (!j) return NO;
    _joinAfterLeave = nil;
    // Đợi một nhịp cho SDK dọn xong phiên cũ rồi mới vào.
    dispatch_async(dispatch_get_main_queue(), ^{
        [self joinMeeting:j[@"meeting"] passcode:j[@"passcode"] zak:j[@"zak"]];
    });
    return YES;
}

- (void)leave {
    _pendingJoin = nil;
    _zakJoin = nil;
    _joinAfterLeave = nil;
    _lastJoin = nil;
    _roomSwitchUntil = 0;
    _inBreakout = NO;
    _boRejoinUsed = NO;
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
            _rejoining = YES;
            [self status:@"reconnecting"];
            // Nối lại mạng thì SDK dựng lại đường tiếng; bộ gửi cũ có thể không còn nhận gói. Vào lại phòng
            // (`inMeeting`) sẽ gắn micro ảo mới.
            if (_micAttached) [self detachMic];
            break;
        case ZoomSDKMeetingStatus_Failed:
            _inMeeting = NO;
            _rawStarted = NO;
            [self stopTick];
            [self dropStreams];
            [self resetSending];
            [self resetAudioSending];
            [self stopAudio];
            if ([self finishPendingJoin]) break;
            if (_zakJoin && ![self isRoomError:error]) {
                // ZAK hết hạn hay không hợp lệ: không để mất hình, vào lại như khách và báo Hệ thống.
                NSDictionary *j = _zakJoin;
                _zakJoin = nil;
                [self emit:@{@"ev": @"zak", @"state": @"rejected", @"code": @(error)}];
                [self joinMeeting:j[@"meeting"] passcode:j[@"passcode"] zak:nil];
                break;
            }
            _zakJoin = nil;
            if (_roomSwitchRejoined && [self isRoomError:error]) {
                // Tự vào lại sau khi đổi phòng phụ mà phòng đã đóng: chủ phòng kết thúc cuộc họp lúc Cầu nối ở phòng phụ.
                _roomSwitchRejoined = NO;
                [self status:@"ended"];
                break;
            }
            [self failForMeetingError:error];
            break;
        case ZoomSDKMeetingStatus_Ended:
            _inMeeting = NO;
            _rawStarted = NO;
            [self stopTick];
            [self dropStreams];
            [self resetSending];
            [self resetAudioSending];
            [self stopAudio];
            [self emitRosterNow];
            if ([self finishPendingJoin]) break;
            if (_leaving) [self status:@"idle"];
            else if ([self rejoinAfterRoomSwitch]) break;
            else [self status:@"ended"];
            break;
        default:
            // Vào, ra phòng phụ hay hậu trường hội thảo: SDK dựng lại đường tiếng nhưng không gọi lại micro ảo.
            if ([self isRoomSwitch:state]) [self roomSwitched:state];
            break;
    }
}

/// Mã trạng thái đổi phòng trong cùng cuộc họp (đối chiếu tệp header ZoomSDK trên máy chiếu 17/12/2026):
/// 14 vào phòng phụ, 15 rời phòng phụ, 16 vào hậu trường hội thảo, 17 rời hậu trường. Dùng số vì tên hằng đổi theo bản SDK.
- (BOOL)isRoomSwitch:(ZoomSDKMeetingStatus)state {
    int raw = (int)state;
    return raw >= 14 && raw <= 17;
}

/// Sự cố 17/12/2026 08:06:49: chủ phòng xếp Cầu nối vào phòng phụ; SDK lấy micro của máy (BlackHole) thay micro ảo,
/// phòng chính mất tiếng tới khi Cầu nối vào lại. Gỡ hẳn micro ảo rồi gắn lại khi đường tiếng mới sẵn sàng.
///
/// Sự cố 31/12/2026: bị xếp vào phòng phụ thì mất hình. Phòng phụ là một phiên Zoom khác: mã người dự đổi, bộ nhận hình,
/// nhận tiếng thô và quyền ghi cục bộ của phiên cũ không còn tác dụng, nhưng Cầu nối vẫn tưởng đang nhận (`_rawStarted`)
/// nên không bắt đầu lại. Gỡ hết, báo Hệ thống đang nối lại, rồi nhận lại từ đầu ở phiên mới (xin lại quyền ghi nếu cần).
- (void)roomSwitched:(ZoomSDKMeetingStatus)state {
    NSLog(@"Cầu nối Zoom: đổi phòng (trạng thái %d), nhận lại hình, tiếng và gắn lại micro ảo", (int)state);
    [self emit:@{@"ev": @"room", @"state": @"switched", @"code": @((int)state)}];
    int raw = (int)state;
    _inBreakout = raw == 14 || raw == 16;
    _roomSwitchUntil = CACurrentMediaTime() + 45;
    _roomSwitchRejoined = NO;
    if (_rawStarted) {
        [self dropStreams];
        [self stopAudio];
        [ZoomSDK.sharedSDK.getMeetingService.getRecordController stopRawRecording];
        _rawStarted = NO;
    }
    if (_sourceAttached) [self resetSending];
    if (!_leaving) [self status:@"reconnecting"];
    [self reattachMicAfter:3.0 reason:@"roomChange"];
    if (raw == 14) {
        // Phuoc chọn 31/12/2026: Oneway Studio là hình và tiếng hội trường cho phòng chính, bị xếp vào phòng phụ thì tự
        // về phòng chính. SDK chỉ cho rời phòng phụ khi đã vào hẳn phiên mới và có quyền người dự hay trợ lý: thử tới
        // 22 giây (thử thật 2/1/2027: có quyền thì tới sau khoảng 1,5 giây), hết thì rời rồi vào lại,
        // và tự đóng bảng "trạng thái hoạt động" của SDK (thử thật 1/1/2027) nếu nó hiện.
        _returnAttempts = 0;
        for (NSNumber *delay in @[@2, @4, @7, @11, @16, @22]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                dispatch_get_main_queue(), ^{ [self returnToMainSession]; });
        }
    }
    // Có bản SDK báo vào phiên mới bằng InMeeting (`inMeeting` lo), có bản không báo gì thêm: tự nhận lại sau 3 và 10 giây.
    for (NSNumber *delay in @[@3, @10]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{ [self restoreAfterRoomSwitch]; });
    }
}

/// Rời phòng phụ về phòng chính (API phòng phụ của SDK: `getNewBreakoutRoomController`, `getBOMeetingAttendee`,
/// `isCanReturnMainSession`, `leaveBO`). Gọi qua bộ chọn để bản SDK thiếu API này vẫn dựng được và chỉ bỏ qua. Chủ phòng
/// không cho quay về thì ở lại phòng phụ, vẫn nhận hình ở đó (`roomSwitched`) và báo Hệ thống `stuckInBreakout`.
- (void)returnToMainSession {
    if (!_inBreakout || _leaving || _returnAttempts >= 6) return;
    [self dismissBreakoutNotice];
    _returnAttempts++;
    id ms = ZoomSDK.sharedSDK.getMeetingService;
    SEL controllerSel = NSSelectorFromString(@"getNewBreakoutRoomController");
    SEL attendeeSel = NSSelectorFromString(@"getBOMeetingAttendee");
    SEL canSel = NSSelectorFromString(@"isCanReturnMainSession");
    SEL leaveSel = NSSelectorFromString(@"leaveBO");
    id controller = [ms respondsToSelector:controllerSel] ? ((id (*)(id, SEL))objc_msgSend)(ms, controllerSel) : nil;
    id attendee = [controller respondsToSelector:attendeeSel]
        ? ((id (*)(id, SEL))objc_msgSend)(controller, attendeeSel) : nil;
    // Thử thật 2/1/2027: vốn là đồng chủ trì thì SDK không cấp quyền người dự phòng phụ (người dự nil suốt 60 giây).
    // Đồng chủ trì trong phòng phụ có quyền trợ lý (`getBOMeetingAssistant`), cũng có `leaveBO`, và "Allow participants
    // to return" không áp cho trợ lý. Phuoc dùng chia tự động, tắt cho người dự tự về, Cầu nối là đồng chủ trì: thử quyền
    // trợ lý TRƯỚC, kể cả khi có đối tượng người dự.
    SEL assistantSel = NSSelectorFromString(@"getBOMeetingAssistant");
    id assistant = [controller respondsToSelector:assistantSel]
        ? ((id (*)(id, SEL))objc_msgSend)(controller, assistantSel) : nil;
    if ([assistant respondsToSelector:leaveSel]) {
        int e = ((int (*)(id, SEL))objc_msgSend)(assistant, leaveSel);
        NSLog(@"Cầu nối Zoom: tự về phòng chính bằng quyền trợ lý phòng phụ = %d", e);
        if (e == ZoomSDKError_Success) {
            _returnAttempts = 6;
            _returnedByLeaveBO = YES;
            return;
        }
    }
    if (![attendee respondsToSelector:leaveSel]) {
        NSLog(@"Cầu nối Zoom: chưa có quyền người dự phòng phụ (lần %d), chờ thử lại", _returnAttempts);
        NSLog(@"Cầu nối Zoom: bộ điều khiển phòng phụ %@, người dự %@", controller ? @"có" : @"nil", attendee ? @"có" : @"nil");
        if (_returnAttempts >= 6) [self rejoinMainAsLastResort];
        return;
    }
    BOOL canReturn = [attendee respondsToSelector:canSel] ? ((BOOL (*)(id, SEL))objc_msgSend)(attendee, canSel) : YES;
    if (!canReturn) {
        NSLog(@"Cầu nối Zoom: chủ phòng không cho về phòng chính, ở lại phòng phụ");
        _returnAttempts = 6;
        [self emit:@{@"ev": @"room", @"state": @"stuckInBreakout", @"code": @0}];
        return;
    }
    int e = ((int (*)(id, SEL))objc_msgSend)(attendee, leaveSel);
    NSLog(@"Cầu nối Zoom: tự về phòng chính = %d", e);
    if (e == ZoomSDKError_Success) { _returnAttempts = 6; _returnedByLeaveBO = YES; }
}

// MARK: Bảng nhắc của SDK, quyền phòng phụ

/// Gán delegate bảng nhắc và phòng phụ, ghi nhật ký từng bộ có hay nil (thử thật 1/1/2027: không delegate nào được gọi).
- (void)attachSessionDelegates:(NSString *)when {
    ZoomSDKReminderController *reminder = ZoomSDK.sharedSDK.getReminderHelper;
    ZoomSDKNewBreakoutRoomController *bo = ZoomSDK.sharedSDK.getMeetingService.getNewBreakoutRoomController;
    ZoomSDKMeetingService *ms = ZoomSDK.sharedSDK.getMeetingService;
    reminder.delegate = self;
    bo.delegate = self;
    if (![when isEqualToString:@"phiên mới"]) {
        // Thử thật 2/1/2027 (8029118f): gán lại delegate và hỏi bộ trợ lý, bộ ghi trước khi vào phòng thì kẹt ở trạng
        // thái 1 (72662a82 chỉ gán hai delegate này vào được trong 1,2 giây). Lúc vào phòng chỉ gán hai delegate trên.
        NSLog(@"Cầu nối Zoom: gán delegate (%@): bảng nhắc %@, phòng phụ %@", when, reminder ? @"có" : @"nil",
            bo ? @"có" : @"nil");
        return;
    }
    // Phiên mới sau khi đổi phòng có thể dựng bộ ghi, bộ thao tác mới: gán lại để không lỡ tin quyền ghi, đồng chủ trì.
    ms.delegate = self;
    ms.getMeetingActionController.delegate = self;
    ms.getRecordController.delegate = self;
    ms.getASController.delegate = self;
    NSLog(@"Cầu nối Zoom: gán delegate (%@): bảng nhắc %@, phòng phụ %@ %p, người dự %@, trợ lý %@, bộ ghi %p", when,
        reminder ? @"có" : @"nil", bo ? @"có" : @"nil", bo, bo.getBOMeetingAttendee ? @"có" : @"nil",
        bo.getBOMeetingAssistant ? @"có" : @"nil", ms.getRecordController);
}

/// Bảng "Trạng thái hoạt động của bạn đang được chia sẻ với người chủ trì" (nút "Rời khỏi phòng", "Đã hiểu") là cửa sổ
/// riêng của phần phòng phụ trong SDK, không đi qua bảng nhắc. Cầu nối không có người bấm: tìm cửa sổ hiện của chính
/// tiến trình có đúng chữ của bảng này, bấm nút "Đã hiểu" ("Got it"). Không bấm bảng nào khác của Zoom (đồng ý ghi hình…),
/// không bao giờ bấm nút rời.
- (void)dismissBreakoutNotice {
    for (NSWindow *window in NSApp.windows) {
        if (!window.isVisible) continue;
        NSMutableArray<NSButton *> *buttons = [NSMutableArray array];
        NSMutableString *text = [NSMutableString stringWithString:window.title ?: @""];
        [self collectButtons:window.contentView into:buttons text:text];
        NSString *lower = text.lowercaseString;
        NSLog(@"Cầu nối Zoom: cửa sổ đang hiện %@ %.0fx%.0f, %lu nút, chữ: %@", window.className, window.frame.size.width,
            window.frame.size.height, (unsigned long)buttons.count, [lower substringToIndex:MIN(lower.length, 120)]);
        if (![lower containsString:@"trạng thái hoạt động"] && ![lower containsString:@"activity status"]) continue;
        if (buttons.count == 0) continue;
        NSButton *pick = nil;
        for (NSButton *b in buttons) {
            NSString *t = b.title.lowercaseString;
            if (!b.isEnabled || t.length == 0) continue;
            if ([t containsString:@"rời"] || [t containsString:@"leave"] || [t containsString:@"thoát"]) continue;
            BOOL ack = [t containsString:@"đã hiểu"] || [t containsString:@"got it"];
            if (ack) { pick = b; break; }
        }
        if (!pick) continue;
        NSLog(@"Cầu nối Zoom: tự đóng bảng của Zoom \"%@\" (nút \"%@\")", window.title, pick.title);
        [self emit:@{@"ev": @"reminder", @"state": @"dismissed", @"code": @(-2)}];
        [pick performClick:nil];
    }
}

- (void)collectButtons:(NSView *)view into:(NSMutableArray<NSButton *> *)out text:(NSMutableString *)text {
    if (!view) return;
    if ([view isKindOfClass:NSButton.class]) [out addObject:(NSButton *)view];
    else if ([view isKindOfClass:NSTextField.class]) [text appendFormat:@" %@", ((NSTextField *)view).stringValue ?: @""];
    for (NSView *sub in view.subviews) [self collectButtons:sub into:out text:text];
}


/// Cầu nối không có người ngồi trước máy để bấm: nhận mọi bảng nhắc (chia sẻ trạng thái hoạt động, ghi hình, phụ đề, AI
/// Companion…) để không bảng nào chặn hình và tiếng. Bảng đòi đăng nhập hay đổi tài khoản thì bỏ qua, không làm theo.
- (void)onReminderNotify:(ZoomSDKReminderHandler *)handle reminderContent:(ZoomSDKReminderContent *)content {
    int type = (int)content.type;
    BOOL login = content.type == ZoomSDKReminderType_LoginRequired
        || content.actionType == ZoomSDKReminderActionType_NeedSignin
        || content.actionType == ZoomSDKReminderActionType_NeedSwitchAccount;
    ZoomSDKError e = login ? [handle ignore] : [handle accept];
    NSLog(@"Cầu nối Zoom: bảng nhắc loại %d, chặn %d, %@ = %d", type, content.isBlocking, login ? @"bỏ qua" : @"nhận",
        (int)e);
    [self emit:@{@"ev": @"reminder", @"state": login ? @"ignored" : @"accepted", @"code": @(type)}];
}

- (void)onEnableReminderNotify:(ZoomSDKMeetingEnableReminderHandler *)handle
               reminderContent:(ZoomSDKReminderContent *)content {
    // Lời mời bật tính năng (ghi hình thông minh…): Cầu nối không bật gì, để SDK tự đóng.
    NSLog(@"Cầu nối Zoom: lời mời bật tính năng loại %d, không bật", (int)content.type);
}

/// Đã vào hẳn phòng phụ, có quyền người dự: lúc này `leaveBO` mới chạy được. Thử về phòng chính lại từ đầu.
- (void)onHasAssistantPermission:(ZoomSDKBOMeetingAssistant *)assistantObject {
    NSLog(@"Cầu nối Zoom: có quyền trợ lý phòng phụ");
    if (!_inBreakout || _leaving) return;
    _returnAttempts = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(),
        ^{ [self returnToMainSession]; });
}

- (void)onHasAttendeePermission:(ZoomSDKBOMeetingAttendee *)attendeeObject {
    NSLog(@"Cầu nối Zoom: có quyền người dự phòng phụ");
    if (!_inBreakout || _leaving) return;
    _returnAttempts = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(),
        ^{ [self returnToMainSession]; });
}

/// Cách cuối khi 60 giây vẫn không có quyền người dự phòng phụ (thử thật 1/1/2027: SDK không gọi delegate phòng phụ,
/// `getBOMeetingAttendee` trả nil mãi): rời phiên rồi vào lại phòng (`rejoinAfterRoomSwitch` lo khi SDK báo kết thúc),
/// mất khoảng 6 đến 8 giây hình. Chỉ một lần cho mỗi lần bị xếp: vào lại mà Zoom đưa thẳng về phòng phụ thì ở lại, nhận
/// hình ở đó, báo Hệ thống. Chủ phòng không cho về (`isCanReturnMainSession` = NO) thì không dùng cách này.
- (void)rejoinMainAsLastResort {
    if (_boRejoinUsed || !_lastJoin || _leaving) {
        NSLog(@"Cầu nối Zoom: không tự về phòng chính được, ở lại phòng phụ");
        [self emit:@{@"ev": @"room", @"state": @"stuckInBreakout", @"code": @(_boRejoinUsed ? -3 : -1)}];
        return;
    }
    _boRejoinUsed = YES;
    _roomSwitchRejoined = NO;
    NSLog(@"Cầu nối Zoom: không có quyền rời phòng phụ sau 22 giây, rời rồi vào lại phòng chính");
    [self emit:@{@"ev": @"room", @"state": @"rejoinMain", @"code": @(-2)}];
    [ZoomSDK.sharedSDK.getMeetingService leaveMeetingWithCmd:LeaveMeetingCmd_Leave];
}

/// Chỉ chạy khi SDK chưa báo InMeeting cho phiên mới (`inMeeting` xoá `_roomSwitchUntil`), để chủ phòng không nhận hai
/// lời xin quyền ghi.
- (void)restoreAfterRoomSwitch {
    if (!_inMeeting || _leaving || _roomSwitchUntil == 0) return;
    ZoomSDKMeetingStatus now = [ZoomSDK.sharedSDK.getMeetingService getMeetingStatus];
    if (now != ZoomSDKMeetingStatus_InMeeting) return;
    os_unfair_lock_lock(&_sendLock);
    BOOL micSending = _micSending;
    os_unfair_lock_unlock(&_sendLock);
    if (_wantAudioSend && !micSending && _micRoomJoinedAt < _roomSwitchUntil - 45) {
        // SDK không báo InMeeting cho phiên mới: gắn micro ảo mới ở đây (một lần mỗi lần đổi phòng).
        if (_micAttached) [self detachMic];
        _micRoomJoinedAt = CACurrentMediaTime();
        _micNotSendingSince = 0;
        [self applyAudioSending];
    }
    if (_rawStarted) return;
    NSLog(@"Cầu nối Zoom: nhận lại sau khi đổi phòng");
    [self emitRosterNow];
    [self applySending];
    [self tryStartRaw];
    if (!_rawStarted) {
        [self status:@"needsPermission"];
        [self requestPrivilege];
    }
}

/// Zoom kết thúc phiên ngay trong lúc đổi phòng phụ (nhật ký 17/12: trạng thái 4 rồi 7 khi về phòng chính): không coi là
/// phòng kết thúc. SDK tự vào phiên mới thì thôi; 6 giây sau vẫn ở ngoài thì Cầu nối tự vào lại phòng một lần.
- (BOOL)rejoinAfterRoomSwitch {
    BOOL switching = _inBreakout || CACurrentMediaTime() < _roomSwitchUntil;
    if (!switching || _roomSwitchRejoined || !_lastJoin) return NO;
    _roomSwitchRejoined = YES;
    _inBreakout = NO;
    NSDictionary *j = _lastJoin;
    NSLog(@"Cầu nối Zoom: phiên kết thúc giữa lúc đổi phòng, chờ vào phiên mới");
    [self status:@"reconnecting"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_leaving || self->_lastJoin != j) return;
        if (![self sdkIsOutOfMeeting:ZoomSDK.sharedSDK.getMeetingService]) return;
        NSLog(@"Cầu nối Zoom: tự vào lại phòng sau khi đổi phòng");
        [self joinMeeting:j[@"meeting"] passcode:j[@"passcode"] zak:j[@"zak"]];
    });
    return YES;
}
/// Lỗi do chính phòng (sai mật khẩu, không có phòng, đã kết thúc, SDK cũ): vào lại không ZAK cũng không giúp gì.
- (BOOL)isRoomError:(ZoomSDKMeetingError)error {
    switch (error) {
        case ZoomSDKMeetingError_PasswordError:
        case ZoomSDKMeetingError_MeetingNotStart:
        case ZoomSDKMeetingError_MeetingNotExist:
        case ZoomSDKMeetingError_vanityNotExist:
        case ZoomSDKMeetingError_MeetingOver:
        case ZoomSDKMeetingError_ClientIncompatible:
            return YES;
        default:
            return NO;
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
    BOOL switchedRoom = _inBreakout || _roomSwitchUntil != 0;
    // Vào phòng phụ hay về phòng chính là phiên mới: SDK có thể dựng bộ điều khiển phòng phụ mới, gán lại delegate.
    if (_inBreakout || _roomSwitchUntil != 0) [self attachSessionDelegates:@"phiên mới"];
    if (_boRejoinUsed) {
        // Vào lại phòng chính bằng cách cuối: ở yên 30 giây (không bị đưa lại phòng phụ) thì lần xếp sau lại được dùng.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self->_inMeeting && !self->_inBreakout) self->_boRejoinUsed = NO;
        });
    }
    _zakJoin = nil;
    _roomSwitchUntil = 0;
    _roomSwitchRejoined = NO;
    _leaveBeforeJoin = 0;
    [self emitRosterNow];
    [self emitSpotlight];
    _lastRole = nil;
    [self emitRole];
    [self startTick];
    BOOL rejoined = _rejoining || _rawStarted;
    _rejoining = NO;
    if (rejoined && _sourceAttached) {
        // Thử thật 28/12 (Kit cũ): sau khi SDK tự nối lại, Hệ thống vẫn đẩy 25 khung/giây nhưng không còn khung nào
        // được gửi. Nguồn hình gắn ở phiên cũ không còn bộ gửi: gỡ để `applySending` gắn lại từ đầu.
        NSLog(@"Cầu nối Zoom: nối lại phòng xong, gắn lại nguồn hình gửi");
        [self resetSending];
    }
    [self applySending];
    if (switchedRoom) {
        // Thử thật 2/1/2027: micro ảo gắn lúc SDK còn đang chuyển phiên (hẹn giờ 3 giây sau khi đổi phòng) thì phiên mới
        // không gọi `onMicStartSend`, mất tiếng gửi 21 giây tới lượt canh notStarted. Vào hẳn phiên mới: gỡ, gắn lại.
        if (_micAttached) [self detachMic];
        _micRoomJoinedAt = CACurrentMediaTime();
        _micNotSendingSince = 0;
    }
    [self applyAudioSending];
    if (_rawStarted) {
        // Mạng chập chờn, SDK tự nối lại xong (Z1): trạng thái Reconnecting không gỡ nhận thô, nên `tryStartRaw`
        // dừng sớm, Hệ thống không nhận lại tin `receiving` và các bộ nhận hình cũ có thể đã chết theo phiên cũ.
        // Gỡ hẳn rồi bắt đầu lại như lần vào phòng đầu.
        NSLog(@"Cầu nối Zoom: nối lại phòng xong, bắt đầu lại nhận hình và tiếng");
        [self dropStreams];
        [self stopAudio];
        [ZoomSDK.sharedSDK.getMeetingService.getRecordController stopRawRecording];
        _rawStarted = NO;
    }
    [self tryStartRaw];
    if (!_rawStarted) {
        [self status:@"needsPermission"];
        [self requestPrivilege];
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
    NSLog(@"Cầu nối Zoom: trả lời xin quyền ghi cục bộ = %d (0 cho, 1 từ chối, 2 quá hạn)", (int)status);
    [self tryStartRaw];
}

/// Xin quyền ghi cục bộ, ghi nhật ký kết quả, rồi kiểm lại mỗi 2 giây trong 60 giây (SDK có lúc không gọi lại delegate
/// sau khi đổi phòng). Mỗi lượt chỉ xin một lần, không làm phiền chủ phòng.
- (void)requestPrivilege {
    ZoomSDKMeetingRecordController *rc = ZoomSDK.sharedSDK.getMeetingService.getRecordController;
    ZoomSDKError can = rc.canStartRawRecording;
    ZoomSDKError e = [rc requestLocalRecordingPrivilege];
    NSLog(@"Cầu nối Zoom: xin quyền ghi cục bộ: được ghi = %d, xin = %d, vừa về bằng leaveBO = %d", (int)can, (int)e,
        _returnedByLeaveBO);
    _returnedByLeaveBO = NO;
    // Thử thật 2/1/2027: về phòng chính thì quyền ghi có lại sau khoảng 2 giây, lượt kiểm 2 giây làm trễ thêm. Kiểm mỗi
    // 0,4 giây trong 4 giây đầu (10 lượt), rồi mỗi 2 giây tới khoảng 64 giây.
    _privilegePolls = 40;
    [self pollPrivilege];
}

- (void)pollPrivilege {
    if (_rawStarted || !_inMeeting || _leaving || _privilegePolls <= 0) return;
    _privilegePolls--;
    int64_t delay = _privilegePolls >= 30 ? 400 * NSEC_PER_MSEC : 2 * NSEC_PER_SEC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
        if (self->_rawStarted || !self->_inMeeting || self->_leaving) return;
        [self tryStartRaw];
        if (self->_rawStarted) NSLog(@"Cầu nối Zoom: đã có quyền ghi cục bộ (kiểm lại), nhận hình");
        else [self pollPrivilege];
    });
}

- (void)onMeetingCoHostChanged:(unsigned int)userID isCoHost:(BOOL)isCoHost {
    [self tryStartRaw];
    [self scheduleRoster];
    [self emitRole];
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
            NSMutableDictionary *item = [@{@"key": key, @"res": @(actual), @"state": @"ok"} mutableCopy];
            // Nâng cỡ bị từ chối: `budget` cho Hệ thống biết có phải vì hết ngân sách (L1).
            if (errors[key]) item[@"budget"] = @(errors[key].intValue == ZoomSDKError_WrongUsage);
            [items addObject:item];
        } else {
            // `budget`: SDK từ chối vì hết ngân sách (`WrongUsage`) hay lý do khác (người đã rời, chưa có hình…). Hệ
            // thống chỉ hạ ngân sách đã học khi đúng là hết ngân sách (L1).
            NSNumber *code = errors[key];
            BOOL budget = code == nil || code.intValue == ZoomSDKError_WrongUsage;
            [items addObject:@{@"key": key, @"res": @0, @"state": @"failed", @"budget": @(budget)}];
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
        int tick = ++strong->_tickCount;
        // Z18: duyệt cả danh sách người dự trên luồng chính; phòng đông (300 người) mỗi giây một lần làm Cầu nối chậm
        // tới mức Hệ thống tưởng treo. Vào, ra phòng vẫn báo ngay qua `scheduleRoster`; nhịp này chỉ để bắt người có
        // sẵn và đổi trạng thái hình, nói, nên phòng trên 40 người duyệt 5 giây một lần.
        if (strong->_rosterSize <= 40 || tick % 5 == 0) [strong emitRosterNow];
        [strong emitSpotlight];
        [strong emitRole];
        if (tick % 5 == 0) [strong guardSpeaker];
        [strong checkMicHealth];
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

/// Z18: rời phòng (xong hay lỗi) thì dừng nhịp; vào lại phòng `startTick` dựng nhịp mới.
- (void)stopTick {
    if (!_tick) return;
    dispatch_source_cancel(_tick);
    _tick = nil;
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

/// Tiếng hội trường (nhạc, hát, giảng) đi lên nguyên bản cần "Âm thanh gốc" (không thì Zoom lọc nhạc như tiếng ồn), kèm
/// tắt tự chỉnh mức micro. Phuoc 18/12: tiếng lên Zoom còn "sôi" khi có nhạc → bật thêm "nhạc chất lượng cao" (Zoom bỏ
/// nén, bỏ hậu xử lý, tăng tốc độ bit). Khử vọng: 18/12 tắt (loa câm BlackHole nên không có vọng), Phuoc 19/12 vẫn nghe
/// sôi và yêu cầu "Cắt echo luôn" → bật lại; tối 19/12 Phuoc muốn tiếng "hi end" và chọn công tắc Khử vọng ở Cài đặt,
/// mặc định tắt (`_echoCancel`, khoá `echo` của lệnh `send`). Hai cài đặt này chỉ nhận khi Âm thanh gốc đã bật (diễn đàn
/// Zoom, mã lỗi Wrong_Usage) nên bật Âm thanh gốc trước. SDK nhớ cài đặt tiếng giữa các lần chạy nên luôn đặt lại rõ
/// ràng. Zoom đã bỏ công tắc cho phép trên trang web (cuối 2025); SDK báo không hỗ trợ thì nhật ký ghi lại.
- (void)enableOriginalSound {
    ZoomSDKAudioSetting *settings = ZoomSDK.sharedSDK.getSettingService.getAudioSetting;
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    BOOL supported = [ac isSupportUseOriginalSound];
    ZoomSDKError adjust = [settings enableAutoAdjustMic:NO];
    ZoomSDKError original = supported ? [ac enableUseOriginalSound:YES] : ZoomSDKError_UnSupportedFeature;
    ZoomSDKError music = [settings setHighFideMusicMode:YES];
    BOOL echoSupported = [settings isSupportEchoCancellation];
    ZoomSDKError echo = echoSupported ? [settings enableEchoCancellation:_echoCancel] : ZoomSDKError_UnSupportedFeature;
    // Stereo: tiếng bus ZOOM DI giữ nguyên hai kênh. Zoom từ chối thì gửi một kênh (trộn trong sendQueuedMic).
    // Lọc ồn nền đặt hẳn về "Không": Âm thanh gốc lẽ ra đã bỏ lọc, nhưng tiếng đưa vào từ ngoài (micro ảo) chưa chắc đi
    // cùng đường với micro thật (Phuoc 19/12: vẫn sôi dù mọi cài đặt trên đã ăn).
    ZoomSDKError noise = [settings setSuppressBackgroundNoise:ZoomSDKSuppressBackgroundNoiseLevel_None];
    ZoomSDKError stereoSet = [settings enableStero:YES];
    BOOL stereo = stereoSet == ZoomSDKError_Success && [settings isEnableStereoOn];
    os_unfair_lock_lock(&_sendLock);
    _micStereo = stereo;
    os_unfair_lock_unlock(&_sendLock);
    NSLog(@"Cầu nối Zoom: âm thanh gốc bật = %d (hỗ trợ %d, đang %d), tắt tự chỉnh micro = %d, nhạc chất lượng cao bật = %d "
          @"(đang %d), khử vọng muốn %d → %d (hỗ trợ %d, đang %d), lọc ồn nền Không = %d (mức %d), stereo bật = %d (gửi %@)",
        original, supported, [ac isUseOriginalSoundOn], adjust, music, [settings isHighFideMusicMode], _echoCancel, echo,
        echoSupported,
        [settings isEchoCancellationOn], noise, (int)[settings getSuppressBackgroundNoiseLevel], stereoSet,
        stereo ? @"hai kênh" : @"một kênh");
}

/// Gỡ micro ảo khỏi SDK (giữ ý muốn gửi): đúng bước bạn làm tay ngày 16/12 khi chọn "Không gửi tiếng".
- (void)detachMic {
    ZoomSDKRawDataAudioSourceController *as = nil;
    [ZoomSDK.sharedSDK.getRawDataController getRawDataAudioSourceHelper:&as];
    [as setExternalAudioSource:nil];
    [self resetAudioSending];
}

/// Gỡ micro ảo rồi `delay` giây sau gắn lại (đúng cách đã cứu tiếng ngày 16/12). Báo Hệ thống `recovering` kèm lý do.
- (void)reattachMicAfter:(double)delay reason:(NSString *)reason {
    if (!_wantAudioSend || _leaving) return;
    _micRecoveries++;
    NSLog(@"Cầu nối Zoom: gắn lại micro ảo lần %d (%@)", _micRecoveries, reason);
    if (_micAttached) [self detachMic];
    [self emit:@{@"ev": @"sendAudio", @"state": @"recovering", @"failure": reason}];
    if (_micReattachPending) return;
    _micReattachPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_micReattachPending = NO;
        if (!self->_wantAudioSend || !self->_inMeeting || self->_leaving) return;
        // Còn đang đổi phòng (chưa vào hẳn phiên mới): `inMeeting` hay `restoreAfterRoomSwitch` sẽ gắn.
        if (CACurrentMediaTime() < self->_roomSwitchUntil) return;
        [self applyAudioSending];
    });
}

/// Chờ giữa các lần tự gắn lại: lần đầu ngay, sau đó 10, 30, 60 giây (không dồn dập khi Zoom từ chối lâu).
static double ZBMicBackoff(int recoveries) {
    static const double steps[] = {0, 10, 30, 60};
    return steps[MIN(MAX(recoveries, 0), 3)];
}

/// Mỗi giây trên luồng chính. Hai tình huống tự gắn lại micro ảo:
/// 1. Đang gửi mà SDK không nhận gói nào quá 5 giây trong khi có tiếng chờ (sự cố 16/12: SDK bảo chờ mãi).
/// 2. Muốn gửi, đã ở trong phòng mà quá 15 giây chưa vào trạng thái gửi (gắn hỏng, đổi phòng mà không có tin).
- (void)checkMicHealth {
    double now = CACurrentMediaTime();
    if (!_wantAudioSend || !_inMeeting || _leaving) {
        _micNotSendingSince = 0;
        _micHealthySince = 0;
        _micRecoveries = 0;
        return;
    }
    os_unfair_lock_lock(&_sendLock);
    BOOL sending = _micSending && _micSender != nil;
    double lastSent = _micLastSentAt;
    NSUInteger queued = _micQueue.length / kMicPacket;
    os_unfair_lock_unlock(&_sendLock);
    if (_micReattachPending || now < _micNextRecoverAt) return;
    if (sending) {
        _micNotSendingSince = 0;
        if (queued > 0 && lastSent > 0 && now - lastSent > 5) {
            [self logMicStats];
            _micHealthySince = 0;
            _micNextRecoverAt = now + ZBMicBackoff(_micRecoveries + 1);
            [self reattachMicAfter:1.5 reason:@"stalled"];
            return;
        }
        if (_micHealthySince == 0) _micHealthySince = now;
        if (now - _micHealthySince > 120) _micRecoveries = 0;
        return;
    }
    _micHealthySince = 0;
    if (_micNotSendingSince == 0) _micNotSendingSince = now;
    // Vừa vào phiên mới sau khi đổi phòng: SDK thường gọi `onMicStartSend` trong 1 giây, chờ 4 giây thay vì 15.
    double limit = (_micRoomJoinedAt > 0 && now - _micRoomJoinedAt < 30) ? 4 : 15;
    if (now - _micNotSendingSince > limit) {
        _micNotSendingSince = 0;
        _micNextRecoverAt = now + ZBMicBackoff(_micRecoveries + 1);
        [self reattachMicAfter:1.5 reason:@"notStarted"];
    }
}

- (void)resetAudioSending {
    _micAttached = NO;
    [self stopMicTimer];
    os_unfair_lock_lock(&_sendLock);
    _micSender = nil;
    _micSending = NO;
    _micQueue.length = 0;
    _micPrimed = NO;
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
    _micLastSentAt = CACurrentMediaTime();
    os_unfair_lock_unlock(&_sendLock);
    NSLog(@"Cầu nối Zoom: micro ảo bắt đầu gửi");
    dispatch_async(dispatch_get_main_queue(), ^{
        [self enableOriginalSound];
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
    // Nhận tới 40 ms stereo một lần; gói lạ (không trọn cặp trái, phải) thì bỏ.
    if (pcm.length < 4 || pcm.length > kMicPacket * 4 || pcm.length % 4) return;
    os_unfair_lock_lock(&_sendLock);
    if (_micSending) {
        [_micQueue appendData:pcm];
        if (_micQueue.length > kMicMaxQueue) {
            NSUInteger extra = _micQueue.length - kMicMaxQueue;
            extra -= extra % 4;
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
        if (now - start - logged * 60.0 >= 60.0) {
            logged++;
            [strong logMicStats];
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
    static int16_t monoChunk[kMicMaxSend / 4];
    os_unfair_lock_lock(&_sendLock);
    ZoomSDKAudioRawDataSender *sender = _micSending ? _micSender : nil;
    BOOL stereo = _micStereo;
    NSUInteger length = 0;
    if (!_micPrimed && _micQueue.length >= kMicPrime) _micPrimed = YES;
    if (_micPrimed && _micQueue.length >= kMicPacket) {
        // Hệ thống đưa tiếng theo đợt của vòng thu (thường 100 ms một đợt): nhả đúng một gói mỗi nhịp cho đều; đệm dồn
        // quá 120 ms mới nhả tới 30 ms để đuổi kịp.
        length = _micQueue.length > kMicPacket * 12 ? MIN(_micQueue.length, (NSUInteger)kMicMaxSend) : kMicPacket;
        length -= length % kMicPacket;
        memcpy(chunk, _micQueue.bytes, length);
        _micEmptyTicks = 0;
    } else if (_micPrimed && ++_micEmptyTicks >= 3) {
        // Hết đệm thật (30 ms không có gì, không phải chỉ đợt sau tới trễ một nhịp): chờ đầy lại 40 ms rồi mới nhả tiếp.
        _micPrimed = NO;
        _micEmptyTicks = 0;
        _micUnderruns++;
    }
    os_unfair_lock_unlock(&_sendLock);
    if (!sender || length == 0) return;
    ZoomSDKError e;
    if (stereo) {
        e = [sender send:chunk dataLength:(unsigned int)length sampleRate:48000 channel:ZoomSDKAudioChannel_Stereo];
    } else {
        // Zoom chưa nhận stereo: trộn trái, phải về một kênh (trung bình, không tràn).
        const int16_t *pairs = (const int16_t *)chunk;
        NSUInteger frames = length / 4;
        for (NSUInteger i = 0; i < frames; i++) monoChunk[i] = (int16_t)(((int32_t)pairs[2 * i] + pairs[2 * i + 1]) / 2);
        e = [sender send:(char *)monoChunk dataLength:(unsigned int)(frames * 2) sampleRate:48000
                 channel:ZoomSDKAudioChannel_Mono];
    }
    os_unfair_lock_lock(&_sendLock);
    if (e == ZoomSDKError_TooFrequentCall) {
        _micBusy++;  // giữ phần chờ, lần sau gửi
    } else {
        // Thành công, hoặc lỗi thật (gói hỏng): bỏ phần đã thử để không kẹt mãi.
        if (_micQueue.length >= length) [_micQueue replaceBytesInRange:NSMakeRange(0, length) withBytes:NULL length:0];
        if (e == ZoomSDKError_Success) {
            _sentAudio += length / kMicPacket;
            _micLastSentAt = CACurrentMediaTime();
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
            [self tuneSendVideo];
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
    int w = _sendWidth, h = _sendHeight, fps = _sendFps;
    os_unfair_lock_unlock(&_sendLock);
    if (!_wantVideo) [self emit:@{@"ev": @"send", @"state": @"off"}];
    else if (sending && w > 0 && h > 0) {
        [self emit:@{@"ev": @"send", @"state": @"sending", @"width": @(w), @"height": @(h), @"fps": @(fps > 0 ? fps : 25)}];
    }
    else [self emit:@{@"ev": @"send", @"state": _inMeeting ? @"waiting" : @"off"}];
}

/// Cỡ gửi tốt nhất Zoom cho: cỡ lớn nhất trong danh sách (tới 1920×1080), cùng cỡ thì khung/giây cao hơn; danh sách
/// trống thì theo gợi ý. Phuoc 18/12 "Ưu tiên luồng video và audio gửi lên Zoom từ Studio có chất lượng tốt nhất": gợi ý
/// của Zoom có lúc thấp hơn cỡ nó nhận được; gửi cỡ ngoài danh sách thì Zoom bỏ khung nên chỉ chọn trong danh sách.
static ZoomSDKVideoCapabilityItem *ZBBestCapability(NSArray *list, ZoomSDKVideoCapabilityItem *suggest) {
    ZoomSDKVideoCapabilityItem *best = nil;
    for (id item in list ?: @[]) {
        if (![item isKindOfClass:ZoomSDKVideoCapabilityItem.class]) continue;
        ZoomSDKVideoCapabilityItem *c = item;
        if (c.getWidth < 2 || c.getHeight < 2 || c.getWidth > 1920 || c.getHeight > 1080) continue;
        if (!best) { best = c; continue; }
        unsigned long area = (unsigned long)c.getWidth * c.getHeight, bestArea = (unsigned long)best.getWidth * best.getHeight;
        if (area > bestArea || (area == bestArea && c.getFrame > best.getFrame)) best = c;
    }
    return best ?: suggest;
}

- (void)applyCapability:(NSArray *)list suggest:(ZoomSDKVideoCapabilityItem *)suggestCap {
    ZoomSDKVideoCapabilityItem *cap = ZBBestCapability(list, suggestCap);
    NSMutableArray *names = [NSMutableArray array];
    for (id item in list ?: @[]) {
        if (![item isKindOfClass:ZoomSDKVideoCapabilityItem.class]) continue;
        ZoomSDKVideoCapabilityItem *c = item;
        [names addObject:[NSString stringWithFormat:@"%ux%u@%u", c.getWidth, c.getHeight, c.getFrame]];
    }
    unsigned int fps = cap.getFrame;
    os_unfair_lock_lock(&_sendLock);
    _sendWidth = (int)cap.getWidth & ~1;
    _sendHeight = (int)cap.getHeight & ~1;
    _sendFps = fps >= 10 && fps <= 30 ? (int)fps : 25;
    os_unfair_lock_unlock(&_sendLock);
    NSLog(@"Cầu nối Zoom: hình gửi chọn %ux%u@%u (gợi ý %ux%u@%u, Zoom cho %@)", cap.getWidth, cap.getHeight, fps,
        suggestCap.getWidth, suggestCap.getHeight, suggestCap.getFrame, [names componentsJoinedByString:@" "]);
}

- (void)onInitialize:(ZoomSDKRawDataSender *)sender supportedCapabilityList:(NSArray *)capabilityList
    suggestCapability:(ZoomSDKVideoCapabilityItem *)suggestCap {
    os_unfair_lock_lock(&_sendLock);
    _videoSender = sender;
    os_unfair_lock_unlock(&_sendLock);
    [self applyCapability:capabilityList suggest:suggestCap];
    dispatch_async(dispatch_get_main_queue(), ^{ [self emitSendState]; });
}

- (void)onPropertyChange:(NSArray *)supportedCapabilityList suggestCapability:(ZoomSDKVideoCapabilityItem *)suggestCap {
    [self applyCapability:supportedCapabilityList suggest:suggestCap];
    dispatch_async(dispatch_get_main_queue(), ^{ [self emitSendState]; });
}

/// Hình gửi rõ nhất: bật HD của SDK, tắt khử nhiễu theo thời gian (khử nhiễu làm nhoè chữ lời bài hát, chữ trang chiếu
/// khi hình đổi). SDK nhớ cài đặt giữa các lần chạy nên luôn đặt lại; nhật ký ghi kết quả.
- (void)tuneSendVideo {
    ZoomSDKVideoSetting *vs = ZoomSDK.sharedSDK.getSettingService.getVideoSetting;
    ZoomSDKError hd = [vs enableCatchHDVideo:YES];
    ZoomSDKError denoise = [vs enableTemporalDeNoise:NO];
    NSLog(@"Cầu nối Zoom: hình gửi HD bật = %d (đang %d), tắt khử nhiễu = %d (đang %d)", hd, [vs isCatchHDVideoOn], denoise,
        [vs isTemporalDeNoiseOn]);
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
    BOOL ready = _sendingVideo && _videoSender && !_frameBusy && _sendWidth > 0 && _sendHeight > 0;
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
    // Thử thật 2/1/2027: trong phòng phụ có lúc SDK trả danh sách loa rỗng (BlackHole vẫn cắm). Danh sách rỗng thì SDK
    // cũng không có loa thật nào để phát: không rời tiếng vì lần chập chờn này, lượt sau kiểm lại.
    NSArray *devices = [ZoomSDK.sharedSDK.getSettingService.getAudioSetting getAudioDeviceList:NO];
    if (devices.count == 0) {
        NSLog(@"Cầu nối Zoom: SDK chưa có danh sách loa (đang đổi phòng?), giữ tiếng, kiểm lại sau");
        return;
    }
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
    _rosterSize = people.count;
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

// MARK: Tiêu điểm phòng Zoom (TZ.20)

/// Vai của Cầu nối trong phòng: `host`, `cohost`, `attendee`. Chỉ gửi khi đổi; Hệ thống dựa vào tin này để biết Cầu
/// nối hỗ trợ lệnh `roomSpotlight` (Cầu nối cũ không gửi thì Hệ thống ẩn nút).
- (void)emitRole {
    if (!_inMeeting) return;
    ZoomSDKUserInfo *me = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController.getMyself;
    if (!me) return;
    NSString *role;
    switch (me.getUserRole) {
        case UserRole_Host: role = @"host"; break;
        case UserRole_CoHost: role = @"cohost"; break;
        default: role = @"attendee"; break;
    }
    if ([role isEqualToString:_lastRole]) return;
    _lastRole = role;
    [self emit:@{@"ev": @"role", @"state": role}];
}

static NSString *ZBSpotlightFailure(ZoomSDKSpotlightResult r) {
    switch (r) {
        case ZoomSDKSpotlightResult_Fail_NotEnoughUsers: return @"notEnoughCameras";
        case ZoomSDKSpotlightResult_Fail_ToMuchSpotlightedUsers: return @"full";
        case ZoomSDKSpotlightResult_Fail_UserCannotBeSpotlighted: return @"notAllowed";
        case ZoomSDKSpotlightResult_Fail_UserWithoutVideo: return @"cameraOff";
        case ZoomSDKSpotlightResult_Fail_NoPrivilegeToSpotlight: return @"noPrivilege";
        case ZoomSDKSpotlightResult_Fail_UserNotSpotlighted: return @"notSpotlighted";
        default: return @"sdk";
    }
}

/// Lệnh `roomSpotlight`: `set` (bỏ hết rồi đặt người này), `add`, `remove`, `clear`. Hỏi `canSpotlight` trước để trả đúng
/// lý do; luôn trả đúng một tin `roomSpotlight` (Hệ thống chờ có hạn 3 giây). Không ném, không chặn lâu luồng chính.
- (void)roomSpotlight:(NSString *)op user:(NSNumber *)user {
    if (![op isKindOfClass:NSString.class]) op = @"";
    unsigned int uid = [user isKindOfClass:NSNumber.class] ? user.unsignedIntValue : 0;
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    if (!_inMeeting || !ac) { [self spotlightReply:@"notAllowed" code:0]; return; }
    ZoomSDKError e = ZoomSDKError_Success;
    ZoomSDKSpotlightResult result = ZoomSDKSpotlightResult_Success;
    if ([op isEqualToString:@"clear"]) {
        e = [ac unSpotlightAllVideos];
    } else if (uid == 0) {
        [self spotlightReply:@"notAllowed" code:0];
        return;
    } else if ([op isEqualToString:@"remove"]) {
        e = [ac canUnSpotlight:uid result:&result];
        if (e == ZoomSDKError_Success && result != ZoomSDKSpotlightResult_Success) {
            [self spotlightReply:ZBSpotlightFailure(result) code:(int)result];
            return;
        }
        if (e == ZoomSDKError_Success) e = [ac unSpotlightVideo:uid];
    } else if ([op isEqualToString:@"set"] || [op isEqualToString:@"add"]) {
        if ([op isEqualToString:@"set"]) {
            // Bỏ những người khác trước (Zoom không có lệnh thay), giữ người này nếu đang có để không nháy hình.
            for (NSNumber *other in ac.getSpotlightedUserList ?: @[]) {
                if (other.unsignedIntValue != uid) [ac unSpotlightVideo:other.unsignedIntValue];
            }
        }
        if ([(ac.getSpotlightedUserList ?: @[]) containsObject:@(uid)]) {
            [self spotlightReply:nil code:0];
            [self emitSpotlight];
            return;
        }
        e = [ac canSpotlight:uid result:&result];
        if (e == ZoomSDKError_Success && result != ZoomSDKSpotlightResult_Success) {
            [self spotlightReply:ZBSpotlightFailure(result) code:(int)result];
            [self emitSpotlight];
            return;
        }
        if (e == ZoomSDKError_Success) e = [ac spotlightVideo:uid];
    } else {
        [self spotlightReply:@"sdk" code:0];
        return;
    }
    if (e != ZoomSDKError_Success) {
        NSLog(@"Cầu nối Zoom: tiêu điểm phòng %@ lỗi SDK %d", op, (int)e);
        [self spotlightReply:(e == ZoomSDKError_NoPermission ? @"noPrivilege" : @"sdk") code:(int)e];
    } else {
        [self spotlightReply:nil code:0];
    }
    [self emitSpotlight];
}

- (void)spotlightReply:(NSString *)failure code:(int)code {
    if (failure) [self emit:@{@"ev": @"roomSpotlight", @"state": @"failed", @"failure": failure, @"code": @(code)}];
    else [self emit:@{@"ev": @"roomSpotlight", @"state": @"ok"}];
}

- (void)onUserJoin:(NSArray *)array { [self scheduleRoster]; }
- (void)onUserLeft:(NSArray *)array { [self scheduleRoster]; }
- (void)onHostChange:(unsigned int)userID {
    [self scheduleRoster];
    [self emitRole];
}
- (void)onUserVideoStatusChange:(BOOL)videoOn UserID:(unsigned int)userID { [self scheduleRoster]; }
- (void)onUserActiveAudioChange:(NSArray *)useridArray { [self scheduleRoster]; }
- (void)onUserNameChanged:(NSArray *)userIDList { [self scheduleRoster]; }
- (void)onSpotlightVideoUserChange:(NSArray *)spotlightedUserList { [self emitSpotlight]; }
- (void)onSharingStatusChanged:(ZoomSDKSharingSourceInfo *)shareInfo { [self scheduleRoster]; }

@end
