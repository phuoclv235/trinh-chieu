// Bộ máy Cầu nối Zoom (TZ.7): phần duy nhất dùng ZoomSDK. Nằm trong ZoomBridgeHost.app (thành phần tải riêng); dịch vụ
// XPC TrinhChieuZoomBridge kiểm chữ ký rồi chuyển hẳn tiến trình sang tệp chạy của thành phần (execv). Bài học từ bản thử TZ.5 (docs/ket-qua-ban-thu-zoom-sdk.md):
// không gọi setAudioDeviceVolume hay stopIncomingAudio; không nối tiếng ở PR này; nguồn ngoài chỉ gắn sau khi vào phòng.
#import <AppKit/AppKit.h>
#import <ZoomSDK/ZoomSDK.h>
#import "ZBEngine.h"

@interface ZBEngine () <ZoomSDKAuthDelegate, ZoomSDKMeetingServiceDelegate,
    ZoomSDKMeetingActionControllerDelegate, ZoomSDKMeetingRecordDelegate, ZoomSDKASControllerDelegate>
@end

@implementation ZBEngine {
    void (^_sink)(NSData *);
    BOOL _sdkReady, _authed, _inMeeting, _rawStarted, _leaving, _rosterPending;
    NSString *_name;
    NSDictionary *_pendingJoin;
    NSString *_lastState;
}

- (instancetype)initWithEventSink:(void (^)(NSData *))sink {
    if ((self = [super init])) {
        _sink = [sink copy];
        _name = @"Oneway Studio";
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
    // Không nối tiếng (TZ.9 mới nối, cần loa câm): SDK không phát tiếng Zoom ra loa thật.
    [sdk.getSettingService.getAudioSetting enableAutoJoinVoip:NO];

    NSString *digits = [[meeting componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet]
        componentsJoinedByString:@""];
    ZoomSDKJoinMeetingElements *el = [ZoomSDKJoinMeetingElements new];
    el.meetingNumber = digits.longLongValue;
    el.password = [passcode isKindOfClass:NSString.class] ? passcode : @"";
    el.displayName = _name;
    el.userType = ZoomSDKUserType_WithoutLogin;
    el.isNoVideo = YES;
    el.isNoAudio = YES;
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
    if (_rawStarted) [ms.getRecordController stopRawRecording];
    _rawStarted = NO;
    if (_inMeeting || [ms getMeetingStatus] != ZoomSDKMeetingStatus_Idle) [ms leaveMeetingWithCmd:LeaveMeetingCmd_Leave];
    else [self status:@"idle"];
}

- (void)shutdown {
    _sink = nil;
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
            [self failForMeetingError:error];
            break;
        case ZoomSDKMeetingStatus_Ended:
            _inMeeting = NO;
            _rawStarted = NO;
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
}

- (void)onRecordPrivilegeChange:(BOOL)canRec {
    if (canRec) {
        [self tryStartRaw];
    } else if (_rawStarted) {
        // Zoom yêu cầu dừng nhận ngay khi quyền bị thu hồi.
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
            [people addObject:@{
                @"id": n,
                @"name": u.getUserName ?: @"",
                @"video": @(u.isVideoOn),
                @"talking": @(u.isTalking),
                @"host": @(u.isHost),
                @"me": @(n.unsignedIntValue == myID),
            }];
        }
        ZoomSDKASController *as = ms.getASController;
        for (NSNumber *owner in as.getViewableSharingUserList) {
            for (ZoomSDKSharingSourceInfo *info in [as getSharingSourceInfoList:owner.unsignedIntValue]) {
                [shares addObject:@{@"id": @(info.shareSourceID), @"owner": owner}];
            }
        }
    }
    [self emit:@{@"ev": @"roster", @"participants": people, @"shares": shares}];
}

- (void)emitSpotlight {
    NSArray *ids = _inMeeting ? (ZoomSDK.sharedSDK.getMeetingService.getMeetingActionController.getSpotlightedUserList ?: @[]) : @[];
    [self emit:@{@"ev": @"spotlight", @"ids": ids}];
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
