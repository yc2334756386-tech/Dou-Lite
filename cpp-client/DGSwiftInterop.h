#pragma once
#import <UIKit/UIKit.h>
#import "DGBridge.h"
#import "DGVideoPlayer.h"

#ifdef __cplusplus
extern "C" {
#endif

NS_ASSUME_NONNULL_BEGIN
UIUserInterfaceStyle DGSwiftPreferredStyle(void);
UIColor *DGSwiftSelectedControlColor(void);
void DGSwiftStyleSurface(UIView *view, BOOL card);
CGFloat DGSwiftAppearanceLevel(NSString *key, CGFloat fallback);
void DGSwiftApplyAppearance(void);
UIVisualEffectView *DGSwiftMakeGlass(CGFloat radius);
UIImageView *DGSwiftMakePreviewImage(NSUInteger maximumPixelSize, UIImage * _Nullable placeholder);
void DGSwiftSetPreviewImage(UIImageView *imageView, NSString *url);
UINavigationController *DGSwiftMakeNavigationController(UIViewController *root);
UIViewController *DGSwiftMakeFeedController(void);
void DGSwiftRestoreFeedScope(void);
void DGSwiftConfigureVideoAudio(void);
void DGSwiftApplyRefreshRate(void);
void DGSwiftLogLifecycle(NSString *event);
void DGSwiftStartDiagnostics(void);
void DGSwiftPrepareProjectPrompt(BOOL firstInstall);
void DGSwiftStartAppNews(UIWindow * _Nullable window);
void DGSwiftStopAppNews(void);
void DGSwiftSaveNavigationResume(UIWindow * _Nullable window);
void DGSwiftApplyDisplayLinkRate(CADisplayLink * _Nullable link, UIView *view);
UIView *DGSwiftMakeTimelineThumb(void);
float DGSwiftRelativeProgress(float initial, CGFloat displacement, CGFloat width, float minimum, float maximum);
NSString *DGSwiftWebUserAgent(void);
CGFloat DGSwiftFeedNotificationTop(UIViewController *host);
void DGSwiftHaptic(void);
void DGSwiftSessionDiagnostic(NSString *event, NSString *details);
NSArray<NSNumber *> *DGSwiftAnimationPoints(void);
UIViewPropertyAnimator *DGSwiftAnimate(NSTimeInterval duration, void (^changes)(void));
void DGSwiftDiagnosticEvent(NSString *event, NSString * _Nullable details);
NSString *DGSwiftFeedScope(void);
void DGSwiftConfigurePageTransition(UIViewController *controller);
BOOL DGSwiftAnimationActive(void);
void DGSwiftAfterAnimations(void (^action)(void));
UIViewController * _Nullable DGSwiftMakeResumedExplore(DGBridge *bridge, NSDictionary *state);
UIViewController * _Nullable DGSwiftMakeResumedWorkPlayer(DGBridge *bridge, NSDictionary *state);
void DGSwiftInstallRightEdgeBack(UIViewController *owner, UIView *view, BOOL (^canReturn)(void), void (^returnAction)(void));
BOOL DGSwiftDiagnosticsEnabled(void);
void DGSwiftReadRecentDiagnosticLog(void (^completion)(NSString *tail));
void DGSwiftExportDiagnosticLog(UIViewController *host);
UIImageView *DGSwiftMakeGalleryThumbnail(void (^ready)(UIImage *image));
CGFloat DGSwiftGalleryRailHeight(void);
CGSize DGSwiftGalleryThumbnailSize(NSInteger index, CGFloat position);
NSArray<UIImage *> *DGSwiftSeasonalParticles(void);
CGFloat DGSwiftMaximumSnowSlope(void);
CGFloat DGSwiftSnowSlope(double gravity);
UIColor *DGSwiftReplyLinkColor(void);
void DGSwiftClearReplyDrop(UITableViewCell *cell);
NSString *DGSwiftValueText(id _Nullable value);
UIImageView *DGSwiftMakeImage(NSUInteger maximumPixelSize, UIImage * _Nullable placeholder, void (^ _Nullable ready)(UIImage *image));
BOOL DGSwiftInboxConversationUnread(NSDictionary *record);
BOOL DGSwiftInboxBadgesEnabled(void);
void DGSwiftUnstyleSurface(UIView *view);

NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif

@interface DGSwiftGalleryScrubber : NSObject
@property(nonatomic, readonly) CGFloat position;
@property(nonatomic, readonly) BOOL canAdvanceAtEdge;
- (void)beginAt:(NSInteger)index fingerX:(CGFloat)x width:(CGFloat)width count:(NSInteger)count NS_SWIFT_NAME(begin(at:fingerX:width:count:));
- (void)move:(CGFloat)x;
- (BOOL)advanceEdge:(CFTimeInterval)elapsed;
- (NSInteger)finish;
- (CGFloat)thumbnailX:(NSInteger)index;
- (NSInteger)indexAt:(CGFloat)x NS_SWIFT_NAME(index(at:));
@end

#import "DGNavigationResume.h"
#import "TZImagePickerController.h"
#import "TZPhotoPickerController.h"
#ifdef __cplusplus
extern "C" {
#endif
void DGSwiftFinishPhotoPreviewBack(TZPhotoPreviewController * _Nonnull preview);
#ifdef __cplusplus
}
#endif
