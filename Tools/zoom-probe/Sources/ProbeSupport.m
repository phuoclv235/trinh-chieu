#import "ProbeSupport.h"
#import <CommonCrypto/CommonHMAC.h>
#import <Security/Security.h>
#import <mach/mach.h>
#import <os/lock.h>
#import <sys/resource.h>
#import <sys/time.h>

void PLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *text = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"HH:mm:ss.SSS";
    });
    NSString *line;
    @synchronized(formatter) {
        line = [NSString stringWithFormat:@"[%@] %@\n", [formatter stringFromDate:[NSDate date]], text];
    }
    fputs(line.UTF8String, stdout);
    fflush(stdout);
}

NSString *PKeychainRead(NSString *account) {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"trinhchieu-probe",
        (__bridge id)kSecAttrAccount: account,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess || !result) return nil;
    NSData *data = (__bridge_transfer NSData *)result;
    NSString *value = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return value.length ? value : nil;
}

static NSString *Base64URL(NSData *data) {
    NSString *s = [data base64EncodedStringWithOptions:0];
    s = [s stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    s = [s stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [s stringByReplacingOccurrencesOfString:@"=" withString:@""];
}

NSString *PMakeJWT(NSString *clientID, NSString *clientSecret) {
    long iat = (long)[NSDate date].timeIntervalSince1970 - 30;  // lùi 30 giây phòng lệch đồng hồ
    long exp = iat + 2 * 3600;
    NSDictionary *payload = @{
        @"appKey": clientID, @"sdkKey": clientID, @"role": @0, @"iat": @(iat), @"exp": @(exp), @"tokenExp": @(exp),
    };
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:NSJSONWritingSortedKeys error:nil];
    NSString *input = [NSString stringWithFormat:@"%@.%@",
        Base64URL([@"{\"alg\":\"HS256\",\"typ\":\"JWT\"}" dataUsingEncoding:NSUTF8StringEncoding]), Base64URL(body)];
    NSData *key = [clientSecret dataUsingEncoding:NSUTF8StringEncoding];
    NSData *msg = [input dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char mac[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, key.bytes, key.length, msg.bytes, msg.length, mac);
    return [NSString stringWithFormat:@"%@.%@", input, Base64URL([NSData dataWithBytes:mac length:sizeof mac])];
}

uint64_t PNowMs(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (uint64_t)tv.tv_sec * 1000 + (uint64_t)tv.tv_usec / 1000;
}

void PProcessUsage(double *cpuPercent, double *footprintMB) {
    static double lastCPU = 0, lastWall = 0;
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    double cpu = usage.ru_utime.tv_sec + usage.ru_utime.tv_usec / 1e6 + usage.ru_stime.tv_sec + usage.ru_stime.tv_usec / 1e6;
    double wall = PNowMs() / 1000.0;
    *cpuPercent = (lastWall > 0 && wall > lastWall) ? (cpu - lastCPU) / (wall - lastWall) * 100 : 0;
    lastCPU = cpu;
    lastWall = wall;
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    *footprintMB = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS
        ? info.phys_footprint / 1048576.0 : 0;
}

@interface PEntry : NSObject
@property int frames, width, height, latencyCount, audioChunks;
@property uint64_t lastArrival, maxGap;
@property double latencySum, latencyMax, rmsMax;
@property unsigned sampleRate, channels, audioBytes;
@end
@implementation PEntry
@end

@implementation PStats {
    os_unfair_lock _lock;
    NSMutableDictionary<NSString *, PEntry *> *_entries;
    FILE *_csv;
    uint64_t _lastFlush;
}

+ (instancetype)shared {
    static PStats *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [PStats new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _lock = OS_UNFAIR_LOCK_INIT;
        _entries = [NSMutableDictionary new];
        _lastFlush = PNowMs();
        NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"TrinhChieuDo/zoom-probe"];
        [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSDateFormatter *f = [NSDateFormatter new];
        f.dateFormat = @"yyyyMMdd-HHmmss";
        NSString *path = [dir stringByAppendingPathComponent:
            [NSString stringWithFormat:@"probe-%@-%d.csv", [f stringFromDate:[NSDate date]], getpid()]];
        _csv = fopen(path.fileSystemRepresentation, "w");
        if (_csv) fputs("time_ms,label,key,fps,width,height,max_gap_ms,latency_avg_ms,latency_max_ms,audio_rate,audio_ch,audio_kbps,audio_rms_max,cpu_pct,mem_mb\n", _csv);
        PLog(@"Số đo ghi vào %@", path);
    }
    return self;
}

- (PEntry *)entry:(NSString *)key {
    PEntry *e = _entries[key];
    if (!e) { e = [PEntry new]; _entries[key] = e; }
    return e;
}

- (void)frame:(NSString *)key width:(int)width height:(int)height {
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    os_unfair_lock_lock(&_lock);
    PEntry *e = [self entry:key];
    if (e.lastArrival) e.maxGap = MAX(e.maxGap, now - e.lastArrival);
    e.lastArrival = now;
    e.frames += 1;
    e.width = width;
    e.height = height;
    os_unfair_lock_unlock(&_lock);
}

- (void)latency:(NSString *)key ms:(double)ms {
    os_unfair_lock_lock(&_lock);
    PEntry *e = [self entry:key];
    e.latencyCount += 1;
    e.latencySum += ms;
    e.latencyMax = MAX(e.latencyMax, ms);
    os_unfair_lock_unlock(&_lock);
}

- (void)audio:(NSString *)key bytes:(unsigned)bytes sampleRate:(unsigned)rate channels:(unsigned)channels rms:(double)rms {
    os_unfair_lock_lock(&_lock);
    PEntry *e = [self entry:key];
    e.audioChunks += 1;
    e.audioBytes += bytes;
    e.sampleRate = rate;
    e.channels = channels;
    e.rmsMax = MAX(e.rmsMax, rms);
    os_unfair_lock_unlock(&_lock);
}

- (void)flushWithLabel:(NSString *)label {
    uint64_t now = PNowMs();
    double elapsed = MAX((now - _lastFlush) / 1000.0, 0.001);
    _lastFlush = now;
    double cpu, mem;
    PProcessUsage(&cpu, &mem);
    os_unfair_lock_lock(&_lock);
    NSArray *keys = [_entries.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *parts = [NSMutableArray new];
    int videoStreams = 0;
    double fpsSum = 0;
    for (NSString *key in keys) {
        PEntry *e = _entries[key];
        double fps = e.frames / elapsed;
        double lat = e.latencyCount ? e.latencySum / e.latencyCount : -1;
        double kbps = e.audioBytes * 8 / elapsed / 1000;
        if (_csv) fprintf(_csv, "%llu,%s,%s,%.1f,%d,%d,%.0f,%.0f,%.0f,%u,%u,%.0f,%.4f,%.0f,%.0f\n", now, label.UTF8String,
            key.UTF8String, fps, e.width, e.height, e.maxGap / 1e6, lat, e.latencyMax, e.sampleRate, e.channels, kbps,
            e.rmsMax, cpu, mem);
        if (e.width) {
            videoStreams += e.frames > 0;
            fpsSum += fps;
            [parts addObject:[NSString stringWithFormat:@"%@ %dx%d %.0ffps%@", key, e.width, e.height, fps,
                lat >= 0 ? [NSString stringWithFormat:@" trễ %.0fms", lat] : @""]];
        } else if (e.audioChunks) {
            [parts addObject:[NSString stringWithFormat:@"%@ %uHz×%u %.0fkbps rms %.3f", key, e.sampleRate, e.channels, kbps, e.rmsMax]];
        }
        e.frames = 0; e.maxGap = 0; e.latencyCount = 0; e.latencySum = 0; e.latencyMax = 0;
        e.audioChunks = 0; e.audioBytes = 0; e.rmsMax = 0;
    }
    os_unfair_lock_unlock(&_lock);
    if (_csv) fflush(_csv);
    PLog(@"[%@] CPU %.0f%% · RAM %.0f MB · %d luồng hình có khung · tổng %.0f khung/giây%@%@", label, cpu, mem, videoStreams,
        fpsSum, parts.count ? @"\n    " : @"", [parts componentsJoinedByString:@"\n    "]);
}

@end
