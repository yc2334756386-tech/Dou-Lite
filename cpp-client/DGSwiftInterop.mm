#import "DGSwiftInterop.h"
#import "DGAnimation.h"
#import "DGAppNews.h"
#import "DGDiagnostics.h"
#import "DGFeedCache.h"
#import "DGInboxCache.h"
#import "DGMedia.h"
#import "DGNavigationResume.h"
#import "DGPreferences.h"
#import "DGSpiderEffect.h"
#import "DouLiteSwift-Swift.h"
#include "InteractionState.hpp"

UIViewController *DGMakeFeedController(void);

CGFloat DGAppearanceLevel(NSString *key, CGFloat fallback) {
    return [DGSwiftAppearance levelForKey:key fallback:fallback];
}

UIUserInterfaceStyle DGPreferredStyle(void) {
    return [DGSwiftAppearance preferredStyle];
}

UIColor *DGSurfaceColor(BOOL card, CGFloat alpha) {
    return [DGSwiftAppearance surfaceColorForCard:card alpha:alpha];
}

UIColor *DGPageBackground(void) {
    return DGSurfaceColor(NO, 1);
}

UIColor *DGCardBackground(void) {
    return DGSurfaceColor(YES, 1);
}

UIColor *DGCommentBackground(void) {
    return [DGSwiftAppearance commentColor];
}

UIColor *DGSelectedControlBackground(void) {
    return [DGSwiftAppearance selectedControlColor];
}

void DGStyleSurface(UIView *view, BOOL card, CGFloat alpha) {
    [DGSwiftAppearance styleSurface:view card:card alpha:alpha];
}

void DGUnstyleSurface(UIView *view) {
    [DGSwiftAppearance unstyleSurface:view];
}

void DGStyleGlass(UIVisualEffectView *view, BOOL card) {
    [DGSwiftAppearance styleGlass:view card:card];
}

void DGUnstyleGlass(UIVisualEffectView *view) {
    [DGSwiftAppearance unstyleGlass:view];
}

void DGApplyAppearance(void) {
    [DGSwiftAppearance apply];
}

UIViewController *DGMakeAppearanceSettings(NSDictionary *profile, DGBridge *bridge) {
    return [DGAppearanceSettings makeWithProfile:profile bridge:bridge];
}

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
    return DGSwiftMakeImage(maximumPixelSize, placeholder, nil);
}

UIImageView *DGSwiftMakeImage(NSUInteger maximumPixelSize, UIImage *placeholder, void (^ready)(UIImage *)) {
    DGImage *imageView = [DGImage new];
    imageView.maximumPixelSize = maximumPixelSize;
    imageView.placeholderImage = placeholder;
    imageView.imageReady = ready;
    return imageView;
}

NSString *DGSwiftValueText(id value) { return Text(String(value)); }
BOOL DGSwiftInboxConversationUnread(NSDictionary *record) { return DGInboxConversationUnread(record); }
BOOL DGSwiftInboxBadgesEnabled(void) { return DGInboxBadgesEnabled(); }
void DGSwiftUnstyleSurface(UIView *view) { DGUnstyleSurface(view); }

void DGSwiftSetPreviewImage(UIImageView *imageView, NSString *url) {
    [(DGImage *)imageView remote:url];
}

UIImageView *DGSwiftMakeGalleryThumbnail(void (^ready)(UIImage *)) {
    DGImage *image = [DGImage new];
    image.imageReady = ready;
    image.maximumPixelSize = 144;
    image.lowPriority = YES;
    image.contentMode = UIViewContentModeScaleAspectFill;
    image.clipsToBounds = YES;
    image.backgroundColor = [UIColor colorWithWhite:1 alpha:.12];
    image.showsLoadingIndicator = YES;
    return image;
}

CGFloat DGSwiftGalleryRailHeight(void) { return douglass::galleryRailHeight; }

CGSize DGSwiftGalleryThumbnailSize(NSInteger index, CGFloat position) {
    const auto size = douglass::galleryThumbnailSize(index, position);
    return CGSizeMake(size.width, size.height);
}

@implementation DGSwiftGalleryScrubber {
    douglass::GalleryScrubber _scrubber;
}
- (CGFloat)position { return _scrubber.position(); }
- (BOOL)canAdvanceAtEdge { return _scrubber.canAdvanceAtEdge(); }
- (void)beginAt:(NSInteger)index fingerX:(CGFloat)x width:(CGFloat)width count:(NSInteger)count { _scrubber.begin(index, x, width, count); }
- (void)move:(CGFloat)x { _scrubber.move(x); }
- (BOOL)advanceEdge:(CFTimeInterval)elapsed { return _scrubber.advanceEdge(elapsed); }
- (NSInteger)finish { return _scrubber.finish(); }
- (CGFloat)thumbnailX:(NSInteger)index { return _scrubber.thumbnailX(index); }
- (NSInteger)indexAt:(CGFloat)x { return _scrubber.indexAt(x); }
@end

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
    [DGSwiftNavigationResume save:window];
}

void DGSaveNavigationResume(UIWindow *window) {
    [DGSwiftNavigationResume save:window];
}

BOOL DGRestoreNavigationResume(UIViewController *root, DGBridge *bridge) {
    return [DGSwiftNavigationResume restore:root bridge:bridge];
}

void DGClearNavigationResume(void) {
    [DGSwiftNavigationResume clear];
}

NSString *DGSwiftFeedScope(void) {
    return DGCurrentFeedScope();
}

void DGSwiftConfigurePageTransition(UIViewController *controller) {
    DGConfigurePageTransition(controller);
}

BOOL DGSwiftAnimationActive(void) {
    return DGAnimationPriorityActive();
}

void DGSwiftAfterAnimations(void (^action)(void)) {
    DGAfterAnimations(action);
}

UIViewController *DGSwiftMakeResumedExplore(DGBridge *bridge, NSDictionary *state) {
    return DGMakeResumedExplore(bridge, state);
}

UIViewController *DGSwiftMakeResumedWorkPlayer(DGBridge *bridge, NSDictionary *state) {
    return DGMakeResumedWorkPlayer(bridge, state);
}

void DGSwiftInstallRightEdgeBack(UIViewController *owner, UIView *view, BOOL (^canReturn)(void), void (^returnAction)(void)) {
    DGInstallRightEdgeBack(owner, view, canReturn, returnAction);
}

void DGSwiftFinishPhotoPreviewBack(TZPhotoPreviewController *preview) {
    if (preview.backButtonClickBlock) preview.backButtonClickBlock(preview.isSelectOriginalPhoto);
}

void DGSwiftApplyDisplayLinkRate(CADisplayLink *link, UIView *view) {
    DGApplyDisplayLinkRate(link, view);
}

UIView *DGSwiftMakeTimelineThumb(void) {
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        glass.tintColor = [UIColor colorWithWhite:1 alpha:0.45];
        return [[UIVisualEffectView alloc] initWithEffect:glass];
    }
    UIView *thumb = [UIView new];
    thumb.backgroundColor = UIColor.whiteColor;
    return thumb;
}

float DGSwiftRelativeProgress(float initial, CGFloat displacement, CGFloat width, float minimum, float maximum) {
    return douglass::relativeProgress(initial, displacement, width, minimum, maximum);
}

NSString *DGSwiftWebUserAgent(void) {
    return DGUserAgent();
}

CGFloat DGSwiftFeedNotificationTop(UIViewController *host) {
    return DGFeedNotificationTop(host);
}

void DGSwiftHaptic(void) {
    DGHaptic();
}

void DGSwiftSessionDiagnostic(NSString *event, NSString *details) {
    DGDiagnostic(event, details);
}
void DGSwiftDiagnosticEvent(NSString *event, NSString *details) {
    DGDiagnostic(event, details);
}

void DGPlaySpiderEffect(UIView *source, NSString *text) {
    [DGSpiderEffectView playFrom:source text:text];
}

void DGToast(UIViewController *host, NSString *message) {
    [DGSwiftToast show:message from:host];
}

void DGSaveURL(UIViewController *host, NSString *url, BOOL video) {
    [DGSwiftStorage saveURL:url from:host video:video];
}

void DGSaveImage(UIViewController *host, UIImage *image) {
    [DGSwiftStorage saveImage:image from:host];
}

void DGSaveAudioDirect(UIViewController *host, NSString *url, NSString *name) {
    [DGSwiftStorage saveAudioDirect:url from:host];
}

void DGSaveAudio(UIViewController *host, NSString *url, NSString *name) {
    [DGSwiftStorage confirmAudio:url from:host name:name];
}

void DGConfirmTextCopy(UIViewController *host, NSString *text, NSString *title, NSString *success) {
    [DGSwiftStorage confirmTextCopy:text from:host title:title success:success];
}

void DGConfirmCopy(UIViewController *host, NSString *text) {
    DGConfirmTextCopy(host, text, @"复制作品文案？", @"文案已复制");
}

void DGConfirmAvatarSave(UIViewController *host, NSString *url) {
    [DGSwiftStorage confirmImageSave:url from:host avatar:YES];
}

void DGConfirmImageSave(UIViewController *host, NSString *url) {
    [DGSwiftStorage confirmImageSave:url from:host avatar:NO];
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
