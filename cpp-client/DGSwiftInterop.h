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
NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
