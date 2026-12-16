#pragma once
#import <AVFoundation/AVFoundation.h>

// Native rate playback and stall monitoring run on the main thread.
@interface DGRateAudio : NSObject
@property(nonatomic,readonly) BOOL engaged;
- (instancetype)initWithPlayer:(AVPlayer *)player;
- (BOOL)validForPlayer:(AVPlayer *)player;
- (void)monitorWithRecovery:(dispatch_block_t)recovery;
- (void)stop;
@end
