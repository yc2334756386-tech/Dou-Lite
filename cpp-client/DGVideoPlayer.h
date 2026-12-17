#pragma once
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@class DGVideoPlayer;

@interface DGVideoLayer : CALayer
@property(nonatomic,weak) DGVideoPlayer *player;
@property(nonatomic,readonly) BOOL readyForDisplay;
@property(nonatomic,copy) dispatch_block_t presentationSizeChanged;
@property(nonatomic,copy) NSString *videoGravity;
@property(nonatomic,readonly) CGRect videoRect;
- (void)setTransitionVideoRect:(CGRect)rect;
- (void)setVideoGravity:(NSString *)gravity animated:(BOOL)animated;
@end

// SGPlayer supplies decoded video. The display timebase remains continuous
// when the speed changes. SGPlayer also owns the audio output.
@interface DGVideoPlayer : NSObject
- (instancetype)initWithAsset:(AVURLAsset *)asset;
@property(nonatomic,readonly) AVURLAsset *asset;
@property(nonatomic,readonly) AVPlayerItemStatus status;
@property(nonatomic,readonly) AVPlayerTimeControlStatus timeControlStatus;
@property(nonatomic,readonly) CMTime currentTime,duration;
@property(nonatomic,readonly) CGSize presentationSize;
@property(nonatomic,readonly) double bufferedAhead;
@property(nonatomic,readonly) CMTimebaseRef timebase;
@property(nonatomic) float rate;
@property(nonatomic) BOOL muted;
@property(nonatomic,readonly) BOOL hasAudio;
@property(nonatomic,readonly) NSError *error;
- (void)playImmediatelyAtRate:(float)rate;
- (void)play;
- (void)pause;
- (void)prerollAtRate:(float)rate completionHandler:(void (^)(BOOL))completion;
- (void)cancelPendingPrerolls;
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))completion;
- (void)cancelPendingSeeks;
- (CVPixelBufferRef)copyVideoFrame CF_RETURNS_RETAINED;
- (void)close;
@end

extern NSNotificationName const DGVideoDidPlayToEnd;
