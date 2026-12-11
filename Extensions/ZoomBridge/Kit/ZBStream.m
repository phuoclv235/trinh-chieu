#import "ZBStream.h"
#import <Accelerate/Accelerate.h>
#import <QuartzCore/QuartzCore.h>

static const NSInteger kPoolSize = 3;

static ZoomSDKResolution SDKResolution(int resolution) {
    switch (resolution) {
        case 90: return ZoomSDKResolution_90P;
        case 180: return ZoomSDKResolution_180P;
        case 360: return ZoomSDKResolution_360P;
        case 1080: return ZoomSDKResolution_1080P;
        default: return ZoomSDKResolution_720P;
    }
}

@implementation ZBStream {
    ZoomSDKRenderer *_renderer;
    ZBFrameSink _sink;
    NSArray<IOSurface *> *_pool;
    NSInteger _next;
    int _poolWidth, _poolHeight;
    vImage_YpCbCrToARGB _conversion;
}

+ (instancetype)streamWithKey:(NSString *)key targetID:(unsigned int)targetID type:(ZoomSDKRawDataType)type
                   resolution:(int)resolution frameSink:(ZBFrameSink)sink error:(ZoomSDKError *)error {
    ZoomSDKRenderer *renderer = nil;
    ZoomSDKError created = [ZoomSDK.sharedSDK.getRawDataController createRender:&renderer];
    if (created != ZoomSDKError_Success || !renderer) {
        if (error) *error = created != ZoomSDKError_Success ? created : ZoomSDKError_Failed;
        return nil;
    }
    ZBStream *s = [ZBStream new];
    s->_key = [key copy];
    s->_targetID = targetID;
    s->_type = type;
    s->_resolution = resolution;
    s->_sink = [sink copy];
    s->_renderer = renderer;
    vImage_YpCbCrPixelRange range = {16, 128, 235, 240, 235, 16, 240, 16};
    vImageConvert_YpCbCrToARGB_GenerateConversion(kvImage_YpCbCrToARGBMatrix_ITU_R_709_2, &range, &s->_conversion,
        kvImage420Yp8_Cb8_Cr8, kvImageARGB8888, kvImageNoFlags);
    renderer.delegate = s;
    [renderer setResolution:type == ZoomSDKRawDataType_Share ? ZoomSDKResolution_1080P : SDKResolution(resolution)];
    ZoomSDKError subscribed = [renderer subscribe:targetID rawDataType:type];
    if (subscribed != ZoomSDKError_Success) {
        renderer.delegate = nil;
        [ZoomSDK.sharedSDK.getRawDataController destroyRender:renderer];
        if (error) *error = subscribed;
        return nil;
    }
    s->_lastActivity = CACurrentMediaTime();
    return s;
}

- (ZoomSDKError)setResolution:(int)resolution {
    if (resolution == _resolution || _type == ZoomSDKRawDataType_Share) return ZoomSDKError_Success;
    if (!_renderer) return ZoomSDKError_Uninit;
    ZoomSDKError e = [_renderer setResolution:SDKResolution(resolution)];
    if (e == ZoomSDKError_Success) _resolution = resolution;
    return e;
}

- (void)resubscribe {
    [_renderer unSubscribe];
    [_renderer subscribe:_targetID rawDataType:_type];
    _lastActivity = CACurrentMediaTime();
}

- (void)destroy {
    _sink = nil;
    if (!_renderer) return;
    _renderer.delegate = nil;
    [_renderer unSubscribe];
    [ZoomSDK.sharedSDK.getRawDataController destroyRender:_renderer];
    _renderer = nil;
}

- (void)onSubscribedUserDataOn {}
- (void)onSubscribedUserDataOff {}
- (void)onRendererBeDestroyed { _renderer = nil; }

/// Zoom dặn không làm việc nặng ở đây: chỉ đổi màu vào IOSurface (vImage, vài trăm micro giây ở 720p) rồi báo.
- (void)onRawDataReceived:(ZoomSDKYUVRawDataI420 *)data {
    ZBFrameSink sink = _sink;
    if (!data || !sink) return;
    int w = (int)data.getStreamWidth, h = (int)data.getStreamHeight;
    const uint8_t *y = (const uint8_t *)data.getYBuffer, *u = (const uint8_t *)data.getUBuffer,
                  *v = (const uint8_t *)data.getVBuffer;
    // Khung cỡ lạ (0, lẻ, quá lớn) hoặc thiếu mặt phẳng: bỏ, không sập.
    if (!y || !u || !v || w < 2 || h < 2 || w > 4096 || h > 4096) return;
    w &= ~1;
    h &= ~1;
    NSArray<IOSurface *> *announce = nil;
    if (!_pool || w != _poolWidth || h != _poolHeight) {
        NSMutableArray<IOSurface *> *pool = [NSMutableArray arrayWithCapacity:kPoolSize];
        for (NSInteger i = 0; i < kPoolSize; i++) {
            IOSurface *surface = [[IOSurface alloc] initWithProperties:@{
                IOSurfacePropertyKeyWidth: @(w),
                IOSurfacePropertyKeyHeight: @(h),
                IOSurfacePropertyKeyBytesPerElement: @4,
                IOSurfacePropertyKeyPixelFormat: @((uint32_t)'BGRA'),
            }];
            if (!surface) return;
            [pool addObject:surface];
        }
        _pool = pool;
        _poolWidth = w;
        _poolHeight = h;
        _next = 0;
        announce = pool;
    }
    NSInteger index = _next;
    _next = (_next + 1) % kPoolSize;
    IOSurface *surface = _pool[index];
    [surface lockWithOptions:0 seed:NULL];
    vImage_Buffer yb = {(void *)y, (vImagePixelCount)h, (vImagePixelCount)w, (size_t)w};
    vImage_Buffer ub = {(void *)u, (vImagePixelCount)h / 2, (vImagePixelCount)w / 2, (size_t)w / 2};
    vImage_Buffer vb = {(void *)v, (vImagePixelCount)h / 2, (vImagePixelCount)w / 2, (size_t)w / 2};
    vImage_Buffer out = {surface.baseAddress, (vImagePixelCount)h, (vImagePixelCount)w, (size_t)surface.bytesPerRow};
    // ARGB -> BGRA trong bộ nhớ: đảo thứ tự 4 kênh, alpha 255.
    const uint8_t permute[4] = {3, 2, 1, 0};
    vImage_Error err = vImageConvert_420Yp8_Cb8_Cr8ToARGB8888(&yb, &ub, &vb, &out, &_conversion, permute, 255,
                                                              kvImageNoFlags);
    [surface unlockWithOptions:0 seed:NULL];
    if (err != kvImageNoError) return;
    _lastActivity = CACurrentMediaTime();
    sink(_key, index, announce);
}

@end
