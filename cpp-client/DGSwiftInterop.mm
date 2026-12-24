#import "DGSwiftInterop.h"
#import "DGAnimation.h"
#import "DGAppNews.h"
#import "DGDiagnostics.h"
#import "DGFeedCache.h"
#import "DGNavigationResume.h"
#import "DouLiteSwift-Swift.h"

UIViewController *DGMakeFeedController(void);

UIUserInterfaceStyle DGSwiftPreferredStyle(void) {
    return DGPreferredStyle();
}

UIColor *DGSwiftSelectedControlColor(void) {
    return DGSelectedControlBackground();
}

void DGSwiftStyleSurface(UIView *view, BOOL card) {
    DGStyleSurface(view, card, 1);
}

CGFloat DGSwiftAppearanceLevel(NSString *key, CGFloat fallback) {
    return DGAppearanceLevel(key, fallback);
}

void DGSwiftApplyAppearance(void) {
    DGApplyAppearance();
}

UIVisualEffectView *DGSwiftMakeGlass(CGFloat radius) {
    return Glass(radius);
}

UIImageView *DGSwiftMakePreviewImage(NSUInteger maximumPixelSize, UIImage *placeholder) {
    DGImage *imageView = [DGImage new];
    imageView.maximumPixelSize = maximumPixelSize;
    imageView.placeholderImage = placeholder;
    return imageView;
}

void DGSwiftSetPreviewImage(UIImageView *imageView, NSString *url) {
    [(DGImage *)imageView remote:url];
}

UINavigationController *DGSwiftMakeNavigationController(UIViewController *root) {
    return [[DGNavigationController alloc] initWithRootViewController:root];
}

UIViewController *DGSwiftMakeFeedController(void) {
    return DGMakeFeedController();
}

void DGSwiftRestoreFeedScope(void) {
    DGRestoreFeedScope();
}

void DGSwiftConfigureVideoAudio(void) {
    DGConfigureVideoAudioSession();
}

void DGSwiftApplyRefreshRate(void) {
    DGRefreshRateApply();
}

void DGSwiftLogLifecycle(NSString *event) {
    DGDiagnostic(event, nil);
}

void DGSwiftStartDiagnostics(void) {
    DGDiagnosticStart();
}

void DGSwiftPrepareProjectPrompt(BOOL firstInstall) {
    DGPrepareProjectPrompt(firstInstall);
}

void DGSwiftStartAppNews(UIWindow *window) {
    DGStartAppNews(window);
}

void DGSwiftStopAppNews(void) {
    DGStopAppNews();
}

void DGSwiftSaveNavigationResume(UIWindow *window) {
    DGSaveNavigationResume(window);
}

void DGShowFullCaption(UIViewController *host, NSString *text) {
    [DGFullCaption presentFrom:host text:text];
}
