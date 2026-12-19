#pragma once
#import "DGCommon.h"
@interface DGFeedCell : UICollectionViewCell
@property(nonatomic,copy) void (^commentsAction)(void);
@property(nonatomic,copy) void (^profileAction)(void);
@property(nonatomic,copy) dispatch_block_t liveRoomAction;
@property(nonatomic,copy) void (^musicAction)(void);
@property(nonatomic,copy) void (^moreAction)(void);
@property(nonatomic,copy) void (^cleanScreenAction)(void);
@property(nonatomic,copy) dispatch_block_t zoomChanged;
@property(nonatomic,copy) void (^actionMenuAction)(CGPoint point);
@property(nonatomic,copy) void (^dismissCommentsAction)(void);
@property(nonatomic,copy) BOOL (^advanceAction)(void);
@property(nonatomic,copy) void (^viewedAction)(void);
@property(nonatomic,copy) void (^checkpointAction)(void);
@property(nonatomic,copy) void (^recommendationWatchAction)(int strength);
@property(nonatomic,strong) DGBridge *bridge;
@property(nonatomic,weak) UIViewController *presenter;
- (void)display:(const Work &)work;
- (void)setAuthorBroadcasting:(BOOL)broadcasting;
- (void)applyPlaybackQuality;
- (NSString *)workIdentifier;
- (void)displayPendingRecord:(NSDictionary *)record;
- (void)active:(BOOL)active;
- (void)compact:(BOOL)compact;
- (void)cleanScreen:(BOOL)clean;
- (void)mediaHeight:(CGFloat)height;
- (void)mediaHeight:(CGFloat)height animationDuration:(NSTimeInterval)duration;
- (void)mediaHeight:(CGFloat)height animationDuration:(NSTimeInterval)duration alongsidePanel:(BOOL)alongsidePanel;
- (void)interactiveMediaHeight:(CGFloat)height;
- (void)syncCommentVideoToHeight:(CGFloat)height progress:(CGFloat)progress;
- (void)finishCommentVideoSync;
- (void)enterBackgroundKeepingPlayback:(BOOL)keep;
- (void)leaveBackground;
- (void)suspendForegroundWork;
- (NSString *)selectedImageURL;
- (NSString *)selectedMotionURL;
- (void)saveCurrentFrame;
- (void)releaseUnusedResources;
- (void)discardInactiveMedia;
- (BOOL)isWorkZoomed;
- (void)resetWorkZoom;
- (UIView *)authorTransitionSource;
- (UIView *)musicTransitionSource;
- (void)pagingInMotion:(BOOL)inMotion;
- (void)resetDanmakuForReturn;
- (void)applyPagingDepth:(CGFloat)offset direction:(CGFloat)direction;
- (BOOL)hasRenderedMedia;
- (BOOL)hasFailedPlayback;
- (void)stagePreparedVideo;
- (void)prepareVisibleGalleryMotion;
- (double)currentPlaybackPosition;
- (BOOL)isPlaybackPaused;
- (BOOL)isPlaybackActive;
- (void)restorePlaybackPosition:(double)seconds paused:(BOOL)paused;
- (CGFloat)notificationTopInView:(UIView *)view;
@end
void DGWarmWorks(const std::vector<Work> &works, NSInteger index, BOOL listPlayback=NO);
void DGSuspendPrerolls(void);
void DGDeferPrerolls(void);
void DGClearPlayers(void);
void DGResetWorkPlayback(NSString *identifier);

void DGTrimPlayers(void);
BOOL DGDanmakuInputKeepsPlayback(UIViewController *controller);

CGFloat DGFeedNotificationTop(UIViewController *host);
void DGSaveCurrentFrame(UIViewController *host);
