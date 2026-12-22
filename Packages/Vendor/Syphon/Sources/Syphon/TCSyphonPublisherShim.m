// TrinhChieu (TX.1 PR 3): xem include/TCSyphonPublisherShim.h.

#import "TCSyphonPublisherShim.h"
#import "Syphon/SyphonMetalServer.h"

@implementation TCSyphonPublisherShim {
    SyphonMetalServer *_server;
}

+ (nullable instancetype)publisherWithName:(NSString *)name
                                    device:(id<MTLDevice>)device
                              errorMessage:(NSString *_Nullable *_Nullable)errorMessage {
    SyphonMetalServer *server = nil;
    @try {
        server = [[SyphonMetalServer alloc] initWithName:name device:device options:nil];
    } @catch (NSException *exception) {
        if (errorMessage) {
            *errorMessage = [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason ?: @""];
        }
        return nil;
    }
    if (server == nil) {
        if (errorMessage) {
            *errorMessage = @"SyphonMetalServer init trả nil";
        }
        return nil;
    }
    TCSyphonPublisherShim *shim = [[TCSyphonPublisherShim alloc] initWithServer:server];
    return shim;
}

- (instancetype)initWithServer:(SyphonMetalServer *)server {
    self = [super init];
    if (self) {
        _server = server;
    }
    return self;
}

- (BOOL)hasClients {
    SyphonMetalServer *server;
    @synchronized (self) {
        server = _server;
    }
    if (server == nil) {
        return NO;
    }
    @try {
        return server.hasClients;
    } @catch (NSException *exception) {
        return NO;
    }
}

- (BOOL)publishTexture:(id<MTLTexture>)texture onCommandBuffer:(id<MTLCommandBuffer>)commandBuffer {
    SyphonMetalServer *server;
    @synchronized (self) {
        server = _server;
    }
    if (server == nil) {
        return NO;
    }
    @try {
        NSRect region = NSMakeRect(0, 0, texture.width, texture.height);
        [server publishFrameTexture:texture onCommandBuffer:commandBuffer imageRegion:region flipped:NO];
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}

- (void)stop {
    SyphonMetalServer *server;
    @synchronized (self) {
        server = _server;
        _server = nil;
    }
    @try {
        [server stop];
    } @catch (NSException *exception) {
    }
}

- (void)dealloc {
    [self stop];
}

@end
