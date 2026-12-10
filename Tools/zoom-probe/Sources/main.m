// Bản thử Zoom Meeting SDK (TZ.5): vào phòng như người dự phụ, nhận hoặc gửi hình, tiếng thô và ghi số đo.
// Chạy: Tools/zoom-probe/build.sh, rồi Tools/zoom-probe/run.sh -mode receive -meeting <số phòng> -password <mật khẩu>
// Không đi vào ứng dụng TrinhChieu. Khoá đọc từ Keychain, không in ra.
#import <Accelerate/Accelerate.h>
#import <AppKit/AppKit.h>
#import <ZoomSDK/ZoomSDK.h>
#import "ProbeSupport.h"

// Thoát bằng _exit: exit() chạy bộ huỷ tĩnh của SDK và SDK 7.2.6 crash ở đó (mã 139).
static void PExit(int code) {
    fflush(stdout);
    _exit(code);
}

static NSString *ErrName(ZoomSDKError e) {
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[@"Success", @"Failed", @"Uninit", @"ServiceFailed", @"WrongUsage", @"InvalidParameter", @"NoPermission",
            @"NoRecordingInProgress", @"TooFrequentCall", @"UnSupportedFeature", @"EmailLoginIsDisabled", @"ModuleLoadFail",
            @"NoVideoData", @"NoAudioData", @"NoShareData", @"NoVideoDeviceFound", @"DeviceError", @"NotInMeeting",
            @"initDevice", @"CanNotChangeVirtualDevice", @"PreprocessRawdataError", @"NoLicense", @"Malloc_Failed",
            @"ShareCannotSubscribeMyself", @"NeedUserConfirmRecordDisclaimer", @"UnKnown", @"NotJoinAudio",
            @"HardwareDontSupport", @"DomainDontSupport", @"FileTransferError", @"Breakout_Room_Not_Created",
            @"SendTooMuchDataInSingleTime", @"FipsInitializationFailed", @"FipsRestartRequired", @"NeedEnableFipsForGovDomain"];
    });
    return (NSUInteger)e < names.count ? [NSString stringWithFormat:@"%@(%d)", names[e], e] : [NSString stringWithFormat:@"%d", e];
}

static NSString *RoleName(UserRole r) {
    switch (r) {
        case UserRole_Host: return @"chủ phòng";
        case UserRole_CoHost: return @"đồng chủ phòng";
        case UserRole_Attendee: return @"người dự";
        default: return [NSString stringWithFormat:@"vai %d", r];
    }
}

// MARK: - Mã thời gian trong hình (đo trễ khi người gửi và người nhận chạy trên cùng một máy)

// Tính theo khung chuẩn 1280×720: 34 ô 32×32 ở giữa chiều cao (Zoom có thể cắt trên dưới khi đổi tỉ lệ):
// ô 0 trắng, ô 1 đen, rồi 32 bit thời gian (ms).
static const int kBarBlocks = 34;

static void DrawTimeBar(uint8_t *y, int width, int height, uint32_t ms) {
    double sx = width / 1280.0, sy = height / 720.0;
    for (int i = 0; i < kBarBlocks; i++) {
        BOOL white = i == 0 ? YES : i == 1 ? NO : ((ms >> (31 - (i - 2))) & 1);
        int x0 = (int)((32 + 32 * i) * sx), x1 = (int)((64 + 32 * i) * sx);
        int y0 = height / 2 - (int)(16 * sy), y1 = height / 2 + (int)(16 * sy);
        for (int row = y0; row < y1; row++) memset(y + row * width + x0, white ? 235 : 16, x1 - x0);
    }
}

static BOOL ReadTimeBar(const uint8_t *y, int width, int height, uint32_t *ms) {
    double sx = width / 1280.0, sy = height / 720.0;
    int row = height / 2;
    (void)sy;
    uint32_t value = 0;
    for (int i = 0; i < kBarBlocks; i++) {
        int x = (int)((48 + 32 * i) * sx);
        BOOL white = y[row * width + x] > 128;
        if (i == 0 && !white) return NO;
        if (i == 1 && white) return NO;
        if (i >= 2) value = (value << 1) | (white ? 1 : 0);
    }
    *ms = value;
    return YES;
}

// MARK: - Nhận một luồng hình

@interface PSubscription : NSObject <ZoomSDKRendererDelegate>
@property(nonatomic, copy) NSString *key;
@property(nonatomic, strong) ZoomSDKRenderer *renderer;
@property(nonatomic) BOOL convert, measureLatency;
@property(atomic) uint64_t lastFrameMs, subscribedMs, pageMs;
@property(atomic) BOOL gotFirstFrame;
@property(nonatomic) unsigned int subID;
@property(nonatomic) ZoomSDKRawDataType type;
@end

@implementation PSubscription {
    vImage_YpCbCrToARGB _conversion;
    BOOL _conversionReady;
    uint8_t *_argb;
    size_t _argbSize;
}

- (void)dealloc { free(_argb); }

- (void)onSubscribedUserDataOn { PLog(@"%@: có hình", self.key); }
- (void)onSubscribedUserDataOff { PLog(@"%@: hết hình (tắt camera hoặc dừng chia sẻ)", self.key); }
- (void)onRendererBeDestroyed { PLog(@"%@: SDK huỷ bộ nhận", self.key); }

- (void)onRawDataReceived:(ZoomSDKYUVRawDataI420 *)data {
    if (!data) return;
    int w = (int)data.getStreamWidth, h = (int)data.getStreamHeight;
    [PStats.shared frame:self.key width:w height:h];
    self.lastFrameMs = PNowMs();
    if (!self.gotFirstFrame) {
        self.gotFirstFrame = YES;
        uint64_t now = self.lastFrameMs;
        PLog(@"Khung đầu %@ %dx%d: %llu ms sau đăng ký, %llu ms sau lệnh trang", self.key, w, h,
             now - self.subscribedMs, self.pageMs ? now - self.pageMs : 0);
    }
    const uint8_t *y = (const uint8_t *)data.getYBuffer;
    if (self.measureLatency && y) {
        uint32_t sent;
        if (ReadTimeBar(y, w, h, &sent)) {
            int32_t diff = (int32_t)((uint32_t)PNowMs() - sent);
            if (diff >= 0 && diff < 10000) [PStats.shared latency:self.key ms:diff];
        }
    }
    if (self.convert && y) [self convertY:y u:(const uint8_t *)data.getUBuffer v:(const uint8_t *)data.getVBuffer width:w height:h];
}

/// Đổi YUV420p sang BGRA bằng vImage như cầu nối thật sẽ làm, để đo đúng chi phí CPU.
- (void)convertY:(const uint8_t *)y u:(const uint8_t *)u v:(const uint8_t *)v width:(int)w height:(int)h {
    if (!u || !v) return;
    if (!_conversionReady) {
        vImage_YpCbCrPixelRange range = {16, 128, 235, 240, 235, 16, 240, 16};
        vImageConvert_YpCbCrToARGB_GenerateConversion(kvImage_YpCbCrToARGBMatrix_ITU_R_709_2, &range, &_conversion,
            kvImage420Yp8_Cb8_Cr8, kvImageARGB8888, kvImageNoFlags);
        _conversionReady = YES;
    }
    size_t need = (size_t)w * h * 4;
    if (need > _argbSize) { free(_argb); _argb = malloc(need); _argbSize = need; }
    if (!_argb) return;
    vImage_Buffer yb = {(void *)y, h, w, w}, ub = {(void *)u, h / 2, w / 2, w / 2}, vb = {(void *)v, h / 2, w / 2, w / 2};
    vImage_Buffer out = {_argb, h, w, (size_t)w * 4};
    const uint8_t bgra[4] = {3, 2, 1, 0};
    vImageConvert_420Yp8_Cb8_Cr8ToARGB8888(&yb, &ub, &vb, &out, &_conversion, bgra, 255, kvImageNoFlags);
}
@end

// MARK: - Bản thử

@interface Probe : NSObject <ZoomSDKAuthDelegate, ZoomSDKMeetingServiceDelegate, ZoomSDKMeetingActionControllerDelegate,
    ZoomSDKMeetingRecordDelegate, ZoomSDKASControllerDelegate, ZoomSDKAudioRawDataDelegate,
    ZoomSDKVirtualVideoSourceDelegate, ZoomSDKVirtualAudioMicDelegate>
@end

@implementation Probe {
    NSUserDefaults *_args;
    NSString *_mode;
    BOOL _rawStarted, _leaving;
    NSMutableDictionary<NSString *, PSubscription *> *_subs;
    ZoomSDKRawDataSender *_videoSender;
    ZoomSDKAudioRawDataSender *_audioSender;
    dispatch_source_t _sendTimer, _audioTimer, _statsTimer, _fastTimer;
    uint64_t _pageMs;
    NSMutableDictionary<NSString *, NSNumber *> *_failUntil;
    uint8_t *_frame;
    int _sendW, _sendH, _capW, _capH;
    uint64_t _sendIndex;
    double _phase;
    NSData *_pcm;
    NSUInteger _pcmPos;
    unsigned int _myID;
    NSMutableDictionary<NSString *, NSNumber *> *_overrides;
}

- (instancetype)init {
    if ((self = [super init])) {
        _args = NSUserDefaults.standardUserDefaults;
        _mode = [_args stringForKey:@"mode"] ?: @"receive";
        _subs = [NSMutableDictionary new];
        _overrides = [NSMutableDictionary new];
        _failUntil = [NSMutableDictionary new];
    }
    return self;
}

- (int)intArg:(NSString *)key fallback:(int)fallback {
    if (_overrides[key]) return _overrides[key].intValue;
    return [_args objectForKey:key] ? (int)[_args integerForKey:key] : fallback;
}

- (void)start {
    // Người gửi chạy với HOME riêng (mỗi máy SDK chỉ cho một tiến trình gửi hình): mã JWT do script truyền qua biến môi trường.
    NSString *envJWT = NSProcessInfo.processInfo.environment[@"ZOOM_PROBE_JWT"];
    NSString *clientID = envJWT ? @"" : PKeychainRead(@"zoom-client-id"), *secret = envJWT ? @"" : PKeychainRead(@"zoom-client-secret");
    if ([_mode isEqualToString:@"jwt"]) {
        if (!clientID || !secret) PExit(2);
        fputs([PMakeJWT(clientID, secret) stringByAppendingString:@"\n"].UTF8String, stdout);
        PExit(0);
    }
    if (!envJWT && (!clientID || !secret)) {
        PLog(@"Thiếu khoá Zoom trong Keychain. Chạy: security add-generic-password -s trinhchieu-probe -a zoom-client-id -w (và zoom-client-secret)");
        PExit(2);
    }
    if (![_args stringForKey:@"meeting"]) { PLog(@"Thiếu -meeting <số phòng>"); PExit(2); }

    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    ZoomSDKInitParams *params = [ZoomSDKInitParams new];
    params.needCustomizedUI = YES;  // không có cửa sổ họp của Zoom
    params.enableLog = YES;
    params.enableFips = NO;
    params.zoomDomain = @"zoom.us";
    ZoomSDKError e = [sdk initSDKWithParams:params];
    PLog(@"SDK %@ khởi tạo: %@ · chế độ %@ · pid %d", sdk.getSDKVersionNumber, ErrName(e), _mode, getpid());
    if (e != ZoomSDKError_Success) PExit(3);

    ZoomSDKAuthService *auth = sdk.getAuthService;
    auth.delegate = self;
    ZoomSDKAuthContext *ctx = [ZoomSDKAuthContext new];
    ctx.jwtToken = envJWT ?: PMakeJWT(clientID, secret);
    PLog(@"Xác thực SDK bằng JWT: %@", ErrName([auth sdkAuth:ctx]));

    _statsTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    int every = [self intArg:@"every" fallback:5];
    dispatch_source_set_timer(_statsTimer, dispatch_time(DISPATCH_TIME_NOW, every * NSEC_PER_SEC), every * NSEC_PER_SEC, NSEC_PER_SEC / 10);
    __weak Probe *weakSelf = self;
    dispatch_source_set_event_handler(_statsTimer, ^{ [weakSelf tick]; });
    dispatch_resume(_statsTimer);
    // Thử đăng ký lại nhanh (0,5 giây) như Cầu nối thật, để đo thời gian lướt trang.
    _fastTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(_fastTimer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC / 2, NSEC_PER_SEC / 20);
    dispatch_source_set_event_handler(_fastTimer, ^{ [weakSelf fastTick]; });
    dispatch_resume(_fastTimer);

    int duration = [self intArg:@"duration" fallback:0];
    if (duration > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)duration * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            PLog(@"Hết %d giây, rời phòng", duration);
            [weakSelf leave];
        });
    }
}

- (void)fastTick {
    if (![_mode isEqualToString:@"receive"] || !_rawStarted) return;
    [self readCommands];
    [self subscribeAll];
}

- (void)leave {
    if (_leaving) return;
    _leaving = YES;
    [PStats.shared flushWithLabel:_mode];
    ZoomSDKMeetingService *ms = ZoomSDK.sharedSDK.getMeetingService;
    if (_rawStarted) [ms.getRecordController stopRawRecording];
    [ms leaveMeetingWithCmd:LeaveMeetingCmd_Leave];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ PExit(0); });
}

- (void)tick {
    [PStats.shared flushWithLabel:_mode];
    if ([_mode isEqualToString:@"send"]) {
        ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
        if (_myID && !_sendTimer) {
            ZoomSDKUserInfo *me = ac.getMyself;
            PLog(@"Chưa có onStartSend: isVideoOn=%d, có bộ gửi=%d · tự gửi khung", me.isVideoOn, _videoSender != nil);
            if (_videoSender) [self onStartSend];
        }
        return;
    }
    if (![_mode isEqualToString:@"receive"]) return;
    [self readCommands];
    if (_rawStarted) [self subscribeAll];
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    NSArray *spot = ac.getSpotlightedUserList, *pin = ac.getPinnedUserListFromFirstView;
    if (spot.count || pin.count) PLog(@"Tiêu điểm: %@ · Ghim: %@", [self names:spot], [self names:pin]);
    if (!_rawStarted) [self tryStartRaw:@"kiểm định kỳ"];
    // Luồng không có khung quá 6 giây: đăng ký lại (đăng ký lúc người đó chưa bật hình thì SDK không tự gửi khi bật).
    if ([self intArg:@"resubscribe" fallback:1]) {
        uint64_t now = PNowMs();
        for (PSubscription *s in _subs.allValues) {
            uint64_t last = MAX(s.lastFrameMs, s.subscribedMs);
            if (now - last > 6000) {
                [s.renderer unSubscribe];
                ZoomSDKError e = [s.renderer subscribe:s.subID rawDataType:s.type];
                s.subscribedMs = now;
                PLog(@"Đăng ký lại %@: %@", s.key, ErrName(e));
            }
        }
    }
}

/// Lệnh lúc đang chạy (khỏi phải ra vào phòng và xin quyền lại): ghi vào ~/TrinhChieuDo/zoom-probe/lenh.txt, mỗi dòng
/// "res 360", "max 9", "convert 0", "resub", "audio 1", "speakerVolume 0", "stopIncomingAudio 1", "leave".
- (void)readCommands {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"TrinhChieuDo/zoom-probe/lenh.txt"];
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!text) return;
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    ZoomSDKMeetingService *ms = ZoomSDK.sharedSDK.getMeetingService;
    ZoomSDKMeetingActionController *ac = ms.getMeetingActionController;
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSArray *w = [[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByString:@" "];
        if (![w.firstObject length]) continue;
        NSString *cmd = w[0];
        int value = w.count > 1 ? [w[1] intValue] : 0;
        PLog(@"Lệnh: %@", line);
        if ([cmd isEqualToString:@"leave"]) { [self leave]; return; }
        if ([cmd isEqualToString:@"resub"]) {
            for (PSubscription *sub in _subs.allValues) {
                [sub.renderer unSubscribe];
                [ZoomSDK.sharedSDK.getRawDataController destroyRender:sub.renderer];
            }
            [_subs removeAllObjects];
            continue;
        }
        if ([cmd isEqualToString:@"audio"] && value) {
            _overrides[@"audio"] = @1;
            PLog(@"Nối tiếng VoIP: %@", ErrName([ac actionMeetingWithCmd:ActionMeetingCmd_JoinVoip userID:0 onScreen:ScreenType_First]));
            ZoomSDKAudioRawDataHelper *helper = nil;
            [ZoomSDK.sharedSDK.getRawDataController getAudioRawDataHelper:&helper];
            PLog(@"Đăng ký nhận tiếng thô: %@", ErrName([helper subscribe:ZoomSDKSessionSource_CurrentSession delegate:self]));
            continue;
        }
        if ([cmd isEqualToString:@"speakerVolume"]) {
            ZoomSDKAudioSetting *as = ZoomSDK.sharedSDK.getSettingService.getAudioSetting;
            PLog(@"Âm lượng loa SDK %d: %@ (trước %.0f)", value, ErrName([as setAudioDeviceVolume:NO Volume:value]), [as getAudioDeviceVolume:NO]);
            continue;
        }
        if ([cmd isEqualToString:@"setres"] && w.count > 2) {
            // "setres HD 720": đổi cỡ những luồng có tên chứa chữ này (đo trộn cỡ trong một tiến trình).
            int r = [w[2] intValue];
            ZoomSDKResolution zr = r >= 1080 ? ZoomSDKResolution_1080P : r >= 720 ? ZoomSDKResolution_720P : r >= 360 ? ZoomSDKResolution_360P : r >= 180 ? ZoomSDKResolution_180P : ZoomSDKResolution_90P;
            for (PSubscription *sub in _subs.allValues)
                if ([sub.key containsString:w[1]]) PLog(@"setResolution %@ %d: %@", sub.key, r, ErrName([sub.renderer setResolution:zr]));
            continue;
        }
        if ([cmd isEqualToString:@"defres"]) { _overrides[@"res"] = @(value); continue; }
        if ([cmd isEqualToString:@"page"]) { _pageMs = PNowMs(); PLog(@"Lướt sang trang %d", value); }
        if ([cmd isEqualToString:@"stopIncomingAudio"]) {
            PLog(@"stopIncomingAudio %d: %@", value, ErrName([ac stopIncomingAudio:value != 0]));
            continue;
        }
        _overrides[cmd] = @(value);
        if ([cmd isEqualToString:@"res"]) {
            for (PSubscription *sub in _subs.allValues)
                if (sub.type == ZoomSDKRawDataType_Video) PLog(@"setResolution %@: %@", sub.key, ErrName([sub.renderer setResolution:self.resolution]));
        }
        if ([cmd isEqualToString:@"convert"]) for (PSubscription *sub in _subs.allValues) sub.convert = value != 0;
    }
}

- (NSString *)names:(NSArray *)ids {
    ZoomSDKMeetingActionController *ac = ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController;
    NSMutableArray *out = [NSMutableArray new];
    for (NSNumber *n in ids) {
        NSString *name = [ac getUserByUserID:n.unsignedIntValue].getUserName ?: @"?";
        [out addObject:[NSString stringWithFormat:@"%@#%@", name, n]];
    }
    return [NSString stringWithFormat:@"[%@]", [out componentsJoinedByString:@", "]];
}

// MARK: Xác thực, vào phòng

- (void)onZoomSDKAuthReturn:(ZoomSDKAuthError)returnValue {
    PLog(@"Kết quả xác thực: %d (0 là thành công)", returnValue);
    if (returnValue != ZoomSDKAuthError_Success) PExit(4);
    [self join];
}

- (void)onZoomIdentityExpired { PLog(@"JWT hết hạn"); }

- (void)attachSources {
    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    BOOL audio = [self intArg:@"audio" fallback:0] != 0;
    ZoomSDKRawDataController *raw = sdk.getRawDataController;
    ZoomSDKRawDataVideoSourceController *vs = nil;
    [raw getRawDataVideoSourceHelper:&vs];
    PLog(@"Gắn nguồn hình ảo: %@", ErrName([vs setExternalVideoSource:self videoDataFormat:ZoomSDKFrameDataFormat_I420_Limited]));
    if (audio) {
        ZoomSDKRawDataAudioSourceController *as = nil;
        [raw getRawDataAudioSourceHelper:&as];
        PLog(@"Gắn micro ảo: %@", ErrName([as setExternalAudioSource:self]));
    }
}

- (void)join {
    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    ZoomSDKMeetingService *ms = sdk.getMeetingService;
    ms.delegate = self;
    ms.getMeetingActionController.delegate = self;
    ms.getRecordController.delegate = self;
    ms.getASController.delegate = self;

    BOOL sending = [_mode isEqualToString:@"send"];
    BOOL audio = [self intArg:@"audio" fallback:0] != 0;
    ZoomSDKAudioSetting *audioSetting = sdk.getSettingService.getAudioSetting;
    [audioSetting enableAutoJoinVoip:audio];
    if ([_args objectForKey:@"speakerVolume"]) {
        float v = [_args floatForKey:@"speakerVolume"];
        PLog(@"Đặt âm lượng loa của SDK về %.0f: %@ (trước đó %.0f)", v, ErrName([audioSetting setAudioDeviceVolume:NO Volume:v]),
            [audioSetting getAudioDeviceVolume:NO]);
    }
    if ([_args stringForKey:@"speakerDevice"]) {
        NSString *wanted = [_args stringForKey:@"speakerDevice"];
        for (SDKDeviceInfo *d in [audioSetting getAudioDeviceList:NO]) {
            PLog(@"Loa của SDK: '%@'%@", d.getDeviceName, d.isSelectedDevice ? @" (đang chọn)" : @"");
            if ([d.getDeviceName localizedCaseInsensitiveContainsString:wanted]) {
                PLog(@"Chọn loa '%@': %@", d.getDeviceName, ErrName([audioSetting selectAudioDevice:NO DeviceID:d.getDeviceID DeviceName:d.getDeviceName]));
            }
        }
    }

    if (sending && ![self intArg:@"attachAfterJoin" fallback:1]) [self attachSources];

    ZoomSDKJoinMeetingElements *el = [ZoomSDKJoinMeetingElements new];
    el.meetingNumber = [_args stringForKey:@"meeting"].longLongValue;
    el.password = [_args stringForKey:@"password"];
    el.displayName = [_args stringForKey:@"name"] ?: (sending ? [NSString stringWithFormat:@"Ảo %d", getpid() % 1000] : @"Oneway Studio");
    el.userType = ZoomSDKUserType_WithoutLogin;
    el.isNoVideo = !sending;
    el.isNoAudio = !audio;
    el.audioRawdataSamplingRate = ZoomSDKAudioRawdataSamplingRate_48K;
    PLog(@"Vào phòng %lld tên '%@' (hình %@, tiếng %@): %@", el.meetingNumber, el.displayName, sending ? @"gửi" : @"không",
        audio ? @"có" : @"không", ErrName([ms joinMeeting:el]));
}

- (void)onMeetingStatusChange:(ZoomSDKMeetingStatus)state meetingError:(ZoomSDKMeetingError)error EndReason:(EndMeetingReason)reason {
    PLog(@"Trạng thái phòng: %d · lỗi %d · lý do kết thúc %d", state, error, reason);
    if (state == ZoomSDKMeetingStatus_InMeeting) [self inMeeting];
    if (state == ZoomSDKMeetingStatus_Failed || state == ZoomSDKMeetingStatus_Ended) {
        [PStats.shared flushWithLabel:_mode];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ PExit(state == ZoomSDKMeetingStatus_Ended ? 0 : 5); });
    }
}

- (void)inMeeting {
    ZoomSDK *sdk = ZoomSDK.sharedSDK;
    ZoomSDKMeetingService *ms = sdk.getMeetingService;
    ZoomSDKMeetingActionController *ac = ms.getMeetingActionController;
    ZoomSDKUserInfo *me = ac.getMyself;
    _myID = me.getUserID;
    PLog(@"Đã vào phòng: tôi là #%u, %@ · %lu người trong phòng", _myID, RoleName(me.getUserRole), (unsigned long)ac.getParticipantsList.count);
    if ([self intArg:@"audio" fallback:0]) {
        PLog(@"Nối tiếng VoIP: %@", ErrName([ac actionMeetingWithCmd:ActionMeetingCmd_JoinVoip userID:0 onScreen:ScreenType_First]));
    }
    if ([_args boolForKey:@"stopIncomingAudio"]) PLog(@"Ngừng phát tiếng tới (stopIncomingAudio): %@", ErrName([ac stopIncomingAudio:YES]));

    if ([_mode isEqualToString:@"send"]) {
        if ([self intArg:@"attachAfterJoin" fallback:1]) [self attachSources];
        PLog(@"Bật hình: %@", ErrName([ac actionMeetingWithCmd:ActionMeetingCmd_UnMuteVideo userID:_myID onScreen:ScreenType_First]));
        if ([self intArg:@"audio" fallback:0]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                PLog(@"Bật tiếng: %@", ErrName([ac actionMeetingWithCmd:ActionMeetingCmd_UnMuteAudio userID:self->_myID onScreen:ScreenType_First]));
            });
        }
        return;
    }
    ZoomSDKRawDataController *raw = sdk.getRawDataController;
    PLog(@"Câu 1: hasRawDataLicense = %@", ErrName(raw.hasRawDataLicense));
    PLog(@"isSupportRequestLocalRecordingPrivilege = %@", ErrName(ms.getRecordController.isSupportRequestLocalRecordingPrivilege));
    [self tryStartRaw:@"vừa vào phòng"];
    if (!_rawStarted && [self intArg:@"requestPrivilege" fallback:1]) {
        PLog(@"Xin chủ phòng quyền ghi cục bộ: %@", ErrName(ms.getRecordController.requestLocalRecordingPrivilege));
    }
}

// MARK: Quyền ghi, bắt đầu nhận

- (void)tryStartRaw:(NSString *)why {
    if (_rawStarted) return;
    ZoomSDKMeetingRecordController *rc = ZoomSDK.sharedSDK.getMeetingService.getRecordController;
    ZoomSDKError can = rc.canStartRawRecording;
    if (can != ZoomSDKError_Success) {
        PLog(@"canStartRawRecording (%@) = %@", why, ErrName(can));
        return;
    }
    ZoomSDKError e = rc.startRawRecording;
    PLog(@"startRawRecording (%@) = %@", why, ErrName(e));
    if (e != ZoomSDKError_Success) return;
    _rawStarted = YES;
    [self subscribeAll];
    if ([self intArg:@"audio" fallback:0]) {
        ZoomSDKAudioRawDataHelper *helper = nil;
        [ZoomSDK.sharedSDK.getRawDataController getAudioRawDataHelper:&helper];
        PLog(@"Đăng ký nhận tiếng thô: %@", ErrName([helper subscribe:ZoomSDKSessionSource_CurrentSession delegate:self]));
    }
}

- (void)onRecordPrivilegeChange:(BOOL)canRec {
    PLog(@"Quyền ghi đổi: %@", canRec ? @"được ghi" : @"bị thu hồi");
    if (canRec) [self tryStartRaw:@"được cho quyền"];
    else [self stopAllRaw];
}

- (void)onLocalRecordingPrivilegeRequestStatus:(ZoomSDKRequestLocalRecordingStatus)status {
    PLog(@"Chủ phòng trả lời xin quyền ghi: %@", status == 0 ? @"đồng ý" : status == 1 ? @"từ chối" : @"quá giờ");
    if (status == ZoomSDKRequestLocalRecordingStatus_Granted) [self tryStartRaw:@"chủ phòng đồng ý"];
}

- (void)onLocalRecordStatus:(ZoomSDKRecordingStatus)status userID:(unsigned int)userID {
    PLog(@"Trạng thái ghi cục bộ của #%u: %d", userID, status);
}

- (void)onLocalRecordingPrivilegeRequested:(ZoomSDKRequestLocalRecordingPrivilegeHandler *)handler {}
- (void)onCloudRecordingStatus:(ZoomSDKRecordingStatus)status {}

- (void)stopAllRaw {
    for (PSubscription *s in _subs.allValues) {
        [s.renderer unSubscribe];
        [ZoomSDK.sharedSDK.getRawDataController destroyRender:s.renderer];
    }
    [_subs removeAllObjects];
    if (_rawStarted) [ZoomSDK.sharedSDK.getMeetingService.getRecordController stopRawRecording];
    _rawStarted = NO;
}

- (ZoomSDKResolution)resolution {
    switch ([self intArg:@"res" fallback:720]) {
        case 1080: return ZoomSDKResolution_1080P;
        case 360: return ZoomSDKResolution_360P;
        case 180: return ZoomSDKResolution_180P;
        case 90: return ZoomSDKResolution_90P;
        default: return ZoomSDKResolution_720P;
    }
}

- (void)subscribeKey:(NSString *)key id:(unsigned int)subID type:(ZoomSDKRawDataType)type {
    if (_subs[key]) return;
    ZoomSDKRenderer *r = nil;
    ZoomSDKError e = [ZoomSDK.sharedSDK.getRawDataController createRender:&r];
    if (e != ZoomSDKError_Success || !r) { PLog(@"createRender %@: %@", key, ErrName(e)); return; }
    PSubscription *s = [PSubscription new];
    s.key = key;
    s.renderer = r;
    s.convert = [self intArg:@"convert" fallback:1] != 0;
    s.measureLatency = YES;
    s.subID = subID;
    s.type = type;
    s.subscribedMs = PNowMs();
    s.pageMs = _pageMs;
    r.delegate = s;
    ZoomSDKError res = [r setResolution:type == ZoomSDKRawDataType_Share ? ZoomSDKResolution_1080P : self.resolution];
    e = [r subscribe:subID rawDataType:type];
    PLog(@"Đăng ký %@ (setResolution %@): %@", key, ErrName(res), ErrName(e));
    if (e == ZoomSDKError_Success) _subs[key] = s;
    else [ZoomSDK.sharedSDK.getRawDataController destroyRender:r];
}

- (void)subscribeAll {
    if (!_rawStarted) return;
    ZoomSDKMeetingService *ms = ZoomSDK.sharedSDK.getMeetingService;
    ZoomSDKMeetingActionController *ac = ms.getMeetingActionController;
    int limit = [self intArg:@"max" fallback:25];
    int page = [self intArg:@"page" fallback:0];
    BOOL reuse = [self intArg:@"reuse" fallback:0] != 0;
    NSMutableSet *alive = [NSMutableSet new];
    // Người dự xếp theo tên; trang `page` gồm `limit` người (giống lưới 25 ô lướt trang).
    NSMutableArray *people = [NSMutableArray new];
    for (NSNumber *n in ac.getParticipantsList) {
        if (n.unsignedIntValue == _myID) continue;
        NSString *name = [ac getUserByUserID:n.unsignedIntValue].getUserName ?: @"?";
        [people addObject:@[name, n]];
    }
    [people sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
    NSMutableArray *wanted = [NSMutableArray new];
    for (NSInteger i = (NSInteger)page * limit; i < (NSInteger)people.count && (NSInteger)wanted.count < limit; i++) {
        NSArray *p = people[i];
        NSString *key = [NSString stringWithFormat:@"v-%@#%u", p[0], [p[1] unsignedIntValue]];
        [wanted addObject:@[key, p[1]]];
        [alive addObject:key];
    }
    // Luồng hình không còn trong trang: dùng lại bộ nhận cho người mới (reuse 1) hoặc huỷ.
    NSMutableArray *missing = [NSMutableArray new];
    for (NSArray *w in wanted) if (!_subs[w[0]]) [missing addObject:w];
    for (NSString *key in _subs.allKeys) {
        if (![key hasPrefix:@"v-"] || [alive containsObject:key]) continue;
        PSubscription *s = _subs[key];
        if (reuse && missing.count) {
            NSArray *w = missing.firstObject;
            [missing removeObjectAtIndex:0];
            uint64_t t0 = PNowMs();
            ZoomSDKError u = [s.renderer unSubscribe];
            ZoomSDKError e = [s.renderer subscribe:[w[1] unsignedIntValue] rawDataType:ZoomSDKRawDataType_Video];
            [_subs removeObjectForKey:key];
            PLog(@"Đổi người trên cùng bộ nhận %@ -> %@: unSubscribe %@, subscribe %@ (%llu ms)", key, w[0], ErrName(u), ErrName(e), PNowMs() - t0);
            if (e == ZoomSDKError_Success) {
                s.key = w[0]; s.subID = [w[1] unsignedIntValue];
                s.subscribedMs = PNowMs(); s.pageMs = _pageMs; s.lastFrameMs = 0; s.gotFirstFrame = NO;
                _subs[w[0]] = s;
            } else {
                [ZoomSDK.sharedSDK.getRawDataController destroyRender:s.renderer];
                [missing addObject:w];
            }
        } else {
            [s.renderer unSubscribe];
            [ZoomSDK.sharedSDK.getRawDataController destroyRender:s.renderer];
            [_subs removeObjectForKey:key];
            PLog(@"Bỏ %@ (ra khỏi trang hoặc đã rời phòng)", key);
        }
    }
    int count = (int)[_subs.allKeys filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'v-'"]].count;
    for (NSArray *w in missing) {
        if (count >= limit) break;
        if (_failUntil[w[0]] && PNowMs() < [_failUntil[w[0]] unsignedLongLongValue]) continue;
        [self subscribeKey:w[0] id:[w[1] unsignedIntValue] type:ZoomSDKRawDataType_Video];
        if (_subs[w[0]]) count++;
        else _failUntil[w[0]] = @(PNowMs() + 1000);
    }
    if ([self intArg:@"share" fallback:1]) {
        ZoomSDKASController *as = ms.getASController;
        for (NSNumber *u in as.getViewableSharingUserList) {
            for (ZoomSDKSharingSourceInfo *info in [as getSharingSourceInfoList:u.unsignedIntValue]) {
                NSString *key = [NSString stringWithFormat:@"s-%u", info.shareSourceID];
                [alive addObject:key];
                [self subscribeKey:key id:info.shareSourceID type:ZoomSDKRawDataType_Share];
            }
        }
    }
    for (NSString *key in _subs.allKeys) {
        if (![alive containsObject:key]) {
            PSubscription *s = _subs[key];
            [s.renderer unSubscribe];
            [ZoomSDK.sharedSDK.getRawDataController destroyRender:s.renderer];
            [_subs removeObjectForKey:key];
            PLog(@"Bỏ %@ (đã rời phòng)", key);
        }
    }
}

// MARK: Người dự, tiêu điểm (câu 8)

- (void)onUserJoin:(NSArray *)array { PLog(@"Vào phòng: %@", [self names:array]); [self subscribeAll]; }
- (void)onUserLeft:(NSArray *)array { PLog(@"Rời phòng: %@", array); [self subscribeAll]; }
- (void)onHostChange:(unsigned int)userID { PLog(@"Chủ phòng mới: #%u", userID); }
- (void)onMeetingCoHostChanged:(unsigned int)userID isCoHost:(BOOL)isCoHost {
    PLog(@"#%u %@ đồng chủ phòng", userID, isCoHost ? @"thành" : @"thôi làm");
    if (userID == _myID && isCoHost) [self tryStartRaw:@"thành đồng chủ phòng"];
}
- (void)onSpotlightVideoUserChange:(NSArray *)spotlightedUserList { PLog(@"Câu 8: chủ phòng đặt tiêu điểm: %@", [self names:spotlightedUserList]); }
- (void)onActiveVideoUserChanged:(unsigned int)userID { PLog(@"Hình đang nổi (active video): #%u", userID); }
- (void)onActiveSpeakerVideoUserChanged:(unsigned int)userID { PLog(@"Người đang nói (hình): %@", [self names:@[@(userID)]]); }
- (void)onHostVideoOrderUpdated:(NSArray *)orderList { PLog(@"Câu 8: chủ phòng đổi thứ tự lưới: %@", [self names:orderList]); }
- (void)onUserActiveAudioChange:(NSArray *)useridArray {}
- (void)onUserAudioStatusChange:(NSArray *)userAudioStatusArray {}
- (void)onUserVideoStatusChange:(BOOL)videoOn UserID:(unsigned int)userID {}

// MARK: Chia sẻ màn hình

- (void)onSharingStatusChanged:(ZoomSDKSharingSourceInfo *)shareInfo {
    PLog(@"Chia sẻ: nguồn %u của #%u trạng thái %d", shareInfo.shareSourceID, shareInfo.userID, shareInfo.status);
    [self subscribeAll];
}

// MARK: Tiếng thô (câu 3, 10, 12)

static double RMS(ZoomSDKAudioRawData *data) {
    const int16_t *p = (const int16_t *)data.getBuffer;
    unsigned n = data.getBufferLen / 2;
    if (!p || !n) return 0;
    double sum = 0;
    for (unsigned i = 0; i < n; i++) sum += (double)p[i] * p[i];
    return sqrt(sum / n) / 32768.0;
}

- (void)onMixedAudioRawDataReceived:(ZoomSDKAudioRawData *)data {
    if (data) [PStats.shared audio:@"a-mix" bytes:data.getBufferLen sampleRate:data.getSampleRate channels:data.getChannelNum rms:RMS(data)];
}

- (void)onOneWayAudioRawDataReceived:(ZoomSDKAudioRawData *)data userID:(unsigned int)userID {
    if (data) [PStats.shared audio:[NSString stringWithFormat:@"a-#%u", userID] bytes:data.getBufferLen sampleRate:data.getSampleRate
        channels:data.getChannelNum rms:RMS(data)];
}

- (void)onShareAudioRawDataReceived:(ZoomSDKAudioRawData *)data userID:(unsigned int)userID {
    if (data) [PStats.shared audio:[NSString stringWithFormat:@"a-share#%u", userID] bytes:data.getBufferLen sampleRate:data.getSampleRate
        channels:data.getChannelNum rms:RMS(data)];
}

- (void)onOneWayInterpreterAudioRawDataReceived:(ZoomSDKAudioRawData *)data strLanguageName:(NSString *)languageName {}

// MARK: Gửi hình ảo (câu 9)

- (void)onInitialize:(ZoomSDKRawDataSender *)sender supportedCapabilityList:(NSArray *)capabilityList suggestCapability:(ZoomSDKVideoCapabilityItem *)suggestCap {
    _videoSender = sender;
    _capW = suggestCap.getWidth; _capH = suggestCap.getHeight;
    NSMutableArray *caps = [NSMutableArray new];
    for (ZoomSDKVideoCapabilityItem *c in capabilityList) [caps addObject:[NSString stringWithFormat:@"%ux%u@%u", c.getWidth, c.getHeight, c.getFrame]];
    PLog(@"Nguồn hình ảo (bộ gửi %@): hỗ trợ %@ · gợi ý %ux%u@%u", sender ? @"có" : @"nil", [caps componentsJoinedByString:@" "], suggestCap.getWidth, suggestCap.getHeight, suggestCap.getFrame);
}

- (void)onPropertyChange:(NSArray *)supportedCapabilityList suggestCapability:(ZoomSDKVideoCapabilityItem *)suggestCap {
    PLog(@"Nguồn hình ảo: gợi ý mới %ux%u@%u", suggestCap.getWidth, suggestCap.getHeight, suggestCap.getFrame);
    _capW = suggestCap.getWidth; _capH = suggestCap.getHeight;
}

- (void)onStartSend {
    // Mặc định gửi đúng cỡ SDK gợi ý (gửi cỡ lớn hơn danh sách hỗ trợ thì Zoom bỏ khung).
    _sendW = [self intArg:@"sendWidth" fallback:_capW ?: 640];
    _sendH = [self intArg:@"sendHeight" fallback:_capH ?: 480];
    int fps = [self intArg:@"fps" fallback:30];
    free(_frame);
    _frame = malloc((size_t)_sendW * _sendH * 3 / 2);
    PLog(@"Bắt đầu gửi hình %dx%d@%d", _sendW, _sendH, fps);
    _sendTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
    dispatch_source_set_timer(_sendTimer, DISPATCH_TIME_NOW, NSEC_PER_SEC / fps, NSEC_PER_MSEC);
    __weak Probe *weakSelf = self;
    dispatch_source_set_event_handler(_sendTimer, ^{ [weakSelf sendFrame]; });
    dispatch_resume(_sendTimer);
}

- (void)sendFrame {
    ZoomSDKRawDataSender *sender = _videoSender;
    if (!sender || !_frame) return;
    int w = _sendW, h = _sendH;
    uint8_t *y = _frame, *u = _frame + w * h, *v = u + w * h / 4;
    memset(y, 60, (size_t)w * h);
    int barX = (int)(_sendIndex * 8 % (uint64_t)w);
    for (int row = h / 3; row < h; row++) memset(y + row * w + barX, 200, MIN(40, w - barX));
    memset(u, 128 + (getpid() % 60) - 30, (size_t)w * h / 4);  // mỗi tiến trình một màu
    memset(v, 128 - (getpid() % 40) + 20, (size_t)w * h / 4);
    DrawTimeBar(y, w, h, (uint32_t)PNowMs());
    [sender sendRawData:(char *)_frame width:w height:h dataLength:w * h * 3 / 2 rotation:ZoomSDKLOCAL_DEVICE_ROTATION_ACTION_0];
    [PStats.shared frame:@"gửi" width:w height:h];
    _sendIndex++;
}

- (void)onStopSend {
    PLog(@"Dừng gửi hình");
    if (_sendTimer) dispatch_source_cancel(_sendTimer);
    _sendTimer = nil;
}

- (void)onUninitialize { PLog(@"Nguồn hình ảo: onUninitialize"); _videoSender = nil; }

// MARK: Gửi tiếng ảo (câu 10)

- (void)onMicInitialize:(ZoomSDKAudioRawDataSender *)rawdataSender { _audioSender = rawdataSender; PLog(@"Micro ảo sẵn sàng"); }

- (void)onMicStartSend {
    PLog(@"Bắt đầu gửi tiếng: sóng 440 Hz, 48 kHz, một kênh, mỗi 10 ms");
    _audioTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0));
    dispatch_source_set_timer(_audioTimer, DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC, NSEC_PER_MSEC);
    __weak Probe *weakSelf = self;
    dispatch_source_set_event_handler(_audioTimer, ^{ [weakSelf sendAudio]; });
    dispatch_resume(_audioTimer);
}

- (void)sendAudio {
    ZoomSDKAudioRawDataSender *sender = _audioSender;
    if (!sender) return;
    int16_t buf[480];
    NSString *file = [_args stringForKey:@"audioFile"];  // PCM 16 bit, 48 kHz, một kênh (giọng nói: khử ồn của Zoom xoá sóng sin đều)
    if (file && !_pcm) _pcm = [NSData dataWithContentsOfFile:file];
    if (_pcm.length >= sizeof buf) {
        for (int i = 0; i < 480; i++) {
            if (_pcmPos + 2 > _pcm.length) _pcmPos = 0;
            buf[i] = ((const int16_t *)_pcm.bytes)[_pcmPos / 2];
            _pcmPos += 2;
        }
    } else {
        for (int i = 0; i < 480; i++) {
            buf[i] = (int16_t)(sin(_phase) * 3276);  // -20 dBFS
            _phase += 2 * M_PI * 440 / 48000;
        }
    }
    ZoomSDKError e = [sender send:(char *)buf dataLength:sizeof buf sampleRate:48000 channel:ZoomSDKAudioChannel_Mono];
    if (e != ZoomSDKError_Success) PLog(@"Gửi tiếng lỗi: %@", ErrName(e));
    [PStats.shared audio:@"gửi-tiếng" bytes:sizeof buf sampleRate:48000 channels:1 rms:0.1];
}

- (void)onMicStopSend {
    PLog(@"Dừng gửi tiếng");
    if (_audioTimer) dispatch_source_cancel(_audioTimer);
    _audioTimer = nil;
}

- (void)onMicUninitialized { _audioSender = nil; }

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        app.activationPolicy = NSApplicationActivationPolicyAccessory;  // không có biểu tượng Dock (câu 4)
        Probe *probe = [Probe new];
        signal(SIGINT, SIG_IGN);
        signal(SIGTERM, SIG_IGN);
        dispatch_source_t sigint = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGINT, 0, dispatch_get_main_queue());
        dispatch_source_t sigterm = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(sigint, ^{ PLog(@"Ctrl-C: rời phòng"); [probe leave]; });
        dispatch_source_set_event_handler(sigterm, ^{ [probe leave]; });
        dispatch_resume(sigint);
        dispatch_resume(sigterm);
        dispatch_async(dispatch_get_main_queue(), ^{ [probe start]; });
        [app run];
    }
    return 0;
}
