#import "DGSwiftInterop.h"
#import "DGAnimation.h"
#import "DGAppNews.h"
#import "DGDiagnostics.h"
#import "DGFeedCache.h"
#import "DGNavigationResume.h"
#import "DGPreferences.h"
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

void DGSwiftApplyDisplayLinkRate(CADisplayLink *link, UIView *view) {
    DGApplyDisplayLinkRate(link, view);
}

NSString *DGSwiftWebUserAgent(void) {
    return DGUserAgent();
}

NSAttributedString *DGRichText(NSString *plain, NSArray *emoticons, UIFont *font, UIColor *color) {
    return [DGSwiftRichText render:plain emoticons:emoticons font:font color:color];
}

NSString *const DGCleanShortcutKey = @"douglass.clean.shortcut";
NSString *const DGCommentMaterialKey = @"douglass.comments.material";
NSString *const DGPlaybackControlsGlassKey = @"douglass.playback.controlsGlass";
NSString *const DGCommentRGBKey = @"douglass.comments.rgb";
NSString *const DGDanmakuRGBKey = @"douglass.danmaku.rgb";

UIColor *DGColorFromRGB(NSArray *values) {
    return [DGSwiftPreferences colorFromRGB:values];
}

NSArray<NSNumber *> *DGCommentRGB(void) {
    return [DGSwiftPreferences commentRGB];
}

double DGHoldSpeed(void) {
    return [DGSwiftPreferences holdSpeed];
}

void DGRenderDanmaku(UILabel *label, NSString *plain, NSArray *emoticons) {
    [DGSwiftPreferences renderDanmaku:label plain:plain emoticons:emoticons];
}

void DGShowFullCaption(UIViewController *host, NSString *text) {
    [DGFullCaption presentFrom:host text:text];
}
