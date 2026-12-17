#pragma once
#import "DGVideoPlayer.h"

@interface DGHoldDiagnostics : NSObject
- (instancetype)initWithPlayer:(DGVideoPlayer *)player layer:(DGVideoLayer *)layer;
- (BOOL)active;
- (void)event:(NSString *)name detail:(NSString *)detail;
- (void)commandRate:(double)rate path:(NSString *)path;
- (void)commandReturned;
- (void)endGesture:(NSString *)reason;
- (void)finish:(NSString *)reason;
@end
