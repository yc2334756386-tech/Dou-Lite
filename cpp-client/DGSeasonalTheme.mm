#import "DGSeasonalTheme.h"
#import <QuartzCore/QuartzCore.h>
#include <cmath>
#include <numbers>

NSNotificationName const DGSeasonalThemeChanged = @"DGSeasonalThemeChanged";

namespace {
NSString *const ThemeCacheKey = @"douglass.theme.configuration";
constexpr NSInteger DefaultSnow = 2;
NSTimer *BoundaryTimer;
douglass::SeasonalTheme CurrentTheme;

NSDictionary *ReadConfiguration(NSDictionary *source) {
    if (![source isKindOfClass:NSDictionary.class]) return nil;
    id theme = source[@"theme"], hat = source[@"hat"], snow = source[@"snow"];
    if (![theme isEqual:@"christmas"] && ![theme isEqual:@"default"]) return nil;
    if (hat && (![hat isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)hat) != CFBooleanGetTypeID())) return nil;
    if (snow && (![snow isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)snow) == CFBooleanGetTypeID())) return nil;
    const double intensity = snow ? [snow doubleValue] : DefaultSnow;
    if (intensity < 0 || intensity > 3 || std::floor(intensity) != intensity) return nil;
    return @{@"theme": theme, @"hat": hat ?: @YES, @"snow": @((NSInteger)intensity)};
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
    const auto next = douglass::christmasTheme(now, ![configuration[@"theme"] isEqual:@"default"],
        {configuration ? [configuration[@"hat"] boolValue] : true, configuration ? [configuration[@"snow"] intValue] : (int)DefaultSnow});
    const auto boundary = now < douglass::ChristmasStart ? douglass::ChristmasStart : douglass::ChristmasEnd;
    if (now >= boundary) {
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
    if (next == CurrentTheme) return;
    CurrentTheme = next;
    [NSNotificationCenter.defaultCenter postNotificationName:DGSeasonalThemeChanged object:nil];
}

void DGApplySeasonalThemeConfiguration(NSDictionary *configuration) {
    NSDictionary *parsed = ReadConfiguration(configuration);
    if (!parsed) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![parsed isEqual:[defaults dictionaryForKey:ThemeCacheKey]]) {
        [defaults setObject:parsed forKey:ThemeCacheKey];
        DGRefreshSeasonalTheme();
    }
}

UIImage *DGChristmasHatImage(void) {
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

@implementation DGSeasonalSnowView {
    CAEmitterLayer *_snow;
}
- (void)setSnowIntensity:(NSInteger)intensity {
    if (!intensity) {
        [_snow removeFromSuperlayer];
        _snow = nil;
        return;
    }
    if (!_snow) {
        UIImage *image = SnowflakeImage();
        CAEmitterCell *flake = [CAEmitterCell emitterCell];
        flake.contents = (__bridge id)image.CGImage;
        flake.contentsScale = image.scale;
        flake.birthRate = 2.4;
        flake.lifetime = 12;
        flake.lifetimeRange = 1.5;
        flake.velocity = 72;
        flake.velocityRange = 14;
        flake.yAcceleration = 3;
        flake.emissionLongitude = std::numbers::pi / 2;
        flake.emissionRange = .30;
        flake.scale = .49;
        flake.scaleRange = .24;
        flake.spinRange = .65;
        flake.alphaRange = .24;
        flake.alphaSpeed = -.047;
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
