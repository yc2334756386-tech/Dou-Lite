#import "DGRateAudio.h"
#import "DGDiagnostics.h"
#import <AVFoundation/AVSampleBufferGenerator.h>
#import <AVFoundation/AVSampleCursor.h>
#import <QuartzCore/QuartzCore.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>

NSString *const DGEqualizerEnabledKey=@"douglass.equalizer.enabled";
NSString *const DGAudioEnhancementKey=@"douglass.equalizer.enhancement";
NSString *const DGEqualizerBassKey=@"douglass.equalizer.bass";
NSString *const DGEqualizerVoiceKey=@"douglass.equalizer.voice";
NSString *const DGEqualizerTrebleKey=@"douglass.equalizer.treble";
NSNotificationName const DGEqualizerPreferencesChanged=@"DGEqualizerPreferencesChanged";

namespace {
enum Band : NSUInteger { bass, voice, treble, lowMid, clarity, bandCount };
}

// Read compressed packets from the same asset the video uses. The cursor and
// converter are confined to a serial queue, including after a batch completes.
@interface DGRateStream : NSObject
- (instancetype)initWithAsset:(AVAsset *)asset track:(AVAssetTrack *)track time:(CMTime)time;
- (void)read:(void (^)(AVAudioPCMBuffer *,double,BOOL))completion;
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
- (void)read:(void (^)(AVAudioPCMBuffer *,double,BOOL))completion {
    dispatch_async(_queue,^{@autoreleasepool{
        if(self->_cancelled.load())return;
        if(self->_atEnd||(!self->_converter&&![self prepare])){
            const BOOL atEnd=self->_atEnd;
            dispatch_async(dispatch_get_main_queue(),^{completion(nil,0,atEnd);});return;
        }
        AVSampleBufferGeneratorBatch *batch=[self->_generator makeBatch];
        NSMutableArray *samples=[NSMutableArray arrayWithCapacity:28];
        const double start=CMTimeGetSeconds(self->_cursor.presentationTimeStamp);
        for(unsigned i=0;i<28;++i){
            if(self->_cancelled.load()){[batch cancel];return;}
            AVSampleBufferRequest *request=[[AVSampleBufferRequest alloc]initWithStartCursor:self->_cursor];
            request.direction=AVSampleBufferRequestDirectionNone;
            CMSampleBufferRef sample=[self->_generator createSampleBufferForRequest:request addingToBatch:batch error:nil];
            if(!sample){[batch cancel];dispatch_async(dispatch_get_main_queue(),^{completion(nil,0,NO);});return;}
            [samples addObject:CFBridgingRelease(sample)];
            if([self->_cursor stepInDecodeOrderByCount:1]==0){self->_atEnd=YES;break;}
        }
        if(!samples.count||!std::isfinite(start)){
            dispatch_async(dispatch_get_main_queue(),^{completion(nil,0,NO);});return;
        }
        [batch makeDataReadyWithCompletionHandler:^(NSError *error){
            dispatch_async(self->_queue,^{@autoreleasepool{
                if(self->_cancelled.load())return;
                AVAudioPCMBuffer *buffer=error?nil:[self convert:samples];
                const BOOL atEnd=self->_atEnd&&!error&&buffer!=nil;
                dispatch_async(dispatch_get_main_queue(),^{completion(buffer,start,atEnd);});
            }});
        }];
    }});
}
@end

static dispatch_queue_t DGRateEngineQueue() {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        queue=dispatch_queue_create("io.douglass.audio.engine",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    });
    return queue;
}

static void DGStopRateEngine(AVAudioEngine *engine,AVAudioPlayerNode *node) {
    if(!engine)return;
    dispatch_async(DGRateEngineQueue(),^{
        [node stop];
        [engine stop];
    });
}

@implementation DGRateAudio {
    __weak AVPlayer *_player;
    __weak AVPlayerItem *_item;
    DGRateStream *_stream;
    AVAudioEngine *_engine;
    AVAudioUnitTimePitch *_pitch;
    AVAudioUnitEQ *_equalizer;
    AVAudioPlayerNode *_node;
    NSTimer *_monitor;
    dispatch_block_t _prepared,_failed;
    BOOL _reading,_readToEnd,_ready,_stopped,_ownsOutput;
    NSUInteger _queued;
    double _anchor,_rateChangedAt,_emptySince,_preparedDuration,_outputLatency;
    float _requestedRate;
}
- (instancetype)initWithPlayer:(AVPlayer *)player
                      prepared:(dispatch_block_t)prepared
                        failed:(dispatch_block_t)failed {
    AVPlayerItem *item=player.currentItem;
    const CMTime time=player.currentTime;
    if(!item||player.muted||player.externalPlaybackActive||!CMTIME_IS_NUMERIC(time))return nil;
    AVAssetTrack *audio=nil;
    for(AVPlayerItemTrack *track in item.tracks){
        if(!track.enabled||![track.assetTrack.mediaType isEqualToString:AVMediaTypeAudio])continue;
        if(audio)return nil;
        audio=track.assetTrack;
    }
    if(!audio)return nil;
    if((self=[super init])){
        _player=player;
        _item=item;
        _prepared=[prepared copy];
        _failed=[failed copy];
        _stream=[[DGRateStream alloc]initWithAsset:item.asset track:audio time:time];
        [self refill];
        __weak DGRateAudio *weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            DGRateAudio *audio=weak;
            if(audio&&!audio.ready)[audio fail];
        });
    }
    return self;
}
- (BOOL)ready {return _ready&&!_stopped;}
- (BOOL)alignBuffer:(AVAudioPCMBuffer *)buffer time:(double)time {
    AVPlayer *player=_player;
    if(!player||player.currentItem!=_item)return NO;
    const double now=CMTimeGetSeconds(player.currentTime);
    const double rate=buffer.format.sampleRate;
    if(!std::isfinite(now)||now<time-.045||now-time>.4||!buffer.floatChannelData)return NO;
    const auto skip=(AVAudioFrameCount)std::max(0.,std::round((now-time)*rate));
    if(buffer.frameLength<=skip)return NO;
    const AVAudioFrameCount frames=buffer.frameLength-skip;
    if(skip){
        for(AVAudioChannelCount channel=0;channel<buffer.format.channelCount;++channel){
            float *data=buffer.floatChannelData[channel];
            std::memmove(data,data+skip,frames*sizeof(float));
        }
        buffer.frameLength=frames;
    }
    _anchor=time+skip/rate;
    return YES;
}
- (void)prepareEngineWithBuffer:(AVAudioPCMBuffer *)buffer atEnd:(BOOL)atEnd {
    __weak DGRateAudio *weak=self;
    dispatch_async(DGRateEngineQueue(),^{
        if(!weak)return;
        AVAudioEngine *engine=[AVAudioEngine new];
        AVAudioPlayerNode *node=[AVAudioPlayerNode new];
        AVAudioUnitTimePitch *pitch=[AVAudioUnitTimePitch new];
        AVAudioUnitEQ *equalizer=[[AVAudioUnitEQ alloc]initWithNumberOfBands:bandCount];
        equalizer.bypass=YES;
        NSArray<AVAudioUnitEQFilterParameters *> *bands=equalizer.bands;
        const double upperFrequency=buffer.format.sampleRate*.42;
        bands[bass].filterType=AVAudioUnitEQFilterTypeLowShelf;
        bands[bass].frequency=140;
        bands[voice].filterType=AVAudioUnitEQFilterTypeParametric;
        bands[voice].frequency=1800;
        bands[voice].bandwidth=1.6;
        bands[treble].filterType=AVAudioUnitEQFilterTypeHighShelf;
        bands[treble].frequency=(float)std::min(5200.,upperFrequency);
        bands[lowMid].filterType=AVAudioUnitEQFilterTypeParametric;
        bands[lowMid].frequency=280;
        bands[lowMid].bandwidth=1.4;
        bands[clarity].filterType=AVAudioUnitEQFilterTypeHighShelf;
        bands[clarity].frequency=(float)std::min(4400.,upperFrequency);
        pitch.pitch=0;
        [engine attachNode:node];
        [engine attachNode:pitch];
        [engine attachNode:equalizer];
        [engine connect:node to:pitch format:buffer.format];
        [engine connect:pitch to:equalizer format:buffer.format];
        [engine connect:equalizer to:engine.mainMixerNode format:buffer.format];
        engine.mainMixerNode.outputVolume=0;
        [engine prepare];
        const BOOL started=[engine startAndReturnError:nil];
        const double latency=started?engine.outputNode.presentationLatency:0;
        dispatch_async(dispatch_get_main_queue(),^{
            DGRateAudio *audio=weak;
            if(!audio||audio->_stopped||!started){
                DGStopRateEngine(engine,node);
                [audio fail];
                return;
            }
            audio->_engine=engine;
            audio->_node=node;
            audio->_pitch=pitch;
            audio->_equalizer=equalizer;
            audio->_outputLatency=latency;
            [NSNotificationCenter.defaultCenter addObserver:audio selector:@selector(updateEqualizer:)
                name:DGEqualizerPreferencesChanged object:nil];
            [audio updateEqualizer:nil];
            [audio enqueueBuffer:buffer atEnd:atEnd];
        });
    });
}
- (void)updateEqualizer:(NSNotification *)notification {
    NSUserDefaults *preferences=NSUserDefaults.standardUserDefaults;
    std::array<float,bandCount> gains{};
    if([preferences boolForKey:DGEqualizerEnabledKey]){
        NSArray<NSString *> *keys=@[DGEqualizerBassKey,DGEqualizerVoiceKey,DGEqualizerTrebleKey];
        for(NSUInteger index=0;index<keys.count;++index){
            const float saved=[preferences floatForKey:keys[index]];
            gains[index]=std::isfinite(saved)?std::clamp(saved,-6.f,6.f):0.f;
        }
    }
    id enhancement=[preferences objectForKey:DGAudioEnhancementKey];
    if(!enhancement||[enhancement boolValue]){
        gains[lowMid]=-1.5f;
        gains[clarity]=.8f;
    }
    NSArray<AVAudioUnitEQFilterParameters *> *bands=_equalizer.bands;
    float headroom=0;
    BOOL flat=YES;
    for(NSUInteger index=0;index<gains.size();++index){
        const float gain=gains[index];
        AVAudioUnitEQFilterParameters *band=bands[index];
        const BOOL bypass=gain==0;
        if(band.gain!=gain)band.gain=gain;
        if(band.bypass!=bypass)band.bypass=bypass;
        headroom+=std::max(0.f,gain);
        flat=flat&&bypass;
    }
    if(_equalizer.globalGain!=-headroom)_equalizer.globalGain=-headroom;
    if(_equalizer.bypass!=flat)_equalizer.bypass=flat;
}
- (void)fail {
    if(_stopped)return;
    dispatch_block_t callback=_failed;
    [self stop];
    if(callback)callback();
}
- (void)enqueueBuffer:(AVAudioPCMBuffer *)buffer atEnd:(BOOL)atEnd {
    _reading=NO;
    _readToEnd=atEnd;
    if(atEnd)_stream=nil;
    ++_queued;
    __weak DGRateAudio *weak=self;
    [_node scheduleBuffer:buffer completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack
        completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type){
            dispatch_async(dispatch_get_main_queue(),^{
                DGRateAudio *audio=weak;
                if(!audio||audio->_stopped)return;
                --audio->_queued;
                [audio refill];
            });
        }];
    if(!_ready){
        _preparedDuration+=buffer.frameLength/buffer.format.sampleRate;
        if(_preparedDuration>=.35||atEnd){
            _ready=YES;
            dispatch_block_t callback=_prepared;
            _prepared=nil;
            if(callback)callback();
        }
    }
    [self refill];
}
- (void)refill {
    // Keep a few seconds of decoded audio available for the highest speed tier.
    if(_stopped||_reading||_readToEnd||_queued>=6)return;
    _reading=YES;
    __weak DGRateAudio *weak=self;
    [_stream read:^(AVAudioPCMBuffer *buffer,double time,BOOL atEnd){
        DGRateAudio *audio=weak;
        if(!audio||audio->_stopped)return;
        if(!buffer){[audio fail];return;}
        if(audio->_engine){
            if(audio->_engine.running)[audio enqueueBuffer:buffer atEnd:atEnd];
            else [audio fail];
            return;
        }
        if([audio alignBuffer:buffer time:time])[audio prepareEngineWithBuffer:buffer atEnd:atEnd];
        else [audio fail];
    }];
}
- (void)checkPlayback {
    AVPlayer *player=_player;
    if(_stopped||!_ownsOutput)return;
    if(!player||player.currentItem!=_item||player.externalPlaybackActive||!_engine.running){
        [self fail];
        return;
    }
    if(player.timeControlStatus!=AVPlayerTimeControlStatusPlaying){
        if(_node.playing)[_node pause];
        _emptySince=0;
        return;
    }
    const double now=CACurrentMediaTime();
    if(!_queued){
        if(!_readToEnd){
            if(!_emptySince)_emptySince=now;
            else if(now-_emptySince>.20)[self fail];
        }
        return;
    }
    _emptySince=0;
    if(!_node.playing){
        _pitch.rate=_requestedRate;
        [_node play];
        _rateChangedAt=now;
        return;
    }
    if(now-_rateChangedAt<.20)return;
    AVAudioTime *render=_node.lastRenderTime;
    AVAudioTime *audio=render?[_node playerTimeForNodeTime:render]:nil;
    const double video=CMTimeGetSeconds(player.currentTime);
    if(!audio.sampleTimeValid||audio.sampleRate<=0||!std::isfinite(video))return;
    const double rendered=_anchor+audio.sampleTime/audio.sampleRate;
    const double audible=rendered-(_pitch.latency+_outputLatency)*_pitch.rate;
    const double drift=video-audible;
    // Use small clock corrections without resetting the audio graph.
    const double correction=std::abs(drift)>.035?std::clamp(drift*.55,-.06,.06):0.;
    const float adjusted=std::clamp(float(_requestedRate*(1.+correction)),.25f,4.f);
    if(std::abs(adjusted-_pitch.rate)>.004)_pitch.rate=adjusted;
}
- (void)playAtRate:(float)rate {
    AVPlayer *player=_player;
    if(!self.ready||!player||player.currentItem!=_item)return;
    const float target=std::clamp(rate,.25f,4.f);
    if(std::abs(_requestedRate-target)>.001){
        _requestedRate=target;
        _pitch.rate=target;
        _rateChangedAt=CACurrentMediaTime();
    }
    if(!_ownsOutput){
        player.muted=YES;
        _ownsOutput=YES;
        _engine.mainMixerNode.outputVolume=player.volume;
        __weak DGRateAudio *weak=self;
        _monitor=[NSTimer timerWithTimeInterval:.035 repeats:YES block:^(NSTimer *timer){
            DGRateAudio *audio=weak;
            if(!audio){[timer invalidate];return;}
            [audio checkPlayback];
        }];
        [NSRunLoop.mainRunLoop addTimer:_monitor forMode:NSRunLoopCommonModes];
        DGDiagnostic(@"playback.audio",@"path=independent");
    }
    [self checkPlayback];
}
- (void)stop {
    if(_stopped)return;
    _stopped=YES;
    [_stream cancel];
    [NSNotificationCenter.defaultCenter removeObserver:self name:DGEqualizerPreferencesChanged object:nil];
    [_monitor invalidate];
    _monitor=nil;
    _engine.mainMixerNode.outputVolume=0;
    DGStopRateEngine(_engine,_node);
    if(_ownsOutput)_player.muted=NO;
    _ownsOutput=NO;
    _prepared=nil;
    _failed=nil;
    _stream=nil;
    _node=nil;
    _pitch=nil;
    _equalizer=nil;
    _engine=nil;
}
- (void)dealloc {[self stop];}
@end
