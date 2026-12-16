#pragma once
#import <AVFoundation/AVFoundation.h>

// One foreground item owns the sound while it changes speed. All calls are on main.
@interface DGRateAudio : NSObject
@property(nonatomic,readonly) BOOL engaged;
- (instancetype)initWithPlayer:(AVPlayer *)player;
- (BOOL)applyRate:(float)rate;
- (void)stop;
@end
