#import "DGMedia.h"
#import "DGFeedCache.h"
#import "DGDiagnostics.h"
#import "DGHoldDiagnostics.h"
#import "DGVideoPlayer.h"
#import "DGPlaybackResume.h"
#import "DGPreferences.h"
#import "DGAnimation.h"
#import "DGPhotoNavigator.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "DGAmbient.h"
#import "DGTimeline.h"
#import "DGDanmaku.h"
#import "DGImageMotion.h"
#import "DGAppNews.h"
#include "InteractionState.hpp"
#include "PlaybackPolicy.hpp"
#include "PlaybackResources.hpp"
#include "PlayerCore.hpp"
#include "DanmakuTimeline.hpp"
#include "ContrastMap.hpp"
#import <QuartzCore/QuartzCore.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
static void DGFreezeLayer(CALayer *layer,BOOL freeze){
 if(freeze){if(layer.speed==0)return;CFTimeInterval time=[layer convertTime:CACurrentMediaTime() fromLayer:nil];layer.speed=0;layer.timeOffset=time;}
 else if(layer.speed==0){CFTimeInterval time=layer.timeOffset;layer.speed=1;layer.timeOffset=0;layer.beginTime=0;layer.beginTime=[layer convertTime:CACurrentMediaTime() fromLayer:nil]-time;}
}
static void DGSetLayerPlaybackRate(CALayer *layer,double rate){
 if(!std::isfinite(rate)||rate<0||fabs(layer.speed-rate)<.001)return;
 CFTimeInterval now=CACurrentMediaTime(),local=[layer convertTime:now fromLayer:nil];
 CFTimeInterval parent=layer.superlayer?[layer.superlayer convertTime:now fromLayer:nil]:now;
 layer.speed=rate;layer.timeOffset=local;layer.beginTime=parent;
}
static BOOL DGPrewarmAllowed=NO;
@interface DGPrepared:NSObject {
@public
 std::shared_ptr<douglass::PreparedPlaybackState> lifecycle;
}
@property(nonatomic,strong) DGVideoPlayer *player;
@property(nonatomic,readonly) NSUInteger leases;
@property(nonatomic,readonly) BOOL warming,warmed,retired;
@property(nonatomic) BOOL needsBeginning;
@property(nonatomic) uint64_t resourceID;
@property(nonatomic) CFTimeInterval createdAt;
@property(nonatomic,copy) NSString *sourceKind,*workIdentifier;
@property(nonatomic) BOOL live;
- (instancetype)initWithURL:(NSString *)url;
- (void)warm;
- (void)requestWarm;
- (void)suspendWarm;
- (void)retire;
- (BOOL)acquireLease;
- (void)releaseLease;
- (void)dispose;
@end
@implementation DGPrepared {
 BOOL _observing,_disposed;
}
- (NSUInteger)leases{return lifecycle->leases();}
- (BOOL)warming{return lifecycle->warming();}
- (BOOL)warmed{return lifecycle->warmed();}
- (BOOL)retired{return lifecycle->retired();}
- (BOOL)needsBeginning{return lifecycle->rewindRequired();}
- (void)setNeedsBeginning:(BOOL)value{lifecycle->rewindRequired(value);}
- (instancetype)initWithURL:(NSString *)url {
 if((self=[super init])){
  lifecycle=std::make_shared<douglass::PreparedPlaybackState>();
  _createdAt=CACurrentMediaTime();NSURL *address=[NSURL URLWithString:url];_sourceKind=address.fileURL?@"local":([address.path containsString:@"/aweme/v1/play/"]?@"redirect":@"direct");
  _player=[[DGVideoPlayer alloc]initWithAsset:Asset(url)];
  [_player addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
  _observing=YES;
  DGDiagnostic(@"playback.pipeline.bound",[NSString stringWithFormat:@"ms=%.0f",(CACurrentMediaTime()-_createdAt)*1000]);
 }return self;
}
- (void)warm {
    if(!NSThread.isMainThread){__weak DGPrepared *weak=self;dispatch_async(dispatch_get_main_queue(),^{[weak warm];});return;}
    const auto ticket=lifecycle->beginWarm(DGPrewarmAllowed,
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive,
        _player.status==AVPlayerItemStatusReadyToPlay,_player.rate==0);
    if(!ticket)return;
    __weak DGPrepared *weak=self;const CFTimeInterval started=CACurrentMediaTime();
    const auto generation=*ticket;
    [_player prerollAtRate:1 completionHandler:^(BOOL ok){
     dispatch_async(dispatch_get_main_queue(),^{
      DGPrepared *prepared=weak;
      if(!prepared||!prepared->lifecycle->finishWarm(generation,ok))return;
      if(DGDiagnosticEnabled())DGDiagnostic(@"playback.preroll",[NSString stringWithFormat:@"ms=%.0f result=%d",
          (CACurrentMediaTime()-started)*1000,prepared.warmed]);
      if(prepared.warmed)[NSNotificationCenter.defaultCenter postNotificationName:@"DGPreparedVideoWarmed" object:prepared];
     });
    }];
}
- (void)requestWarm{lifecycle->requestWarm();[self warm];}
- (void)suspendWarm{if(lifecycle->suspendWarm())[_player cancelPendingPrerolls];}
- (BOOL)acquireLease {
 if(!lifecycle->acquire())return NO;
 [self suspendWarm];
 return YES;
}
- (void)releaseLease {
 switch(lifecycle->release()){
  case douglass::PreparedPlaybackState::Release::inUse:break;
  case douglass::PreparedPlaybackState::Release::idle:
   [_player pause];break;
  case douglass::PreparedPlaybackState::Release::dispose:[self dispose];break;
 }
}
- (void)dispose {
 if(_disposed)return;
 _disposed=YES;
 if(_observing){_observing=NO;[_player removeObserver:self forKeyPath:@"status"];}
 [_player close];_player=nil;
 DGDiagnostic(@"playback.resource.disposed",nil);
}
- (void)retire {
    const BOOL unleased=lifecycle->retire();
    [_player cancelPendingPrerolls];
    if(unleased)[self dispose];
}
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
 if(object==_player&&_player.status==AVPlayerItemStatusReadyToPlay)DGDiagnostic(@"playback.asset_ready",[NSString stringWithFormat:@"ms=%.0f source=%@",(CACurrentMediaTime()-_createdAt)*1000,_sourceKind]);
 if(object==_player)[self warm];
}
- (void)dealloc {
 if(_observing){[_player removeObserver:self forKeyPath:@"status"];}
 [_player close];
}
@end
static NSHashTable<DGFeedCell *> *MediaCells() {
    static NSHashTable<DGFeedCell *> *cells;
    static dispatch_once_t once;
    dispatch_once(&once,^{cells=[NSHashTable weakObjectsHashTable];});
    return cells;
}
@interface DGFeedCell (MediaCleanup)
- (void)discardInactiveMedia;
- (void)resetPlaybackForWork:(NSString *)identifier;
- (BOOL)keepsDisplayAwake;
@end
static void DGUpdateGalleryWake(){
 BOOL awake=NO;for(DGFeedCell *cell in MediaCells())if(cell.window&&[cell keepsDisplayAwake]){awake=YES;break;}
 if(UIApplication.sharedApplication.idleTimerDisabled!=awake)UIApplication.sharedApplication.idleTimerDisabled=awake;
}
static douglass::PlaybackResourcePool ResourcePolicy;
static NSMutableDictionary<NSNumber *,DGPrepared *> *PlayerResources(){
 static NSMutableDictionary *resources;
 static dispatch_once_t once;
 dispatch_once(&once,^{resources=[NSMutableDictionary dictionary];});
 return resources;
}
static void ReleaseResources(const std::vector<douglass::PlaybackResourcePool::ID> &identifiers){
 for(const auto identifier:identifiers){
  DGPrepared *prepared=PlayerResources()[@(identifier)];
  [prepared retire];
  [PlayerResources() removeObjectForKey:@(identifier)];
 }
}
static void TrackResource(DGPrepared *prepared,NSString *key,const Work &work){
 const auto admission=ResourcePolicy.insert(String(key),work.id,prepared->lifecycle);
 prepared.workIdentifier=Text(work.id);
 prepared.resourceID=admission.id;
 if(admission.id)PlayerResources()[@(admission.id)]=prepared;
 ReleaseResources(admission.retired);
}
static void TraceResources(){
 if(!DGDiagnosticEnabled())return;
 const auto counts=ResourcePolicy.counts();
 DGDiagnostic(@"playback.resources",[NSString stringWithFormat:@"retained=%lu leased=%lu warming=%lu warmed=%lu",
    (unsigned long)counts.total,(unsigned long)counts.leased,(unsigned long)counts.warming,(unsigned long)counts.ready]);
}
void DGSuspendPrerolls(void){
 DGPrewarmAllowed=NO;
 for(DGPrepared *prepared in PlayerResources().allValues){
  [prepared suspendWarm];

 }
}
void DGDeferPrerolls(void){DGPrewarmAllowed=NO;}
static NSString *PlayerURL(const Work &work){
 if(work.originalQualityRequested)return Text(work.play);
 NSString *identifier=Text(work.id);
 NSURL *file=DGListCacheLocalVideo(identifier,Text(work.play))?:DGCacheLocalVideo(identifier)?:DGPlaybackResumeLocalVideo(identifier);
 return file.absoluteString?:Text(work.play);
}
static NSString *PoolKey(const Work &work,NSString *url){return [NSString stringWithFormat:@"%@|%@",Text(work.id),url];}
static BOOL MatchesPreparation(DGPrepared *prepared){
 return prepared&&!prepared.retired&&prepared.player.status!=AVPlayerItemStatusFailed;
}
static DGPrepared *PreparedForWork(const Work &work,NSString *url,NSString *key){
 DGPrepared *prepared=PlayerResources()[@(ResourcePolicy.find(String(key)))];
 if(MatchesPreparation(prepared))return prepared;
 NSString *stream=Text(work.play);
 if([url isEqualToString:stream])return nil;
 // A disk download may finish after this URL was already prepared. Retain the
 // decoded stream instead of discarding its preroll to open the new local file.
 NSString *streamKey=PoolKey(work,stream);
 prepared=PlayerResources()[@(ResourcePolicy.find(String(streamKey)))];
 if(!MatchesPreparation(prepared))return nil;
 if(prepared.warmed)return prepared;
 if(!prepared.warming&&prepared.player.status!=AVPlayerItemStatusReadyToPlay)return nil;
 return DGListCacheLocalVideo(Text(work.id),stream)?nil:prepared;
}
static DGPrepared *Obtain(const Work &work,bool exclusive=false){
 if(work.play.empty())return nil;
 NSString *url=PlayerURL(work);
 NSString *key=PoolKey(work,url);
 DGPrepared *prepared=PreparedForWork(work,url,key);
 BOOL occupied=exclusive&&prepared.leases>0;
 if(occupied)prepared=nil;
 BOOL reused=prepared!=nil;
 if(!prepared){
  prepared=[[DGPrepared alloc]initWithURL:url];
  prepared.live=work.isLive;
  TrackResource(prepared,key,work);
  if(occupied)DGDiagnostic(@"playback.pool.isolated",@"reason=existing_reader_lease");
 }
 if(DGDiagnosticEnabled())DGDiagnostic(@"playback.prepare",[NSString stringWithFormat:@"reuse=%d source=%@ ready=%d warmed=%d pool=%lu",reused,prepared.sourceKind,prepared.player.status==AVPlayerItemStatusReadyToPlay,prepared.warmed,(unsigned long)ResourcePolicy.counts().total]);
 return prepared;
}
void DGWarmWorks(const std::vector<Work>&works,NSInteger index,BOOL listPlayback){
 if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive||index<0||index>=(NSInteger)works.size())return;
 if(NSProcessInfo.processInfo.lowPowerModeEnabled){
  DGDeferPrerolls();
  ReleaseResources(ResourcePolicy.trimIdle());
  return;
 }
 DGPrewarmAllowed=YES;
 std::vector<std::string> nearby;
 nearby.reserve(3);
 const NSInteger first=listPlayback?index:MAX(0,index-1);
 const NSInteger last=MIN((NSInteger)works.size()-1,index+(listPlayback?2:1));
 for(NSInteger row=first;row<=last;++row)nearby.push_back(works[row].id);
 ReleaseResources(ResourcePolicy.retainWindow(nearby));
 for(NSInteger row=index+1;row<=last;++row){
  const Work &work=works[row];
  if(work.photo()||(listPlayback&&work.isLive)||work.play.empty())continue;
  DGPrepared *prepared=Obtain(work);
  [prepared requestWarm];
  if(!prepared.warmed)break;
 }
 TraceResources();
}
void DGResetWorkPlayback(NSString *identifier) {
 if(!identifier.length)return;
 for(const auto resource:ResourcePolicy.forWork(String(identifier)))PlayerResources()[@(resource)].needsBeginning=YES;
 for(DGFeedCell *cell in MediaCells().allObjects)[cell resetPlaybackForWork:identifier];
}
void DGTrimPlayers(){
 DGSuspendPrerolls();
 for(DGFeedCell *cell in MediaCells().allObjects)[cell discardInactiveMedia];
 ReleaseResources(ResourcePolicy.trimIdle());
 TraceResources();
}
void DGClearPlayers(){
 DGSuspendPrerolls();
 ReleaseResources(ResourcePolicy.clear());
 TraceResources();
}
static constexpr NSTimeInterval DGHoldRecognitionDelay=.30;
static constexpr NSTimeInterval DGEdgeHoldRecognitionDelay=.18;

static NSString *TimeLabel(double value){if(!std::isfinite(value)||value<0)value=0;return [NSString stringWithFormat:@"%02ld:%02ld",(long)value/60,(long)value%60];}
static UIImage *DanmakuWriteIcon(){
 static UIImage *icon;
 static dispatch_once_t once;
 dispatch_once(&once,^{
  UIGraphicsImageRenderer *render=[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(19,19)];
  icon=[[render imageWithActions:^(UIGraphicsImageRendererContext *context){
   [UIColor.whiteColor setFill];
   [@"弹" drawAtPoint:CGPointMake(0,1) withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
   UIImage *pencil=[UIImage systemImageNamed:@"pencil" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:8 weight:UIImageSymbolWeightBold]];
   [[pencil imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal] drawInRect:CGRectMake(12,10,7,8)];
  }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
 });
 return icon;
}
static NSString *DanmakuReceiptKey(){
 return [@"douglass.danmaku.own." stringByAppendingString:DGCurrentFeedScope()?:@"anonymous"];
}
static char DanmakuEditorKey;
BOOL DGDanmakuInputKeepsPlayback(UIViewController *controller){
 return [objc_getAssociatedObject(controller,&DanmakuEditorKey) boolValue];
}
static NSCache<NSString *,NSArray<NSDictionary *> *> *SentDanmakuCache(){
 static NSCache *cache;
 static dispatch_once_t once;
 dispatch_once(&once,^{cache=[NSCache new];cache.countLimit=80;});
 return cache;
}
static NSString *SentDanmakuKey(NSString *work){
 return [NSString stringWithFormat:@"%@/%@",DanmakuReceiptKey(),work];
}
static BOOL DanmakuReceipt(NSString *identifier){
 return identifier.length&&[[NSUserDefaults.standardUserDefaults arrayForKey:DanmakuReceiptKey()] containsObject:identifier];
}
static void SaveDanmakuReceipt(NSString *identifier,BOOL own){
 if(!identifier.length)return;
 NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
 NSString *key=DanmakuReceiptKey();
 NSMutableArray *ids=[[prefs arrayForKey:key] mutableCopy]?:[NSMutableArray array];
 [ids removeObject:identifier];
 if(own)[ids addObject:identifier];
 if(ids.count>512)[ids removeObjectsInRange:NSMakeRange(0,ids.count-512)];
 [prefs setObject:ids forKey:key];
}
@interface DGFeedCell()<UIScrollViewDelegate,UIGestureRecognizerDelegate>
- (BOOL)openMoreFromCleanShortcut;
- (void)updateCleanShortcut;
- (douglass::PlayerObservation)playbackObservation;
- (void)finishHoldBoost:(NSString *)reason restoreRate:(BOOL)restoreRate;
- (void)applyHoldRate:(uint64_t)ticket requestedAt:(CFTimeInterval)requestedAt;
- (void)prepareBackgroundStill;
- (void)clearBackgroundStill;
- (void)applyVideoGravityAnimated:(BOOL)animated;
- (void)updatePlaybackClock;
- (void)playVideoAllowingPreviewLoop:(BOOL)previewLoop;
- (void)showDanmaku:(NSDictionary *)row lane:(NSUInteger)lane immediate:(BOOL)immediate;
@end
@implementation DGFeedCell {
 UIButton *_sendDanmakuButton;
 NSString *_danmakuDraft,*_danmakuDraftWork;
 NSString *_tappedOwnDanmaku;
 NSMutableSet<NSString *> *_deletedDanmaku;
 NSMutableSet<NSString *> *_emittedSentDanmaku;
 BOOL _replaySentDanmaku;
 BOOL _sendingDanmaku;
 DGAmbient *_ambient;UIPanGestureRecognizer *_railShield,*_moreShield;NSCache *_frameCache;
 UIActivityIndicatorView *_loadingSpinner;UILabel *_elapsed,*_totalTime;UIButton *_expandCaption;BOOL _captionExpanded;BOOL _backgroundSoundState;UITapGestureRecognizer *_danmakuTap;NSString *_tappedDanmaku;
 UILabel *_liveAuthorBadge,*_liveCaption,*_liveHostName;
 DGImage *_liveHostAvatar;
 UIButton *_liveAuthor,*_enterLive;
 CAShapeLayer *_liveAvatarRing,*_liveAvatarPulse;
 BOOL _authorBroadcasting;
 DGPhotoNavigator *_photoNavigator;Work _work;DGImage *_cover,*_avatar,*_musicAvatar;UIImageView *_photoBrowse;UIScrollView *_photos;NSMutableArray<DGImage*> *_images;
 UIView *_musicAvatarAnchor;
 UIPinchGestureRecognizer *_workPinch;
 UIPanGestureRecognizer *_workPan;
 BOOL _zoomActive,_pinching;
 CGFloat _workZoom;
 CGPoint _workZoomOffset,_pinchAnchor;
 UIView *_shade,*_captionDim,*_danmakuViewport;DGDanmakuOverlay *_danmaku;CAGradientLayer *_gradient;UILabel *_author,*_following,*_caption,*_metadata,*_photoCount,*_likeCount,*_commentCount,*_collectCount,*_pause,*_message,*_speedText,*_previewTime;
 long _shownElapsed,_shownDuration;
 UIVisualEffectView *_speedBadge;
 UIImpactFeedbackGenerator *_boostFeedback;
 std::optional<uint64_t> _pendingBoostCheck;
 BOOL _playbackQualityPending;
 UIVisualEffectView *_rail,*_moreGlass,*_photoGlass,*_previewGlass;UIButton *_avatarButton,*_likeButton,*_commentButton,*_collectButton,*_fillButton,*_moreButton,*_musicButton;UIImageView *_previewImage;UIView *_updateDot;
 UIVisualEffect *_playbackControlsEffect;
 UILongPressGestureRecognizer *_cleanShortcutHold,*_actionHold,*_edgeHold;
 UIAccessibilityCustomAction *_openMoreAccessibilityAction;
 DGVideoPlayer *_player;DGVideoPlayer *_musicPlayer;DGVideoLayer *_playerLayer;DGPrepared *_prepared;AVAssetImageGenerator *_generator,*_frameExport;id _loopToken,_musicLoopToken;NSTimer *_clock;DGTimeline *_slider;
 NSMutableArray<UIScrollView*> *_locked;BOOL _compact,_fill,_busy;NSInteger _photoIndex;NSUInteger _generation;NSArray<NSDictionary*> *_danmakuItems;
 BOOL _cleanScreen,_commentVideoDriven;CGFloat _pagingDepth;CGFloat _mediaHeight;BOOL _watchdogScheduled;NSUInteger _watchdogToken,_spinnerToken,_restartToken;BOOL _spinnerPending;
 douglass::PlayerCore _core;
 NSUInteger _galleryAudioWatch,_galleryAudioRequest;
 CFTimeInterval _clockTraceUntil,_clockTraceLast;
 douglass::DanmakuTimeline _danmakuTimeline;
 DGImageMotion *_galleryMotion,*_adjacentGalleryMotion;
 UIVisualEffectView *_galleryLiveGlass;
 UIButton *_galleryLive;
 NSInteger _motionPage,_galleryAutoMotionPage;
 DGHoldDiagnostics *_holdDiagnostics;
 CALayer *_backgroundStill;
 NSString *_pendingWorkID;
}
- (instancetype)initWithFrame:(CGRect)frame {
 if((self=[super initWithFrame:frame])){
 _workZoom=1;
 self.contentView.clipsToBounds=YES;
 _workPinch=[[UIPinchGestureRecognizer alloc]initWithTarget:self action:@selector(pinchWork:)];
 _workPinch.delegate=self;
 [self.contentView addGestureRecognizer:_workPinch];
 _workPan=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(panWork:)];
 _workPan.maximumNumberOfTouches=1;
 _workPan.delegate=self;
 _workPan.enabled=NO;
 [self.contentView addGestureRecognizer:_workPan];
 [MediaCells()addObject:self];
 self.contentView.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;self.contentView.backgroundColor=UIColor.blackColor;_loadingSpinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];_loadingSpinner.color=UIColor.whiteColor;_loadingSpinner.hidesWhenStopped=YES;_ambient=[DGAmbient new];[self.contentView addSubview:_ambient];_frameCache=[NSCache new];_frameCache.countLimit=20;_frameCache.totalCostLimit=3*1024*1024;_images=[NSMutableArray array];_locked=[NSMutableArray array];
 _cover=[DGImage new];_cover.contentMode=UIViewContentModeScaleAspectFit;_cover.clipsToBounds=YES;[self.contentView addSubview:_cover];_playerLayer=[DGVideoLayer layer];_playerLayer.videoGravity=AVLayerVideoGravityResizeAspect;_playerLayer.masksToBounds=YES;[self.contentView.layer addSublayer:_playerLayer];[_playerLayer addObserver:self forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionNew context:NULL];
 __weak DGFeedCell *geometryCell=self;
 _playerLayer.presentationSizeChanged=^{[geometryCell applyVideoGravityAnimated:NO];};
 _photos=[UIScrollView new];_photos.pagingEnabled=YES;_photos.panGestureRecognizer.maximumNumberOfTouches=1;_photos.scrollsToTop=NO;_photos.clipsToBounds=YES;_photos.directionalLockEnabled=YES;_photos.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;_photos.alwaysBounceVertical=NO;_photos.showsHorizontalScrollIndicator=NO;_photos.delegate=self;[self.contentView addSubview:_photos];_photoBrowse=[UIImageView new];_photoBrowse.contentMode=UIViewContentModeScaleAspectFit;_photoBrowse.clipsToBounds=YES;_photoBrowse.hidden=YES;[self.contentView addSubview:_photoBrowse];_photoNavigator=[DGPhotoNavigator new];__weak DGFeedCell *photoCell=self;_photoNavigator.onThumbnailReady=^(UIImage *image){DGFeedCell *cell=photoCell;if(cell&&cell->_photoNavigator.browsing&&cell->_photoIndex>=0&&cell->_photoIndex<(NSInteger)cell->_images.count&&!cell->_images[cell->_photoIndex].image)cell->_photoBrowse.image=image;};_photoNavigator.onSelect=^(NSInteger index){DGFeedCell *self=photoCell;if(!self)return;[UIView performWithoutAnimation:^{[self->_photos.layer removeAnimationForKey:@"bounds"];[self->_photos setContentOffset:CGPointMake(index*self->_photos.bounds.size.width,0) animated:NO];[self loadPhotos];}];if(self->_photoNavigator.browsing)[self refreshPhotoBrowse];};_photoNavigator.onBrowsingChanged=^(BOOL browsing){DGFeedCell *self=photoCell;if(!self)return;if(browsing)[self refreshPhotoBrowse];self->_photoBrowse.hidden=!browsing;self->_photos.hidden=browsing||!self->_work.photo();if(!browsing)self->_photoBrowse.image=nil;[self setNeedsLayout];DGAnimate(.18,^{[self layoutIfNeeded];},nil);};[self.contentView addSubview:_photoNavigator];
 _danmaku=[DGDanmakuOverlay new];__weak DGDanmakuOverlay *contrastOverlay=_danmaku;__weak DGAmbient *contrastAmbient=_ambient;_danmaku.samplingChanged=^(BOOL enabled){[contrastAmbient adaptive:enabled];};_ambient.contrastReady=^(UIImage *white,UIImage *black){[contrastOverlay whiteMask:white blackMask:black];};_danmaku.clipsToBounds=YES;_danmakuTap=[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(copyDanmaku:)];_danmakuTap.delegate=self;[_danmaku addGestureRecognizer:_danmakuTap];_danmakuViewport=[UIView new];
 _danmakuViewport.clipsToBounds=YES;
 [_danmakuViewport addSubview:_danmaku];
 _captionDim=[UIView new];
 _captionDim.userInteractionEnabled=NO;
 _captionDim.backgroundColor=UIColor.blackColor;
 _captionDim.alpha=0;
 _captionDim.frame=self.contentView.bounds;
 _captionDim.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 [self.contentView addSubview:_captionDim];
 [self.contentView addSubview:_danmakuViewport];_shade=[UIView new];_shade.userInteractionEnabled=NO;_gradient=[CAGradientLayer layer];_gradient.colors=@[(id)UIColor.clearColor.CGColor,(id)[UIColor colorWithWhite:0 alpha:.75].CGColor];[_shade.layer addSublayer:_gradient];[self.contentView addSubview:_shade];
 _author=Label(17,UIFontWeightSemibold);_author.userInteractionEnabled=NO;_following=Label(11,UIFontWeightMedium);_following.text=@"正在关注";_following.textColor=[UIColor colorWithWhite:1 alpha:.78];_following.hidden=YES;[self.contentView addSubview:_following];
 _caption=Label(14,UIFontWeightRegular);_caption.numberOfLines=3;_caption.userInteractionEnabled=YES;[_caption addGestureRecognizer:[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(copyCaption:)]];
 _expandCaption=[UIButton buttonWithType:UIButtonTypeSystem];_expandCaption.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];_expandCaption.tintColor=UIColor.whiteColor;[_expandCaption setTitle:@"展开 ﹀" forState:UIControlStateNormal];[_expandCaption addTarget:self action:@selector(expandCaption) forControlEvents:UIControlEventTouchUpInside];[self.contentView addSubview:_expandCaption];_elapsed=Label(10,UIFontWeightRegular);_totalTime=Label(10,UIFontWeightRegular);_totalTime.textAlignment=NSTextAlignmentRight;[self.contentView addSubview:_elapsed];[self.contentView addSubview:_totalTime];_metadata=Label(11,UIFontWeightRegular);_metadata.textColor=[UIColor colorWithWhite:1 alpha:.64];for(UIView *v in @[_author,_caption,_metadata])[self.contentView addSubview:v];
 _musicButton=[UIButton buttonWithType:UIButtonTypeSystem];_musicButton.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;_musicButton.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];_musicButton.tintColor=[UIColor colorWithWhite:1 alpha:.78];_musicButton.titleLabel.lineBreakMode=NSLineBreakByTruncatingTail;[_musicButton addTarget:self action:@selector(music) forControlEvents:UIControlEventTouchUpInside];[self.contentView addSubview:_musicButton];
 _musicAvatar=[DGImage new];_musicAvatar.maximumPixelSize=128;_musicAvatar.placeholderImage=[UIImage systemImageNamed:@"opticaldisc"];_musicAvatar.tintColor=[UIColor colorWithWhite:1 alpha:.75];_musicAvatar.contentMode=UIViewContentModeScaleAspectFill;_musicAvatar.layer.cornerRadius=11;_musicAvatar.clipsToBounds=YES;_musicAvatar.userInteractionEnabled=YES;[_musicAvatar addGestureRecognizer:[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(music)]];_musicAvatarAnchor=[UIView new];_musicAvatarAnchor.clipsToBounds=YES;[_musicAvatarAnchor addSubview:_musicAvatar];[self.contentView addSubview:_musicAvatarAnchor];
 _rail=Glass(27);[self.contentView addSubview:_rail];_avatarButton=[UIButton buttonWithType:UIButtonTypeCustom];[_avatarButton addTarget:self action:@selector(profile) forControlEvents:UIControlEventTouchUpInside];_avatar=[DGImage new];_avatar.contentMode=UIViewContentModeScaleAspectFill;_avatar.layer.cornerRadius=20;_avatar.clipsToBounds=YES;[_avatarButton addSubview:_avatar];[_rail.contentView addSubview:_avatarButton];
 _likeButton=Symbol(@"heart",self,@selector(like));_commentButton=Symbol(@"text.bubble",self,@selector(comments));_collectButton=Symbol(@"star",self,@selector(collect));_fillButton=Symbol(@"headphones",self,@selector(fill));_likeButton.accessibilityLabel=@"点赞";_commentButton.accessibilityLabel=@"评论";_collectButton.accessibilityLabel=@"收藏";_fillButton.accessibilityLabel=@"后台音频播放";
 UIImageSymbolConfiguration *railSymbols=[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];for(UIButton *button in @[_likeButton,_commentButton,_collectButton])[button setPreferredSymbolConfiguration:railSymbols forImageInState:UIControlStateNormal];_likeCount=Label(11,UIFontWeightMedium);_commentCount=Label(11,UIFontWeightMedium);_collectCount=Label(11,UIFontWeightMedium);for(UILabel *l in @[_likeCount,_commentCount,_collectCount])l.textAlignment=NSTextAlignmentCenter;for(UIView *v in @[_likeButton,_likeCount,_commentButton,_commentCount,_collectButton,_collectCount,_fillButton])[_rail.contentView addSubview:v];
 _moreGlass=Glass(25);_moreButton=Symbol(@"ellipsis",self,@selector(more));_moreButton.accessibilityLabel=@"更多选项";[_moreGlass.contentView addSubview:_moreButton];[self.contentView addSubview:_moreGlass];_photoGlass=Glass(16);_photoCount=Label(11,UIFontWeightMedium);_photoCount.textAlignment=NSTextAlignmentCenter;[_photoGlass.contentView addSubview:_photoCount];[self.contentView addSubview:_photoGlass];
 _sendDanmakuButton=[UIButton buttonWithType:UIButtonTypeSystem];
 [_sendDanmakuButton setImage:DanmakuWriteIcon() forState:UIControlStateNormal];
 [_sendDanmakuButton addTarget:self action:@selector(composeDanmaku) forControlEvents:UIControlEventTouchUpInside];
 _sendDanmakuButton.tintColor=UIColor.whiteColor;
 _sendDanmakuButton.accessibilityLabel=@"发弹幕";
 [self.contentView addSubview:_sendDanmakuButton];
 _liveCaption=Label(18,UIFontWeightSemibold);_liveCaption.textColor=UIColor.whiteColor;_liveCaption.numberOfLines=2;
 _liveCaption.layer.shadowColor=UIColor.blackColor.CGColor;_liveCaption.layer.shadowOpacity=.9;_liveCaption.layer.shadowRadius=4;
 _liveAuthor=[UIButton buttonWithType:UIButtonTypeSystem];_liveAuthor.tintColor=UIColor.whiteColor;
 _liveAuthor.accessibilityLabel=@"主播主页";
 _liveHostAvatar=[DGImage new];_liveHostAvatar.frame=CGRectMake(0,0,32,32);_liveHostAvatar.layer.cornerRadius=16;
 _liveHostAvatar.clipsToBounds=YES;_liveHostAvatar.contentMode=UIViewContentModeScaleAspectFill;_liveHostAvatar.userInteractionEnabled=NO;
 [_liveAuthor addSubview:_liveHostAvatar];
 [_liveAuthor addTarget:self action:@selector(profile) forControlEvents:UIControlEventTouchUpInside];
 _liveHostName=Label(14,UIFontWeightSemibold);_liveHostName.textColor=UIColor.whiteColor;
 _enterLive=[UIButton buttonWithType:UIButtonTypeSystem];
 UIButtonConfiguration *enterStyle=[UIButtonConfiguration filledButtonConfiguration];
 enterStyle.title=@"进入直播间";enterStyle.cornerStyle=UIButtonConfigurationCornerStyleCapsule;
 enterStyle.baseBackgroundColor=UIColor.systemPinkColor;enterStyle.baseForegroundColor=UIColor.whiteColor;
 _enterLive.configuration=enterStyle;
 [_enterLive addTarget:self action:@selector(openLiveRoom) forControlEvents:UIControlEventTouchUpInside];
 for(UIView *view in @[_liveCaption,_liveAuthor,_liveHostName,_enterLive]){view.hidden=YES;[self.contentView addSubview:view];}
 _liveAuthorBadge=Label(9,UIFontWeightBold);_liveAuthorBadge.text=@"直播中";_liveAuthorBadge.textColor=UIColor.whiteColor;
 _liveAuthorBadge.textAlignment=NSTextAlignmentCenter;_liveAuthorBadge.backgroundColor=UIColor.systemPinkColor;
 _liveAuthorBadge.layer.cornerRadius=4;_liveAuthorBadge.clipsToBounds=YES;_liveAuthorBadge.hidden=YES;
 _liveAvatarPulse=[CAShapeLayer layer];_liveAvatarRing=[CAShapeLayer layer];
 for(CAShapeLayer *ring in @[_liveAvatarPulse,_liveAvatarRing]){
  ring.fillColor=nil;ring.strokeColor=UIColor.systemPinkColor.CGColor;ring.lineWidth=2;ring.hidden=YES;
  [_avatarButton.layer addSublayer:ring];
 }
 [_avatarButton addSubview:_liveAuthorBadge];
 _cleanShortcutHold=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(holdCleanShortcut:)];
 _cleanShortcutHold.enabled=NO;
 _cleanShortcutHold.delegate=self;
 [_moreGlass addGestureRecognizer:_cleanShortcutHold];
 _updateDot=[[UIView alloc]initWithFrame:CGRectMake(37,6,8,8)];
 _updateDot.backgroundColor=UIColor.systemRedColor;_updateDot.layer.cornerRadius=4;_updateDot.userInteractionEnabled=NO;
 [_moreGlass.contentView addSubview:_updateDot];
 [self updateVersionBadge];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateCleanShortcut) name:DGAppNewsChanged object:nil];
 __weak DGFeedCell *shortcutCell=self;
 _openMoreAccessibilityAction=[[UIAccessibilityCustomAction alloc]initWithName:@"更多设置" actionHandler:^BOOL(UIAccessibilityCustomAction *action){
  return [shortcutCell openMoreFromCleanShortcut];
 }];
 _pause=Label(52,UIFontWeightLight);_pause.text=@"▶";_pause.textAlignment=NSTextAlignmentCenter;_pause.hidden=YES;_pause.layer.shadowColor=UIColor.blackColor.CGColor;_pause.layer.shadowOpacity=.35;_pause.layer.shadowRadius=7;[self.contentView addSubview:_pause];_message=Label(13,UIFontWeightRegular);_message.textAlignment=NSTextAlignmentCenter;_message.numberOfLines=2;[self.contentView addSubview:_message];
 _slider=[DGTimeline new];_slider.minimumValue=0;_slider.maximumValue=1;_slider.tintColor=[UIColor colorWithRed:.76 green:.96 blue:.96 alpha:1];_slider.maximumTrackTintColor=[UIColor colorWithWhite:1 alpha:.18];_slider.tintColor=UIColor.whiteColor;__weak DGFeedCell *timelineCell=self;((DGTimeline *)_slider).trackingBegan=^{[timelineCell seekStart];};((DGTimeline *)_slider).trackingChanged=^{[timelineCell seekChange];};((DGTimeline *)_slider).trackingEnded=^(BOOL cancelled){if(cancelled)[timelineCell seekCancel];else[timelineCell seekEnd];};[self.contentView addSubview:_slider];
 _previewGlass=Glass(14);_previewGlass.hidden=YES;_previewGlass.userInteractionEnabled=NO;_previewImage=[UIImageView new];_previewImage.contentMode=UIViewContentModeScaleAspectFit;_previewTime=Label(11,UIFontWeightMedium);_previewTime.textAlignment=NSTextAlignmentCenter;[_previewGlass.contentView addSubview:_previewImage];[_previewGlass.contentView addSubview:_previewTime];[self.contentView addSubview:_previewGlass];_speedBadge=Glass(19);_speedBadge.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;_speedBadge.hidden=YES;_speedBadge.userInteractionEnabled=NO;
 _speedText=Label(13,UIFontWeightSemibold);_speedText.textAlignment=NSTextAlignmentCenter;_speedText.textColor=UIColor.whiteColor;
 [_speedBadge.contentView addSubview:_speedText];[self.contentView addSubview:_speedBadge];
 _boostFeedback=[[UIImpactFeedbackGenerator alloc]initWithStyle:UIImpactFeedbackStyleLight];
  _motionPage=_galleryAutoMotionPage=NSNotFound;
  _galleryMotion=[DGImageMotion new];
  _adjacentGalleryMotion=[DGImageMotion new];
  _galleryMotion.source=_adjacentGalleryMotion.source=@"gallery";
  _galleryLiveGlass=Glass(15);_galleryLiveGlass.hidden=YES;
  _galleryLive=[UIButton buttonWithType:UIButtonTypeSystem];
  [_galleryLive setTitle:@"实况" forState:UIControlStateNormal];
  [_galleryLive setImage:[UIImage systemImageNamed:@"livephoto"] forState:UIControlStateNormal];
  _galleryLive.accessibilityLabel=@"重播当前图片实况";
  _galleryLive.tintColor=UIColor.whiteColor;
  _galleryLive.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
  [_galleryLive addTarget:self action:@selector(playGalleryMotion) forControlEvents:UIControlEventTouchUpInside];
  [_galleryLiveGlass.contentView addSubview:_galleryLive];
  [self.contentView addSubview:_galleryLiveGlass];
  _slider.displayPosition=^double(double seconds){
   DGFeedCell *cell=timelineCell;
   return cell?cell->_core.continuity.displayPosition(seconds,CACurrentMediaTime()):seconds;
  };
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preparedVideoWarmed:) name:@"DGPreparedVideoWarmed" object:nil];
 UITapGestureRecognizer *single=[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(toggle)];single.delegate=self;single.cancelsTouchesInView=NO;[self.contentView addSubview:_loadingSpinner];UITapGestureRecognizer *doubleTap=[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(doubleLike:)];doubleTap.numberOfTapsRequired=2;doubleTap.delegate=self;[single requireGestureRecognizerToFail:doubleTap];[self.contentView addGestureRecognizer:single];[self.contentView addGestureRecognizer:doubleTap];_edgeHold=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(hold:)];
 _edgeHold.minimumPressDuration=DGEdgeHoldRecognitionDelay;
 _edgeHold.allowableMovement=22;
 _edgeHold.delegate=self;
 [self.contentView addGestureRecognizer:_edgeHold];
 _actionHold=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(hold:)];
 _actionHold.minimumPressDuration=DGHoldRecognitionDelay;
 _actionHold.allowableMovement=22;
 _actionHold.delegate=self;
 [self.contentView addGestureRecognizer:_actionHold];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(settingsChanged) name:@"DouGlassSettingsChanged" object:nil];[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(emojiReady) name:@"DGEmojiAssetsReady" object:nil];[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interactionChanged:) name:@"DouGlassWorkStateChanged" object:nil];
 }return self;
}
- (void)layoutSubviews {
 [super layoutSubviews];CGRect b=self.contentView.bounds;if(_mediaHeight>0)b.size.height=_mediaHeight;CGFloat w=b.size.width,h=b.size.height,bottom=_compact?4:MAX(self.safeAreaInsets.bottom,14),top=MAX(self.safeAreaInsets.top,18)+65;
 [CATransaction begin];[CATransaction setDisableActions:YES];CGRect media=b;if(_compact){media.origin.y=MAX(self.safeAreaInsets.top,18)+45;media.size.height=MAX(80,b.size.height-media.origin.y-6);}if(!_commentVideoDriven)[self updateVideoFrame:media];[self applyVideoGravity];[CATransaction commit];_loadingSpinner.center=CGPointMake(CGRectGetMidX(media),CGRectGetMidY(media));_ambient.frame=b;_cover.bounds=(CGRect){CGPointZero,media.size};_cover.center=CGPointMake(CGRectGetMidX(media),CGRectGetMidY(media));_photoBrowse.frame=media;_photos.bounds=(CGRect){_photos.bounds.origin,media.size};_photos.center=CGPointMake(CGRectGetMidX(media),CGRectGetMidY(media));_photos.contentSize=CGSizeMake(w*_images.count,_photos.bounds.size.height);for(NSUInteger i=0;i<_images.count;++i)_images[i].frame=CGRectMake(i*w,0,w,_photos.bounds.size.height);if(_work.photo()&&w>0&&!_photoNavigator.browsing&&!_photos.tracking&&!_photos.dragging&&!_photos.decelerating&&fabs(_photos.contentOffset.x-_photoIndex*w)>.5)_photos.contentOffset=CGPointMake(_photoIndex*w,0);
 _captionDim.alpha=_captionExpanded&&!_compact&&!_cleanScreen&&!_photoNavigator.browsing?.21:0;_shade.frame=CGRectMake(0,MAX(0,h-260),w,260);_gradient.frame=_shade.bounds;CGFloat tw=MAX(80,MIN(w-103,680));CGFloat line=_caption.font.lineHeight;BOOL hasCaption=douglass::hasVisibleCaption(_work.caption);CGFloat full=hasCaption?ceil([Text(_work.caption)boundingRectWithSize:CGSizeMake(tw,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:_caption.font} context:nil].size.height):0;BOOL expandable=full>line*3+1;CGFloat ch=_captionExpanded?full:MIN(full,line*3);_caption.numberOfLines=_captionExpanded?0:3;CGFloat expansion=expandable?22:0;_expandCaption.hidden=!expandable||_compact||_cleanScreen;[_expandCaption setTitle:_captionExpanded?@"收起 ︿":@"展开 ﹀" forState:UIControlStateNormal];
 _musicAvatarAnchor.frame=CGRectMake(20,h-bottom-56,22,22);_musicAvatar.bounds=CGRectMake(0,0,22,22);_musicAvatar.center=CGPointMake(11,11);_musicButton.frame=CGRectMake(49,h-bottom-60,tw-29,30);_metadata.frame=CGRectMake(20,CGRectGetMinY(_musicAvatarAnchor.frame)-23,tw,18);_expandCaption.frame=CGRectMake(20,CGRectGetMinY(_metadata.frame)-expansion-4,64,expansion);_caption.frame=CGRectMake(20,CGRectGetMinY(_metadata.frame)-ch-expansion-7,tw,ch);_author.frame=CGRectMake(20,hasCaption?CGRectGetMinY(_caption.frame)-30:CGRectGetMinY(_metadata.frame)-33,tw,26);_following.frame=CGRectMake(20,MAX(0,CGRectGetMinY(_author.frame)-21),tw,17);_following.hidden=_compact||_cleanScreen||!douglass::isFollowing(_work.followStatus);
 CGFloat textTop=_following.hidden?CGRectGetMinY(_author.frame):CGRectGetMinY(_following.frame);
 _galleryLiveGlass.frame=CGRectMake(18,MAX(top+6,textTop-76),84,34);
 _galleryLive.frame=_galleryLiveGlass.bounds;
 const CGFloat fullHeight=self.contentView.bounds.size.height;
 CGFloat font=[NSUserDefaults.standardUserDefaults doubleForKey:@"douglass.danmaku.size"];
 if(font<12||font>28)font=14;
 const CGFloat laneHeight=font+12;
 CGFloat limit=MIN(CGRectGetMinY(_author.frame)+fullHeight-h-18,fullHeight*.36);
 const CGSize videoSize=_player.presentationSize;
 if(videoSize.width>videoSize.height&&videoSize.height>0){
  const CGFloat regularVideoTop=(fullHeight-w*videoSize.height/videoSize.width)/2;
  limit=MIN(limit,regularVideoTop-12);
 }
 const CGFloat available=MAX(laneHeight,limit-top);
 NSInteger scope=MIN(2,MAX(0,[NSUserDefaults.standardUserDefaults integerForKey:@"douglass.danmaku.range"]));
 const CGFloat range=scope==0?MIN(available,3*laneHeight):scope==1?MIN(available,MAX(3*laneHeight,available*.68)):available;
 _danmakuViewport.bounds=CGRectMake(0,0,w,range);
 _danmaku.frame=_danmakuViewport.bounds;
 CGFloat scale=1,x=w/2,y=top;
 if(_compact&&w>0){
  const auto displayed=douglass::fittedMedia(videoSize.width,videoSize.height,{media.origin.x,media.origin.y,media.size.width,media.size.height},false);
  const CGRect anchor=displayed.width>0&&displayed.height>0?CGRectMake(displayed.x,displayed.y,displayed.width,displayed.height):media;
  scale=std::clamp(MIN(anchor.size.width/w,anchor.size.height/range),.01,1.);
  x=CGRectGetMidX(anchor);
  y=CGRectGetMinY(anchor);
 }
 _danmakuViewport.center=CGPointMake(x,y+range*scale/2);
 _danmakuViewport.transform=CGAffineTransformMakeScale(scale,scale);
 [_ambient contrastInRect:_danmakuViewport.frame playerLayer:_playerLayer];
 _rail.frame=CGRectMake(w-73,MAX(top+42,h-bottom-436),53,310);_avatarButton.frame=CGRectMake(4,8,45,45);_avatar.frame=CGRectMake(2.5,2.5,40,40);NSArray<UIButton*> *buttons=@[_likeButton,_commentButton,_collectButton];NSArray<UILabel*> *counts=@[_likeCount,_commentCount,_collectCount];for(NSUInteger i=0;i<3;++i){buttons[i].frame=CGRectMake(1,59+i*65,51,40);counts[i].frame=CGRectMake(0,98+i*65,53,17);}_fillButton.frame=CGRectMake(1,257,51,45);_moreGlass.frame=CGRectMake(w-73,CGRectGetMaxY(_rail.frame)+12,53,49);_moreButton.frame=_moreGlass.bounds;
 _photoGlass.frame=CGRectMake(w-110,top+5,90,30);_photoCount.frame=_photoGlass.bounds;_pause.frame=CGRectMake((w-80)/2,(h-80)/2,80,80);_message.frame=CGRectMake(25,h/2+48,w-50,50);_slider.frame=CGRectMake(20,h-bottom-27,w-40,24);_elapsed.frame=CGRectMake(20,CGRectGetMaxY(_slider.frame),75,13);_totalTime.frame=CGRectMake(w-95,CGRectGetMaxY(_slider.frame),75,13);_elapsed.hidden=_cleanScreen||_compact||_work.photo();_totalTime.hidden=_cleanScreen||_compact||_work.photo();
 CGSize source=_player.presentationSize;if(source.width<1||source.height<1)source=CGSizeMake(9,16);CGFloat ratio=source.width/source.height;CGFloat imageW=MIN(272,w-48),imageH=imageW/ratio,maxH=MIN(330,MAX(100,h*.44));if(imageH>maxH){imageH=maxH;imageW=imageH*ratio;}CGFloat pw=imageW+12,ph=imageH+40;CGFloat px=MAX(12,MIN(w-pw-12,20+_slider.value*(w-40)-pw/2));_previewGlass.frame=CGRectMake(px,MAX(0,CGRectGetMinY(_slider.frame)-ph-12),pw,ph);_previewImage.frame=CGRectMake(6,6,imageW,imageH);_previewTime.frame=CGRectMake(6,imageH+12,imageW,22);_speedBadge.frame=CGRectMake((w-184)/2,top+8,184,38);_speedText.frame=_speedBadge.bounds;
 const BOOL clean=_cleanScreen;
 _sendDanmakuButton.frame=CGRectMake(15,MAX(top,(_following.hidden?CGRectGetMinY(_author.frame):CGRectGetMinY(_following.frame))-33),30,30);
 id danmakuSetting=[NSUserDefaults.standardUserDefaults objectForKey:@"douglass.danmaku"];
 _sendDanmakuButton.hidden=clean||_compact||_work.photo()||_work.isLive||_work.id.empty()||
     (danmakuSetting&&![danmakuSetting boolValue]);
 for(UIView *v in @[_author,_caption,_metadata,_musicAvatarAnchor,_musicButton,_rail,_shade])v.hidden=_compact||clean;
 _moreGlass.hidden=_compact||(_cleanScreen&&!_zoomActive&&!_cleanShortcutHold.enabled);
 _caption.hidden=!hasCaption||_compact||clean;_following.hidden|=clean;_expandCaption.hidden|=clean;_elapsed.hidden|=clean;_totalTime.hidden|=clean;_photoGlass.hidden=clean||!_work.photo();_slider.hidden=clean||_compact||_work.photo();_photoNavigator.hidden=clean||_compact||!_work.photo();_photoNavigator.frame=CGRectMake(24,MAX(top+16,CGRectGetMinY(_author.frame)-40),MAX(80,w-48),30);CGFloat browsingAlpha=_photoNavigator.browsing?0:1;for(UIView *chrome in @[_author,_following,_caption,_metadata,_musicAvatarAnchor,_musicButton,_rail,_moreGlass,_expandCaption,_photoGlass,_pause,_danmaku])chrome.alpha=browsingAlpha;
 _pause.alpha=_zoomActive?0:browsingAlpha;
 [self.contentView bringSubviewToFront:_photoNavigator];if(_compact)_previewGlass.hidden=YES;if(_work.photo())[self loadPhotos];
 _liveAuthorBadge.frame=CGRectMake(5,35,35,15);
 for(CAShapeLayer *ring in @[_liveAvatarPulse,_liveAvatarRing]){
  ring.frame=_avatarButton.bounds;ring.path=[UIBezierPath bezierPathWithOvalInRect:CGRectInset(_avatarButton.bounds,1,1)].CGPath;
 }
 if(_work.isLive){
  for(UIView *view in @[_author,_caption,_following,_musicAvatarAnchor,_musicButton,_metadata,_rail,_moreGlass,_pause,_slider,_danmakuViewport,_expandCaption,_photoGlass,_galleryLiveGlass,_elapsed,_totalTime])view.hidden=YES;
  const CGFloat base=h-MAX(self.safeAreaInsets.bottom,18)-20;
  _enterLive.frame=CGRectMake(20,base-44,137,44);
  _liveCaption.frame=CGRectMake(20,base-112,MAX(0,w-40),56);
  _liveAuthor.frame=CGRectMake(20,base-148,32,32);
  _liveHostName.frame=CGRectMake(59,base-148,MAX(0,w-79),32);
  _liveHostName.text=[@"@" stringByAppendingString:Text(_work.author)];
  _liveCaption.text=Text(_work.caption);
 }
 _liveAuthor.userInteractionEnabled=!_work.authorID.empty();
 _liveHostName.hidden=_liveAuthor.hidden=_liveCaption.hidden=_enterLive.hidden=!_work.isLive;
 _danmakuViewport.hidden=_work.isLive;
 [self updateLiveAvatarAnimation];
}
- (void)setAuthorBroadcasting:(BOOL)broadcasting {
 _authorBroadcasting=broadcasting;[self updateLiveAvatarAnimation];
}
- (void)updateLiveAvatarAnimation {
 const BOOL show=_authorBroadcasting&&!_work.isLive&&!_cleanScreen&&!_compact;
 _liveAuthorBadge.hidden=_liveAvatarRing.hidden=!show;
 const BOOL animated=show&&_core.state().active&&!UIAccessibilityIsReduceMotionEnabled();
 _liveAvatarPulse.hidden=!animated;
 if(!animated){[_liveAvatarPulse removeAnimationForKey:@"live-pulse"];return;}
 if([_liveAvatarPulse animationForKey:@"live-pulse"])return;
 CABasicAnimation *scale=[CABasicAnimation animationWithKeyPath:@"transform.scale"];
 scale.fromValue=@1;scale.toValue=@1.30;
 CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
 fade.fromValue=@.7;fade.toValue=@0;
 CAAnimationGroup *pulse=[CAAnimationGroup animation];
 pulse.animations=@[scale,fade];pulse.duration=1.25;pulse.repeatCount=HUGE_VALF;
 [_liveAvatarPulse addAnimation:pulse forKey:@"live-pulse"];
}
- (void)openLiveRoom {if(self.liveRoomAction)self.liveRoomAction();}
- (void)mediaHeight:(CGFloat)value {
 [self mediaHeight:value animationDuration:.30];
}
- (void)mediaHeight:(CGFloat)value animationDuration:(NSTimeInterval)duration {
 [self mediaHeight:value animationDuration:duration alongsidePanel:NO];
}
- (void)mediaHeight:(CGFloat)value animationDuration:(NSTimeInterval)duration alongsidePanel:(BOOL)alongsidePanel {
 if(fabs(_mediaHeight-value)<.1)return;
 CALayer *displayLayer=_playerLayer;
 CALayer *visible=displayLayer.presentationLayer?:displayLayer;
 const CGRect previous=visible.frame;
 _mediaHeight=value;
 [self setNeedsLayout];
 if(alongsidePanel&&_commentVideoDriven){[self layoutIfNeeded];return;}
 if(alongsidePanel)[self layoutIfNeeded];
 else DGAnimate(duration,^{[self layoutIfNeeded];},nil);
 const CGRect target=displayLayer.frame;
 CABasicAnimation *position=[CABasicAnimation animationWithKeyPath:@"position"];
 position.fromValue=[NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(previous),CGRectGetMidY(previous))];
 position.toValue=[NSValue valueWithCGPoint:displayLayer.position];
 position.duration=DGDuration(duration);
 position.timingFunction=DGTiming();
 CABasicAnimation *bounds=[CABasicAnimation animationWithKeyPath:@"bounds"];
 bounds.fromValue=[NSValue valueWithCGRect:CGRectMake(0,0,previous.size.width,previous.size.height)];
 bounds.toValue=[NSValue valueWithCGRect:CGRectMake(0,0,target.size.width,target.size.height)];
 bounds.duration=position.duration;
 bounds.timingFunction=position.timingFunction;
 [displayLayer addAnimation:position forKey:@"comment-position"];
 [displayLayer addAnimation:bounds forKey:@"comment-bounds"];
}
- (void)updateVideoFrame:(CGRect)frame {
 _playerLayer.bounds=(CGRect){CGPointZero,frame.size};
 _playerLayer.position=CGPointMake(CGRectGetMidX(frame),CGRectGetMidY(frame));
 [_playerLayer layoutIfNeeded];
 _backgroundStill.bounds=_playerLayer.bounds;
 _backgroundStill.position=_playerLayer.position;
}
- (void)syncCommentVideoToHeight:(CGFloat)height progress:(CGFloat)progress {
 _commentVideoDriven=YES;
 const CGRect full=self.contentView.bounds;
 const CGFloat top=MAX(self.safeAreaInsets.top,18)+45;
 const CGRect compact=CGRectMake(0,top,full.size.width,MAX(80,height-top-6));
 const auto interpolate=[&](CGRect from,CGRect to){
  return CGRectMake(std::lerp(from.origin.x,to.origin.x,progress),std::lerp(from.origin.y,to.origin.y,progress),
                    std::lerp(from.size.width,to.size.width,progress),std::lerp(from.size.height,to.size.height,progress));
 };
 const CGRect frame=interpolate(full,compact);
 const CGSize size=_player.presentationSize;
 [CATransaction begin];
 [CATransaction setDisableActions:YES];
 if(size.width>0&&size.height>0){
  NSNumber *saved=[NSUserDefaults.standardUserDefaults objectForKey:@"douglass.fillThreshold"];
  const BOOL fill=douglass::fillsPortrait(_fill,false,_work.photo(),size.width,size.height,full.size.width,full.size.height,
      douglass::fillCoverageThreshold(saved?saved.doubleValue:72.));
  const auto fitted=[&](CGRect area,BOOL crop){
   const auto rect=douglass::fittedMedia(size.width,size.height,{area.origin.x,area.origin.y,area.size.width,area.size.height},crop);
   return CGRectMake(rect.x,rect.y,rect.width,rect.height);
  };
  const CGRect picture=interpolate(fitted(full,fill),fitted(compact,NO));
  [_playerLayer setTransitionVideoRect:CGRectOffset(picture,-frame.origin.x,-frame.origin.y)];
 }
 [self updateVideoFrame:frame];
 [CATransaction commit];
}
- (void)finishCommentVideoSync {
 if(!_commentVideoDriven)return;
 _commentVideoDriven=NO;
 [CATransaction begin];
 [CATransaction setDisableActions:YES];
 [_playerLayer setTransitionVideoRect:CGRectNull];
 [UIView performWithoutAnimation:^{[self setNeedsLayout];[self layoutIfNeeded];}];
 [CATransaction commit];
}
- (void)interactiveMediaHeight:(CGFloat)value{
 CALayer *displayLayer=_playerLayer;
 [displayLayer removeAnimationForKey:@"comment-position"];[displayLayer removeAnimationForKey:@"comment-bounds"];
 _mediaHeight=value;
 [UIView performWithoutAnimation:^{[self setNeedsLayout];[self layoutIfNeeded];}];
}

- (void)enterBackgroundKeepingPlayback:(BOOL)keep {
 if(!_core.background())return;
 [self updatePlaybackClock];
 if(!keep&&!_backgroundStill.contents)[self prepareBackgroundStill];
 [self finishHoldBoost:@"background" restoreRate:keep];
 [self stopGalleryMotion];
 if([_holdDiagnostics active])[_holdDiagnostics event:@"background" detail:[NSString stringWithFormat:@"keep=%d",keep]];
 [_holdDiagnostics finish:@"background"];
 DGUpdateGalleryWake();[self syncDanmakuPlayback];[_slider stopFollowing];
 [self stopWatchdog];[_ambient active:NO];[_ambient item:nil imageView:nil];
 if(!keep)[self active:NO];
 [self releaseUnusedResources];
 if(keep&&_player){
   DGDiagnostic(@"playback.background_audio",[NSString stringWithFormat:@"source=current_player layer_bound=%d still=%d",
      _playerLayer.player==_player,_backgroundStill.contents!=nil]);
 }
}
- (void)prepareBackgroundStill {
 if(!_core.state().active||!self.window||_work.photo())return;
 UIImage *still=nil;
 CVPixelBufferRef buffer=_playerLayer.readyForDisplay?[_player copyVideoFrame]:nullptr;
 if(buffer){
  CIImage *frame=[CIImage imageWithCVPixelBuffer:buffer];
  CVPixelBufferRelease(buffer);
  const CGSize source=_player.presentationSize,bitmap=frame.extent.size;
  // If the decoded buffer differs from the display orientation, use the cover.
  if(source.width>0&&source.height>0&&bitmap.width>0&&bitmap.height>0&&
     (source.width>source.height)==(bitmap.width>bitmap.height)){
   static CIContext *context;static dispatch_once_t once;
   dispatch_once(&once,^{context=[CIContext contextWithOptions:@{kCIContextCacheIntermediates:@NO}];});
   const CGFloat scale=MIN(1.,480./MAX(bitmap.width,bitmap.height));
   CIImage *small=[frame imageByApplyingTransform:CGAffineTransformMakeScale(scale,scale)];
   CGImageRef image=[context createCGImage:small fromRect:CGRectIntegral(small.extent)];
   if(image){still=[UIImage imageWithCGImage:image];CGImageRelease(image);}
  }
 }
 if(!still)still=_cover.image;
 if(!still.CGImage){_cover.hidden=NO;return;}
 if(!_backgroundStill){
  _backgroundStill=[CALayer layer];
  _backgroundStill.masksToBounds=YES;
  [self.contentView.layer insertSublayer:_backgroundStill above:_playerLayer];
 }
 [CATransaction begin];
 [CATransaction setDisableActions:YES];
 _backgroundStill.bounds=_playerLayer.bounds;_backgroundStill.position=_playerLayer.position;_backgroundStill.transform=_playerLayer.transform;
 _backgroundStill.contentsGravity=[_playerLayer.videoGravity isEqualToString:AVLayerVideoGravityResizeAspectFill]?kCAGravityResizeAspectFill:kCAGravityResizeAspect;
 _backgroundStill.contents=(__bridge id)still.CGImage;
 [CATransaction commit];
}
- (void)clearBackgroundStill {
 if(!_backgroundStill.contents)return;
 [CATransaction begin];[CATransaction setDisableActions:YES];
 _backgroundStill.contents=nil;
 [CATransaction commit];
}
- (void)suspendForegroundWork {
 [self finishHoldBoost:@"app_inactive" restoreRate:YES];
 if(!DGBackgroundAudioEnabled()||_core.state().paused)[self prepareBackgroundStill];
 [self stopGalleryMotion];
 ++_galleryAudioWatch;
 _core.suspend();[self updatePlaybackClock];DGUpdateGalleryWake();[_photoNavigator cancelBrowsing];[_slider stopFollowing];[self stopWatchdog];[self cancelLoadingIndicator];[_ambient active:NO];
 [self syncDanmakuPlayback];
}
- (void)leaveBackground {
 const BOOL wasInactive=_core.state().appInactive;
 BOOL rebound=_core.foreground(CACurrentMediaTime());[self updatePlaybackClock];DGUpdateGalleryWake();
 if(!wasInactive&&!rebound)return;
 if(rebound&&_player)_core.remember(CMTimeGetSeconds(_player.currentTime));
 [self displayFirstFrame];
}
- (void)discardInactiveMedia {if(!_core.state().active){[self stopGalleryMotion];[self releaseUnusedResources];}}
- (void)releaseUnusedResources {

 if(_core.state().dragging){_core.drag(NO);_core.seek(NO);[self playCurrentVideo];}
 _core.preview.cancel();_core.preview.released();[_generator cancelAllCGImageGeneration];_generator=nil;_previewImage.image=nil;_previewGlass.hidden=YES;[_frameCache removeAllObjects];_core.preview.clear();
 for(NSUInteger i=0;i<_images.count;i++)if(!_core.state().active||labs((long)i-_photoIndex)>(_core.state().backgroundMode?0:1))[_images[i] remote:@""];
 if(!_core.state().active){_photoBrowse.hidden=YES;_photoBrowse.image=nil;}
 if(!_core.state().active&&(_player||_musicPlayer)){_core.remember([self currentPlaybackPosition]);[self detach];}
}
- (void)cleanScreen:(BOOL)clean {
 clean=clean||_zoomActive;
 if(_cleanScreen==clean)return;
 _cleanScreen=clean;
 _workPan.enabled=clean;
 _photos.panGestureRecognizer.enabled=!clean;
 [self updateCleanShortcut];
 if(clean)[self finishHoldBoost:@"clean_screen" restoreRate:YES];
 id saved=[NSUserDefaults.standardUserDefaults objectForKey:@"douglass.danmaku"];
 _danmaku.hidden=clean||(saved&&![saved boolValue]);
 if(clean){[_photoNavigator cancelBrowsing];[_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];_previewGlass.hidden=YES;_speedBadge.hidden=YES;}
 [self setNeedsLayout];[self layoutIfNeeded];
}
- (void)applyVideoGravity {[self applyVideoGravityAnimated:NO];}
- (void)applyVideoGravityAnimated:(BOOL)animated {
 CGSize size=_player.presentationSize,viewport=_playerLayer.bounds.size;
 NSNumber *saved=[NSUserDefaults.standardUserDefaults objectForKey:@"douglass.fillThreshold"];
 double threshold=douglass::fillCoverageThreshold(saved?saved.doubleValue:72.);
 BOOL fill=!_work.isLive&&douglass::fillsPortrait(_fill,_compact,_work.photo(),size.width,size.height,viewport.width,viewport.height,threshold);
 NSString *gravity=fill?AVLayerVideoGravityResizeAspectFill:AVLayerVideoGravityResizeAspect;
 const BOOL animate=animated&&self.window&&_playerLayer.readyForDisplay&&!_commentVideoDriven&&
   !_core.state().pagingMotion&&!UIAccessibilityIsReduceMotionEnabled();
 [_playerLayer setVideoGravity:gravity animated:animate];
 _cover.contentMode=fill?UIViewContentModeScaleAspectFill:UIViewContentModeScaleAspectFit;
}
- (void)compact:(BOOL)value {if(_compact==value)return;_compact=value;[self applyVideoGravity];[self setNeedsLayout];}
- (CGFloat)notificationTopInView:(UIView *)view {
 if(!_core.state().active||!self.window||!view)return 0;
 double font=[NSUserDefaults.standardUserDefaults doubleForKey:@"douglass.danmaku.size"];if(font<12||font>28)font=14;
 NSInteger lanes=MAX(1,(NSInteger)(_danmaku.bounds.size.height/(font+12)));
 CGRect area=CGRectMake(0,0,_danmaku.bounds.size.width,MIN(_danmaku.bounds.size.height,lanes*(font+12)));
 return CGRectGetMaxY([_danmaku convertRect:area toView:view])+12;
}
- (void)detach {
 [_player pause];
 [self stopGalleryMotion];
 _galleryAutoMotionPage=NSNotFound;
 _galleryLiveGlass.hidden=YES;
 [self finishHoldBoost:@"player_detached" restoreRate:NO];
 [_holdDiagnostics finish:@"player_detached"];
 _holdDiagnostics=nil;
 _core.detach();
 _shownElapsed=_shownDuration=-1;
 _clockTraceUntil=_clockTraceLast=0;
 ++_galleryAudioWatch;++_galleryAudioRequest;
 DGUpdateGalleryWake();
 [_frameExport cancelAllCGImageGeneration];_frameExport=nil;
 [_danmaku adaptive:[NSUserDefaults.standardUserDefaults boolForKey:@"douglass.danmaku.adaptive"] playing:NO];
 if(_core.state().seeking)[_player cancelPendingSeeks];
 _core.seek(NO);++_restartToken;_slider.userInteractionEnabled=YES;[_slider stopFollowing];[self cancelLoadingIndicator];

 [self stopWatchdog];[_ambient active:NO];[_ambient item:nil imageView:nil];_core.preview.released();
 _core.preview.cancel();[_generator cancelAllCGImageGeneration];_generator=nil;
 if(_player)[_player removeObserver:self forKeyPath:@"status"];
 [_clock invalidate];_clock=nil;
 if(_loopToken){[NSNotificationCenter.defaultCenter removeObserver:_loopToken];_loopToken=nil;}
 if(_musicLoopToken){[NSNotificationCenter.defaultCenter removeObserver:_musicLoopToken];_musicLoopToken=nil;}
 _playerLayer.player=nil;
 if(_prepared){[_prepared releaseLease];_prepared=nil;}
 [_musicPlayer close];_musicPlayer=nil;_player=nil;
}
- (void)prepareForReuse {
 [self resetWorkZoom];
 [self applyPagingDepth:0 direction:0];
 [self clearBackgroundStill];
 _playbackQualityPending=NO;
 _captionExpanded=NO;
 _captionDim.alpha=0;
 _pendingWorkID=nil;
 [super prepareForReuse];[_photoNavigator images:@[]];_core.activate(NO);_core.foreground(CACurrentMediaTime());++_generation;
 [self unlock];[self detach];[self releaseUnusedResources];
 for(DGImage *image in _images){[image remote:@""];image.imageReady=nil;[image removeFromSuperview];}
 [_images removeAllObjects];[_cover remote:@""];[_avatar remote:@""];[_musicAvatar remote:@""];
 _photoBrowse.image=nil;_work=Work{};_danmakuItems=@[];_danmakuTimeline.reset();
 [_emittedSentDanmaku removeAllObjects];
 self.commentsAction=nil;self.profileAction=nil;self.musicAction=nil;self.moreAction=nil;self.actionMenuAction=nil;self.dismissCommentsAction=nil;self.advanceAction=nil;self.viewedAction=nil;self.checkpointAction=nil;
 self.cleanScreenAction=nil;self.zoomChanged=nil;
 self.liveRoomAction=nil;[self setAuthorBroadcasting:NO];
 self.recommendationWatchAction=nil;
 [_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
}
- (NSString *)workIdentifier{return _pendingWorkID?:Text(_work.id);}
- (void)displayPendingRecord:(NSDictionary *)record{
 NSString *identifier=Text(String(record[@"id"]));if([_pendingWorkID isEqual:identifier])return;
 Work placeholder=ReadWork(record);placeholder.id.clear();placeholder.play.clear();placeholder.alternate.clear();placeholder.images.clear();placeholder.imageMotions.clear();placeholder.photoSource=placeholder.videoSource=false;placeholder.materialized=true;
 BOOL active=_core.state().active;[self active:NO];[self display:placeholder];_pendingWorkID=identifier;_cover.hidden=NO;[_cover remote:Text(placeholder.cover)];_photos.hidden=YES;
 self.commentsAction=nil;self.profileAction=nil;self.musicAction=nil;self.moreAction=nil;self.actionMenuAction=nil;self.viewedAction=nil;self.advanceAction=nil;self.checkpointAction=nil;
 self.cleanScreenAction=nil;
 self.recommendationWatchAction=nil;
 [self active:active];[_loadingSpinner startAnimating];
}
- (void)applyPlaybackQuality {
 _playbackQualityPending=YES;
 [self applyPendingPlaybackQuality];
}
- (void)applyPendingPlaybackQuality {
 const auto &state=_core.state();
 if(!_playbackQualityPending||state.pagingMotion||state.dragging||state.seeking||
    state.backgroundMode||state.appInactive)return;
 _playbackQualityPending=NO;
 if(!_player||_work.photo()||_work.isLive||_work.play.empty())return;
 AVURLAsset *asset=(AVURLAsset *)_player.asset;
 if([asset isKindOfClass:AVURLAsset.class]&&[asset.URL isEqual:[NSURL URLWithString:PlayerURL(_work)]])return;

 const double position=_core.start.hasPosition()?_core.start.targetPosition():[self currentPlaybackPosition];
 DGPrepared *prepared=Obtain(_work,true);
 if(!prepared)return;
 prepared.needsBeginning=position<=.1&&
     (prepared.needsBeginning||CMTimeGetSeconds(prepared.player.currentTime)>.1);
 _core.remember(position);
 _core.resetRecovery();
 [_frameCache removeAllObjects];
 _core.preview.clear();
 [self attach:prepared position:position];
 if(state.active&&!state.paused)[self showLoadingIndicatorIfNeeded];
}
- (void)display:(const Work&)work {
 const BOOL pendingPaused=[_pendingWorkID isEqualToString:Text(work.id)]&&_core.state().paused;_pendingWorkID=nil;
 if(work.id!=_work.id){_playbackQualityPending=NO;[self resetWorkZoom];}
 if(!_work.id.empty()&&work.id==_work.id&&(work.photo()!=_work.photo()||work.images!=_work.images))_work.id.clear();
 if(!_work.id.empty()&&work.id==_work.id){BOOL sourceChanged=work.play!=_work.play;double position=[self currentPlaybackPosition];_work=work;[_avatar remote:Text(work.avatar)];[_musicAvatar remote:Text(work.musicCover)];if(sourceChanged&&!work.photo()&&_player&&!_core.state().pagingMotion&&_core.start.mayReplaceSource(_player.status==AVPlayerItemStatusFailed,_core.state().watchdogExhausted,_core.state().receivedFirstFrame,position)){_core.resetRecovery();[_frameCache removeAllObjects];_core.preview.clear();[self attach:Obtain(work,true) position:position];if(_core.state().active)[self active:YES];}[self labels];if(work.photo())[self loadPhotos];return;}++_generation;[self unlock];[self clearBackgroundStill];[self detach];_work=work;_core.resetWork(CACurrentMediaTime());_core.pause(pendingPaused,CACurrentMediaTime());DGDiagnostic(@"playback.core",@"event=bind owner=cpp");_photoIndex=0;_busy=NO;_captionExpanded=NO;_captionDim.alpha=0;_core.preview.released();[_frameCache removeAllObjects];_core.preview.clear();_pause.hidden=YES;_previewGlass.hidden=YES;_speedBadge.hidden=YES;_message.text=@"";_slider.value=0;_core.progressValue(-1);_core.touchProgress(CACurrentMediaTime());_danmakuItems=@[];_danmakuTimeline.reset();[_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];for(DGImage *i in _images)[i removeFromSuperview];[_images removeAllObjects];_cover.hidden=work.photo();[_cover remote:work.photo()?@"":Text(work.cover)];[_avatar remote:Text(work.avatar)];[_musicAvatar remote:Text(work.musicCover)];NSMutableArray *photoURLs=[NSMutableArray array];for(const auto &url:work.images)[photoURLs addObject:Text(url)];[_photoNavigator images:photoURLs];_photos.contentOffset=CGPointZero;_photos.hidden=!work.photo();_photoGlass.hidden=!work.photo();[self settingsChanged];[self labels];
 if(work.photo()){__weak DGFeedCell *weak=self;NSUInteger generation=_generation,photo=0;for(const auto &url:work.images){DGImage *i=[DGImage new];i.contentMode=UIViewContentModeScaleAspectFit;NSUInteger index=photo++;i.imageReady=^(UIImage *image){DGFeedCell *cell=weak;if(cell&&generation==cell->_generation&&cell->_photoNavigator.browsing&&cell->_photoIndex==(NSInteger)index)cell->_photoBrowse.image=image;};[_photos addSubview:i];[_images addObject:i];}if(_core.state().active)[self attachPhotoSound:0];}
 else if(_core.state().active&&work.playable())[self attach:Obtain(work,true) position:0];[self setNeedsLayout];if(_core.state().active)[self active:YES];
}
- (void)attachPhotoSound:(double)position {
 if(_musicPlayer||!_work.photo()||!_core.state().active||_core.state().backgroundMode)return;
 _core.gallery.seed(_work.music,_work.musicSources);
 if(_core.gallery.index()>=_core.gallery.count()){[self resolvePhotoSound];return;}
 NSString *url=Text(_core.gallery.source());
 _musicPlayer=[[DGVideoPlayer alloc]initWithAsset:Asset(url)];
 DGConfigureVideoAudioSession();
 _core.gallery.progress.begin(CACurrentMediaTime(),position);
 __weak DGFeedCell *weak=self;
 __weak DGVideoPlayer *weakPlayer=_musicPlayer;
 const NSUInteger generation=_generation;
 if(position>.05){
  [_musicPlayer seekToTime:CMTimeMakeWithSeconds(position,600) completionHandler:^(BOOL ok){
   dispatch_async(dispatch_get_main_queue(),^{
    DGFeedCell *cell=weak;DGVideoPlayer *player=weakPlayer;
    if(cell&&player&&player==cell->_musicPlayer&&cell->_generation==generation&&cell->_core.state().active&&!cell->_core.state().paused)
      [player playImmediatelyAtRate:1];
   });
  }];
 }else if(!_core.state().paused)[_musicPlayer playImmediatelyAtRate:1];
 _musicLoopToken=[NSNotificationCenter.defaultCenter addObserverForName:DGVideoDidPlayToEnd object:_musicPlayer queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification){
  DGFeedCell *cell=weak;DGVideoPlayer *player=weakPlayer;
  if(!cell||!player||player!=cell->_musicPlayer)return;
  [player seekToTime:kCMTimeZero completionHandler:^(BOOL ok){
   dispatch_async(dispatch_get_main_queue(),^{
    DGFeedCell *current=weak;DGVideoPlayer *sound=weakPlayer;
    if(current&&ok&&sound&&sound==current->_musicPlayer&&current->_core.state().active&&!current->_core.state().paused)[sound play];
   });
  }];
 }];
 DGDiagnostic(@"gallery.audio.prepare",[NSString stringWithFormat:@"candidate=%lu available=%lu",
     (unsigned long)_core.gallery.index()+1,(unsigned long)_core.gallery.count()]);
 [self watchPhotoSound:++_galleryAudioWatch];
}
- (void)watchPhotoSound:(NSUInteger)token {
 __weak DGFeedCell *weak=self;
 const int64_t delay=_core.state().lastPlaybackTime<=.05?350*NSEC_PER_MSEC:NSEC_PER_SEC;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,delay),dispatch_get_main_queue(),^{
  DGFeedCell *cell=weak;
  if(!cell||token!=cell->_galleryAudioWatch||!cell->_musicPlayer||!cell->_core.state().active||cell->_core.state().backgroundMode||cell->_core.state().appInactive)return;
  DGVideoPlayer *player=cell->_musicPlayer;
  double position=CMTimeGetSeconds(player.currentTime);
  const BOOL canSwitch=cell->_core.gallery.startupRetry(cell->_core.state(),position,(player.bufferedAhead<=0),CACurrentMediaTime());
  if(canSwitch||cell->_core.gallery.progress.stalled(CACurrentMediaTime(),position,
       player.status==AVPlayerItemStatusFailed,!cell->_core.state().paused&&!cell->_core.state().pagingMotion)){
   DGDiagnostic(@"gallery.audio.retry",[NSString stringWithFormat:@"candidate=%lu code=%ld empty=%d early=%d",
      (unsigned long)cell->_core.gallery.index()+1,(long)player.error.code,(player.bufferedAhead<=0),canSwitch]);
   [cell discardPhotoSound];
   cell->_core.gallery.advance();
   [cell attachPhotoSound:std::isfinite(position)&&position>0?position:0];
   return;
  }
  if(std::isfinite(position)&&position>.05&&cell->_core.gallery.index()<cell->_core.gallery.count()){
   if(cell->_core.state().lastPlaybackTime==0)DGDiagnostic(@"gallery.audio.playing",nil);
   cell->_core.remember(position);
  }
  [cell watchPhotoSound:token];
 });
}
- (void)discardPhotoSound {
 ++_galleryAudioWatch;
 if(_musicLoopToken){[NSNotificationCenter.defaultCenter removeObserver:_musicLoopToken];_musicLoopToken=nil;}
 [_musicPlayer cancelPendingSeeks];
 [_musicPlayer close];_musicPlayer=nil;
}
- (void)resolvePhotoSound {
 if(!self.bridge||!_core.gallery.beginResolve())return;
 const NSUInteger request=++_galleryAudioRequest,generation=_generation;
 const std::string identifier=_work.id;
 __weak DGFeedCell *weak=self;
 NSString *operation=_work.musicID.empty()?@"detail":@"musicDetail";
 NSDictionary *parameters=@{@"id":Text(_work.musicID.empty()?_work.id:_work.musicID)};
 [self.bridge request:operation parameters:parameters completion:^(NSDictionary *result,NSString *error){
  DGFeedCell *cell=weak;
  if(!cell||request!=cell->_galleryAudioRequest||generation!=cell->_generation||cell->_work.id!=identifier)return;
  cell->_core.gallery.endResolve();
  std::vector<std::string> alternatives;
  std::string primary=String(result[@"url"]);
  for(id value in Array(result[@"urls"]))alternatives.emplace_back(String(value));
  for(NSDictionary *record in Array(result[@"items"])){
   if(String(record[@"id"])!=identifier)continue;
   primary=String(record[@"music"]);
   for(id value in Array(record[@"musicSources"]))alternatives.emplace_back(String(value));
  }
  const auto candidates=douglass::galleryAudioSources(primary,alternatives);
  const auto added=cell->_core.gallery.merge(candidates,!error);
  DGDiagnostic(@"gallery.audio.resolved",[NSString stringWithFormat:@"added=%lu failed=%d",(unsigned long)added,error!=nil]);
  if(cell->_core.state().active&&!cell->_core.state().paused&&!cell->_core.state().backgroundMode)[cell attachPhotoSound:cell->_core.state().lastPlaybackTime];
 }];
}
- (void)labels {
 [_liveHostAvatar remote:_work.isLive?Text(_work.avatar):@""];
 _following.hidden=_compact||_cleanScreen||!douglass::isFollowing(_work.followStatus);_author.text=[@"@" stringByAppendingString:Text(_work.author)];_caption.text=Text(_work.caption);NSMutableArray *meta=[NSMutableArray array];NSString *published=DGPublicationDateText(_work.publishedAt);if(published.length)[meta addObject:published];if(_work.location.empty()||(_work.locationKind!="ip"&&_work.locationKind!="IP属地"))[meta addObject:@"IP属地：未提供"];if(!_work.location.empty())[meta addObject:[NSString stringWithFormat:@"%@%@",(_work.locationKind=="ip"||_work.locationKind=="IP属地")?@"IP属地 ":@"作品发布地 ",Text(_work.location)]];_metadata.text=[meta componentsJoinedByString:@" · "];NSString *music=_work.musicTitle.empty()?@"作品原声":Text(_work.musicTitle),*by=_work.musicAuthor.empty()?Text(_work.author):Text(_work.musicAuthor);[_musicButton setTitle:[NSString stringWithFormat:@"♫ %@ · %@",music,by] forState:UIControlStateNormal];_likeCount.text=Text(douglass::compact(_work.likes));_commentCount.text=Text(douglass::compact(_work.comments));_collectCount.text=Text(douglass::compact(_work.collects));[_likeButton setImage:[UIImage systemImageNamed:_work.liked?@"heart.fill":@"heart" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium]] forState:UIControlStateNormal];_likeButton.tintColor=_work.liked?[UIColor colorWithRed:1 green:.25 blue:.38 alpha:1]:UIColor.whiteColor;[_collectButton setImage:[UIImage systemImageNamed:_work.collected?@"star.fill":@"star" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium]] forState:UIControlStateNormal];_collectButton.tintColor=_work.collected?[UIColor colorWithRed:1 green:.83 blue:.32 alpha:1]:UIColor.whiteColor;
}
- (void)attach:(DGPrepared*)prepared position:(double)position {
 if(prepared&&![prepared acquireLease])return;
 [self detach];if(!prepared)return;_prepared=prepared;_player=prepared.player;_slider.userInteractionEnabled=!prepared.needsBeginning;_cover.hidden=NO;
 double current=CMTimeGetSeconds(_player.currentTime);
 _clockTraceUntil=CACurrentMediaTime()+5;_clockTraceLast=0;
 _core.attached(position,current,prepared.needsBeginning,CACurrentMediaTime());
 if(_core.start.hasPosition())[_player pause];
 _slider.userInteractionEnabled=!_core.start.hasPosition();
 [self applyVideoGravityAnimated:NO];
 _playerLayer.player=_player;
 DGConfigureVideoAudioSession();
 if(_core.state().active&&!_core.state().backgroundMode&&!_core.state().pagingMotion)[_ambient item:_player imageView:nil];
 [_player addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
 _core.touchProgress(CACurrentMediaTime());_core.frameClock(_core.state().progressAt);_core.progressValue(-1);
 __weak DGFeedCell *weak=self;
 _loopToken=[NSNotificationCenter.defaultCenter addObserverForName:DGVideoDidPlayToEnd object:_player queue:nil
     usingBlock:^(NSNotification *event){[weak handlePlaybackEnd:event];}];
 [self updatePlaybackClock];
 if(_core.state().active&&!_core.state().backgroundMode){
  if(_core.state().paused)[self applyPendingPlaybackPosition];
  else{[self playCurrentVideo];[self queueWatchdogAfter:3];}
 }
}
- (void)resetPlaybackForWork:(NSString *)identifier {
 if(_work.photo()||![identifier isEqualToString:Text(_work.id)])return;
 _core.continuity.reset();
 DGDiagnostic(@"playback.rewind.mark",[NSString stringWithFormat:@"position=%.3f active=%d",CMTimeGetSeconds(_player.currentTime),_core.state().active]);
 _prepared.needsBeginning=YES;_core.remember(0);_core.progressValue(0);_core.touchProgress(CACurrentMediaTime());
 _core.start.position(0);
 if(_core.state().seeking||_core.state().dragging){
  ++_restartToken;_core.preview.cancel();_core.seek(NO);_core.drag(NO);_core.preview.released();
  [_player cancelPendingSeeks];[_generator cancelAllCGImageGeneration];_previewGlass.hidden=YES;
  [self cancelLoadingIndicator];
  _pause.hidden=!_core.state().paused;
 }
 [_slider stopFollowing];_slider.userInteractionEnabled=!_prepared.needsBeginning;_slider.value=0;_shownElapsed=0;_elapsed.text=TimeLabel(0);
 _danmakuTimeline.clearEmitted();[_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
}
- (void)handlePlaybackEnd:(NSNotification *)event {
 if(event.object!=_player)return;
 const auto observed=[self playbackObservation];const auto action=_core.ended(observed,_compact,[NSUserDefaults.standardUserDefaults boolForKey:@"douglass.autoScroll"]);
 double position=observed.seconds,duration=observed.duration;
 if(action==douglass::EndAction::ignore){DGDiagnostic(@"playback.end.ignored",[NSString stringWithFormat:@"position=%.3f duration=%.3f",position,duration]);return;}
 [_player pause];
 _core.start.suspend();
 if([_holdDiagnostics active])[_holdDiagnostics event:@"media_end" detail:[NSString stringWithFormat:@"position=%.3f duration=%.3f",position,duration]];
 if(action==douglass::EndAction::previewLoop){
  NSUInteger request=++_restartToken;__weak DGFeedCell *weak=self;__weak DGVideoPlayer *weakPlayer=_player;
  [_player seekToTime:kCMTimeZero completionHandler:^(BOOL finished){
   dispatch_async(dispatch_get_main_queue(),^{
    DGFeedCell *cell=weak;DGVideoPlayer *player=weakPlayer;
    if(!cell||!player||player!=cell->_player||request!=cell->_restartToken||!finished)return;
    cell->_danmakuTimeline.clearEmitted();
    [cell->_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [cell playVideoAllowingPreviewLoop:YES];
   });
  }];
  return;
 }
 [self resetPlaybackForWork:Text(_work.id)];
 if(action==douglass::EndAction::advance&&self.advanceAction&&self.advanceAction())return;
 if(!_core.state().paused&&!_core.state().pagingMotion)[self playCurrentVideo];
}
- (douglass::PlayerObservation)playbackObservation {
 douglass::PlayerObservation observed;
 observed.hasPlayer=_player!=nil;observed.ready=_player.status==AVPlayerItemStatusReadyToPlay;observed.failed=_player.status==AVPlayerItemStatusFailed;
 observed.rendered=_playerLayer.readyForDisplay;observed.rewind=_prepared.needsBeginning;observed.photo=_work.photo();observed.live=_work.isLive;
 observed.backgroundAudio=DGBackgroundAudioEnabled();observed.applicationActive=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
 observed.seconds=CMTimeGetSeconds(_player.currentTime);observed.duration=CMTimeGetSeconds(_player.duration);if(!std::isfinite(observed.duration)||observed.duration<=0)observed.duration=_work.duration;
 observed.currentRate=_player.rate;observed.activity=_player.timeControlStatus==AVPlayerTimeControlStatusPlaying?douglass::PlaybackActivity::playing:_player.timeControlStatus==AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate?douglass::PlaybackActivity::waiting:douglass::PlaybackActivity::paused;return observed;
}
- (void)playCurrentVideo {
 [self playVideoAllowingPreviewLoop:NO];
}
- (void)playVideoAllowingPreviewLoop:(BOOL)previewLoop {
 const auto &state=_core.state();
 const BOOL allowScrub=previewLoop&&state.dragging&&state.active&&!state.paused&&!state.seeking&&!state.pagingMotion&&_player;
 if(!allowScrub&&!_core.allows(douglass::PlayerTask::play,[self playbackObservation]))return;
 if(_prepared.needsBeginning&&!_core.start.hasPosition())_core.start.position(0);
 if(_core.start.hasPosition()){
  [_holdDiagnostics event:@"start_deferred" detail:@"reason=pending_position"];
  [self applyPendingPlaybackPosition];
  return;
 }
 const double desired=_core.desiredRate();
 const auto activity=_player.timeControlStatus==AVPlayerTimeControlStatusPlaying?douglass::PlaybackActivity::playing:
    (_player.timeControlStatus==AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate?douglass::PlaybackActivity::waiting:douglass::PlaybackActivity::paused);
 const BOOL ready=_player.status==AVPlayerItemStatusReadyToPlay;
 if(!_core.start.claimStart(ready,activity,_player.rate,desired,CACurrentMediaTime())){
  [_holdDiagnostics event:@"start_deferred" detail:ready?@"reason=already_playing_or_requested":@"reason=item_not_ready"];
  return;
 }
 DGDiagnostic(@"playback.start.command",[NSString stringWithFormat:@"position=%.3f rate=%.2f",CMTimeGetSeconds(_player.currentTime),desired]);
 [_holdDiagnostics commandRate:desired path:@"sgplayer"];
 [_player playImmediatelyAtRate:(float)desired];
 [_holdDiagnostics commandReturned];
}
- (void)applyPendingPlaybackPosition {
 if(!_core.allows(douglass::PlayerTask::position,[self playbackObservation]))return;
 const uint64_t ticket=_core.start.beginPosition();
 if(!ticket)return;

 const double target=_core.start.targetPosition();
 const BOOL rewinding=_prepared.needsBeginning;

 _core.seek(YES);[_player pause];NSUInteger request=++_restartToken;
 _slider.userInteractionEnabled=NO;
 DGDiagnostic(@"playback.position.begin",[NSString stringWithFormat:@"target=%.3f rewind=%d",target,rewinding]);
 if([_holdDiagnostics active])[_holdDiagnostics event:@"seek_begin" detail:[NSString stringWithFormat:@"target=%.3f rewind=%d",target,rewinding]];
 __weak DGFeedCell *weak=self;__weak DGVideoPlayer *weakPlayer=_player;
 [_player seekToTime:CMTimeMakeWithSeconds(target,600) completionHandler:^(BOOL finished){
  dispatch_async(dispatch_get_main_queue(),^{
   DGFeedCell *cell=weak;DGVideoPlayer *player=weakPlayer;
   if(!cell||!player||player!=cell->_player||request!=cell->_restartToken)return;
   if(!cell->_core.start.completePosition(ticket,finished))return;
   cell->_core.seek(NO);
   DGDiagnostic(@"playback.position.end",[NSString stringWithFormat:@"target=%.3f finished=%d",target,finished]);
    if([cell->_holdDiagnostics active])[cell->_holdDiagnostics event:@"seek_end" detail:[NSString stringWithFormat:@"target=%.3f finished=%d",target,finished]];
   if(!finished){if(cell->_core.state().active&&!cell->_core.state().paused&&!cell->_core.state().pagingMotion)[cell queueWatchdogAfter:1];return;}
   if(rewinding)cell->_prepared.needsBeginning=NO;
   cell->_slider.userInteractionEnabled=YES;cell->_core.completedSeek(target,CACurrentMediaTime());
   [cell applyPendingPlaybackQuality];
   if(cell->_core.state().active&&!cell->_core.state().paused){[cell playCurrentVideo];[cell displayFirstFrame];[cell queueWatchdogAfter:3];}
  });
 }];
}
- (void)observeValueForKeyPath:(NSString*)key ofObject:(id)object change:(NSDictionary*)change context:(void*)context {
 if(object==_playerLayer){__weak DGFeedCell *weak=self;dispatch_async(dispatch_get_main_queue(),^{[weak displayFirstFrame];});return;}
 __weak DGFeedCell *weak=self;__weak DGVideoPlayer *observed=object;
 dispatch_async(dispatch_get_main_queue(),^{
  DGFeedCell *self=weak;DGVideoPlayer *item=observed;
  if(!self||!item||item!=self->_player||self->_core.state().backgroundMode)return;
  if(item.status==AVPlayerItemStatusReadyToPlay){
   [self applyVideoGravity];self->_message.text=@"";
   if(self->_core.state().active){
    if(self->_core.state().paused)[self applyPendingPlaybackPosition];
    else[self playCurrentVideo];
   }
  }
  else if(item.status==AVPlayerItemStatusFailed)[self recover];
 });
}

- (void)displayFirstFrame {
 if(!_player||_prepared.needsBeginning||_core.start.hasPosition()||_core.state().seeking||_playerLayer.player!=_player||!_playerLayer.readyForDisplay)return;
 [self applyVideoGravity];
 if(_core.state().active&&!_core.state().receivedFirstFrame)[self setNeedsLayout];
 if(!_core.state().appInactive&&!_core.state().backgroundMode)[self clearBackgroundStill];
 _cover.hidden=YES;if(_spinnerPending||_loadingSpinner.isAnimating)[self cancelLoadingIndicator];
 if(_core.state().active&&!_core.state().receivedFirstFrame){
  _core.firstFrame();
  const double seconds=CMTimeGetSeconds(_player.currentTime);
  if(self.viewedAction&&_core.viewed(seconds,true,false))self.viewedAction();
  if(DGDiagnosticEnabled()){
   const double ahead=_player.bufferedAhead;
   DGDiagnostic(@"playback.first_frame",[NSString stringWithFormat:@"ms=%.0f preroll=%d source=%@ buffered_s=%.2f",(CACurrentMediaTime()-_core.state().firstFrameStarted)*1000,_prepared.warmed,_prepared.sourceKind,ahead]);
  }
 }
}
- (void)cancelLoadingIndicator {++_spinnerToken;_spinnerPending=NO;[_loadingSpinner stopAnimating];}
- (void)showLoadingIndicatorIfNeeded {
 if(_spinnerPending||_loadingSpinner.isAnimating)return;
 if(!_core.allows(douglass::PlayerTask::animate,[self playbackObservation])||!_player||_playerLayer.readyForDisplay||_message.text.length)return;
 _spinnerPending=YES;NSUInteger token=++_spinnerToken;__weak DGFeedCell *weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,480*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
  DGFeedCell *self=weak;if(!self||token!=self->_spinnerToken)return;
  self->_spinnerPending=NO;
  if(self->_core.state().active&&!self->_core.state().paused&&!self->_core.state().backgroundMode&&!self->_core.state().pagingMotion&&self->_player&&!self->_playerLayer.readyForDisplay&&!self->_message.text.length)[self->_loadingSpinner startAnimating];
 });
}
- (void)stagePreparedVideo {
 if(_core.state().active||_player||_work.photo()||_work.play.empty()||_core.state().backgroundMode)return;
 NSString *url=PlayerURL(_work);
 DGPrepared *prepared=PreparedForWork(_work,url,PoolKey(_work,url));
 if(!prepared||prepared.leases||prepared.retired||prepared.needsBeginning||!prepared.warmed)return;
 // Attach only a prepared source during the transition.
 [self attach:prepared position:0];
}
- (void)preparedVideoWarmed:(NSNotification *)note {
 DGPrepared *prepared=note.object;
 if(!_player&&self.window&&!_core.state().active&&!_core.state().backgroundMode&&!_core.state().appInactive&&
    [prepared.workIdentifier isEqualToString:Text(_work.id)])[self stagePreparedVideo];
}
- (void)prepareVisibleGalleryMotion {
 if(NSProcessInfo.processInfo.lowPowerModeEnabled)return;
 if(_work.photo()&&!_core.state().active&&!_core.state().appInactive&&!_core.state().backgroundMode){
  NSString *motion=[self selectedMotionURL];
  if(motion.length)[_galleryMotion prepareURL:motion];
 }
}
- (void)recover {
 if(!NSThread.isMainThread){__weak DGFeedCell *weak=self;dispatch_async(dispatch_get_main_queue(),^{[weak recover];});return;}
 AVAsset *asset=_player.asset;BOOL local=[asset isKindOfClass:AVURLAsset.class]&&[((AVURLAsset *)asset).URL isFileURL];
 auto plan=_core.recover([self playbackObservation],local,_work.play,_work.alternate,CACurrentMediaTime());
 if(plan.kind==douglass::RecoveryPlan::skip)return;
 if(plan.kind==douglass::RecoveryPlan::exhausted){DGDiagnostic(@"playback.exhausted",nil);[_loadingSpinner stopAnimating];[self stopWatchdog];_message.text=@"视频暂未加载成功，点击画面重试";return;}
 NSString *url=Text(plan.source);double pos=plan.position;
 DGDiagnostic(@"playback.retry",[NSString stringWithFormat:@"attempt=%u local=%d",plan.attempt,local]);
 if([_holdDiagnostics active])[_holdDiagnostics event:@"retry" detail:[NSString stringWithFormat:@"attempt=%u",plan.attempt]];
 DGPrepared *old=_prepared;
 DGPrepared *replacement=[[DGPrepared alloc]initWithURL:url];
 [self attach:replacement position:pos];
 // A failed pooled item must never be offered to the next cell or prewarmed again.
 if(old){ReleaseResources(ResourcePolicy.remove(old.resourceID));[old retire];}
 TrackResource(replacement,PoolKey(_work,PlayerURL(_work)),_work);
}
- (void)stopWatchdog {++_watchdogToken;_watchdogScheduled=NO;}
- (void)queueWatchdogAfter:(NSTimeInterval)delay {
 if(_watchdogScheduled||!_core.allows(douglass::PlayerTask::watchdog,[self playbackObservation]))return;
 _watchdogScheduled=YES;NSUInteger token=++_watchdogToken,generation=_generation;__weak DGFeedCell *weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  DGFeedCell *cell=weak;if(!cell||token!=cell->_watchdogToken||generation!=cell->_generation)return;cell->_watchdogScheduled=NO;
  const auto observed=[cell playbackObservation];if(observed.rendered)cell->_cover.hidden=YES;
  const auto action=cell->_core.watchdog(observed,CACurrentMediaTime());
  if(action==douglass::WatchdogAction::recover)[cell recover];
  else if(action==douglass::WatchdogAction::restart)[cell playCurrentVideo];
  [cell queueWatchdogAfter:1];
 });
}
- (void)updatePlaybackClock {
 const auto &state=_core.state();
 if(!_player||!state.active||state.pagingMotion||state.appInactive||state.backgroundMode){
  [_clock invalidate];_clock=nil;
  return;
 }
 if(_clock)return;
 __weak DGFeedCell *weak=self;
 _clock=[NSTimer timerWithTimeInterval:.25 repeats:YES block:^(NSTimer *timer){
  DGFeedCell *cell=weak;
  if(cell)[cell tick:cell->_player.currentTime];
 }];
 [NSRunLoop.mainRunLoop addTimer:_clock forMode:NSRunLoopCommonModes];
}
- (void)tick:(CMTime)time {
 auto observed=[self playbackObservation];
 [self syncDanmakuPlaybackWithActivity:observed.activity rate:observed.currentRate];
 if(!_core.allows(douglass::PlayerTask::tick,observed))return;
 const double seconds=CMTimeGetSeconds(time),duration=observed.duration;
 observed.seconds=seconds;
 const double now=CACurrentMediaTime();
 if(_core.state().active&&!_core.state().paused&&!_core.state().dragging&&!_core.state().seeking)[_slider followPlayer:_player duration:duration];
 const double displaySeconds=_core.continuity.displayPosition(seconds,now);
 const long elapsedSecond=std::isfinite(displaySeconds)&&displaySeconds>=0?(long)displaySeconds:0;
 const long durationSecond=std::isfinite(duration)&&duration>=0?(long)duration:0;
 if(_shownElapsed!=elapsedSecond){_shownElapsed=elapsedSecond;_elapsed.text=TimeLabel(elapsedSecond);}
 if(_shownDuration!=durationSecond){_shownDuration=durationSecond;_totalTime.text=TimeLabel(durationSecond);}
 if(!_core.state().receivedFirstFrame||_backgroundStill.contents)[self displayFirstFrame];
 if(self.recommendationWatchAction){
  if(const int strength=_core.takeRecommendationSignal(observed,now))self.recommendationWatchAction(strength);
 }
 if(_core.state().active&&!_core.state().paused&&!_core.state().seeking&&!_core.state().dragging&&std::isfinite(seconds)&&DGDiagnosticEnabled()){
  if(_core.state().lastPlaybackTime>seconds+.15)DGDiagnostic(@"playback.clock.backward",
      [NSString stringWithFormat:@"from=%.3f to=%.3f rate=%.2f",_core.state().lastPlaybackTime,seconds,_player.rate]);
  if(now<_clockTraceUntil&&now-_clockTraceLast>=.45){
   _clockTraceLast=now;
   DGDiagnostic(@"playback.clock",[NSString stringWithFormat:@"position=%.3f rate=%.2f waiting=%d",
       seconds,_player.rate,_player.timeControlStatus==AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate]);
  }
 }
 if(std::isfinite(displaySeconds)&&displaySeconds>=0)_core.remember(displaySeconds);
 if(_core.state().active&&!_core.state().paused&&!_core.state().seeking&&!_core.state().backgroundMode&&std::isfinite(seconds)){
  if(self.viewedAction&&_core.viewed(seconds,_playerLayer.readyForDisplay,false))self.viewedAction();
  if(_core.state().reportedView&&self.checkpointAction)self.checkpointAction();

  _core.observeProgress(seconds,now);
  [self updateDanmaku:seconds];
 }
}
- (double)currentPlaybackPosition {
    if(_prepared.needsBeginning)return 0;
 const CMTime time=_work.photo()?(_musicPlayer?_musicPlayer.currentTime:kCMTimeInvalid):(_player?_player.currentTime:kCMTimeInvalid);
 double seconds=CMTIME_IS_NUMERIC(time)?CMTimeGetSeconds(time):_core.state().lastPlaybackTime;
  if(!_work.photo())seconds=_core.continuity.displayPosition(seconds,CACurrentMediaTime());
    return std::isfinite(seconds)&&seconds>0?seconds:0;
}
- (BOOL)isPlaybackPaused{return _core.state().paused;}
- (BOOL)isPlaybackActive{return _core.state().active;}
- (BOOL)keepsDisplayAwake{return douglass::keepGalleryAwake(UIApplication.sharedApplication.applicationState==UIApplicationStateActive,_core.state().active,_work.photo(),_core.state().backgroundMode||_core.state().appInactive);}
- (void)restorePlaybackPosition:(double)seconds paused:(BOOL)paused {
     _core.continuity.reset();
    _core.remember(_prepared.needsBeginning?0:std::max(0.,seconds));_core.pause(paused,CACurrentMediaTime());_pause.hidden=!paused;
    [_galleryMotion setPlaybackPaused:paused];
    if(_work.duration>0)_slider.value=_core.state().lastPlaybackTime/_work.duration;
    if(_player){
     if(paused){
      [_player pause];
      _core.start.suspend();
     }
     const double current=CMTimeGetSeconds(_player.currentTime);
     if(_prepared.needsBeginning||(_core.state().lastPlaybackTime>.1&&(!std::isfinite(current)||fabs(current-_core.state().lastPlaybackTime)>.25))){
      if(_core.state().seeking){++_restartToken;[_player cancelPendingSeeks];_core.seek(NO);}
      _core.start.position(_core.state().lastPlaybackTime);
      [self applyPendingPlaybackPosition];
     }
    }
}
- (BOOL)hasFailedPlayback {
 return !_work.photo()&&!_work.isLive&&(_core.state().watchdogExhausted||_player.status==AVPlayerItemStatusFailed);
}
- (BOOL)hasRenderedMedia {
 if(_work.photo())return _photoIndex>=0&&_photoIndex<(NSInteger)_images.count&&_images[_photoIndex].image!=nil;
 return !_prepared.needsBeginning&&!_core.start.hasPosition()&&_playerLayer.player&&_playerLayer.readyForDisplay;
}
- (void)applyPagingDepth:(CGFloat)offset direction:(CGFloat)direction {
 if(_zoomActive)return;
 if(_compact||_cleanScreen||UIAccessibilityIsReduceMotionEnabled())offset=0;
 const CGFloat distance=sin(M_PI*std::clamp(fabs(offset),0.,1.))*direction;
 if(fabs(distance-_pagingDepth)<.0005)return;
 _pagingDepth=distance;
 const CGFloat video=distance*12;
 [CATransaction begin];
 [CATransaction setDisableActions:YES];
 _playerLayer.transform=CATransform3DMakeTranslation(0,video,0);
 _backgroundStill.transform=_playerLayer.transform;
 _cover.transform=_photos.transform=_photoBrowse.transform=CGAffineTransformMakeTranslation(0,video);
 _following.transform=_author.transform=CGAffineTransformMakeTranslation(0,distance*18);
 _sendDanmakuButton.transform=_author.transform;
 _caption.transform=_expandCaption.transform=CGAffineTransformMakeTranslation(0,distance*22);
 _metadata.transform=CGAffineTransformMakeTranslation(0,distance*26);
 _musicAvatarAnchor.transform=_musicButton.transform=CGAffineTransformMakeTranslation(0,distance*30);
 _rail.transform=_moreGlass.transform=CGAffineTransformMakeTranslation(0,distance*20);
 [CATransaction commit];
}
- (void)pagingInMotion:(BOOL)inMotion {
 if(!_core.paging(inMotion))return;
 [self updatePlaybackClock];
 if(!inMotion&&!_zoomActive)[self applyPagingDepth:0 direction:0];
 if(inMotion)[self finishHoldBoost:@"paging" restoreRate:YES];
 if(inMotion){[self cancelLoadingIndicator];[_slider stopFollowing];[self stopWatchdog];[_ambient active:NO];}
 [self syncDanmakuPlayback];
}
- (void)resetDanmakuForReturn {
 [_emittedSentDanmaku removeAllObjects];
 _replaySentDanmaku=YES;
 _danmakuTimeline.clearEmitted();
 [_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
}
- (void)active:(BOOL)value {
 if(!NSThread.isMainThread){__weak DGFeedCell *weak=self;dispatch_async(dispatch_get_main_queue(),^{[weak active:value];});return;}
 if(value)[self applyPendingPlaybackQuality];
 if(!value){if(_core.state().active)[self stopGalleryMotion];_galleryAutoMotionPage=NSNotFound;_galleryLiveGlass.hidden=YES;}
 BOOL changed=_core.state().active!=value;_core.activate(value);[self updatePlaybackClock];DGUpdateGalleryWake();if(value&&!_core.state().backgroundMode){if(!_work.photo()&&!_player&&!_work.id.empty())[self attach:Obtain(_work,true) position:_core.state().lastPlaybackTime];else if(_work.photo()&&!_musicPlayer)[self attachPhotoSound:_core.state().lastPlaybackTime];}if(value&&!_core.state().paused)[self showLoadingIndicatorIfNeeded];else [self cancelLoadingIndicator];if(!value||_core.state().backgroundMode||_core.state().pagingMotion)[_ambient item:nil imageView:nil];else if(!_work.photo())[_ambient item:_player imageView:nil];[_ambient active:value&&!_core.state().paused&&!_core.state().backgroundMode&&!_core.state().pagingMotion];if(_work.photo()&&value&&!_core.state().backgroundMode)[self loadPhotos];if(_work.photo()&&value&&!_core.state().backgroundMode)[_ambient item:nil imageView:_images.count?_images[MIN((NSUInteger)MAX(0,_photoIndex),_images.count-1)]:_cover];[self syncDanmakuPlayback];if(![_musicAvatar.layer animationForKey:@"album-spin"]){CABasicAnimation *spin=[CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];spin.fromValue=@0;spin.toValue=@(M_PI*2);spin.duration=9;spin.repeatCount=HUGE_VALF;[_musicAvatar.layer addAnimation:spin forKey:@"album-spin"];}DGFreezeLayer(_musicAvatar.layer,!value||_core.state().paused||_core.state().backgroundMode);
 if(value&&!_core.state().paused){
  if(_core.state().backgroundMode)return;
  if(_work.photo()&&self.viewedAction&&_core.viewed(0,true,true))self.viewedAction();
  if(changed||_core.state().foregroundRebind){_core.rebound(CACurrentMediaTime());if(_prepared.warming)[_player cancelPendingPrerolls];_core.touchProgress(CACurrentMediaTime());_core.frameClock(_core.state().progressAt);}
  if(!_core.state().dragging&&!_core.state().seeking&&(_player.rate==0||changed||_prepared.needsBeginning))[self playCurrentVideo];
  if(_musicPlayer&&(changed||_musicPlayer.timeControlStatus==AVPlayerTimeControlStatusPaused))[_musicPlayer playImmediatelyAtRate:1];
  if(_musicPlayer){
   if(changed)_core.gallery.progress.begin(CACurrentMediaTime(),CMTimeGetSeconds(_musicPlayer.currentTime));
   [self watchPhotoSound:++_galleryAudioWatch];
  }
  [self displayFirstFrame];if(!_core.state().pagingMotion){[self queueWatchdogAfter:3];}
 }else{
  ++_galleryAudioWatch;
  _core.start.suspend();
   [_slider stopFollowing];[self stopWatchdog];[_player pause];[_musicPlayer pause];
   if(!value){[self finishHoldBoost:@"cell_inactive" restoreRate:NO];[_holdDiagnostics finish:@"cell_inactive"];[_photoNavigator cancelBrowsing];}
 }

}
- (void)toggle {if(self.dismissCommentsAction){self.dismissCommentsAction();return;}if(_work.isLive){[self openLiveRoom];return;}if(DGMusicPlayer()){DGMusicStop();_core.pause(NO,CACurrentMediaTime());[_galleryMotion setPlaybackPaused:NO];[self active:YES];return;}if(_player.status==AVPlayerItemStatusFailed||_core.state().watchdogExhausted){_core.resetRecovery();[self recover];return;}_core.pause(!_core.state().paused,CACurrentMediaTime());[_galleryMotion setPlaybackPaused:_core.state().paused];_pause.hidden=!_core.state().paused;if(!_core.state().paused){_core.touchProgress(CACurrentMediaTime());_core.frameClock(_core.state().progressAt);}[self active:_core.state().active];}
- (BOOL)gestureRecognizer:(UIGestureRecognizer*)gesture shouldReceiveTouch:(UITouch*)touch {
 if(_work.isLive&&![gesture isKindOfClass:UITapGestureRecognizer.class])return NO;
 if([touch.view isDescendantOfView:_sendDanmakuButton])return NO;
 if(gesture==_workPan)return _cleanScreen&&!_compact&&!_core.state().pagingMotion&&
    ![touch.view isDescendantOfView:_moreGlass]&&!_photoNavigator.browsing;
 if(gesture==_workPinch)return !_compact&&!_core.state().pagingMotion&&!_photoNavigator.browsing&&!_core.state().dragging;
 if(_cleanScreen&&gesture!=_cleanShortcutHold&&[gesture isKindOfClass:UILongPressGestureRecognizer.class])return NO;
 if(_cleanShortcutHold.enabled&&[touch.view isDescendantOfView:_moreGlass])return gesture==_cleanShortcutHold;
 if([touch.view isDescendantOfView:_galleryLiveGlass])return NO;
 if(gesture==_edgeHold)return !_work.photo()&&[self canHoldBoost]&&[self isBoostEdge:[touch locationInView:self.contentView]];
 if(gesture==_actionHold&&!_work.photo()&&[self canHoldBoost]&&[self isBoostEdge:[touch locationInView:self.contentView]])return NO;
 if(self.dismissCommentsAction&&[gesture isKindOfClass:UITapGestureRecognizer.class])return NO;
 if(gesture==_danmakuTap){
  CGPoint point=[touch locationInView:_danmaku];
  DGDanmakuLabel *label=[_danmaku labelAtPoint:point];
  CGRect frame=(label.layer.presentationLayer?:label.layer).frame;
  _tappedDanmaku=label.plain;
  _tappedOwnDanmaku=point.x>=CGRectGetMaxX(frame)-23?label.ownIdentifier:nil;
  return _tappedDanmaku.length>0;
 }
 if([gesture isKindOfClass:UILongPressGestureRecognizer.class]){
  for(UIView *view=touch.view;view&&view!=self.contentView;view=view.superview)
   if(view==_caption||view==_author||view==_musicButton||view==_musicAvatar||view==_slider||view==_photoNavigator)return NO;
  return YES;
 }
 if([gesture isKindOfClass:UIPanGestureRecognizer.class])return YES;
 for(UIView *view=touch.view;view&&view!=self.contentView;view=view.superview)if([view isKindOfClass:UIControl.class]||view==_caption||view==_author||view==_musicAvatar||view==_rail||view==_moreGlass||view==_danmaku)return NO;return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer*)first shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer*)second{
 if((first==_workPan&&second==_workPinch)||(first==_workPinch&&second==_workPan))return YES;
 UIGestureRecognizer *other=first==_edgeHold?second:second==_edgeHold?first:nil;
 if([other isKindOfClass:UIScreenEdgePanGestureRecognizer.class])return YES;
 return ([first isKindOfClass:UILongPressGestureRecognizer.class]&&(second==_railShield||second==_moreShield))||
        ([second isKindOfClass:UILongPressGestureRecognizer.class]&&(first==_railShield||first==_moreShield));
}
- (void)absorbRail:(UIPanGestureRecognizer*)gesture{}
- (void)lock {[_locked removeAllObjects];for(UIView *v=self.superview;v;v=v.superview)if([v isKindOfClass:UIScrollView.class]&&((UIScrollView*)v).scrollEnabled){[_locked addObject:(UIScrollView*)v];((UIScrollView*)v).scrollEnabled=NO;}}
- (void)unlock {for(UIScrollView *v in _locked)v.scrollEnabled=YES;[_locked removeAllObjects];}
- (BOOL)canHoldBoost {
 const auto &state=_core.state();
 return self.window&&_player&&state.active&&!state.appInactive&&!state.backgroundMode&&!state.pagingMotion&&
     !state.dragging&&!state.seeking&&!_core.start.hasPosition()&&!_cleanScreen;
}
- (BOOL)isBoostEdge:(CGPoint)point {
 return point.x<56||point.x>self.contentView.bounds.size.width-80;
}
- (void)hold:(UILongPressGestureRecognizer*)g {
 CGPoint point=[g locationInView:self.contentView];
 if(g.state==UIGestureRecognizerStateBegan){
  if(_cleanScreen)return;
  if(g!=_edgeHold){
   if(self.actionMenuAction)self.actionMenuAction(point);
   return;
  }
  if(![self canHoldBoost]||!_player||_player.status==AVPlayerItemStatusFailed)return;
  const BOOL wasPaused=_core.state().paused;
  CFTimeInterval requestedAt=CACurrentMediaTime();
  const auto ticket=_core.boost.begin(point.y,DGHoldSpeed());
  if(DGDiagnosticEnabled()){
   [_holdDiagnostics finish:@"next_gesture"];
   _holdDiagnostics=[[DGHoldDiagnostics alloc] initWithPlayer:_player layer:_playerLayer];
   NSArray<AVAudioSessionPortDescription *> *outputs=AVAudioSession.sharedInstance.currentRoute.outputs;
   NSMutableArray<NSString *> *ports=[NSMutableArray array];
   for(AVAudioSessionPortDescription *port in outputs)if(port.portType.length)[ports addObject:port.portType];
   [_holdDiagnostics event:@"gesture_begin" detail:[NSString stringWithFormat:@"side=%@ paused=%d max=%.2f pitch=%@ source=%@ route=%@",
      point.x<56?@"left":@"right",wasPaused,_core.boost.maximum(),@"SGPlayer",
     _prepared.sourceKind?:@"unknown",ports.count?[ports componentsJoinedByString:@","]:@"none"]];
  }
  [self lock];
  [_boostFeedback prepare];
  [_boostFeedback impactOccurredWithIntensity:.72];
  [self applyHoldRate:ticket requestedAt:requestedAt];
  return;
 }
 if(g!=_edgeHold||!_core.boost.active())return;
 if(g.state==UIGestureRecognizerStateChanged){
  if(_cleanScreen)return;
  const auto change=_core.boost.move(point.y);
  if(!change)return;
  if([_holdDiagnostics active]){
   [_holdDiagnostics event:@"slide" detail:[NSString stringWithFormat:@"target=%.2f from=%.2f committed=%.2f dy_pt=%.1f",
     change->requestedRate,change->previousTarget,change->appliedRate,change->upward]];
   if(fabs(change->previousTarget-change->appliedRate)>.01)[_holdDiagnostics event:@"rate_skipped" detail:@"reason=gesture_moved"];
  }
  if(fabs(change->requestedRate-change->appliedRate)<.01&&!_core.boost.waiting())return;
  [self applyHoldRate:change->ticket requestedAt:CACurrentMediaTime()];
 }else if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){
  [self finishHoldBoost:g.state==UIGestureRecognizerStateEnded?@"released":@"cancelled" restoreRate:YES];
 }
}
- (void)finishHoldBoost:(NSString *)reason restoreRate:(BOOL)restoreRate {
 if(!_core.boost.active())return;
 _pendingBoostCheck.reset();
 const bool waiting=_core.boost.waiting();
 const bool skipped=_core.boost.end();
 NSString *detail=[@"reason=" stringByAppendingString:reason];
 if(skipped&&[_holdDiagnostics active])
  [_holdDiagnostics event:waiting?@"start_skipped":@"rate_skipped" detail:detail];
 [_holdDiagnostics endGesture:detail];
 if(restoreRate&&!waiting)[self updateHoldPlaybackRate:NO requestedAt:CACurrentMediaTime()];
 _speedBadge.hidden=YES;
 [self unlock];
}
- (void)applyHoldRate:(uint64_t)ticket requestedAt:(CFTimeInterval)requestedAt {
 const bool waiting=_core.boost.waiting();
 if(!_core.boost.pendingRate(ticket))return;
 if(![self canHoldBoost]){
  [_holdDiagnostics event:@"rate_skipped" detail:@"reason=playback_unavailable"];
  [self finishHoldBoost:@"playback_unavailable" restoreRate:!waiting];
  return;
 }
 const double position=CMTimeGetSeconds(_player.currentTime);
 const double duration=[self playbackObservation].duration;
 const double buffered=[_prepared.sourceKind isEqualToString:@"local"]?HUGE_VAL:_player.bufferedAhead;
 const double rate=_core.state().paused?0:std::max((double)_player.rate,_core.desiredRate());
 const auto speed=_core.boost.apply(ticket,rate,buffered,duration-position);
 if(!speed){
  if(CACurrentMediaTime()-requestedAt>=1.25){
   _pendingBoostCheck.reset();
   if(waiting)[self finishHoldBoost:@"buffer_timeout" restoreRate:NO];
   else{
    _core.boost.cancelPending();
    [_holdDiagnostics event:@"rate_skipped" detail:@"reason=buffer_timeout"];
   }
   return;
  }
  const bool firstCheck=_pendingBoostCheck!=ticket;
  _pendingBoostCheck=ticket;
  if(firstCheck&&waiting&&!_cleanScreen){
   _speedText.text=@"正在缓冲 · 松手取消";
   _speedBadge.hidden=NO;
  }
  if(firstCheck)[_holdDiagnostics event:@"buffer_wait" detail:@"waiting_for_forward_buffer"];
  __weak DGFeedCell *weak=self;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,80*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
   DGFeedCell *cell=weak;
   if(!cell||cell->_pendingBoostCheck!=ticket)return;
   [cell applyHoldRate:ticket requestedAt:requestedAt];
  });
  return;
 }
 _pendingBoostCheck.reset();
 const BOOL resumePaused=waiting&&_core.state().paused;
 if(waiting){
  if(DGMusicPlayer())DGMusicStop();
  _core.pause(NO,CACurrentMediaTime());
  _pause.hidden=YES;
 }
 [self updateHoldPlaybackRate:resumePaused requestedAt:requestedAt];
 const double applied=*speed;
 __weak DGFeedCell *weak=self;
 dispatch_async(dispatch_get_main_queue(),^{
  DGFeedCell *cell=weak;
  if(!cell||cell->_cleanScreen||!cell->_core.boost.active()||fabs(cell->_core.desiredRate()-applied)>.01)return;
  cell->_speedText.text=[NSString stringWithFormat:@"%.2f× · 上滑调速，松手恢复",applied];
  cell->_speedBadge.hidden=NO;
 });
}
- (void)updateHoldPlaybackRate:(BOOL)resumePaused requestedAt:(CFTimeInterval)requestedAt {
 const double desired=_core.desiredRate();
 if([_holdDiagnostics active])
  [_holdDiagnostics event:@"request" detail:[NSString stringWithFormat:@"target=%.2f gesture_ms=%.1f resume_paused=%d",
    desired,(CACurrentMediaTime()-requestedAt)*1000,resumePaused]];
 if(!_core.state().active||_core.state().paused||!_player||_core.state().dragging||_core.state().seeking){
  if([_holdDiagnostics active])
   [_holdDiagnostics event:@"blocked" detail:[NSString stringWithFormat:@"active=%d paused=%d player=%d dragging=%d seeking=%d",
     _core.state().active,_core.state().paused,_player!=nil,_core.state().dragging,_core.state().seeking]];
  return;
 }
 const auto action=_core.changeRate([self playbackObservation],resumePaused,CACurrentMediaTime());
 if(action==douglass::RateAction::blocked)return;
 if(action==douglass::RateAction::unchanged){
  [_holdDiagnostics event:@"skipped" detail:@"reason=rate_already_set"];
  return;
 }
 if(action==douglass::RateAction::start)[self playCurrentVideo];
 else {
  DGDeferPrerolls();
  [_holdDiagnostics commandRate:desired path:@"sgplayer"];
  if(_player.timeControlStatus!=AVPlayerTimeControlStatusPlaying)[_player playImmediatelyAtRate:(float)desired];
  else _player.rate=(float)desired;
  [_holdDiagnostics commandReturned];
 }
 if(resumePaused){
  DGFreezeLayer(_musicAvatar.layer,NO);
  [_ambient active:!_core.state().backgroundMode&&!_core.state().appInactive&&!_core.state().pagingMotion];
  [self showLoadingIndicatorIfNeeded];
  [self queueWatchdogAfter:3];
 }
 [self syncDanmakuPlayback];
}
- (void)expandCaption{
 CGFloat width=MAX(80,MIN(self.contentView.bounds.size.width-103,680));
 CGFloat full=ceil([Text(_work.caption)boundingRectWithSize:CGSizeMake(width,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:_caption.font} context:nil].size.height);
 if(!_captionExpanded&&full>self.contentView.bounds.size.height*.45){DGShowFullCaption(self.presenter,Text(_work.caption));return;}
 _captionExpanded=!_captionExpanded;
 [self setNeedsLayout];
 DGAnimate(.2,^{[self layoutIfNeeded];},nil);
}
- (void)copyCaption:(UILongPressGestureRecognizer*)g {if(g.state==UIGestureRecognizerStateBegan&&!_work.caption.empty())DGConfirmCopy(self.presenter,Text(_work.caption));}
- (void)saveCurrentFrame{
 UIViewController *host=self.presenter;if(!host)return;DGDiagnostic(@"frame.export.begin",[NSString stringWithFormat:@"photo=%d active=%d attached=%d",_work.photo(),_core.state().active,_player!=nil]);
 if(_frameExport){DGToast(host,@"正在保存此帧，请稍候");return;}
 CMTime time=kCMTimeInvalid;
 AVAsset *asset=nil;
 const BOOL live=_work.photo();
 if(live){
  if(![self selectedMotionURL].length)return;
  if(_motionPage==_photoIndex)asset=[_galleryMotion displayedFrameAssetAtTime:&time];
  if(!asset){
   UIImage *image=_photoIndex>=0&&_photoIndex<(NSInteger)_images.count?_images[_photoIndex].image:nil;
   if(image)DGSaveImage(host,image);else DGSaveURL(host,[self selectedImageURL],NO);
   return;
  }
 }else{
  if(!_player||!_playerLayer.readyForDisplay){DGToast(host,@"视频画面尚未就绪");return;}
  time=_player.currentTime;
  asset=_player.asset;
 }
 if(!CMTIME_IS_NUMERIC(time)){DGToast(host,@"暂时无法读取当前画面");return;}
 const CMTime tolerance=live?CMTimeMake(1,30):kCMTimeZero;
 DGHaptic();DGToast(host,@"正在保存此帧画面…");_frameExport=[[AVAssetImageGenerator alloc]initWithAsset:asset];_frameExport.appliesPreferredTrackTransform=YES;_frameExport.maximumSize=CGSizeMake(2160,2160);_frameExport.requestedTimeToleranceBefore=tolerance;_frameExport.requestedTimeToleranceAfter=tolerance;
 __weak DGFeedCell *weak=self;__weak UIViewController *owner=host;__weak AVAssetImageGenerator *request=_frameExport;
 [_frameExport generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:time]] completionHandler:^(CMTime requested,CGImageRef frame,CMTime actual,AVAssetImageGeneratorResult result,NSError *error){UIImage *image=frame?[UIImage imageWithCGImage:frame]:nil;dispatch_async(dispatch_get_main_queue(),^{DGFeedCell *cell=weak;if(!cell||cell->_frameExport!=request)return;cell->_frameExport=nil;if(image)DGSaveImage(owner,image);else DGToast(owner,@"此帧暂时无法保存，请稍后重试");});}];
}
- (void)saveMusic:(UILongPressGestureRecognizer*)g {if(g.state!=UIGestureRecognizerStateBegan)return;if(_work.music.empty()){DGToast(self.presenter,@"这条作品没有可保存的原声地址");return;}DGSaveAudio(self.presenter,Text(_work.music),_work.musicTitle.empty()?@"作品原声":Text(_work.musicTitle));}
- (void)download:(CGPoint)p {UIViewController *host=self.presenter;if(!host||host.presentedViewController)return;UIAlertController *menu=[UIAlertController alertControllerWithTitle:_work.photo()?@"保存图集":@"保存视频" message:nil preferredStyle:UIAlertControllerStyleActionSheet];if(_work.photo()){NSString *url=Text(_work.images[MIN((std::size_t)MAX(0,_photoIndex),_work.images.size()-1)]);[menu addAction:[UIAlertAction actionWithTitle:@"保存当前图片" style:UIAlertActionStyleDefault handler:^(UIAlertAction*a){DGSavePhotoBatch(host,@[url],@[[self selectedMotionURL]]);}]];NSMutableArray *urls=[NSMutableArray array];for(const auto &u:_work.images)[urls addObject:Text(u)];if(urls.count>1)[menu addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"保存全部 %lu 张图片",(unsigned long)urls.count] style:UIAlertActionStyleDefault handler:^(UIAlertAction*a){NSMutableArray *motions=[NSMutableArray array];for(const auto &motion:self->_work.imageMotions)[motions addObject:Text(motion)];DGSavePhotoBatch(host,urls,motions);}]];}else{NSString *url=Text(_work.play);[menu addAction:[UIAlertAction actionWithTitle:@"保存视频到相册" style:UIAlertActionStyleDefault handler:^(UIAlertAction*a){DGSaveURL(host,url,YES);}]];}[menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];menu.popoverPresentationController.sourceView=self.contentView;menu.popoverPresentationController.sourceRect=CGRectMake(p.x,p.y,1,1);[host presentViewController:menu animated:YES completion:nil];}
- (NSString *)selectedImageURL{return _work.images.empty()?@"":Text(_work.images[MIN((std::size_t)MAX(0,_photoIndex),_work.images.size()-1)]);}
- (NSString *)selectedMotionURL {
 return [self motionURLAtPage:_photoIndex];
}
- (NSString *)motionURLAtPage:(NSInteger)page {
 return page>=0&&(std::size_t)page<_work.imageMotions.size()?Text(_work.imageMotions[page]):@"";
}
- (void)stopGalleryMotion {
 [_galleryMotion stop];
 [_adjacentGalleryMotion stop];
 _motionPage=NSNotFound;
 _galleryLive.enabled=YES;
}
- (void)playGalleryMotion {
 NSString *url=[self selectedMotionURL];
 if(!_core.allows(douglass::PlayerTask::live,[self playbackObservation])||_galleryLiveGlass.hidden||_galleryMotion.playing||!url.length||_photoIndex<0||_photoIndex>=(NSInteger)_images.count)return;
 if(_core.state().paused){_core.pause(NO,CACurrentMediaTime());_pause.hidden=YES;[_musicPlayer playImmediatelyAtRate:1];[self watchPhotoSound:++_galleryAudioWatch];}
 _motionPage=_photoIndex;
 _galleryAutoMotionPage=_photoIndex;
 _galleryLive.enabled=NO;
 __weak DGFeedCell *weak=self;
 [_galleryMotion playURL:url inImage:_images[_photoIndex] completion:^(BOOL success){
  DGFeedCell *cell=weak;if(!cell)return;
  cell->_motionPage=NSNotFound;
  cell->_galleryLive.enabled=YES;
  if(!success)DGToast(cell.presenter,@"实况加载失败");
 }];
}
- (void)startGalleryMotionIfNeeded {
 if(_core.state().paused||_galleryLiveGlass.hidden||_galleryAutoMotionPage==_photoIndex||!self.window||_photos.dragging||_photos.tracking)return;
 const CGFloat width=_photos.bounds.size.width;
 if(width<=0||fabs(_photos.contentOffset.x/width-_photoIndex)>.18)return;
 [self playGalleryMotion];
}
- (void)prepareGalleryMotionAtPage:(NSInteger)page {
 if(!_core.state().active||_core.state().appInactive||_core.state().backgroundMode||_compact||_cleanScreen||_photoNavigator.browsing||page==_photoIndex)return;
 NSString *url=[self motionURLAtPage:page];
 if(url.length&&![_galleryMotion isPreparedForURL:url])[_adjacentGalleryMotion prepareURL:url];
}
- (void)comments {if(self.commentsAction)self.commentsAction();}
- (UIView *)authorTransitionSource {return _work.isLive?_liveHostAvatar:(_avatar.hidden?nil:_avatar);}
- (UIView *)musicTransitionSource {return _musicAvatarAnchor;}
- (BOOL)isWorkZoomed {return _zoomActive;}
- (void)applyWorkZoom {
 const CGFloat travel=MAX(.5,fabs(_workZoom-1))/2;
 const CGFloat maxX=CGRectGetWidth(_playerLayer.bounds)*travel;
 const CGFloat maxY=CGRectGetHeight(_playerLayer.bounds)*travel;
 _workZoomOffset.x=std::clamp(_workZoomOffset.x,-maxX,maxX);
 _workZoomOffset.y=std::clamp(_workZoomOffset.y,-maxY,maxY);
 const CGAffineTransform zoom=CGAffineTransformMake(_workZoom,0,0,_workZoom,_workZoomOffset.x,_workZoomOffset.y);
 [CATransaction begin];
 [CATransaction setDisableActions:YES];
 [_playerLayer setAffineTransform:zoom];
 [_backgroundStill setAffineTransform:zoom];
 [_cover.layer setAffineTransform:zoom];
 [_photos.layer setAffineTransform:zoom];
 [CATransaction commit];
}
- (void)resetWorkZoom {[self resetWorkZoomAnimated:NO];}
- (void)resetWorkZoomAnimated:(BOOL)animated {
 const BOOL wasZoomed=_zoomActive;
 if(!wasZoomed&&![_playerLayer animationForKey:@"work-zoom-reset"])return;
 animated=animated&&wasZoomed&&self.window&&!UIAccessibilityIsReduceMotionEnabled();
 CALayer *layers[]={_playerLayer,_backgroundStill,_cover.layer,_photos.layer};
 CATransform3D previous[4];
 for(NSUInteger i=0;i<4;++i){
  CALayer *layer=layers[i];
  previous[i]=layer?(layer.presentationLayer?:layer).transform:CATransform3DIdentity;
  [layer removeAnimationForKey:@"work-zoom-reset"];
 }
 if(!wasZoomed)return;
 _zoomActive=NO;
 _pinching=NO;
 _workZoom=1;
 _workZoomOffset=CGPointZero;
 [self applyWorkZoom];
 if(animated){
  const NSTimeInterval duration=DGDuration(.25);
  CAMediaTimingFunction *curve=DGTiming();
  for(NSUInteger i=0;i<4;++i){
   if(!layers[i]||CATransform3DIsIdentity(previous[i]))continue;
   CABasicAnimation *transition=[CABasicAnimation animationWithKeyPath:@"transform"];
   transition.fromValue=[NSValue valueWithCATransform3D:previous[i]];
   transition.toValue=[NSValue valueWithCATransform3D:CATransform3DIdentity];
   transition.duration=duration;
   transition.timingFunction=curve;
   [layers[i] addAnimation:transition forKey:@"work-zoom-reset"];
  }
 }
 [self cleanScreen:NO];
 _ambient.hidden=NO;
 _loadingSpinner.alpha=_message.alpha=1;
 [self setNeedsLayout];
 if(self.zoomChanged)self.zoomChanged();
}
- (void)beginWorkZoom {
 if(_zoomActive)return;
 const BOOL restoring=[_playerLayer animationForKey:@"work-zoom-reset"]!=nil;
 if(restoring){
  const CGAffineTransform visible=(_playerLayer.presentationLayer?:_playerLayer).affineTransform;
  _workZoom=MAX(.25,visible.a);
  _workZoomOffset=CGPointMake(visible.tx,visible.ty);
  [self resetWorkZoom];
  [self applyWorkZoom];
 }
 [self finishHoldBoost:@"zoom" restoreRate:YES];
 _pagingDepth=0;
 _zoomActive=YES;
 [self cleanScreen:YES];
 _ambient.hidden=YES;
 _loadingSpinner.alpha=_message.alpha=0;
 [self updateCleanShortcut];
 [self setNeedsLayout];
 if(self.zoomChanged)self.zoomChanged();
}
- (void)panWork:(UIPanGestureRecognizer *)gesture {
 if(gesture.state!=UIGestureRecognizerStateBegan&&gesture.state!=UIGestureRecognizerStateChanged)return;
 CGPoint delta=[gesture translationInView:self.contentView];
 [gesture setTranslation:CGPointZero inView:self.contentView];
 if(!_cleanScreen||_pinching||gesture.numberOfTouches!=1||_compact||_core.state().pagingMotion)return;
 [self beginWorkZoom];
 _workZoomOffset.x+=delta.x;
 _workZoomOffset.y+=delta.y;
 [self applyWorkZoom];
}
- (void)pinchWork:(UIPinchGestureRecognizer *)gesture {
 switch(gesture.state){
  case UIGestureRecognizerStateBegan:{
   if(_work.id.empty()||_core.state().pagingMotion||_compact||gesture.numberOfTouches<2)return;
   [self beginWorkZoom];
   _pinching=YES;
   _pinchAnchor=[gesture locationInView:self.contentView];
   [[fallthrough]];
  }
  case UIGestureRecognizerStateChanged:{
   // The last finger alone is not a new pinch midpoint.
   if(!_pinching||gesture.numberOfTouches!=2||!std::isfinite(gesture.scale))return;
   const CGPoint point=[gesture locationInView:self.contentView];
   const CGPoint center=_playerLayer.position;
   const CGFloat next=std::clamp(_workZoom*gesture.scale,.25,4.);
   const CGFloat relative=next/_workZoom;
   _workZoomOffset=CGPointMake(point.x-center.x-relative*(_pinchAnchor.x-center.x-_workZoomOffset.x),
                               point.y-center.y-relative*(_pinchAnchor.y-center.y-_workZoomOffset.y));
   _workZoom=next;
   _pinchAnchor=point;
   gesture.scale=1;
   [self applyWorkZoom];
   break;
  }
  case UIGestureRecognizerStateEnded:
  case UIGestureRecognizerStateCancelled:
  case UIGestureRecognizerStateFailed:
   _pinching=NO;
   break;
  default:break;
 }
}
- (void)profile {if(self.profileAction)self.profileAction();}
- (void)music {if(self.musicAction)self.musicAction();}
- (void)fill {DGHaptic();BOOL enabled=!DGBackgroundAudioEnabled();[NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"douglass.backgroundAudio"];[NSNotificationCenter.defaultCenter postNotificationName:@"DouGlassSettingsChanged" object:nil];DGToast(self.presenter,enabled?@"已开启后台音频播放":@"已关闭后台音频播放");}
- (void)updateCleanShortcut {
 if(self.isWorkZoomed){
  _cleanShortcutHold.enabled=NO;
  [_moreButton setImage:[UIImage systemImageNamed:@"rectangle.expand.vertical"] forState:UIControlStateNormal];
  _moreButton.accessibilityLabel=@"恢复原始大小";
  _moreButton.accessibilityHint=nil;
  _moreButton.accessibilityCustomActions=nil;
  [self updateVersionBadge];
  return;
 }
 const BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:DGCleanShortcutKey];
 if(_cleanShortcutHold.enabled!=enabled)_cleanShortcutHold.enabled=enabled;
 const BOOL settingsButton=!enabled||DGHasAppUpdate();
 NSString *symbol=settingsButton?@"ellipsis":(_cleanScreen?@"rectangle.expand.vertical":@"circle.dotted.circle");
 UIImageSymbolConfiguration *size=[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
 [_moreButton setImage:[UIImage systemImageNamed:symbol withConfiguration:size] forState:UIControlStateNormal];
 _moreButton.accessibilityLabel=settingsButton?@"更多设置":(_cleanScreen?@"恢复界面":@"一键清屏");
 _moreButton.accessibilityHint=settingsButton?nil:@"长按打开更多设置";
 _moreButton.accessibilityCustomActions=settingsButton?nil:@[_openMoreAccessibilityAction];
 [self updateVersionBadge];
}
- (void)updateVersionBadge {
 _updateDot.hidden=!DGHasAppUpdate()||self.isWorkZoomed;
 _moreButton.accessibilityValue=_updateDot.hidden?nil:@"有新版本";
}
- (BOOL)openMoreFromCleanShortcut {
 if(!_cleanShortcutHold.enabled||!self.moreAction||_moreGlass.hidden)return NO;
 DGHaptic();
 self.moreAction();
 return YES;
}
- (void)holdCleanShortcut:(UILongPressGestureRecognizer *)gesture {
 if(gesture.state==UIGestureRecognizerStateBegan)[self openMoreFromCleanShortcut];
}
- (void)more {
 if(self.isWorkZoomed){[self resetWorkZoomAnimated:YES];return;}
 if(_cleanShortcutHold.enabled){
  if(DGHasAppUpdate()&&[self openMoreFromCleanShortcut])return;
  if(self.cleanScreenAction)self.cleanScreenAction();
  return;
 }
 if(self.moreAction)self.moreAction();
 else [self download:CGPointMake(self.contentView.bounds.size.width-40,self.contentView.bounds.size.height-140)];
}
- (void)like {[self write:@"digg" add:!_work.liked];}
- (void)collect {[self write:@"favorite" add:!_work.collected];}
- (void)doubleLike:(UITapGestureRecognizer*)g {
 if(_work.isLive){[self openLiveRoom];return;}
 if(_cleanScreen)return;
 if(_cleanScreen)return;CGPoint point=[g locationInView:self.contentView];CGFloat angle=(arc4random_uniform(2)?1:-1)*(.16+arc4random_uniform(25)/100.);UIImageView *heart=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"heart.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:106 weight:UIImageSymbolWeightBold]]];heart.tintColor=[UIColor colorWithRed:1 green:.16 blue:.34 alpha:1];heart.bounds=CGRectMake(0,0,116,116);heart.center=point;heart.userInteractionEnabled=NO;heart.layer.shadowColor=UIColor.blackColor.CGColor;heart.layer.shadowOpacity=.15;heart.layer.shadowRadius=8;heart.transform=CGAffineTransformConcat(CGAffineTransformMakeRotation(angle),CGAffineTransformMakeScale(.25,.25));heart.alpha=0;[self.contentView addSubview:heart];
 DGAnimate(.22,^{heart.alpha=1;heart.transform=CGAffineTransformMakeRotation(angle);},^(BOOL done){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(DGDuration(.15)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{DGAnimate(.42,^{heart.alpha=0;heart.center=CGPointMake(point.x,point.y-75);heart.transform=CGAffineTransformConcat(CGAffineTransformMakeRotation(angle*.6),CGAffineTransformMakeScale(1.4,1.4));},^(BOOL done){[heart removeFromSuperview];});});});
 if(!_work.liked)[self write:@"digg" add:YES];else [[[UIImpactFeedbackGenerator alloc]initWithStyle:UIImpactFeedbackStyleLight]impactOccurred];
}
- (void)interactionChanged:(NSNotification *)note {
 NSDictionary *state=note.userInfo;if(String(state[@"id"])!=_work.id)return;_work.liked=[state[@"liked"]boolValue];_work.collected=[state[@"collected"]boolValue];_work.likes=Number(state[@"likes"]);_work.collects=Number(state[@"collects"]);[self labels];_likeButton.alpha=[state[@"pendingLike"]boolValue]?.75:1;_collectButton.alpha=[state[@"pendingCollect"]boolValue]?.75:1;
}
- (void)write:(NSString*)operation add:(BOOL)add {
 if(!self.bridge)return;DGOptimisticAction(self.bridge,self.presenter,@{@"id":Text(_work.id),@"liked":@(_work.liked),@"collected":@(_work.collected),@"likes":@(_work.likes),@"collects":@(_work.collects)},operation,add);
 UIButton *button=[operation isEqualToString:@"digg"]?_likeButton:_collectButton;[UIView animateWithDuration:.1 animations:^{button.transform=CGAffineTransformMakeScale(1.2,1.2);} completion:^(BOOL done){[UIView animateWithDuration:.18 animations:^{button.transform=CGAffineTransformIdentity;}];}];
}
- (void)refreshPhotoBrowse{
 UIImage *ready=_photoIndex>=0&&_photoIndex<(NSInteger)_images.count?_images[_photoIndex].image:nil;
 _photoBrowse.image=ready?:[_photoNavigator selectedThumbnail];
}
- (void)loadPhotos {
 if(_photos.bounds.size.width<=0||!_images.count)return;
 NSInteger page=MAX(0,MIN((NSInteger)_images.count-1,(NSInteger)llround(_photos.contentOffset.x/_photos.bounds.size.width)));
 if(page!=_photoIndex){
  _galleryAutoMotionPage=NSNotFound;
  [_galleryMotion stop];_motionPage=NSNotFound;_galleryLive.enabled=YES;
  if([_adjacentGalleryMotion isPreparedForURL:[self motionURLAtPage:page]]){
   DGImageMotion *previous=_galleryMotion;
   _galleryMotion=_adjacentGalleryMotion;
   _adjacentGalleryMotion=previous;
  } else [_adjacentGalleryMotion stop];
 }
 _photoIndex=page;
 if(_motionPage!=NSNotFound&&(_motionPage!=page||_photoNavigator.browsing))[self stopGalleryMotion];
 _galleryLiveGlass.hidden=!_core.state().active||_compact||_cleanScreen||_photoNavigator.browsing||![self selectedMotionURL].length;
 for(NSUInteger i=0;i<_images.count;i++)if(labs((long)i-page)>1)[_images[i] remote:@""];
 [_photoNavigator page:page];
 if(_core.state().active&&!_core.state().backgroundMode)[_ambient item:nil imageView:_images[page]];
 for(NSInteger i=MAX(0,page-1);i<=MIN((NSInteger)_images.count-1,page+1);++i)[_images[i] remote:Text(_work.images[i])];
 _photoCount.text=[NSString stringWithFormat:@"图文 %ld/%lu",(long)page+1,(unsigned long)_images.count];
 if(!_galleryLiveGlass.hidden&&!_galleryMotion.playing)[_galleryMotion prepareURL:[self selectedMotionURL]];
 [self startGalleryMotionIfNeeded];
 if(!_core.state().pagingMotion&&!_photos.dragging&&!_photos.decelerating&&!_photos.tracking){
  const NSInteger adjacent=[self motionURLAtPage:page+1].length?page+1:page-1;
  [self prepareGalleryMotionAtPage:adjacent];
 }
}
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
 if(scroll!=_photos||_photos.bounds.size.width<=0||!_images.count)return;
 const auto page=std::clamp((NSInteger)llround(_photos.contentOffset.x/_photos.bounds.size.width),(NSInteger)0,(NSInteger)_images.count-1);
 if(page!=_photoIndex)[self loadPhotos];
 else [self startGalleryMotionIfNeeded];
}
- (void)scrollViewWillEndDragging:(UIScrollView *)scroll withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)target {
 if(scroll!=_photos||!target||!_images.count||scroll.bounds.size.width<=0)return;
 CGFloat width=scroll.bounds.size.width;
 NSInteger index=std::clamp((NSInteger)llround(target->x/width),(NSInteger)0,(NSInteger)_images.count-1);
 *target=CGPointMake(index*width,0);
 [self prepareGalleryMotionAtPage:index];
}
- (void)settlePhotoPage {
 if(!_work.photo()||!_images.count||_photos.bounds.size.width<=0)return;
 CGFloat width=_photos.bounds.size.width;
 NSInteger index=std::clamp((NSInteger)llround(_photos.contentOffset.x/width),(NSInteger)0,(NSInteger)_images.count-1);
 [_photos setContentOffset:CGPointMake(index*width,0) animated:NO];
 [self loadPhotos];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll {if(scroll==_photos)[self settlePhotoPage];}
- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate {if(scroll==_photos&&!decelerate)[self settlePhotoPage];}
- (void)cacheFrame:(UIImage *)frame key:(NSNumber *)key{if(!frame)return;[_frameCache setObject:frame forKey:key cost:CGImageGetBytesPerRow(frame.CGImage)*CGImageGetHeight(frame.CGImage)];_core.preview.remember(key.longLongValue);}
- (UIImage *)closestFrame:(double)seconds{for(auto key:_core.preview.nearest(seconds)){UIImage *frame=[_frameCache objectForKey:@(key)];if(frame)return frame;}return nil;}
- (void)seekStart {
 if(!_core.beginScrub(_player!=nil,_prepared.needsBeginning))return;
 ++_restartToken;_core.preview.cancel();[_generator cancelAllCGImageGeneration];_core.drag(YES);_previewImage.image=nil;_previewGlass.hidden=YES;_core.preview.released();
}
- (void)preparePreview {
 if(!_generator&&_player.asset){_generator=[[AVAssetImageGenerator alloc]initWithAsset:_player.asset];_generator.appliesPreferredTrackTransform=YES;_generator.maximumSize=CGSizeMake(360,480);_generator.requestedTimeToleranceBefore=CMTimeMakeWithSeconds(.12,600);_generator.requestedTimeToleranceAfter=CMTimeMakeWithSeconds(.12,600);}
}
- (void)seekChange {
 if(!_core.state().dragging||_compact||!((DGTimeline *)_slider).scrubbing)return;
 _previewGlass.hidden=NO;
 double duration=CMTimeGetSeconds(_player.duration);
 if(!std::isfinite(duration)||duration<=0)duration=_work.duration;
 if(!std::isfinite(duration)||duration<=0)return;
 _core.preview.target(_slider.value*duration);
 const double seconds=_core.preview.target();
 UIImage *frame=[_frameCache objectForKey:@(llround(seconds*2))]?:[self closestFrame:seconds];
 if(frame&&_previewImage.image!=frame)_previewImage.image=frame;
 NSString *elapsed=TimeLabel(seconds);
 _previewTime.text=_previewImage.image?[NSString stringWithFormat:@"%@ / %@",elapsed,TimeLabel(duration)]:
     [NSString stringWithFormat:@"%@ · 正在取帧",elapsed];
 [self setNeedsLayout];[self requestPreview];
}
- (void)requestPreview {
 if(!_core.state().dragging||_core.preview.busy()||!_player)return;
 [self preparePreview];if(!_generator)return;_core.preview.busy(true);double wanted=_core.preview.target();
 NSUInteger generation=_generation,request=_core.preview.revision();__weak DGFeedCell *weak=self;
 // The thumbnail decoder is independent from the player shown on screen.
 [_generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:CMTimeMakeWithSeconds(wanted,600)]] completionHandler:^(CMTime requested,CGImageRef image,CMTime actual,AVAssetImageGeneratorResult result,NSError *error){
  UIImage *frame=image?[UIImage imageWithCGImage:image]:nil;
  dispatch_async(dispatch_get_main_queue(),^{DGFeedCell *cell=weak;if(!cell||generation!=cell->_generation||request!=cell->_core.preview.revision())return;
   cell->_core.preview.released();[cell cacheFrame:frame key:@(llround(wanted*2))];
   if(!cell->_core.state().dragging)return;
   if(frame&&cell->_core.preview.publish(wanted))cell->_previewImage.image=frame;
   if(cell->_core.preview.refresh(wanted))[cell requestPreview];
   else if(!frame&&!cell->_previewImage.image)cell->_previewTime.text=[NSString stringWithFormat:@"%@ · 暂未取得缩略图",TimeLabel(wanted)];
  });
 }];
}
- (void)finishScrubAt:(double)seconds {
 const BOOL seeking=_core.finishScrub(seconds,_player!=nil,CACurrentMediaTime());_previewGlass.hidden=YES;_core.preview.cancel();_core.preview.released();[_generator cancelAllCGImageGeneration];
 if(!seeking){[self playCurrentVideo];return;}
 [_player pause];
 [_slider stopFollowing];
 _core.start.suspend();
 [self syncDanmakuPlayback];
 [self cancelLoadingIndicator];
 _slider.userInteractionEnabled=NO;

 const NSUInteger request=++_restartToken;
 __weak DGFeedCell *weak=self;__weak DGVideoPlayer *weakPlayer=_player;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,180*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
  DGFeedCell *cell=weak;
  if(!cell||request!=cell->_restartToken||!cell->_core.state().seeking)return;
  const auto &state=cell->_core.state();
  if(state.active&&!state.appInactive&&!state.backgroundMode&&!state.pagingMotion){
   cell->_pause.hidden=YES;
   [cell->_loadingSpinner startAnimating];
  }
 });
 [_player seekToTime:CMTimeMakeWithSeconds(seconds,600) completionHandler:^(BOOL finished){
  dispatch_async(dispatch_get_main_queue(),^{[weak completeScrubRequest:request player:weakPlayer finished:finished];});
 }];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{
  DGFeedCell *cell=weak;
  if(!cell||request!=cell->_restartToken||!cell->_core.state().seeking)return;
  [cell->_player cancelPendingSeeks];
  [cell completeScrubRequest:request player:weakPlayer finished:NO];
 });
}
- (void)completeScrubRequest:(NSUInteger)request player:(DGVideoPlayer *)player finished:(BOOL)finished {
 if(!player||player!=_player||request!=_restartToken||!_core.state().seeking)return;
 ++_restartToken;
 const double position=CMTimeGetSeconds(player.currentTime);
 const double duration=CMTimeGetSeconds(player.duration);
 const CFTimeInterval now=CACurrentMediaTime();
 const BOOL resumePaused=finished&&_core.state().paused;
 _core.completedScrub(position,finished,now);
 _slider.userInteractionEnabled=YES;
 [self cancelLoadingIndicator];
 _pause.hidden=!_core.state().paused;
 if(std::isfinite(position)&&std::isfinite(duration)&&duration>0)_slider.value=position/duration;
 if(std::isfinite(position)&&position>=0){
  _shownElapsed=(long)position;
  _elapsed.text=TimeLabel(position);
 }
 if(!finished&&_core.state().active&&!_core.state().appInactive&&!_core.state().backgroundMode&&
    !_core.state().pagingMotion&&self.window)DGToast(self.presenter,@"进度跳转失败，可再次拖动");
 [self applyPendingPlaybackQuality];
 if(resumePaused&&_core.state().active)[self active:YES];
 else [self playCurrentVideo];
}
- (void)seekCancel{
 if(!_core.state().dragging)return;
 _core.drag(NO);_core.seek(NO);_previewGlass.hidden=YES;_core.preview.cancel();_core.preview.released();[_generator cancelAllCGImageGeneration];
 double duration=CMTimeGetSeconds(_player.duration),position=CMTimeGetSeconds(_player.currentTime);if(std::isfinite(duration)&&duration>0&&std::isfinite(position))_slider.value=position/duration;
 _core.touchProgress(CACurrentMediaTime());[self applyPendingPlaybackQuality];[self playCurrentVideo];
}
- (void)seekEnd {
 if(!_core.state().dragging)return;
 double duration=CMTimeGetSeconds(_player.duration);if(!std::isfinite(duration)||duration<=0)duration=_work.duration;
 _danmakuTimeline.clearEmitted();[_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
 [self finishScrubAt:std::isfinite(duration)&&duration>0?_slider.value*duration:NAN];
}
- (double)videoDuration {
 if(_work.photo()||_work.isLive)return 0;
 const double duration=CMTimeGetSeconds(_player.duration);
 return std::isfinite(duration)&&duration>0?duration:_work.duration;
}
- (void)seekToCommentTime:(double)seconds {
 const double duration=[self videoDuration];
 if(!_player||!std::isfinite(duration)||duration<=0||seconds<0||seconds>duration)return;
 [self seekStart];
 if(!_core.state().dragging)return;
 _danmakuTimeline.clearEmitted();[_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
 _slider.value=seconds/duration;
 [self finishScrubAt:seconds];
}
- (void)settingsChanged {[self updatePlaybackControlsGlass];[self updateCleanShortcut];_fill=[NSUserDefaults.standardUserDefaults boolForKey:@"douglass.fillPortrait"];[self applyVideoGravityAnimated:YES];DGConfigureVideoAudioSession();[self setNeedsLayout];[self emojiReady];BOOL state=DGBackgroundAudioEnabled();if(_backgroundSoundState!=state){_backgroundSoundState=state;[UIView transitionWithView:_fillButton duration:.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{[self->_fillButton setImage:[UIImage systemImageNamed:state?@"headphones.circle.fill":@"headphones"] forState:UIControlStateNormal];} completion:nil];[UIView animateWithDuration:.12 animations:^{self->_fillButton.transform=CGAffineTransformMakeScale(1.15,1.15);} completion:^(BOOL done){[UIView animateWithDuration:.18 animations:^{self->_fillButton.transform=CGAffineTransformIdentity;}];}];}else [_fillButton setImage:[UIImage systemImageNamed:state?@"headphones.circle.fill":@"headphones"] forState:UIControlStateNormal];id enabled=[NSUserDefaults.standardUserDefaults objectForKey:@"douglass.danmaku"];_danmaku.hidden=_cleanScreen||(enabled&&![enabled boolValue]);if(_danmaku.hidden)[_danmaku.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];if(_core.state().active&&!_core.state().paused&&!_core.boost.active()){if(fabs(_player.rate-_core.state().rate)>.01&&_player.rate>0){_player.rate=_core.state().rate;}if(fabs(_musicPlayer.rate-_core.state().rate)>.01&&_musicPlayer.rate>0)_musicPlayer.rate=_core.state().rate;}}
- (void)updatePlaybackControlsGlass {
    NSNumber *preference=[NSUserDefaults.standardUserDefaults objectForKey:DGPlaybackControlsGlassKey];
    const BOOL enabled=!preference||preference.boolValue;
    if(!_playbackControlsEffect)_playbackControlsEffect=_rail.effect;
    for(UIVisualEffectView *surface in @[_rail,_moreGlass]){
        if(enabled){
            if(!surface.effect){
                surface.effect=_playbackControlsEffect;
                DGStyleGlass(surface,NO);
            }
        }else if(surface.effect){
            surface.effect=nil;
            DGUnstyleGlass(surface);
        }
    }
}
- (void)composeDanmaku {
 UIViewController *host=self.presenter;
 if(!host||host.presentedViewController||_work.id.empty()||!_core.state().active||_sendingDanmaku)return;
 NSString *workID=Text(_work.id);
 const double offset=[self currentPlaybackPosition];
 const NSUInteger generation=_generation;
 const BOOL wasPaused=_core.state().paused;
 [self finishHoldBoost:@"danmaku_input" restoreRate:YES];
 _core.pause(YES,CACurrentMediaTime());
 [self active:YES];
 UIAlertController *editor=[UIAlertController alertControllerWithTitle:@"发弹幕" message:TimeLabel(offset)
     preferredStyle:UIAlertControllerStyleAlert];
 objc_setAssociatedObject(editor,&DanmakuEditorKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 [editor addTextFieldWithConfigurationHandler:^(UITextField *field){
  field.placeholder=@"输入弹幕";
  if([self->_danmakuDraftWork isEqualToString:workID])field.text=self->_danmakuDraft;
 }];
 __weak DGFeedCell *weak=self;
 void (^resume)(BOOL)=^(BOOL shouldPlay){
  DGFeedCell *cell=weak;
  if(!cell||generation!=cell->_generation||!shouldPlay)return;
  cell->_core.pause(NO,CACurrentMediaTime());
  cell->_pause.hidden=YES;
  cell->_core.start.suspend();
  if(cell->_core.state().active&&!cell->_core.state().appInactive&&!cell->_core.state().backgroundMode)[cell active:YES];
  [NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
 };
 [editor addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){resume(!wasPaused);}]];
 __weak UIAlertController *weakEditor=editor;
 [editor addAction:[UIAlertAction actionWithTitle:@"发送" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  DGFeedCell *cell=weak;
  if(!cell||generation!=cell->_generation||cell->_sendingDanmaku)return;
  NSString *draft=[weakEditor.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(!draft.length){resume(!wasPaused);return;}
  cell->_danmakuDraft=draft;cell->_danmakuDraftWork=workID;
  if(draft.length>100){resume(!wasPaused);DGToast(host,@"弹幕最多 100 字");return;}
  cell->_sendingDanmaku=YES;
  NSString *scope=DGCurrentFeedScope();
  NSString *cacheKey=SentDanmakuKey(workID);
  [cell.bridge request:@"danmakuPublish" parameters:@{@"id":workID,@"text":draft,@"offset":@(llround(offset*1000))} completion:^(NSDictionary *result,NSString *error){
   DGFeedCell *current=weak;
   if(!current)return;
   current->_sendingDanmaku=NO;
   if(error||![result[@"ok"] boolValue]){resume(!wasPaused);DGToast(host,error?:@"平台未确认弹幕");return;}
   NSString *identifier=Text(String(result[@"id"]));
   if(![scope isEqualToString:DGCurrentFeedScope()])return;
   SaveDanmakuReceipt(identifier,YES);
   NSString *key=identifier.length?identifier:NSUUID.UUID.UUIDString;
   NSDictionary *sent=@{@"id":identifier,@"key":key,@"text":draft,@"offset":@(offset),@"own":@YES};
   NSMutableArray *cached=[[SentDanmakuCache() objectForKey:cacheKey] mutableCopy]?:[NSMutableArray array];
   if(cached.count>=40)[cached removeObjectAtIndex:0];
   [cached addObject:sent];
   [SentDanmakuCache() setObject:cached.copy forKey:cacheKey];
   if(generation!=current->_generation)return;
   current->_danmakuDraft=nil;current->_danmakuDraftWork=nil;
   resume(YES);
   if(!current->_emittedSentDanmaku)current->_emittedSentDanmaku=[NSMutableSet set];
   [current->_emittedSentDanmaku addObject:key];
   [current showDanmaku:sent lane:0 immediate:YES];
   if(!identifier.length)DGToast(host,@"已发送，平台未返回可删除的弹幕标识");
  }];
 }]];
 [host presentViewController:editor animated:YES completion:nil];
}
- (void)copyDanmaku:(UITapGestureRecognizer *)gesture {
 if(gesture.state!=UIGestureRecognizerStateRecognized)return;
 NSString *text=_tappedDanmaku,*identifier=_tappedOwnDanmaku;
 _tappedDanmaku=nil;_tappedOwnDanmaku=nil;
 if(!identifier.length){if(text.length)DGConfirmTextCopy(self.presenter,text,@"复制这条弹幕？",@"弹幕已复制");return;}
 UIViewController *host=self.presenter;
 if(!host||host.presentedViewController)return;
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"删除这条弹幕？" message:nil preferredStyle:UIAlertControllerStyleAlert];
 [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 __weak DGFeedCell *weak=self;
 [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
  DGFeedCell *cell=weak;
  if(!cell)return;
  NSString *scope=DGCurrentFeedScope();
  NSString *cacheKey=SentDanmakuKey(Text(cell->_work.id));
  [cell.bridge request:@"danmakuDelete" parameters:@{@"id":identifier} completion:^(NSDictionary *result,NSString *error){
   if(error||![result[@"ok"] boolValue]){DGToast(host,error?:@"平台未确认删除");return;}
   if([scope isEqualToString:DGCurrentFeedScope()]){
    SaveDanmakuReceipt(identifier,NO);
    NSArray *cached=[SentDanmakuCache() objectForKey:cacheKey];
    [SentDanmakuCache() setObject:[cached filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *row,NSDictionary *bindings){
     return ![row[@"id"] isEqualToString:identifier];
    }]]?:@[] forKey:cacheKey];
   }
   DGFeedCell *current=weak;
   if(!current)return;
   if(!current->_deletedDanmaku)current->_deletedDanmaku=[NSMutableSet set];
   [current->_deletedDanmaku addObject:identifier];
   for(DGDanmakuLabel *label in current->_danmaku.subviews.copy)
    if([label.ownIdentifier isEqualToString:identifier])[label removeFromSuperview];
  }];
 }]];
 [host presentViewController:alert animated:YES completion:nil];
}
- (void)emojiReady{for(DGDanmakuLabel *label in _danmaku.subviews){DGRenderDanmaku(label,label.plain,label.emoticons);[label refreshAppearance];}[self syncDanmakuPlayback];}
- (void)syncDanmakuPlayback{
 const auto observed=[self playbackObservation];
 [self syncDanmakuPlaybackWithActivity:observed.activity rate:observed.currentRate];
}
- (void)syncDanmakuPlaybackWithActivity:(douglass::PlaybackActivity)activity rate:(double)rate {
 double speed=_core.danmakuRate(activity,rate);
 DGSetLayerPlaybackRate(_danmaku.layer,speed);
 [_danmaku adaptive:[NSUserDefaults.standardUserDefaults boolForKey:@"douglass.danmaku.adaptive"] playing:speed>0];
}
- (void)updateDanmaku:(double)seconds {
 if(_danmaku.hidden||_work.photo()||!self.bridge)return;
 NSArray<NSDictionary *> *sent=[SentDanmakuCache() objectForKey:SentDanmakuKey(Text(_work.id))];
 NSUInteger replayLane=0;
 for(NSDictionary *row in sent.reverseObjectEnumerator){
  NSString *key=row[@"key"];
  const double offset=[row[@"offset"] doubleValue];
  if(offset>seconds+.2||(!_replaySentDanmaku&&offset<seconds-1.2)||[_emittedSentDanmaku containsObject:key])continue;
  if(!_emittedSentDanmaku)_emittedSentDanmaku=[NSMutableSet set];
  [_emittedSentDanmaku addObject:key];
  if(replayLane<2)[self showDanmaku:row lane:replayLane++ immediate:YES];
 }
 _replaySentDanmaku=NO;
 if(const auto requested=_danmakuTimeline.requestWindow(seconds)){
  const auto window=*requested;
  NSUInteger generation=_generation;
  __weak DGFeedCell *weak=self;
  [self.bridge request:@"danmaku" parameters:@{@"id":Text(_work.id),@"from":@(window*30000),@"to":@((window+1)*30000),
     @"duration":@(MAX(30000.,_work.duration*1000))} completion:^(NSDictionary *result,NSString *error){
   DGFeedCell *cell=weak;
   if(!cell||generation!=cell->_generation)return;
   NSMutableArray *payload=[NSMutableArray array];
   std::vector<douglass::DanmakuSample> samples;
   for(id row in (error?@[]:Array(result[@"items"]))){
    if(![row isKindOfClass:NSDictionary.class])continue;
    id text=row[@"text"],offset=row[@"offset"];
    const bool hasText=[text isKindOfClass:NSString.class]&&[text length]>0;
    const double when=[offset respondsToSelector:@selector(doubleValue)]?[offset doubleValue]:0;
    samples.push_back({when,String(row[@"id"]),hasText});
    [payload addObject:row];
   }
   if(cell->_danmakuTimeline.acceptWindow(window,samples))cell->_danmakuItems=payload;
  }];
 }
 if(!_danmakuTimeline.ready(seconds))return;
 double font=[NSUserDefaults.standardUserDefaults doubleForKey:@"douglass.danmaku.size"];
 if(font<12||font>28)font=14;
 const auto lanes=(std::size_t)MAX(1,(NSInteger)(_danmaku.bounds.size.height/(font+12)));
 const CGFloat area=_danmaku.bounds.size.width;
 const CFTimeInterval now=[_danmaku.layer convertTime:CACurrentMediaTime() fromLayer:nil];
 std::vector<unsigned char> occupied(lanes,0);
 for(DGDanmakuLabel *label in _danmaku.subviews){
  if(label.tag<0||(std::size_t)label.tag>=lanes)continue;
  CALayer *presentation=label.layer.presentationLayer;
  CGRect frame=presentation?presentation.frame:label.frame;
  if(douglass::danmakuBlocksLane(now-label.born,CGRectGetMaxX(frame),area))occupied[label.tag]=1;
 }
 for(const auto &placement:_danmakuTimeline.place(seconds,occupied)){
  NSDictionary *row=_danmakuItems[placement.row];
  if([_emittedSentDanmaku containsObject:row[@"id"]])continue;
  [self showDanmaku:row lane:placement.lane immediate:NO];
 }
}
- (void)showDanmaku:(NSDictionary *)row lane:(NSUInteger)lane immediate:(BOOL)immediate {
 NSString *identifier=Text(String(row[@"id"]));
 if([_deletedDanmaku containsObject:identifier])return;
 const BOOL own=[row[@"own"]boolValue]||DanmakuReceipt(identifier);
 if(own&&identifier.length)
  for(DGDanmakuLabel *visible in _danmaku.subviews)if([visible.ownIdentifier isEqualToString:identifier])return;
 const CGFloat area=_danmaku.bounds.size.width;
 if(_danmaku.hidden||area<=0)return;
 double font=[NSUserDefaults.standardUserDefaults doubleForKey:@"douglass.danmaku.size"];
 if(font<12||font>28)font=14;
 DGDanmakuLabel *label=[DGDanmakuLabel new];
 label.own=own;
 label.ownIdentifier=own?identifier:nil;
 label.plain=row[@"text"];
 label.emoticons=Array(row[@"emoticons"]);
 DGRenderDanmaku(label,label.plain,label.emoticons);
 label.tag=lane;
 label.born=[_danmaku.layer convertTime:CACurrentMediaTime() fromLayer:nil];
 [label sizeToFit];
 const CGFloat padding=own?10+(identifier.length?22:0):0;
 const CGFloat width=MIN(own?MAX(1,area-16):900,label.bounds.size.width+padding);
 const CGFloat start=immediate?MAX(0,area-width-8):area;
 label.frame=CGRectMake(start,lane*(font+12),width,font+8);
 [_danmaku addSubview:label];
 const double duration=douglass::danmakuDuration(width,area)*(start+width)/(area+width);
 [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionCurveLinear|UIViewAnimationOptionAllowUserInteraction animations:^{
  label.frame=CGRectOffset(label.frame,-start-width,0);
 } completion:^(BOOL done){[label removeFromSuperview];}];
}
- (void)dealloc {_core.activate(NO);DGUpdateGalleryWake();[_playerLayer removeObserver:self forKeyPath:@"readyForDisplay"];[NSNotificationCenter.defaultCenter removeObserver:self];[self unlock];[self detach];}
@end
CGFloat DGFeedNotificationTop(UIViewController *host){
 CGFloat top=0;for(DGFeedCell *cell in MediaCells().allObjects)if(cell.presenter==host)top=MAX(top,[cell notificationTopInView:host.view]);return top;
}


void DGSaveCurrentFrame(UIViewController *host){for(DGFeedCell *cell in MediaCells().allObjects)if((cell.presenter==host||cell.presenter.navigationController==host)&&cell.window&&[cell isPlaybackActive]){[cell saveCurrentFrame];return;}DGToast(host,@"没有正在显示的作品画面");}
