#pragma once
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
@class DGVideoPlayer,DGVideoLayer;
@interface DGAmbient:UIView
@property(nonatomic,copy) void (^contrastReady)(UIImage *white,UIImage *black);
- (void)item:(DGVideoPlayer *)item imageView:(UIImageView *)image;
- (void)active:(BOOL)active;
- (void)adaptive:(BOOL)enabled;
- (void)contrastInRect:(CGRect)region playerLayer:(DGVideoLayer *)layer;
@end
