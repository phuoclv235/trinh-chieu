// Bản thử Zoom Meeting SDK (TZ.5). Phần hỗ trợ không phụ thuộc SDK: nhật ký, khoá, JWT, số đo.
// Không đi vào ứng dụng TrinhChieu.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// In một dòng có giờ ra stdout (không bao giờ in khoá hay mã JWT).
void PLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

/// Đọc khoá trong Keychain: dịch vụ `trinhchieu-probe`, tài khoản `zoom-client-id`, `zoom-client-secret`.
NSString *_Nullable PKeychainRead(NSString *account);

/// JWT HS256 cho Meeting SDK, hạn 2 giờ.
NSString *PMakeJWT(NSString *clientID, NSString *clientSecret);

/// Giờ tường tính bằng mili giây (dùng chung giữa các tiến trình trên một máy để đo trễ).
uint64_t PNowMs(void);

/// CPU (%) từ lần gọi trước và bộ nhớ thật (MB) của tiến trình.
void PProcessUsage(double *cpuPercent, double *footprintMB);

/// Bộ đếm theo từng luồng, an toàn với nhiều luồng gọi lại của SDK.
@interface PStats : NSObject
+ (instancetype)shared;
- (void)frame:(NSString *)key width:(int)width height:(int)height;
- (void)latency:(NSString *)key ms:(double)ms;
- (void)audio:(NSString *)key bytes:(unsigned)bytes sampleRate:(unsigned)rate channels:(unsigned)channels rms:(double)rms;
/// Ghi một dòng tóm tắt ra stdout và các dòng CSV, rồi đặt lại bộ đếm.
- (void)flushWithLabel:(NSString *)label;
@end

NS_ASSUME_NONNULL_END
