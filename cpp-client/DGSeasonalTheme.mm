#import "DGSeasonalTheme.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>

NSNotificationName const DGSeasonalThemeChanged = @"DGSeasonalThemeChanged";

namespace {
constexpr NSUInteger ThemeImageByteLimit = 1024 * 1024;

NSURL *ThemeImageURL(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 1400) return nil;
    NSURL *url = [NSURL URLWithString:value];
    if (![url.scheme.lowercaseString isEqualToString:@"https"] || !url.host.length ||
        url.user || url.password || url.fragment) return nil;
    return url;
}

UIImage *DecodeThemePNG(NSData *data) {
    if (!data.length) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, nullptr);
    if (!source) return nil;
    UIImage *result = nil;
    if ([(__bridge NSString *)CGImageSourceGetType(source) isEqualToString:UTTypePNG.identifier]) {
        NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, nullptr));
        NSUInteger width = [properties[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedIntegerValue];
        NSUInteger height = [properties[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedIntegerValue];
        if (width && height && MAX(width, height) <= 2048) {
            NSDictionary *options = @{
                (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @144,
                (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES
            };
            CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
            if (thumbnail) {
                result = [UIImage imageWithCGImage:thumbnail];
                CGImageRelease(thumbnail);
            }
        }
    }
    CFRelease(source);
    return result;
}
}

@interface DGThemePNGRequest : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSMutableData *data;
@property(nonatomic, copy) void (^completion)(NSURLSessionTask *, UIImage *);
@end

@implementation DGThemePNGRequest
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    completion(ThemeImageURL(request.URL.absoluteString) ? request : nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    const BOOL allowed = [response isKindOfClass:NSHTTPURLResponse.class] &&
        ((NSHTTPURLResponse *)response).statusCode == 200 && response.expectedContentLength <= (int64_t)ThemeImageByteLimit;
    if (allowed) self.data = [NSMutableData data];
    completion(allowed ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (data.length > ThemeImageByteLimit - self.data.length) {
        self.data = nil;
        [task cancel];
        return;
    }
    [self.data appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    UIImage *image = error ? nil : DecodeThemePNG(self.data);
    dispatch_async(dispatch_get_main_queue(), ^{ self.completion(task, image); });
}
@end

@interface DGThemePNG : NSObject
@property(nonatomic, readonly) UIImage *image;
- (void)updateURL:(NSURL *)url size:(CGSize)size;
@end

@implementation DGThemePNG {
    NSURL *_url;
    NSURLSessionDataTask *_task;
    NSTimeInterval _retryAt;
}
- (void)updateURL:(NSURL *)url size:(CGSize)size {
    if (_url != url && ![_url isEqual:url]) {
        [_task cancel];
        _task = nil;
        _image = nil;
        _url = url;
        _retryAt = 0;
    }
    if (!_url || _task || _image || NSProcessInfo.processInfo.systemUptime < _retryAt) return;
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.HTTPShouldSetCookies = NO;
    configuration.URLCredentialStorage = nil;
    configuration.timeoutIntervalForResource = 12;
    DGThemePNGRequest *loader = [DGThemePNGRequest new];
    __weak DGThemePNG *weak = self;
    loader.completion = ^(NSURLSessionTask *task, UIImage *image) {
        DGThemePNG *slot = weak;
        if (!slot || slot->_task != task) return;
        slot->_task = nil;
        if (!image) {
            slot->_retryAt = NSProcessInfo.processInfo.systemUptime + 120;
            return;
        }
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        slot->_image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGFloat scale = MIN(size.width / image.size.width, size.height / image.size.height);
            CGSize fitted = CGSizeMake(image.size.width * scale, image.size.height * scale);
            [image drawInRect:CGRectMake((size.width - fitted.width) * .5, (size.height - fitted.height) * .5,
                fitted.width, fitted.height)];
        }];
        [NSNotificationCenter.defaultCenter postNotificationName:DGSeasonalThemeChanged object:nil];
    };
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:loader delegateQueue:nil];
    _task = [session dataTaskWithURL:_url];
    _task.priority = NSURLSessionTaskPriorityLow;
    [_task resume];
    [session finishTasksAndInvalidate];
}
@end

namespace {
NSString *const ThemeCacheKey = @"douglass.theme.configuration";
NSTimer *BoundaryTimer;
douglass::SeasonalTheme CurrentTheme;
NSString *CurrentBadge, *CurrentParticle;
UIImage *CurrentBadgeImage, *CurrentParticleImage;
DGThemePNG *BadgePNG, *ParticlePNG;

douglass::ThemeKind ThemeFromName(NSString *name) {
    if ([name isEqual:@"christmas"]) return douglass::ThemeKind::Christmas;
    if ([name isEqual:@"spring"]) return douglass::ThemeKind::Spring;
    if ([name isEqual:@"custom"]) return douglass::ThemeKind::Custom;
    return douglass::ThemeKind::Default;
}

bool IsNumber(id number) {
    return [number isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)number) != CFBooleanGetTypeID();
}

NSDictionary *ReadConfiguration(NSDictionary *source) {
    if (![source isKindOfClass:NSDictionary.class]) return nil;
    id theme = source[@"theme"], hat = source[@"hat"], snow = source[@"snow"];
    if (![theme isKindOfClass:NSString.class]) return nil;
    if (ThemeFromName(theme) == douglass::ThemeKind::Default && ![theme isEqual:@"default"]) return nil;
    if (hat && (![hat isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)hat) != CFBooleanGetTypeID())) return nil;
    if (snow && !IsNumber(snow)) return nil;
    const double intensity = snow ? [snow doubleValue] : 2;
    if (intensity < 0 || intensity > 3 || std::floor(intensity) != intensity) return nil;
    NSMutableDictionary *result = [@{@"theme": theme, @"hat": hat ?: @YES, @"snow": @((NSInteger)intensity)} mutableCopy];
    for (NSString *key in @[@"startsAt", @"endsAt"]) {
        id value = source[key];
        if (value && (!IsNumber(value) || !std::isfinite([value doubleValue]) || [value doubleValue] < 0)) return nil;
        if (value) result[key] = value;
    }
    if (result[@"startsAt"] && result[@"endsAt"] && [result[@"startsAt"] doubleValue] >= [result[@"endsAt"] doubleValue]) return nil;
    for (NSString *key in @[@"badge", @"particle"]) {
        id value = source[key];
        if ([value isKindOfClass:NSString.class] && [value length] <= 32 && [value length] > 0) result[key] = value;
    }
    for (NSString *key in @[@"badgeURL", @"particleURL"]) {
        NSURL *url = ThemeImageURL(source[key]);
        if (url) result[key] = url.absoluteString;
    }
    return result.copy;
}

bool SameGlyph(NSString *a, NSString *b) {
    return a == b || [a isEqualToString:b];
}

UIImage *GlyphImage(NSString *glyph, CGSize size) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGFloat fontSize = size.height * .78;
        NSDictionary *attributes = @{NSFontAttributeName: [UIFont systemFontOfSize:fontSize], NSForegroundColorAttributeName: UIColor.systemRedColor};
        CGSize text = [glyph sizeWithAttributes:attributes];
        if (text.width > size.width - 2) {
            fontSize *= (size.width - 2) / text.width;
            attributes = @{NSFontAttributeName: [UIFont systemFontOfSize:fontSize], NSForegroundColorAttributeName: UIColor.systemRedColor};
            text = [glyph sizeWithAttributes:attributes];
        }
        [glyph drawAtPoint:CGPointMake((size.width - text.width) * .5, (size.height - text.height) * .5) withAttributes:attributes];
    }];
}

UIImage *SnowflakeImage() {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(20, 20)];
        image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGContextRef canvas = context.CGContext;
            CGContextTranslateCTM(canvas, 10, 10);
            CGContextSetShadowWithColor(canvas, CGSizeZero, 1.3, [UIColor colorWithWhite:.1 alpha:.58].CGColor);
            CGContextSetLineCap(canvas, kCGLineCapRound);
            CGContextSetLineWidth(canvas, 1.15);
            CGContextSetStrokeColorWithColor(canvas, UIColor.whiteColor.CGColor);
            for (int branch = 0; branch < 6; ++branch) {
                CGContextMoveToPoint(canvas, 0, 0);
                CGContextAddLineToPoint(canvas, 0, -7.8);
                CGContextMoveToPoint(canvas, -2.1, -6.1);
                CGContextAddLineToPoint(canvas, 0, -4.1);
                CGContextAddLineToPoint(canvas, 2.1, -6.1);
                CGContextStrokePath(canvas);
                CGContextRotateCTM(canvas, std::numbers::pi / 3);
            }
        }];
    });
    return image;
}
}

douglass::SeasonalTheme DGCurrentSeasonalTheme(void) {
    return CurrentTheme;
}

void DGRefreshSeasonalTheme(void) {
    NSDictionary *configuration = ReadConfiguration([NSUserDefaults.standardUserDefaults dictionaryForKey:ThemeCacheKey]);
    const NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    using douglass::ThemeKind;
    const auto kind = ThemeFromName(configuration[@"theme"] ?: @"christmas");
    double start = configuration[@"startsAt"] ? [configuration[@"startsAt"] doubleValue] :
        (kind == ThemeKind::Christmas ? douglass::ChristmasStart : 0);
    double end = configuration[@"endsAt"] ? [configuration[@"endsAt"] doubleValue] :
        (kind == ThemeKind::Christmas ? douglass::ChristmasEnd : std::numeric_limits<double>::infinity());
    if (kind == ThemeKind::Christmas && !configuration[@"startsAt"]) end = std::min(end, (double)douglass::ChristmasEnd);
    const auto next = kind == ThemeKind::Default ? douglass::SeasonalTheme{} :
        douglass::activeTheme(now, start, end, {configuration ? [configuration[@"hat"] boolValue] : true,
            configuration ? [configuration[@"snow"] intValue] : 2, kind});
    const auto boundary = now < start ? start : end;
    if (kind == ThemeKind::Default || !std::isfinite(boundary) || now >= boundary) {
        [BoundaryTimer invalidate];
        BoundaryTimer = nil;
    } else if (BoundaryTimer.fireDate.timeIntervalSince1970 != boundary) {
        [BoundaryTimer invalidate];
        BoundaryTimer = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSince1970:boundary]
            interval:0 repeats:NO block:^(NSTimer *timer) {
            BoundaryTimer = nil;
            DGRefreshSeasonalTheme();
        }];
        [NSRunLoop.mainRunLoop addTimer:BoundaryTimer forMode:NSRunLoopCommonModes];
    }
    NSString *badge = nil, *particle = nil;
    if (next.kind == ThemeKind::Spring || next.kind == ThemeKind::Custom) {
        badge = configuration[@"badge"] ?: (next.kind == ThemeKind::Spring ? @"🧧" : @"✨");
        particle = configuration[@"particle"] ?: (next.kind == ThemeKind::Spring ? @"🌸" : @"✨");
    }
    const bool badgeChanged = !SameGlyph(CurrentBadge, badge);
    const bool particleChanged = !SameGlyph(CurrentParticle, particle);
    UIImage *previousBadge = BadgePNG.image, *previousParticle = ParticlePNG.image;
    NSURL *badgeURL = next.hat ? ThemeImageURL(configuration[@"badgeURL"]) : nil;
    NSURL *particleURL = next.snow ? ThemeImageURL(configuration[@"particleURL"]) : nil;
    if (badgeURL && !BadgePNG) BadgePNG = [DGThemePNG new];
    if (particleURL && !ParticlePNG) ParticlePNG = [DGThemePNG new];
    [BadgePNG updateURL:badgeURL size:CGSizeMake(36, 26)];
    [ParticlePNG updateURL:particleURL size:CGSizeMake(20, 20)];
    if (next == CurrentTheme && !badgeChanged && !particleChanged &&
        previousBadge == BadgePNG.image && previousParticle == ParticlePNG.image) return;
    CurrentTheme = next;
    if (badgeChanged) { CurrentBadge = badge; CurrentBadgeImage = nil; }
    if (particleChanged) { CurrentParticle = particle; CurrentParticleImage = nil; }
    [NSNotificationCenter.defaultCenter postNotificationName:DGSeasonalThemeChanged object:nil];
}

void DGApplySeasonalThemeConfiguration(NSDictionary *configuration) {
    NSDictionary *parsed = ReadConfiguration(configuration[@"skin"]) ?: ReadConfiguration(configuration);
    if (!parsed) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![parsed isEqual:[defaults dictionaryForKey:ThemeCacheKey]]) {
        [defaults setObject:parsed forKey:ThemeCacheKey];
    }
    DGRefreshSeasonalTheme();
}

static UIImage *ChristmasHatImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(36, 26)];
        image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            UIBezierPath *crown = [UIBezierPath bezierPath];
            [crown moveToPoint:CGPointMake(8, 20)];
            [crown addCurveToPoint:CGPointMake(19, 3) controlPoint1:CGPointMake(9, 11) controlPoint2:CGPointMake(12, 4)];
            [crown addCurveToPoint:CGPointMake(32, 13) controlPoint1:CGPointMake(25, 1) controlPoint2:CGPointMake(30, 6)];
            [crown addQuadCurveToPoint:CGPointMake(23, 11) controlPoint:CGPointMake(27, 9)];
            [crown addQuadCurveToPoint:CGPointMake(26, 17) controlPoint:CGPointMake(23, 14)];
            [crown closePath];
            [[UIColor colorWithRed:.89 green:.12 blue:.22 alpha:1] setFill];
            [crown fill];
            UIBezierPath *brim = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 22, 6.6) cornerRadius:3.3];
            [brim applyTransform:CGAffineTransformRotate(CGAffineTransformMakeTranslation(6, 19), -.18)];
            CGContextSetShadowWithColor(context.CGContext, CGSizeMake(0, .6), 1, [UIColor colorWithWhite:0 alpha:.24].CGColor);
            [[UIColor colorWithRed:.98 green:.99 blue:1 alpha:1] setFill];
            [brim fill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(27, 9, 8, 8)] fill];
        }];
    });
    return image;
}

UIImage *DGSeasonalBadgeImage(void) {
    if (!CurrentTheme.hat) return nil;
    if (BadgePNG.image) return BadgePNG.image;
    if (!CurrentBadge.length) return ChristmasHatImage();
    if (!CurrentBadgeImage) CurrentBadgeImage = GlyphImage(CurrentBadge, CGSizeMake(36, 26));
    return CurrentBadgeImage;
}

@implementation DGSeasonalSnowView {
    CAEmitterLayer *_snow;
    UIImage *_flakeImage;
    BOOL _fullScreen;
}
- (void)setSnowIntensity:(NSInteger)intensity fullScreen:(BOOL)fullScreen {
    if (!intensity) {
        [_snow removeFromSuperlayer];
        _snow = nil;
        _flakeImage = nil;
        return;
    }
    UIImage *image = ParticlePNG.image;
    if (!image) {
        if (CurrentParticle.length && !CurrentParticleImage) CurrentParticleImage = GlyphImage(CurrentParticle, CGSizeMake(20, 20));
        image = CurrentParticleImage ?: SnowflakeImage();
    }
    if (_snow && (_flakeImage != image || _fullScreen != fullScreen)) {
        [_snow removeFromSuperlayer];
        _snow = nil;
    }
    if (!_snow) {
        _flakeImage = image;
        _fullScreen = fullScreen;
        CAEmitterCell *flake = [CAEmitterCell emitterCell];
        flake.contents = (__bridge id)image.CGImage;
        flake.contentsScale = image.scale;
        flake.birthRate = 2.4;
        flake.lifetime = fullScreen ? 22 : 12;
        flake.lifetimeRange = 1.5;
        flake.velocity = fullScreen ? 82 : 72;
        flake.velocityRange = 14;
        flake.yAcceleration = 3;
        flake.emissionLongitude = std::numbers::pi / 2;
        flake.emissionRange = fullScreen ? .20 : .30;
        flake.scale = .49;
        flake.scaleRange = .24;
        flake.spinRange = .65;
        flake.alphaRange = .24;
        flake.alphaSpeed = fullScreen ? -.024 : -.047;
        _snow = [CAEmitterLayer layer];
        _snow.emitterShape = kCAEmitterLayerLine;
        _snow.emitterCells = @[flake];
        [self.layer addSublayer:_snow];
        [self setNeedsLayout];
    }
    const float rate = intensity * .63;
    if (_snow.birthRate != rate) _snow.birthRate = rate;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _snow.frame = self.bounds;
    _snow.emitterSize = CGSizeMake(self.bounds.size.width + 32, 1);
    _snow.emitterPosition = CGPointMake(CGRectGetMidX(self.bounds), -8);
    [CATransaction commit];
}
@end
