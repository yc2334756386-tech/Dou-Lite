#import "DGRateAudio.h"
#import "DGDiagnostics.h"
#import <AVFoundation/AVSampleBufferGenerator.h>
#import <AVFoundation/AVSampleCursor.h>
#import <QuartzCore/QuartzCore.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>

// Read compressed packets from the same asset the video uses. The cursor and
// converter are confined to a serial queue, including after a batch completes.
@interface DGRateStream : NSObject
- (instancetype)initWithAsset:(AVAsset *)asset track:(AVAssetTrack *)track time:(CMTime)time;
- (void)read:(void (^)(AVAudioPCMBuffer *,double))completion;
- (void)cancel;
@end

@implementation DGRateStream {
    AVAsset *_asset;
    AVAssetTrack *_track;
    CMTime _start;
    AVSampleCursor *_cursor;
    AVSampleBufferGenerator *_generator;
    AVAudioConverter *_converter;
    dispatch_queue_t _queue;
    BOOL _atEnd;
    std::atomic_bool _cancelled;
}
- (instancetype)initWithAsset:(AVAsset *)asset track:(AVAssetTrack *)track time:(CMTime)time {
    if((self=[super init])){
        _asset=asset;
        _track=track;
        _start=time;
        _cancelled.store(false);
        _queue=dispatch_queue_create("io.douglass.boost.audio",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    }
    return self;
}
- (BOOL)prepare {
    if(!_track.canProvideSampleCursors)return NO;
    _cursor=[_track makeSampleCursorWithPresentationTimeStamp:_start];
    if(!_cursor)return NO;
    CMFormatDescriptionRef description=[_cursor copyCurrentSampleFormatDescription];
    if(!description)return NO;
    const auto codec=CMFormatDescriptionGetMediaSubType(description);
    if(codec!=kAudioFormatMPEG4AAC&&codec!=kAudioFormatMPEG4AAC_HE&&codec!=kAudioFormatMPEG4AAC_HE_V2){
        CFRelease(description);return NO;
    }
    AVAudioFormat *input=[[AVAudioFormat alloc]initWithCMAudioFormatDescription:description];
    const AudioFormatListItem *rich=CMAudioFormatDescriptionGetRichestDecodableFormat(description);
    const double sampleRate=rich?rich->mASBD.mSampleRate:input.sampleRate;
    const AVAudioChannelCount channels=rich?rich->mASBD.mChannelsPerFrame:input.channelCount;
    CFRelease(description);
    if(!input||!std::isfinite(sampleRate)||sampleRate<8000||sampleRate>96000||channels<1||channels>2)return NO;
    AVAudioFormat *pcm=[[AVAudioFormat alloc]initStandardFormatWithSampleRate:sampleRate channels:channels];
    if(!pcm)return NO;
    _converter=[[AVAudioConverter alloc]initFromFormat:input toFormat:pcm];
    _generator=[[AVSampleBufferGenerator alloc]initWithAsset:_asset timebase:nullptr];
    return _converter&&_generator;
}
- (AVAudioPCMBuffer *)convert:(NSArray *)samples {
    // AVAudioConverter holds its internal lock while calling the input block.
    // Snapshot both formats here so the callback never re-enters the converter.
    AVAudioFormat *inputFormat=_converter.inputFormat;
    const BOOL atEnd=_atEnd;
    AVAudioPCMBuffer *pcm=[[AVAudioPCMBuffer alloc]initWithPCMFormat:_converter.outputFormat
                                                   frameCapacity:(AVAudioFrameCount)((samples.count+4)*2048)];
    if(!pcm)return nil;
    __block NSUInteger index=0;
    __block BOOL invalid=NO;
    AVAudioConverterOutputStatus result=[_converter convertToBuffer:pcm error:nil
        withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count,AVAudioConverterInputStatus *status){
        *status=AVAudioConverterInputStatus_NoDataNow;
        if(index==samples.count){
            if(atEnd)*status=AVAudioConverterInputStatus_EndOfStream;
            return nil;
        }
        CMSampleBufferRef sample=(__bridge CMSampleBufferRef)samples[index++];
        CMBlockBufferRef data=CMSampleBufferGetDataBuffer(sample);
        size_t bytes=data?CMBlockBufferGetDataLength(data):0;
        if(!bytes||bytes>65536||CMSampleBufferGetNumSamples(sample)!=1){invalid=YES;return nil;}
        AVAudioCompressedBuffer *packet=[[AVAudioCompressedBuffer alloc]initWithFormat:inputFormat
            packetCapacity:1 maximumPacketSize:bytes];
        if(!packet||CMBlockBufferCopyDataBytes(data,0,bytes,packet.data)!=noErr){invalid=YES;return nil;}
        packet.byteLength=(uint32_t)bytes;
        if(packet.packetDescriptions)packet.packetDescriptions[0]=AudioStreamPacketDescription{0,0,(uint32_t)bytes};
        packet.packetCount=1;
        *status=AVAudioConverterInputStatus_HaveData;
        return packet;
    }];
    if(invalid||result==AVAudioConverterOutputStatus_Error||!pcm.frameLength||index!=samples.count)return nil;
    return pcm;
}
- (void)cancel {_cancelled.store(true);}
- (void)read:(void (^)(AVAudioPCMBuffer *,double))completion {
    dispatch_async(_queue,^{@autoreleasepool{
        if(self->_cancelled.load())return;
        if(self->_atEnd||(!self->_converter&&![self prepare])){
            dispatch_async(dispatch_get_main_queue(),^{completion(nil,0);});return;
        }
        AVSampleBufferGeneratorBatch *batch=[self->_generator makeBatch];
        NSMutableArray *samples=[NSMutableArray arrayWithCapacity:28];
        const double start=CMTimeGetSeconds(self->_cursor.presentationTimeStamp);
        for(unsigned i=0;i<28;++i){
            if(self->_cancelled.load()){[batch cancel];return;}
            AVSampleBufferRequest *request=[[AVSampleBufferRequest alloc]initWithStartCursor:self->_cursor];
            request.direction=AVSampleBufferRequestDirectionNone;
            CMSampleBufferRef sample=[self->_generator createSampleBufferForRequest:request addingToBatch:batch error:nil];
            if(!sample){self->_atEnd=YES;break;}
            [samples addObject:CFBridgingRelease(sample)];
            if([self->_cursor stepInDecodeOrderByCount:1]==0){self->_atEnd=YES;break;}
        }
        if(!samples.count||!std::isfinite(start)){
            dispatch_async(dispatch_get_main_queue(),^{completion(nil,0);});return;
        }
        [batch makeDataReadyWithCompletionHandler:^(NSError *error){
            dispatch_async(self->_queue,^{@autoreleasepool{
                if(self->_cancelled.load())return;
                AVAudioPCMBuffer *buffer=error?nil:[self convert:samples];
                dispatch_async(dispatch_get_main_queue(),^{completion(buffer,start);});
            }});
        }];
    }});
}
@end

@implementation DGRateAudio {
    __weak AVPlayer *_player;
    __weak AVPlayerItem *_item;
    AVPlayerItemTrack *_audioTrack;
    DGRateStream *_stream;
    AVAudioEngine *_engine;
    AVAudioUnitTimePitch *_pitch;
    AVAudioPlayerNode *_node;
    NSTimer *_monitor;
    BOOL _reading,_stopped;
    NSUInteger _queued;
    double _anchor,_end,_lastAligned,_rateChangedAt,_outputLatency;
    float _pendingRate;
}
- (instancetype)initWithPlayer:(AVPlayer *)player {
    AVPlayerItem *item=player.currentItem;
    if(!item||player.muted||player.externalPlaybackActive||player.timeControlStatus!=AVPlayerTimeControlStatusPlaying)return nil;
    AVPlayerItemTrack *audio=nil;
    for(AVPlayerItemTrack *track in item.tracks){
        if(!track.enabled||![track.assetTrack.mediaType isEqualToString:AVMediaTypeAudio])continue;
        if(audio)return nil;
        audio=track;
    }
    if(!audio||!CMTIME_IS_NUMERIC(player.currentTime))return nil;
    if((self=[super init])){
        _player=player;
        _item=item;
        _audioTrack=audio;
        _stream=[[DGRateStream alloc]initWithAsset:item.asset track:audio.assetTrack time:player.currentTime];
        [self refill];
        __weak DGRateAudio *weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if(!weak.engaged)[weak stop];
        });
    }
    return self;
}
- (BOOL)startWithBuffer:(AVAudioPCMBuffer *)buffer time:(double)time {
    AVPlayer *player=_player;
    if(!player||player.currentItem!=_item||player.timeControlStatus!=AVPlayerTimeControlStatusPlaying)return NO;
    _engine=[AVAudioEngine new];
    _node=[AVAudioPlayerNode new];
    _pitch=[AVAudioUnitTimePitch new];
    _pitch.rate=player.rate;
    _pitch.pitch=0;
    [_engine attachNode:_node];
    [_engine attachNode:_pitch];
    [_engine connect:_node to:_pitch format:buffer.format];
    [_engine connect:_pitch to:_engine.mainMixerNode format:buffer.format];
    // Prewarm behind a closed output even if connecting the nodes reset their gains.
    _engine.mainMixerNode.outputVolume=0;
    [_engine prepare];
    if(![_engine startAndReturnError:nil])return NO;
    _outputLatency=_engine.outputNode.presentationLatency;
    const double now=CMTimeGetSeconds(player.currentTime);
    const double rate=buffer.format.sampleRate;
    if(!std::isfinite(now)||now<time-.08||now-time>.4)return NO;
    const auto skip=(AVAudioFrameCount)std::max(0.,std::round((now-time)*rate));
    if(buffer.frameLength<=skip+rate*.10||!buffer.floatChannelData)return NO;
    const AVAudioFrameCount frames=buffer.frameLength-skip;
    for(AVAudioChannelCount ch=0;ch<buffer.format.channelCount;++ch){
        float *data=buffer.floatChannelData[ch];
        std::memmove(data,data+skip,frames*sizeof(float));
    }
    buffer.frameLength=frames;
    _anchor=time+skip/rate;
    return YES;
}
- (void)refill {
    // Keep more decoded audio ahead of rapid switches, including the 4x tier.
    const NSUInteger capacity=_engaged?8:4;
    if(_stopped||_reading||!_stream||_queued>=capacity)return;
    _reading=YES;
    __weak DGRateAudio *weak=self;
    [_stream read:^(AVAudioPCMBuffer *buffer,double time){
        DGRateAudio *self=weak;
        if(!self||self->_stopped)return;
        self->_reading=NO;
        if(!buffer){self->_stream=nil;if(!self->_queued)[self stop];return;}
        const BOOL start=!self->_engine;
        if(start&&![self startWithBuffer:buffer time:time]){[self stop];return;}
        if(!self->_engine.running){[self stop];return;}
        self->_end=(start?self->_anchor:time)+buffer.frameLength/buffer.format.sampleRate;
        ++self->_queued;
        [self->_node scheduleBuffer:buffer completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack
            completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type){
             dispatch_async(dispatch_get_main_queue(),^{
              DGRateAudio *audio=weak;
              if(!audio||audio->_stopped)return;
              --audio->_queued;
              if(!audio->_queued)[audio stop];else [audio refill];
             });
        }];
        if(start)[self->_node play];
        [self refill];
    }];
}
- (double)playbackDrift {
    AVPlayer *player=_player;
    if(_stopped||!_engine.running||!_node.playing||!player||player.currentItem!=_item||
       player.externalPlaybackActive||player.timeControlStatus!=AVPlayerTimeControlStatusPlaying)return NAN;
    AVAudioTime *render=_node.lastRenderTime;
    AVAudioTime *audio=render?[_node playerTimeForNodeTime:render]:nil;
    if(!audio.sampleTimeValid||audio.sampleRate<=0)return NAN;
    const double video=CMTimeGetSeconds(player.currentTime);
    if(!std::isfinite(video)||video>=_end)return NAN;
    // Compare the picture to samples reaching the output, not the converter's
    // read head. Output latency is in wall time, while the samples are media time.
    const double rendered=_anchor+audio.sampleTime/audio.sampleRate;
    const double audible=rendered-_pitch.latency-_outputLatency*_pitch.rate;
    return video-audible;
}
- (BOOL)aligned {
    return fabs([self playbackDrift])<.125;
}
- (void)checkPlayback {
    AVPlayer *player=_player;
    if(!_engaged){
        if(!player||player.currentItem!=_item||player.muted||player.externalPlaybackActive){[self stop];return;}
        if(fabs(player.rate-_pendingRate)<.01&&[self aligned])[self applyRate:_pendingRate];
        return;
    }
    if(!player||player.currentItem!=_item||!player.muted||player.externalPlaybackActive||
       !_engine.running||!_node.playing){
        [self stop];
        return;
    }
    const double now=CACurrentMediaTime();
    // A real pause, seek or item switch stops this session at the source.
    // Let the timebase and time-pitch processor settle after each rate change.
    if(now-_rateChangedAt<.18)return;
    const double drift=[self playbackDrift];
    if(!std::isfinite(drift)||fabs(drift)>.35){
        if(now-_lastAligned>.32)[self stop];
        return;
    }
    _lastAligned=now;
    const double correction=fabs(drift)>.035?std::clamp(drift*.5,-.03,.03):0.;
    const float adjusted=std::clamp(float(_pendingRate*(1.+correction)),.25f,4.f);
    if(fabs(adjusted-_pitch.rate)>.004)_pitch.rate=adjusted;
}
- (BOOL)applyRate:(float)rate {
    if(_stopped)return NO;
    const float target=std::clamp(rate,.25f,4.f);
    if(fabs(_pendingRate-target)>.001){
        _pendingRate=target;
        _rateChangedAt=CACurrentMediaTime();
    }
    if(!_engaged){
        if(!_monitor){
            __weak DGRateAudio *weak=self;
            _monitor=[NSTimer timerWithTimeInterval:.06 repeats:YES block:^(NSTimer *timer){
                DGRateAudio *audio=weak;
                if(!audio){[timer invalidate];return;}
                [audio checkPlayback];
            }];
            [NSRunLoop.mainRunLoop addTimer:_monitor forMode:NSRunLoopCommonModes];
        }
        // Native sound continues until the warmed output catches the current tier.
        if(![self aligned]){
            _pitch.rate=target;
            return NO;
        }
        AVPlayer *player=_player;
        if(!player||!_audioTrack.enabled||player.muted){[self stop];return NO;}
        // An item can replace its audio track during a rate change. Mute the
        // player itself before opening the independent engine's output.
        player.muted=YES;
        if(!player.muted){[self stop];return NO;}
        _engaged=YES;
        _lastAligned=CACurrentMediaTime();
        _audioTrack.enabled=NO;
        _engine.mainMixerNode.outputVolume=player.volume;
        [self refill];
        DGDiagnostic(@"playback.boost.audio",@"path=independent");
    }
    if(fabs(_pitch.rate-target)>.001)_pitch.rate=target;
    return YES;
}
- (void)stop {
    if(_stopped)return;
    _stopped=YES;
    [_stream cancel];
    [_monitor invalidate];_monitor=nil;
    _engine.mainMixerNode.outputVolume=0;
    [_node stop];
    [_engine stop];
    if(_engaged){
        _engaged=NO;
        _audioTrack.enabled=YES;
        _player.muted=NO;
    }
    _stream=nil;_audioTrack=nil;
    _node=nil;_pitch=nil;_engine=nil;
}
- (void)dealloc {[self stop];}
@end
