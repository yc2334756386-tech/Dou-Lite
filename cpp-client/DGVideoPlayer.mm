#import "DGVideoPlayer.h"
#import "DGCommon.h"
#import "DGAnimation.h"
#import "DGDiagnostics.h"
#import "SGPlayer.h"
#import "SGClock+Internal.h"
#import "SGPlayerItem+Internal.h"
#include <cmath>
#include <cstring>
extern "C" {
#include <libavutil/pixfmt.h>
}

NSNotificationName const DGVideoDidPlayToEnd=@"DGVideoDidPlayToEnd";

@interface SGPlayer (DGClockAccess)
- (SGClock *)clock;
@end

@interface DGVideoLayer ()
@property(nonatomic,readonly) AVSampleBufferDisplayLayer *sampleLayer;
@property(nonatomic,readwrite) BOOL readyForDisplay;
@end

@interface DGVideoPlayer ()
@property(nonatomic,weak) DGVideoLayer *displayLayer;
@property(nonatomic,readwrite) AVPlayerItemStatus status;
@property(nonatomic,readwrite) AVPlayerTimeControlStatus timeControlStatus;
- (void)presentCurrentFrame;
- (BOOL)useFrame:(SGVideoFrame *)frame;
@end

@implementation DGVideoLayer {
    __weak DGVideoPlayer *_player;
    AVSampleBufferDisplayLayer *_sampleLayer;
    CGRect _transitionVideoRect;
    CGRect _lastVideoLayout;
    NSString *_videoGravity;
}
- (instancetype)init {
    if((self=[super init])){
        _sampleLayer=[AVSampleBufferDisplayLayer layer];
        _transitionVideoRect=_lastVideoLayout=CGRectNull;
        self.videoGravity=AVLayerVideoGravityResizeAspect;
        [self addSublayer:_sampleLayer];
    }
    return self;
}
- (AVSampleBufferDisplayLayer *)sampleLayer {return _sampleLayer;}
- (void)layoutSublayers {
    [super layoutSublayers];
    const CGRect picture=self.videoRect;
    const BOOL hasGeometry=!CGRectIsEmpty(picture);
    const CGRect frame=hasGeometry?picture:self.bounds;
    NSString *gravity=hasGeometry?AVLayerVideoGravityResize:_videoGravity;
    if(CGRectEqualToRect(_lastVideoLayout,frame)&&[_sampleLayer.videoGravity isEqualToString:gravity])return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _sampleLayer.videoGravity=gravity;
    _sampleLayer.frame=frame;
    _lastVideoLayout=frame;
    [CATransaction commit];
}
- (NSString *)videoGravity {return _videoGravity;}
- (void)setVideoGravity:(NSString *)gravity {[self setVideoGravity:gravity animated:NO];}
- (void)setVideoGravity:(NSString *)gravity animated:(BOOL)animated {
    if([_videoGravity isEqualToString:gravity])return;
    const CALayer *visible=_sampleLayer.presentationLayer?:_sampleLayer;
    const CGRect previousBounds=visible.bounds;
    const CGPoint previousPosition=visible.position;
    [_sampleLayer removeAnimationForKey:@"video-gravity"];
    _videoGravity=gravity.copy;
    [self layoutSublayers];
    if(!animated||!CGRectIsNull(_transitionVideoRect)||CGRectIsEmpty(previousBounds)||
       CGRectEqualToRect(previousBounds,_sampleLayer.bounds))return;

    CABasicAnimation *size=[CABasicAnimation animationWithKeyPath:@"bounds"];
    size.fromValue=[NSValue valueWithCGRect:previousBounds];
    size.toValue=[NSValue valueWithCGRect:_sampleLayer.bounds];
    CABasicAnimation *position=[CABasicAnimation animationWithKeyPath:@"position"];
    position.fromValue=[NSValue valueWithCGPoint:previousPosition];
    position.toValue=[NSValue valueWithCGPoint:_sampleLayer.position];
    const NSTimeInterval duration=DGDuration(.24);
    size.duration=position.duration=duration;
    CAAnimationGroup *transition=[CAAnimationGroup animation];
    transition.animations=@[size,position];
    transition.duration=duration;
    transition.timingFunction=DGTiming();
    [_sampleLayer addAnimation:transition forKey:@"video-gravity"];
}
- (void)setTransitionVideoRect:(CGRect)rect {
    [_sampleLayer removeAnimationForKey:@"video-gravity"];
    _transitionVideoRect=rect;
    [self layoutSublayers];
}
- (CGRect)videoRect {
    if(!CGRectIsNull(_transitionVideoRect))return _transitionVideoRect;
    const CGSize size=_player.presentationSize;
    if(size.width<=0||size.height<=0)return CGRectZero;
    if([_videoGravity isEqualToString:AVLayerVideoGravityResizeAspect]){
        return AVMakeRectWithAspectRatioInsideRect(size,self.bounds);
    }
    const CGFloat scale=MAX(self.bounds.size.width/size.width,self.bounds.size.height/size.height);
    return CGRectMake(CGRectGetMidX(self.bounds)-size.width*scale/2,
                      CGRectGetMidY(self.bounds)-size.height*scale/2,size.width*scale,size.height*scale);
}
- (DGVideoPlayer *)player {return _player;}
- (void)setPlayer:(DGVideoPlayer *)player {
    if(_player==player)return;
    if(_player.displayLayer==self)_player.displayLayer=nil;
    _player=player;
    [_sampleLayer removeAnimationForKey:@"video-gravity"];
    [self layoutSublayers];
    self.readyForDisplay=NO;
    [_sampleLayer flushAndRemoveImage];
    _sampleLayer.controlTimebase=player.timebase;
    player.displayLayer=self;
    [player presentCurrentFrame];
}
@end


@implementation DGVideoPlayer {
    SGPlayer *_player;
    AVURLAsset *_asset;
    CMTimebaseRef _timebase;
    CMTime _frameTime,_seekPosition,_deferredSeekTime;
    CGSize _presentationSize;
    CVPixelBufferRef _frame;
    CVPixelBufferPoolRef _softwarePool;
    CMVideoFormatDescriptionRef _format;
    id _notification;
    void (^_preroll)(BOOL);
    void (^_seek)(BOOL);
    NSUInteger _seekRevision;
    BOOL _closed,_ended,_seekDemuxed,_seekFrameBeforeCallback;
    float _rate;
}
- (instancetype)initWithAsset:(AVURLAsset *)asset {
    if((self=[super init])){
        _asset=asset;
        _frameTime=_seekPosition=_deferredSeekTime=kCMTimeInvalid;
        CMTimebaseCreateWithSourceClock(kCFAllocatorDefault,CMClockGetHostTimeClock(),&_timebase);
        CMTimebaseSetTime(_timebase,kCMTimeZero);

        _player=[SGPlayer new];
        _player.pausesWhenEnteredBackgroundIfNoAudioTrack=NO;
        _player.minimumTimeInfoInterval=.1;
        _player.options.demuxer.options=@{@"user_agent":DGUserAgent(),@"referer":@"https://www.douyin.com/",
                                          @"reconnect":@1,@"rw_timeout":@(12*1000*1000)};
        _player.options.decoder.supportedPixelFormats=@[@(AV_PIX_FMT_NV12)];
        _player.videoRenderer.preferredFramesPerSecond=60;
        __weak DGVideoPlayer *weak=self;
        _player.videoRenderer.frameOutput=^(SGVideoFrame *frame){
            DGVideoPlayer *player=weak;
            if(!player||player->_closed)return;
            const BOOL earlySeekFrame=player->_seek&&!player->_seekDemuxed;
            if(earlySeekFrame&&fabs(CMTimeGetSeconds(CMTimeSubtract(frame.timeStamp,player->_seekPosition)))>.15)return;
            if(![player useFrame:frame])return;
            if(earlySeekFrame){player->_seekFrameBeforeCallback=YES;return;}
            [player presentCurrentFrame];
            [player finishPreroll:YES];
            [player finishSeek:YES];
        };
        _notification=[NSNotificationCenter.defaultCenter addObserverForName:SGPlayerDidChangeInfosNotification
            object:_player queue:nil usingBlock:^(NSNotification *notification){[weak updateStatus];}];
        if(!asset.URL||![_player replaceWithURL:asset.URL])self.status=AVPlayerItemStatusFailed;
    }
    return self;
}
- (AVURLAsset *)asset {return _asset;}
- (CMTimebaseRef)timebase {return _timebase;}
- (CMTime)currentTime {
    if(CMTIME_IS_NUMERIC(_seekPosition))return _seekPosition;
    if(_ended)return self.duration;
    CMTime time=_player?_player.clock.currentTime:kCMTimeZero;
    return CMTIME_IS_NUMERIC(time)?time:kCMTimeZero;
}
- (CMTime)duration {return _player?_player.timeInfo.duration:kCMTimeInvalid;}
- (CGSize)presentationSize {return _presentationSize;}
- (NSError *)error {return _player.error;}
- (BOOL)hasAudio {return [_player.currentItem isAvailable:SGMediaTypeAudio];}
- (void)setMuted:(BOOL)muted {_player.audioRenderer.volume=muted?0:1;}
- (BOOL)muted {return _player.audioRenderer.volume==0;}
- (float)rate {return _rate;}
- (double)bufferedAhead {
    const double seconds=CMTimeGetSeconds(_player.timeInfo.cached);
    return std::isfinite(seconds)?MAX(0.,seconds):0.;
}
- (CVPixelBufferRef)copyVideoFrame {return _frame?CVPixelBufferRetain(_frame):nullptr;}
- (void)updateStatus {
    if(_closed)return;
    const SGStateInfo state=[_player sstateInfo];
    if(state.player==SGPlayerStateFailed){
        self.timeControlStatus=AVPlayerTimeControlStatusPaused;
        self.status=AVPlayerItemStatusFailed;
        DGDiagnostic(@"playback.sgplayer.failed",[NSString stringWithFormat:@"code=%ld",(long)_player.error.code]);
        [self finishPreroll:NO];
        [self finishSeek:NO];
        return;
    }
    if(state.player==SGPlayerStateReady&&self.status!=AVPlayerItemStatusReadyToPlay){
        self.status=AVPlayerItemStatusReadyToPlay;
        if(CMTIME_IS_NUMERIC(_deferredSeekTime)){
            const CMTime time=_deferredSeekTime;
            void (^completion)(BOOL)=_seek;
            _seek=nil;
            _seekPosition=_deferredSeekTime=kCMTimeInvalid;
            [self seekToTime:time completionHandler:completion];
        }
    }
    AVPlayerTimeControlStatus activity=AVPlayerTimeControlStatusPaused;
    const BOOL finished=(state.playback&SGPlaybackStateFinished)!=0;
    if(_rate&&!finished){
        const BOOL waiting=state.player!=SGPlayerStateReady||(state.playback&SGPlaybackStateSeeking)||
                           state.loading==SGLoadingStateStalled;
        activity=waiting?AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate:AVPlayerTimeControlStatusPlaying;
    }
    if(self.timeControlStatus!=activity){
        self.timeControlStatus=activity;
        CMTimebaseSetRateAndAnchorTime(_timebase,activity==AVPlayerTimeControlStatusPlaying?_rate:0,
            self.currentTime,CMClockGetTime(CMClockGetHostTimeClock()));
    }
    if(finished&&!_ended&&!_seek&&!(state.playback&SGPlaybackStateSeeking)){
        _ended=YES;
        [NSNotificationCenter.defaultCenter postNotificationName:DGVideoDidPlayToEnd object:self];
    }
}
- (void)prerollAtRate:(float)rate completionHandler:(void (^)(BOOL))completion {
    [self finishPreroll:NO];
    if(_frame){if(completion)completion(YES);return;}
    _preroll=[completion copy];
}
- (void)finishPreroll:(BOOL)ready {
    void (^completion)(BOOL)=_preroll;
    _preroll=nil;
    if(completion)completion(ready);
}
- (void)cancelPendingPrerolls {[self finishPreroll:NO];}
- (void)playImmediatelyAtRate:(float)rate {self.rate=rate;}
- (void)setRate:(float)rate {
    if(_closed||(_rate==rate&&(rate==0||_player.wantsToPlay)))return;
    _rate=rate;
    if(rate>0){
        _player.rate=rate;
        if(!_player.wantsToPlay)[_player play];
        if(self.timeControlStatus==AVPlayerTimeControlStatusPlaying)CMTimebaseSetRate(_timebase,rate);
    }else{
        [_player pause];
    }
    [self updateStatus];
}
- (void)play {self.rate=1;}
- (void)pause {self.rate=0;}
- (void)seekToTime:(CMTime)time completionHandler:(void (^)(BOOL))completion {
    [self cancelPendingSeeks];
    if(CMTIME_IS_NUMERIC(time)&&!_closed&&self.status==AVPlayerItemStatusUnknown){
        _deferredSeekTime=time;
        _seekPosition=time;
        _seek=completion ?: ^(BOOL finished){};
        return;
    }
    if(!CMTIME_IS_NUMERIC(time)||self.status!=AVPlayerItemStatusReadyToPlay||![_player seekable]){
        if(completion)completion(NO);
        return;
    }
    _seek=completion ?: ^(BOOL finished){};
    _seekPosition=time;
    const BOOL rewindAfterEnd=_ended&&CMTimeCompare(time,kCMTimeZero)==0;
    _ended=NO;
    _seekFrameBeforeCallback=NO;
    _seekDemuxed=NO;
    const NSUInteger revision=++_seekRevision;
    __weak DGVideoPlayer *weak=self;
    const BOOL accepted=[_player seekToTime:time toleranceBefor:kCMTimeZero toleranceAfter:kCMTimeZero result:^(CMTime actual,NSError *error){
        DGVideoPlayer *player=weak;
        if(!player||revision!=player->_seekRevision||!player->_seek)return;
        if(error){[player finishSeek:NO];return;}
        player->_seekDemuxed=YES;
        player->_seekPosition=CMTIME_IS_NUMERIC(actual)?actual:time;
        [player.displayLayer.sampleLayer flush];
        if(player->_seekFrameBeforeCallback)[player presentCurrentFrame];
        if(rewindAfterEnd||player->_seekFrameBeforeCallback||![player->_player.currentItem isAvailable:SGMediaTypeVideo])
            [player finishSeek:YES];
    }];
    if(!accepted){[self finishSeek:NO];return;}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,11*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DGVideoPlayer *player=weak;
        if(player&&revision==player->_seekRevision)[player finishSeek:NO];
    });
}
- (void)finishSeek:(BOOL)finished {
    void (^completion)(BOOL)=_seek;
    if(!completion)return;
    _seek=nil;
    _seekPosition=_deferredSeekTime=kCMTimeInvalid;
    completion(finished);
}
- (void)cancelPendingSeeks {
    ++_seekRevision;
    [self finishSeek:NO];
}
- (void)presentCurrentFrame {
    DGVideoLayer *layer=self.displayLayer;
    if(!_frame||!layer)return;
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    AVSampleBufferDisplayLayer *display=layer.sampleLayer;
    if(display.status==AVQueuedSampleBufferRenderingStatusFailed)[display flush];
    if(!display.readyForMoreMediaData)return;
    CMSampleTimingInfo timing={kCMTimeInvalid,_frameTime,kCMTimeInvalid};
    CMSampleBufferRef sample=nullptr;
    if(CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault,_frame,_format,&timing,&sample)!=noErr)return;
    CFArrayRef attachments=CMSampleBufferGetSampleAttachmentsArray(sample,true);
    if(attachments&&CFArrayGetCount(attachments)){
        auto flags=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments,0);
        CFDictionarySetValue(flags,kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanTrue);
    }
    [display enqueueSampleBuffer:sample];
    CFRelease(sample);
    if(!layer.readyForDisplay)layer.readyForDisplay=YES;
}
- (BOOL)useFrame:(SGVideoFrame *)frame {
    CVPixelBufferRef pixel=frame.pixelBuffer;
    if(pixel){
        CVPixelBufferRetain(pixel);
    }else{
        const int width=frame.descriptor.width,height=frame.descriptor.height;
        if(frame.descriptor.format!=AV_PIX_FMT_NV12||width<=0||height<=0)return NO;
        if(!_softwarePool||!_frame||CVPixelBufferGetWidth(_frame)!=(size_t)width||CVPixelBufferGetHeight(_frame)!=(size_t)height){
            if(_softwarePool)CVPixelBufferPoolRelease(_softwarePool);
            _softwarePool=nullptr;
            NSDictionary *attributes=@{(__bridge NSString *)kCVPixelBufferWidthKey:@(width),(__bridge NSString *)kCVPixelBufferHeightKey:@(height),
                (__bridge NSString *)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                (__bridge NSString *)kCVPixelBufferIOSurfacePropertiesKey:@{}};
            CVPixelBufferPoolCreate(kCFAllocatorDefault,nullptr,(__bridge CFDictionaryRef)attributes,&_softwarePool);
        }
        if(!_softwarePool||CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault,_softwarePool,&pixel)!=kCVReturnSuccess)return NO;
        if(CVPixelBufferLockBaseAddress(pixel,0)!=kCVReturnSuccess){CVPixelBufferRelease(pixel);return NO;}
        for(size_t plane=0;plane<2;++plane){
            uint8_t *destination=(uint8_t *)CVPixelBufferGetBaseAddressOfPlane(pixel,plane);
            const size_t stride=CVPixelBufferGetBytesPerRowOfPlane(pixel,plane);
            const size_t bytes=MIN(stride,(size_t)std::abs(frame.linesize[plane]));
            for(size_t row=0;row<CVPixelBufferGetHeightOfPlane(pixel,plane);++row)
                std::memcpy(destination+row*stride,frame.data[plane]+(ptrdiff_t)row*frame.linesize[plane],bytes);
        }
        CVPixelBufferUnlockBaseAddress(pixel,0);
    }
    if(!_format||!CMVideoFormatDescriptionMatchesImageBuffer(_format,pixel)){
        if(_format)CFRelease(_format);
        _format=nullptr;
        if(CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault,pixel,&_format)!=noErr){
            CVPixelBufferRelease(pixel);
            return NO;
        }
    }
    if(_frame)CVPixelBufferRelease(_frame);
    _frame=pixel;
    const SGRational size=frame.descriptor.presentationSize;
    const CGSize presentation=CGSizeMake(size.num,size.den);
    if(!CGSizeEqualToSize(_presentationSize,presentation)){
        _presentationSize=presentation;
        DGVideoLayer *layer=self.displayLayer;
        if(layer.presentationSizeChanged)layer.presentationSizeChanged();
        [layer layoutSublayers];
    }
    _frameTime=frame.timeStamp;
    return YES;
}

- (void)close {
    if(_closed)return;
    [self pause];
    _closed=YES;
    [self finishPreroll:NO];
    [self cancelPendingSeeks];
    self.displayLayer.player=nil;
    [NSNotificationCenter.defaultCenter removeObserver:_notification];
    _notification=nil;
    _player.videoRenderer.frameOutput=nil;
    SGPlayer *player=_player;
    _player=nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{[player replaceWithPlayerItem:nil];});
    [_asset cancelLoading];
}
- (void)dealloc {
    if(_notification)[NSNotificationCenter.defaultCenter removeObserver:_notification];
    if(_frame)CVPixelBufferRelease(_frame);
    if(_format)CFRelease(_format);
    if(_softwarePool)CVPixelBufferPoolRelease(_softwarePool);
    if(_timebase)CFRelease(_timebase);
}
@end
