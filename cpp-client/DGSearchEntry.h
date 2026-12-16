#pragma once
#import <UIKit/UIKit.h>

@interface DGSearchEntry : UIView
@property(nonatomic,strong,readonly) UIVisualEffectView *glass;
@property(nonatomic,strong,readonly) UITextField *field;
@property(nonatomic,strong,readonly) UIButton *icon,*submit;
- (void)setCompact:(BOOL)compact animated:(BOOL)animated;
- (void)setCollapseProgress:(CGFloat)progress;
@end
