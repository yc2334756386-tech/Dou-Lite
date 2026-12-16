#pragma once
#import <AVFoundation/AVFoundation.h>

extern NSString *const DGEqualizerEnabledKey;
extern NSString *const DGAudioEnhancementKey;
extern NSString *const DGEqualizerBassKey;
extern NSString *const DGEqualizerVoiceKey;
extern NSString *const DGEqualizerTrebleKey;
extern NSNotificationName const DGEqualizerPreferencesChanged;

// One playback item uses the same audio engine at every rate. Calls are on main.
@interface DGRateAudio : NSObject
@property(nonatomic,readonly) BOOL ready;
- (instancetype)initWithPlayer:(AVPlayer *)player
                      prepared:(dispatch_block_t)prepared
                        failed:(dispatch_block_t)failed;
- (void)playAtRate:(float)rate;
- (void)stop;
@end
