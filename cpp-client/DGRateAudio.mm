#import "DGRateAudio.h"
#import "DGVideoFrames.h"
#import <QuartzCore/QuartzCore.h>
#include <cmath>

// The player owns audio and video for the entire hold. Only the forward buffer
// and the rate change, so the output gain and the selected track stay stable.
@implementation DGRateAudio {
    __weak AVPlayer *_player;
    __weak AVPlayerItem *_item;
    NSTimer *_monitor;
    dispatch_block_t _onStall;
    NSTimeInterval _previousBuffer;
    CFTimeInterval _advancedAt,_frameAt;
    double _position;
    CMTime _frameTime;
    BOOL _stopped;
}
- (instancetype)initWithPlayer:(AVPlayer *)player {
    AVPlayerItem *item=player.currentItem;
    if(!item||player.externalPlaybackActive)return nil;
    if((self=[super init])){
        _player=player;
        _item=item;
        _previousBuffer=item.preferredForwardBufferDuration;
        if(_previousBuffer>0&&_previousBuffer<14)item.preferredForwardBufferDuration=14;
        __weak DGRateAudio *weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if(!weak.engaged)[weak stop];
        });
    }
    return self;
}
- (BOOL)validForPlayer:(AVPlayer *)player {
    return !_stopped&&_player==player&&_item&&_item==player.currentItem;
}
- (void)monitorWithRecovery:(dispatch_block_t)recovery {
    if(_stopped)return;
    _engaged=YES;
    _onStall=[recovery copy];
    _position=CMTimeGetSeconds(_player.currentTime);
    _advancedAt=_frameAt=CACurrentMediaTime();
    _frameTime=kCMTimeInvalid;
    if(_monitor)return;
    __weak DGRateAudio *weak=self;
    _monitor=[NSTimer timerWithTimeInterval:.16 repeats:YES block:^(NSTimer *timer){
        DGRateAudio *session=weak;
        if(!session){[timer invalidate];return;}
        [session checkProgress];
    }];
    [NSRunLoop.mainRunLoop addTimer:_monitor forMode:NSRunLoopCommonModes];
}
- (void)checkProgress {
    AVPlayer *player=_player;
    AVPlayerItem *item=_item;
    if(![self validForPlayer:player]||player.externalPlaybackActive){[self stop];return;}
    const double now=CACurrentMediaTime();
    const double position=CMTimeGetSeconds(player.currentTime);
    const double duration=CMTimeGetSeconds(item.duration);
    if(std::isfinite(duration)&&position>=duration-.12)return;
    if(std::isfinite(position)&&(!std::isfinite(_position)||fabs(position-_position)>.02)){
        _position=position;
        _advancedAt=now;
    }

    // A video decoder can stop presenting frames even while its clock advances.
    CMTime frame=kCMTimeInvalid;
    CVPixelBufferRef pixel=DGCopyVideoFrame(item,now,&frame);
    if(pixel)CVPixelBufferRelease(pixel);
    if(CMTIME_IS_NUMERIC(frame)&&(!CMTIME_IS_NUMERIC(_frameTime)||CMTimeCompare(frame,_frameTime)!=0)){
        _frameTime=frame;
        _frameAt=now;
    }
    const BOOL frozen=CMTIME_IS_NUMERIC(_frameTime)&&now-_frameAt>.72;
    if(now-_advancedAt<.46&&!frozen)return;
    dispatch_block_t recover=_onStall;
    _advancedAt=_frameAt=now;
    if(recover)recover();
}
- (void)stop {
    if(_stopped)return;
    _stopped=YES;
    _engaged=NO;
    [_monitor invalidate];
    _monitor=nil;
    _onStall=nil;
    AVPlayerItem *item=_item;
    if(_previousBuffer>0&&_previousBuffer<14&&item.preferredForwardBufferDuration==14)
        item.preferredForwardBufferDuration=_previousBuffer;
}
- (void)dealloc {[self stop];}
@end
