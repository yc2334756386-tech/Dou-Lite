#pragma once
#import <AVFoundation/AVFoundation.h>

// One playback item uses the same audio engine at every rate. Calls are on main.
@interface DGRateAudio : NSObject
@property(nonatomic,readonly) BOOL ready;
- (instancetype)initWithPlayer:(AVPlayer *)player
                      prepared:(dispatch_block_t)prepared
                        failed:(dispatch_block_t)failed;
- (void)setPreparedHandler:(dispatch_block_t)prepared failureHandler:(dispatch_block_t)failed;
- (BOOL)isUsableAtCurrentPosition;
- (void)expirePreparation;
- (void)playAtRate:(float)rate;
- (void)stop;
@end
