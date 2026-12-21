#import "DGSpiderEffect.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

namespace {
constexpr NSTimeInterval SpiderEffectDuration = 3.3;
char ActiveEffectKey;

BOOL IsTrigger(NSString *text) {
    NSString *value = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [value isEqualToString:@"蜘蛛侠"] || [value isEqualToString:@"小蜘蛛"] ||
        (value.length == 2 && [value caseInsensitiveCompare:@"mj"] == NSOrderedSame);
}

}

@interface DGSpiderEffectView : UIView
- (void)start:(NSString *)resource;
- (void)stop;
- (void)stopWhenInactive:(NSNotification *)notification;
@end

@implementation DGSpiderEffectView {
    CALayer *_sprite;
    AVAudioPlayer *_audio;
}

- (void)start:(NSString *)resource {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stopWhenInactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
    NSURL *artURL = [NSBundle.mainBundle URLForResource:resource withExtension:@"png"];
    NSURL *audioURL = [NSBundle.mainBundle URLForResource:resource withExtension:@"m4a"];
    if (!artURL) { [self stop]; return; }
    _sprite = [CALayer layer];
    _sprite.contentsGravity = kCAGravityResizeAspect;
    [self.layer addSublayer:_sprite];
    [self setNeedsLayout];
    [self layoutIfNeeded];
    if (audioURL) {
        _audio = [[AVAudioPlayer alloc] initWithContentsOfURL:audioURL error:nil];
        [_audio prepareToPlay];
    }
    const BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    NSDictionary *options = reduceMotion ?
        @{(__bridge NSString *)kCGImageAnimationStartIndex: @33} : nil;
    __weak DGSpiderEffectView *weak = self;
    __block BOOL started = NO;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("douglass.spider.frames", DISPATCH_QUEUE_CONCURRENT); });
    dispatch_async(queue, ^{
        if (!weak) return;
        OSStatus status = CGAnimateImageAtURLWithBlock((__bridge CFURLRef)artURL, (__bridge CFDictionaryRef)options,
            ^(size_t index, CGImageRef image, bool *stop) {
            DGSpiderEffectView *view = weak;
            if (!view.window) { *stop = true; return; }
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            view->_sprite.contents = (__bridge id)image;
            [CATransaction commit];
            if (!started) {
                started = YES;
                [view->_audio play];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, static_cast<int64_t>(SpiderEffectDuration * NSEC_PER_SEC)),
                    dispatch_get_main_queue(), ^{ [weak stop]; });
            }
            if (reduceMotion || index >= 65) *stop = true;
        });
        if (status != 0) dispatch_async(dispatch_get_main_queue(), ^{ [weak stop]; });
    });
}

- (void)layoutSubviews {
    [super layoutSubviews];
    const CGFloat width = MIN(360, MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds) * .72));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _sprite.frame = CGRectMake((CGRectGetWidth(self.bounds) - width) * .5, 0, width, width);
    [CATransaction commit];
}

- (void)stop {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_audio stop];
    UIWindow *window = self.window;
    [self removeFromSuperview];
    if (window && objc_getAssociatedObject(window, &ActiveEffectKey) == self) {
        objc_setAssociatedObject(window, &ActiveEffectKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (void)stopWhenInactive:(NSNotification *)notification {
    [self stop];
}
@end

void DGPlaySpiderEffect(UIView *source, NSString *text) {
    UIWindow *window = source.window;
    if (!window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !IsTrigger(text)) return;
    DGSpiderEffectView *previous = objc_getAssociatedObject(window, &ActiveEffectKey);
    [previous stop];
    DGSpiderEffectView *view = [[DGSpiderEffectView alloc] initWithFrame:window.bounds];
    view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    objc_setAssociatedObject(window, &ActiveEffectKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [window addSubview:view];
    [view start:arc4random_uniform(2) == 0 ? @"SpiderHang" : @"SpiderSwing"];
}
