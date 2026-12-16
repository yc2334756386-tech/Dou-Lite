#import "DGSearchEntry.h"
#import "DGCommon.h"

@implementation DGSearchEntry {
    BOOL _compact;
    CGFloat _collapse;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])){
        _glass=Glass(22);
        [self addSubview:_glass];
        _icon=[UIButton buttonWithType:UIButtonTypeSystem];
        [_icon setImage:[UIImage systemImageNamed:@"magnifyingglass"
             withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium]]
              forState:UIControlStateNormal];
        _icon.tintColor=UIColor.labelColor;
        _icon.accessibilityLabel=@"展开搜索";
        [_glass.contentView addSubview:_icon];
        _field=[UITextField new];
        _field.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        _field.textColor=UIColor.labelColor;
        _field.placeholder=@"搜索视频与图文";
        _field.clearButtonMode=UITextFieldViewModeWhileEditing;
        _field.returnKeyType=UIReturnKeySearch;
        _field.accessibilityLabel=@"搜索关键词";
        [_glass.contentView addSubview:_field];
        _submit=[UIButton buttonWithType:UIButtonTypeSystem];
        [_submit setTitle:@"搜索" forState:UIControlStateNormal];
        [_submit setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        _submit.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightBold];
        [_glass.contentView addSubview:_submit];
    }
    return self;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if(!CGRectContainsPoint(_glass.frame,point))return nil;
    return [super hitTest:point withEvent:event];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width=MAX(44,CGRectGetWidth(self.bounds));
    CGFloat visibleWidth=width+(44-width)*_collapse;
    _glass.frame=CGRectMake(width-visibleWidth,0,visibleWidth,44);
    _icon.frame=CGRectMake(visibleWidth-44,0,44,44);
    _field.frame=CGRectMake(12,0,MAX(1,visibleWidth-74),44);
    _submit.frame=CGRectMake(visibleWidth-56,0,56,44);
    _icon.alpha=MAX(0,(_collapse-.45)/.55);
    _field.alpha=_submit.alpha=MAX(0,1-_collapse/.70);
}
- (void)setCollapseProgress:(CGFloat)progress {
    const CGFloat next=std::clamp(progress,0.,1.);
    if(fabs(_collapse-next)<.001)return;
    _collapse=next;
    _compact=next>=.72;
    _icon.userInteractionEnabled=_icon.isAccessibilityElement=_compact;
    _field.userInteractionEnabled=_field.isAccessibilityElement=!_compact;
    _submit.userInteractionEnabled=_submit.isAccessibilityElement=!_compact;
    [UIView performWithoutAnimation:^{[self layoutSubviews];}];
}
- (void)setCompact:(BOOL)compact animated:(BOOL)animated {
    if(_collapse==(compact?1:0))return;
    _compact=compact;
    _collapse=compact?1:0;
    _icon.userInteractionEnabled=_icon.isAccessibilityElement=compact;
    _field.userInteractionEnabled=_field.isAccessibilityElement=!compact;
    _submit.userInteractionEnabled=_submit.isAccessibilityElement=!compact;
    if(animated&&self.window&&!UIAccessibilityIsReduceMotionEnabled()){
        [UIView animateWithDuration:.48 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0
              options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
              animations:^{[self layoutSubviews];} completion:nil];
    }else [UIView performWithoutAnimation:^{[self layoutSubviews];}];
}
@end
