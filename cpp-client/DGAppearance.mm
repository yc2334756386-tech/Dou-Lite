#import "DGAppearance.h"
#import "DGCommon.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
static NSString *const DGLightLevel=@"douglass.appearance.light";
static NSString *const DGDarkLevel=@"douglass.appearance.dark";
static NSString *const DGGlassLevel=@"douglass.appearance.glass";
static NSString *const DGSelectionLevel=@"douglass.appearance.selection";
static NSString *const DGAppearanceMode=@"douglass.appearance";
static constexpr CGFloat DGLightDefault=1,DGDarkDefault=0,DGGlassDefault=.38,DGSelectionDefault=.50;
static constexpr CGFloat DGEasterImageReveal=46;
static char DGSurfaceKey,DGGlassKey;
CGFloat DGAppearanceLevel(NSString *key,CGFloat fallback){
 id value=[NSUserDefaults.standardUserDefaults objectForKey:key];
 const double level=value?[value doubleValue]:fallback;
 return std::isfinite(level)?std::clamp(level,0.,1.):fallback;
}
UIUserInterfaceStyle DGPreferredStyle(void) {
 switch([NSUserDefaults.standardUserDefaults integerForKey:DGAppearanceMode]){
  case 1:return UIUserInterfaceStyleLight;
  case 2:return UIUserInterfaceStyleUnspecified;
  default:return UIUserInterfaceStyleDark;
 }
}
UIColor *DGSurfaceColor(BOOL card,CGFloat alpha){
 const CGFloat light=DGAppearanceLevel(DGLightLevel,DGLightDefault),dark=DGAppearanceLevel(DGDarkLevel,DGDarkDefault);
 return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){
  if(traits.userInterfaceStyle==UIUserInterfaceStyleDark)return [UIColor colorWithWhite:dark*.25+(card?.12:0) alpha:alpha];
  return [UIColor colorWithWhite:(card?.66:.68)+light*(card?.29:.32) alpha:alpha];
 }];
}
UIColor *DGPageBackground(void){return DGSurfaceColor(NO,1);}
UIColor *DGCardBackground(void){return DGSurfaceColor(YES,1);}
UIColor *DGCommentBackground(void){
 UIColor *page=DGPageBackground();
 return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){
  UIColor *surface=[page resolvedColorWithTraitCollection:traits];
  return [surface colorWithAlphaComponent:traits.userInterfaceStyle==UIUserInterfaceStyleDark?.28:1];
 }];
}
void DGStyleSurface(UIView *view,BOOL card,CGFloat alpha){
 if(!view)return;
 objc_setAssociatedObject(view,&DGSurfaceKey,@[@(card),@(alpha)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 view.backgroundColor=DGSurfaceColor(card,alpha);
}
void DGUnstyleSurface(UIView *view){
 if(view)objc_setAssociatedObject(view,&DGSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void DGStyleGlass(UIVisualEffectView *view,BOOL card){
 if(!view)return;
 objc_setAssociatedObject(view,&DGGlassKey,@(card),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 const CGFloat level=DGAppearanceLevel(DGGlassLevel,DGGlassDefault);
 view.contentView.backgroundColor=DGSurfaceColor(YES,card?.28+level*.66:level*.68);
}
void DGUnstyleGlass(UIVisualEffectView *view){
 objc_setAssociatedObject(view,&DGGlassKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 view.contentView.backgroundColor=UIColor.clearColor;
}
UIColor *DGSelectedControlBackground(void) {
 const CGFloat selection=DGAppearanceLevel(DGSelectionLevel,DGSelectionDefault);
 const CGFloat light=DGAppearanceLevel(DGLightLevel,DGLightDefault);
 const CGFloat dark=DGAppearanceLevel(DGDarkLevel,DGDarkDefault);
 return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){
  const BOOL isDark=traits.userInterfaceStyle==UIUserInterfaceStyleDark;
  const CGFloat base=isDark?.12+dark*.25:.647+light*.35;
  const CGFloat offset=(selection-DGSelectionDefault)*(isDark?.30:.32);
  return [UIColor colorWithWhite:std::clamp(base+offset,isDark?.05:.50,isDark?.50:.99) alpha:1];
 }];
}
static void DGRefreshAppearance(UIView *view){
 NSArray *surface=objc_getAssociatedObject(view,&DGSurfaceKey);
 if(surface)view.backgroundColor=DGSurfaceColor([surface[0]boolValue],[surface[1]doubleValue]);
 NSNumber *glass=objc_getAssociatedObject(view,&DGGlassKey);
 if(glass)DGStyleGlass((UIVisualEffectView *)view,glass.boolValue);
 if([view isKindOfClass:UISegmentedControl.class])
  ((UISegmentedControl *)view).selectedSegmentTintColor=DGSelectedControlBackground();
 for(UIView *child in view.subviews.copy)DGRefreshAppearance(child);
}
void DGApplyAppearance(void) {
 static BOOL pending=NO;
 if(pending)return;
 pending=YES;
 dispatch_async(dispatch_get_main_queue(),^{
  pending=NO;
  const UIUserInterfaceStyle style=DGPreferredStyle();
  [UISegmentedControl appearance].selectedSegmentTintColor=DGSelectedControlBackground();
  [UIView performWithoutAnimation:^{
   for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
    if(![scene isKindOfClass:UIWindowScene.class])continue;
    for(UIWindow *window in ((UIWindowScene *)scene).windows){
     UIViewController *root=window.rootViewController;
     if(!root)continue;
     if(window.overrideUserInterfaceStyle!=style)window.overrideUserInterfaceStyle=style;
     DGRefreshAppearance(window);
     [root setNeedsStatusBarAppearanceUpdate];
     [root.presentedViewController setNeedsStatusBarAppearanceUpdate];
    }
   }
   [NSNotificationCenter.defaultCenter postNotificationName:@"DGAppearanceChanged" object:nil];
  }];
 });
}

@interface DGAppearanceSettings:UIViewController<UIScrollViewDelegate>
@property(nonatomic,copy) NSDictionary *profile;
@property(nonatomic,strong) DGBridge *bridge;
@end
@implementation DGAppearanceSettings {
 UIScrollView *_scroll,*_previewScroll;
 UIView *_preview;
 DGImage *_avatar;
 UILabel *_name,*_bio;
 NSArray<DGImage *> *_tiles;
 NSMutableDictionary<NSString *,NSArray *> *_previewWorks;
 NSArray<UILabel *> *_letters;
 UIImageView *_easterImage;
 UIView *_letterSweep;
 CAGradientLayer *_letterGradient;
 UISelectionFeedbackGenerator *_letterFeedback;
 CGFloat _gridEnd,_releaseOffset;
 NSInteger _revealedLetters;
 NSUInteger _letterFeedbackGeneration;
 BOOL _lettersSwept,_shouldSettle;
 UIVisualEffectView *_tabsGlass;
 UISegmentedControl *_tabs,*_modes;
 NSArray<UISlider *> *_sliders;
 NSArray<UILabel *> *_captions;
 UIButton *_reset;
}
- (void)viewDidLoad {
 [super viewDidLoad];
 self.title=@"外观调节";
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
 DGStyleSurface(self.view,NO,1);
 _scroll=[UIScrollView new];
 [self.view addSubview:_scroll];
 _preview=[UIView new];
 _preview.layer.cornerRadius=26;
 _preview.layer.cornerCurve=kCACornerCurveContinuous;
 _preview.clipsToBounds=YES;
 DGStyleSurface(_preview,YES,1);
 [_scroll addSubview:_preview];
 _previewScroll=[UIScrollView new];
 _previewScroll.alwaysBounceVertical=YES;
 _previewScroll.showsVerticalScrollIndicator=YES;
 _previewScroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
 _previewScroll.delegate=self;
 [_preview addSubview:_previewScroll];
 [_scroll.panGestureRecognizer requireGestureRecognizerToFail:_previewScroll.panGestureRecognizer];
 _avatar=[DGImage new];
 _avatar.contentMode=UIViewContentModeScaleAspectFill;
 _avatar.clipsToBounds=YES;
 _avatar.layer.cornerRadius=25;
 _avatar.tintColor=UIColor.secondaryLabelColor;
 _avatar.placeholderImage=[UIImage systemImageNamed:@"person.crop.circle.fill"];
 [_avatar remote:@""];
 [_previewScroll addSubview:_avatar];
 _name=Label(21,UIFontWeightBold);
 NSString *nickname=Text(String(self.profile[@"nickname"]));
 _name.text=nickname.length?nickname:@"个人主页";
 [_previewScroll addSubview:_name];
 _bio=Label(12,UIFontWeightRegular);
 _bio.textColor=UIColor.secondaryLabelColor;
 NSString *signature=Text(String(self.profile[@"signature"]));
 _bio.text=signature.length?signature:@"作品、喜欢和收藏";
 [_previewScroll addSubview:_bio];
 NSMutableArray *tiles=[NSMutableArray array];
 for(NSUInteger index=0;index<9;++index){
  DGImage *tile=[DGImage new];
  tile.maximumPixelSize=360;
  tile.contentMode=UIViewContentModeScaleAspectFill;
  tile.clipsToBounds=YES;
  tile.layer.cornerRadius=8;
  tile.backgroundColor=UIColor.tertiarySystemFillColor;
  [_previewScroll addSubview:tile];
  [tiles addObject:tile];
 }
 _tiles=tiles.copy;
 _previewWorks=[NSMutableDictionary dictionary];
 _letterFeedback=[UISelectionFeedbackGenerator new];
 NSMutableArray *letters=[NSMutableArray array];
 for(NSString *character in @[@"D",@"O",@"U",@"!"]){
  UILabel *letter=Label(35,UIFontWeightHeavy);
  letter.text=character;letter.textAlignment=NSTextAlignmentCenter;letter.alpha=0;
  [letters addObject:letter];[_previewScroll addSubview:letter];
 }
 _letters=letters.copy;
 _letterSweep=[UIView new];
 _letterSweep.userInteractionEnabled=NO;
 _letterSweep.hidden=YES;
 _letterSweep.clipsToBounds=YES;
 UIView *mask=[UIView new];
 for(UILabel *source in _letters){
  UILabel *letter=Label(35,UIFontWeightHeavy);
  letter.text=source.text;
  letter.textColor=UIColor.whiteColor;
  letter.textAlignment=NSTextAlignmentCenter;
  [mask addSubview:letter];
 }
 _letterSweep.maskView=mask;
 _letterGradient=[CAGradientLayer layer];
 _letterGradient.colors=@[
  (__bridge id)UIColor.clearColor.CGColor,(__bridge id)UIColor.systemPinkColor.CGColor,
  (__bridge id)UIColor.systemYellowColor.CGColor,(__bridge id)UIColor.systemCyanColor.CGColor,
  (__bridge id)UIColor.systemPurpleColor.CGColor,(__bridge id)UIColor.clearColor.CGColor
 ];
 _letterGradient.startPoint=CGPointMake(0,.5);
 _letterGradient.endPoint=CGPointMake(1,.5);
 [_letterSweep.layer addSublayer:_letterGradient];
 [_previewScroll addSubview:_letterSweep];
 NSString *art=[NSBundle.mainBundle pathForResource:@"DouLitePreview" ofType:@"png"];
 _easterImage=[[UIImageView alloc]initWithImage:art?[UIImage imageWithContentsOfFile:art]:nil];
 _easterImage.contentMode=UIViewContentModeScaleAspectFit;
 _easterImage.clipsToBounds=YES;_easterImage.layer.cornerRadius=16;_easterImage.alpha=0;
 [_previewScroll addSubview:_easterImage];
 _tabsGlass=Glass(19);
 [_preview addSubview:_tabsGlass];
 _tabs=[[UISegmentedControl alloc]initWithItems:@[@"作品",@"喜欢",@"收藏"]];
 _tabs.selectedSegmentIndex=0;
 [_tabs addTarget:self action:@selector(previewTabChanged) forControlEvents:UIControlEventValueChanged];
 [_tabsGlass.contentView addSubview:_tabs];
 _modes=[[UISegmentedControl alloc]initWithItems:@[@"深色",@"浅色",@"自动"]];
 _modes.selectedSegmentIndex=std::clamp([NSUserDefaults.standardUserDefaults integerForKey:DGAppearanceMode],(NSInteger)0,(NSInteger)2);
 [_modes addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
 [_scroll addSubview:_modes];
 NSMutableArray *sliders=[NSMutableArray array],*captions=[NSMutableArray array];
 NSArray *keys=@[DGLightLevel,DGDarkLevel,DGGlassLevel,DGSelectionLevel];
 NSArray *labels=@[@"浅色亮度",@"深色亮度",@"玻璃色调",@"选中背景亮度"];
 const CGFloat defaults[]={DGLightDefault,DGDarkDefault,DGGlassDefault,DGSelectionDefault};
 for(NSUInteger index=0;index<keys.count;++index){
  UILabel *caption=Label(15,UIFontWeightSemibold);
  caption.text=labels[index];
  [_scroll addSubview:caption];
  [captions addObject:caption];
  UISlider *slider=[UISlider new];
  slider.continuous=YES;
  slider.minimumValue=0;
  slider.maximumValue=1;
  slider.value=DGAppearanceLevel(keys[index],defaults[index]);
  slider.accessibilityIdentifier=keys[index];
  slider.accessibilityLabel=labels[index];
  NSString *min=index==2?@"square.on.square":@"sun.min";
  NSString *max=index==2?@"square.fill.on.square.fill":@"sun.max";
  slider.minimumValueImage=[UIImage systemImageNamed:min];
  slider.maximumValueImage=[UIImage systemImageNamed:max];
  DGStyleSurface(slider,YES,1);
  slider.layer.cornerRadius=18;
  [slider addTarget:self action:@selector(levelChanged:) forControlEvents:UIControlEventValueChanged];
  [_scroll addSubview:slider];
  [sliders addObject:slider];
 }
 _sliders=sliders.copy;_captions=captions.copy;
 _reset=[UIButton buttonWithType:UIButtonTypeSystem];
 [_reset setTitle:@"重置默认" forState:UIControlStateNormal];
 [_reset addTarget:self action:@selector(resetDefaults) forControlEvents:UIControlEventTouchUpInside];
 DGStyleSurface(_reset,YES,1);
 _reset.layer.cornerRadius=18;
 [_scroll addSubview:_reset];
 [self updateBrightnessControls];
 [self applyPreviewProfile];
 if(self.bridge&&![self.profile[@"loggedIn"] boolValue]){
  __weak DGAppearanceSettings *weak=self;
  [self.bridge request:@"profile" parameters:@{} completion:^(NSDictionary *profile,NSString *error){
   DGAppearanceSettings *page=weak;
   if(page&&!error&&[profile[@"loggedIn"] boolValue]){page.profile=profile;[page applyPreviewProfile];}
  }];
 }
}
- (void)applyPreviewProfile {
 if([self.profile[@"loggedIn"] boolValue]){
  [_avatar remote:Text(String(self.profile[@"avatar"]))];
  _name.text=Text(String(self.profile[@"nickname"]));
  _bio.text=Text(String(self.profile[@"signature"]));
 }
 [self previewTabChanged];
}
- (void)showPreviewWorks:(NSArray *)records {
 for(NSUInteger index=0;index<_tiles.count;++index){
  NSDictionary *record=index<records.count?records[index]:nil;
  [_tiles[index] remote:Text(String(record[@"cover"]))];
 }
}
- (void)previewTabChanged {
 ++_letterFeedbackGeneration;
 _lettersSwept=NO;
 [_letterGradient removeAnimationForKey:@"letterSweep"];
 _letterSweep.hidden=YES;
 _shouldSettle=NO;
 [_previewScroll setContentOffset:CGPointZero animated:NO];
 NSString *key=@[@"works",@"likes",@"collections"][MAX(0,_tabs.selectedSegmentIndex)];
 NSArray *saved=_previewWorks[key];
 [self showPreviewWorks:saved];
 if(saved||![self.profile[@"loggedIn"] boolValue]||!self.bridge)return;
 _previewWorks[key]=@[];
 __weak DGAppearanceSettings *weak=self;
 NSString *sec=Text(String(self.profile[@"sec"]));
 [self.bridge request:key parameters:@{@"sec":sec,@"count":@9,@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
  DGAppearanceSettings *page=weak;
  if(!page)return;
  if(error){[page->_previewWorks removeObjectForKey:key];return;}
  NSArray *records=Array(result[@"items"]);
  page->_previewWorks[key]=[records subarrayWithRange:NSMakeRange(0,MIN((NSUInteger)9,records.count))];
  if([key isEqualToString:@[@"works",@"likes",@"collections"][MAX(0,page->_tabs.selectedSegmentIndex)]])
   [page showPreviewWorks:page->_previewWorks[key]];
 }];
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
 if(scrollView!=_previewScroll||_gridEnd<=0)return;
 const CGFloat bottom=CGRectGetMaxY(scrollView.bounds);
 const CGFloat reveal=MAX(0,bottom-_gridEnd-50);
 const BOOL reduceMotion=UIAccessibilityIsReduceMotionEnabled();
 NSInteger shown=0;
 for(NSUInteger index=0;index<_letters.count;++index){
  CGFloat progress=std::clamp((reveal-index*26)/20.,0.,1.);
  UILabel *letter=_letters[index];
  letter.alpha=progress;
  letter.transform=reduceMotion?CGAffineTransformIdentity:
   CGAffineTransformMakeTranslation(0,12*(1-progress));
  if(progress>=.65)++shown;
 }
 if(shown>_revealedLetters&&scrollView.dragging){
  [_letterFeedback selectionChanged];
  const NSUInteger generation=_letterFeedbackGeneration;
  __weak DGAppearanceSettings *weak=self;
  for(NSInteger step=1;step<shown-_revealedLetters;++step){
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,step*38*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
    DGAppearanceSettings *page=weak;
    if(page&&page.viewIfLoaded.window&&page->_letterFeedbackGeneration==generation)
     [page->_letterFeedback selectionChanged];
   });
  }
  [_letterFeedback prepare];
 }
 _revealedLetters=shown;
 _letterSweep.alpha=_letters.lastObject.alpha;
 _tabsGlass.alpha=1-std::clamp(reveal/46.,0.,1.);
 _easterImage.alpha=std::clamp((bottom-CGRectGetMinY(_easterImage.frame))/DGEasterImageReveal,0.,1.);
 if(!scrollView.dragging)return;
 if(reveal<=0){
  _lettersSwept=NO;
  [_letterGradient removeAnimationForKey:@"letterSweep"];
  _letterSweep.hidden=YES;
 }else if(!_lettersSwept&&reveal>=(_letters.count-1)*26+20){
  _lettersSwept=YES;
  [self sweepEasterLetters];
 }
}
- (void)sweepEasterLetters {
 if(UIAccessibilityIsReduceMotionEnabled())return;
 _letterSweep.hidden=NO;
 const CGFloat width=_letterSweep.bounds.size.width;
 if(width<=0)return;
 [CATransaction begin];
 [CATransaction setDisableActions:YES];
 _letterGradient.frame=CGRectMake(width,0,width,_letterSweep.bounds.size.height);
 [CATransaction commit];
 CABasicAnimation *sweep=[CABasicAnimation animationWithKeyPath:@"position.x"];
 sweep.fromValue=@(-width*.5);
 sweep.toValue=@(width*1.5);
 sweep.duration=.58;
 sweep.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
 [_letterGradient addAnimation:sweep forKey:@"letterSweep"];
}
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
 if(scrollView!=_previewScroll)return;
 _shouldSettle=NO;
 [_letterFeedback prepare];
}
- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(CGPoint *)target {
 if(scrollView!=_previewScroll||_gridEnd<=0)return;
 const CGFloat gridOffset=MAX(0,_gridEnd+45-scrollView.bounds.size.height);
 const CGFloat imageOffset=MAX(0,scrollView.contentSize.height-scrollView.bounds.size.height);
 const CGFloat offset=scrollView.contentOffset.y;
 if(offset<=gridOffset){
  target->y=MIN(target->y,gridOffset);
  return;
 }
 const BOOL fullyVisible=CGRectGetMaxY(scrollView.bounds)>=CGRectGetMaxY(_easterImage.frame)-1;
 const BOOL showImage=fullyVisible&&velocity.y>=-.15;
 _releaseOffset=showImage?imageOffset:gridOffset;
 _shouldSettle=YES;
 target->y=_releaseOffset;
}
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
 if(scrollView==_previewScroll&&!decelerate)[self finishPreviewScroll];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
 if(scrollView==_previewScroll)[self finishPreviewScroll];
}
- (void)finishPreviewScroll {
 if(!_shouldSettle)return;
 _shouldSettle=NO;
 if(fabs(_previewScroll.contentOffset.y-_releaseOffset)>1)
  [_previewScroll setContentOffset:CGPointMake(0,_releaseOffset) animated:!UIAccessibilityIsReduceMotionEnabled()];
}
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews];
 _scroll.frame=self.view.bounds;
 const CGFloat width=MIN(470,self.view.bounds.size.width-36);
 const CGFloat left=(self.view.bounds.size.width-width)*.5;
 const CGFloat topSpace=14;
 _preview.frame=CGRectMake(left,14+topSpace,width,244);
 _previewScroll.frame=_preview.bounds;
 _avatar.frame=CGRectMake(16,16,50,50);
 _name.frame=CGRectMake(78,17,width-96,26);
 _bio.frame=CGRectMake(78,44,width-96,18);
 const CGFloat tileWidth=(width-44)/3;
 for(NSUInteger index=0;index<_tiles.count;++index)
  _tiles[index].frame=CGRectMake(16+(index%3)*(tileWidth+6),87+(index/3)*141,tileWidth,135);
 _gridEnd=87+((_tiles.count+2)/3)*141;
 _letterSweep.frame=CGRectMake(width*.5-76,_gridEnd+13,152,50);
 _letterSweep.maskView.frame=_letterSweep.bounds;
 for(NSUInteger index=0;index<_letters.count;++index){
  const CGRect frame=CGRectMake(index*38,0,38,50);
  _letters[index].frame=CGRectOffset(frame,_letterSweep.frame.origin.x,_letterSweep.frame.origin.y);
  _letterSweep.maskView.subviews[index].frame=frame;
 }
 const CGFloat imageSize=MIN(width-32,222);
 _easterImage.frame=CGRectMake((width-imageSize)*.5,_gridEnd+151,imageSize,imageSize);
 _previewScroll.contentSize=CGSizeMake(width,CGRectGetMaxY(_easterImage.frame)+16);
 [self scrollViewDidScroll:_previewScroll];
 _tabsGlass.frame=CGRectMake(16,181,width-32,42);
 _tabs.frame=CGRectInset(_tabsGlass.bounds,5,5);
 _modes.frame=CGRectMake(left,278+topSpace,width,34);
 CGFloat y=333+topSpace;
 for(NSUInteger index=0;index<_sliders.count;++index){
  if(_sliders[index].hidden)continue;
  _captions[index].frame=CGRectMake(left+2,y,width-4,21);
  _sliders[index].frame=CGRectMake(left,y+26,width,39);
  y+=79;
 }
 _reset.frame=CGRectMake(left,y+3,width,44);
 _scroll.contentSize=CGSizeMake(self.view.bounds.size.width,CGRectGetMaxY(_reset.frame)+24);
}
- (void)updateBrightnessControls {
 const NSInteger mode=_modes.selectedSegmentIndex;
 const BOOL dark=mode==0||(mode==2&&self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark);
 _sliders[0].hidden=_captions[0].hidden=dark;
 _sliders[1].hidden=_captions[1].hidden=!dark;
 [self.view setNeedsLayout];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
 [super traitCollectionDidChange:previous];
 if(_sliders.count&&[previous hasDifferentColorAppearanceComparedToTraitCollection:self.traitCollection])[self updateBrightnessControls];
}
- (void)modeChanged{
 [NSUserDefaults.standardUserDefaults setInteger:_modes.selectedSegmentIndex forKey:DGAppearanceMode];
 [self updateBrightnessControls];
 DGApplyAppearance();
}
- (void)levelChanged:(UISlider *)slider{
 if(slider.hidden)return;
 [NSUserDefaults.standardUserDefaults setDouble:slider.value forKey:slider.accessibilityIdentifier];
 DGApplyAppearance();
}
- (void)resetDefaults {
 NSUserDefaults *preferences=NSUserDefaults.standardUserDefaults;
 for(NSString *key in @[DGLightLevel,DGDarkLevel,DGGlassLevel,DGSelectionLevel])[preferences removeObjectForKey:key];
 [_sliders[0] setValue:DGLightDefault animated:YES];
 [_sliders[1] setValue:DGDarkDefault animated:YES];
 [_sliders[2] setValue:DGGlassDefault animated:YES];
 [_sliders[3] setValue:DGSelectionDefault animated:YES];
 DGApplyAppearance();
}
- (void)close{[self dismissViewControllerAnimated:YES completion:nil];}
@end
UIViewController *DGMakeAppearanceSettings(NSDictionary *profile,DGBridge *bridge){
 DGAppearanceSettings *settings=[DGAppearanceSettings new];settings.profile=profile;settings.bridge=bridge;return settings;
}
