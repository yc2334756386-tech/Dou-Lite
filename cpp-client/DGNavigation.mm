#import "DGAnimation.h"
#import "DGCommon.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "DGDiagnostics.h"
#include <algorithm>
@interface DGTransitionClock:NSObject
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic) CFTimeInterval last,maxGap;
@property(nonatomic) NSUInteger frames,longFrames;
- (void)tick:(CADisplayLink *)link;
@end
@implementation DGTransitionClock
- (void)tick:(CADisplayLink *)link{if(_last){CFTimeInterval gap=link.timestamp-_last,nominal=link.targetTimestamp-link.timestamp;_maxGap=MAX(_maxGap,gap);if(nominal>0&&gap>nominal*1.65)++_longFrames;}++_frames;_last=link.timestamp;}
@end
@interface DGPagePresentation:UIPresentationController
@end
@implementation DGPagePresentation
- (BOOL)shouldRemovePresentersView{return NO;}
- (BOOL)shouldPresentInFullscreen{return YES;}
- (CGRect)frameOfPresentedViewInContainerView{return self.containerView.bounds;}
@end
@interface DGPageAnimator:NSObject<UIViewControllerAnimatedTransitioning>
@property(nonatomic) BOOL presenting;
@property(nonatomic) BOOL search;
@property(nonatomic,weak) UIView *searchSource,*searchDestination;
@end
@implementation DGPageAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context{return DGDuration(self.search?.42:.32);}
- (void)animateSearch:(id<UIViewControllerContextTransitioning>)context {
 UIView *container=context.containerView;
 UIViewController *to=[context viewControllerForKey:UITransitionContextToViewControllerKey];
 UIView *front=[context viewForKey:(self.presenting?UITransitionContextToViewKey:UITransitionContextFromViewKey)];
 if(!front)front=(self.presenting?to:[context viewControllerForKey:UITransitionContextFromViewControllerKey]).view;
 if(self.presenting){
  CGRect frame=[context finalFrameForViewController:to];
  front.frame=CGRectIsEmpty(frame)?container.bounds:frame;
  [container addSubview:front];
 }
 [front setNeedsLayout];
 [front layoutIfNeeded];
 UIView *source=self.searchSource;
 UIView *bar=self.searchDestination;
 UIView *header=bar.superview;
 const NSUInteger index=[header.subviews indexOfObjectIdenticalTo:bar];
 const BOOL morph=source.window&&bar.window&&index!=NSNotFound&&[bar isDescendantOfView:front];
 const CGRect compact=[source convertRect:source.bounds toView:container];
 const CGRect expanded=[bar convertRect:bar.bounds toView:container];
 const BOOL opening=self.presenting;
 const CGFloat progress=DGSearchBarCollapse(header);
 if(morph){
  [container addSubview:bar];
  DGLayoutSearchTransitionBar(header,opening?compact:expanded,opening?1:progress);
  source.hidden=YES;
 }
 UIVisualEffectView *blur=[[UIVisualEffectView alloc]initWithEffect:nil];
 blur.frame=container.bounds;
 blur.userInteractionEnabled=NO;
 [container insertSubview:blur belowSubview:front];
 UIVisualEffect *effect=UIAccessibilityIsReduceMotionEnabled()?nil:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
 blur.effect=opening?nil:effect;
 front.alpha=opening?0:1;
 DGAnimatePresentation(opening?to:nil,.42,^{
  blur.effect=opening?effect:nil;
  front.alpha=opening?1:0;
  if(morph)DGLayoutSearchTransitionBar(header,opening?expanded:compact,opening?progress:1);
 },^(BOOL done){
  const BOOL completed=(done||!opening)&&!context.transitionWasCancelled;
  [UIView performWithoutAnimation:^{
   if(morph){
    [header insertSubview:bar atIndex:MIN(index,header.subviews.count)];
    [header setNeedsLayout];
    [header layoutIfNeeded];
    source.hidden=NO;
   }
   if(opening!=completed)[front removeFromSuperview];
   [blur removeFromSuperview];
   front.alpha=1;
  }];
  [context completeTransition:completed];
  if(completed!=opening)[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
 });
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context{
 if(self.search){[self animateSearch:context];return;}
 UIView *container=context.containerView,*from=[context viewForKey:UITransitionContextFromViewKey],*to=[context viewForKey:UITransitionContextToViewKey];
 UIViewController *destination=[context viewControllerForKey:UITransitionContextToViewControllerKey];if(!to)to=destination.view;CGRect frame=[context finalFrameForViewController:destination];if(CGRectIsEmpty(frame))frame=container.bounds;to.frame=frame;CGFloat width=container.bounds.size.width;
 if(self.presenting){[container addSubview:to];to.transform=CGAffineTransformMakeTranslation(width,0);}else{to.hidden=NO;to.alpha=1;if(!to.superview)[container insertSubview:to belowSubview:from];if(to.superview==container)to.transform=CGAffineTransformMakeTranslation(-width*.24,0);}
 DGAnimatePresentation(self.presenting?destination:nil,.32,^{
  to.transform=CGAffineTransformIdentity;
  from.transform=CGAffineTransformMakeTranslation(self.presenting?-width*.24:width,0);
 },^(BOOL done){
  const BOOL completed=(done||!self.presenting)&&!context.transitionWasCancelled;
  if(self.presenting&&!completed)[to removeFromSuperview];
  from.transform=CGAffineTransformIdentity;to.transform=CGAffineTransformIdentity;
  [context completeTransition:completed];
  if(completed!=self.presenting)[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
 });
}
@end
@interface DGPageTransition:NSObject<UIViewControllerTransitioningDelegate>
@property(nonatomic,strong) UIPercentDrivenInteractiveTransition *interaction;
@property(nonatomic,weak) UIView *searchSource,*searchDestination;
@end
@implementation DGPageTransition
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source{
 DGPageAnimator *animation=[DGPageAnimator new];animation.presenting=YES;
 animation.search=self.searchSource!=nil;
 animation.searchSource=self.searchSource;
 animation.searchDestination=self.searchDestination;
 return animation;
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed{DGPageAnimator *animation=[DGPageAnimator new];
 animation.search=self.searchSource!=nil;
 animation.searchSource=self.searchSource;
 animation.searchDestination=self.searchDestination;
 return animation;}
- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForDismissal:(id<UIViewControllerAnimatedTransitioning>)animator{return self.interaction;}
- (UIPresentationController *)presentationControllerForPresentedViewController:(UIViewController *)presented presentingViewController:(UIViewController *)presenting sourceViewController:(UIViewController *)source{return [[DGPagePresentation alloc]initWithPresentedViewController:presented presentingViewController:presenting];}
@end
static const void *DGPageKey=&DGPageKey;
static id<DGInPageBack> InPageBackTarget(UIViewController *page) {
 id<DGInPageBack> target=(id<DGInPageBack>)page;
 if(![page conformsToProtocol:@protocol(DGInPageBack)]||
    ![page respondsToSelector:@selector(dgHandleBackGesture)]||![target dgHasPreviousPage])return nil;
 return target;
}
static BOOL CanDismissNavigationRoot(UINavigationController *navigation,BOOL allowTransition) {
 UIViewController *root=navigation.topViewController;
 if(!root||navigation.viewControllers.count!=1||!navigation.presentingViewController||
    navigation.presentedViewController||(!allowTransition&&navigation.transitionCoordinator)||
    navigation.isBeingDismissed||navigation.modalInPresentation||root.modalInPresentation||
    !DGWorkAllowsReturnGesture(root)||DGHasInlineImagePreview(root))return NO;
 return ![root conformsToProtocol:@protocol(DGInPageBack)]||![(id<DGInPageBack>)root dgHasPreviousPage];
}
BOOL DGCanSwipeToDismissNavigationRoot(UINavigationController *navigation) {
 return CanDismissNavigationRoot(navigation,NO);
}
void DGConfigurePageTransition(UIViewController *controller){DGPageTransition *transition=[DGPageTransition new];objc_setAssociatedObject(controller,DGPageKey,transition,OBJC_ASSOCIATION_RETAIN_NONATOMIC);controller.transitioningDelegate=transition;controller.modalPresentationStyle=UIModalPresentationCustom;controller.modalPresentationCapturesStatusBarAppearance=YES;}
void DGConfigureSearchTransition(UIViewController *controller,UIView *source,UIView *destination){
 DGConfigurePageTransition(controller);
 DGPageTransition *transition=objc_getAssociatedObject(controller,DGPageKey);
 transition.searchSource=source;
 transition.searchDestination=destination;
}

@interface DGRightEdgeBack:NSObject<UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,copy) BOOL (^canReturn)(void);
@property(nonatomic,copy) dispatch_block_t returnAction;
- (void)installInView:(UIView *)view;
- (void)finishQueuedReturn;
@end
@implementation DGRightEdgeBack {
 CAShapeLayer *_surface;
 UIImageView *_arrow;
 CGFloat _startY,_furthest;
 __weak UIViewController *_returnPage;
 __weak UIWindow *_returnWindow;
 CFTimeInterval _returnDeadline;
 BOOL _returnQueued;
}
- (void)installInView:(UIView *)view {
 UIPanGestureRecognizer *gesture=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(pan:)];
 gesture.maximumNumberOfTouches=1;
 gesture.delegate=self;
 [view addGestureRecognizer:gesture];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
 if(![NSUserDefaults.standardUserDefaults boolForKey:@"douglass.navigation.rightBack"]||!self.canReturn||!self.canReturn())return NO;
 UIView *view=gesture.view;
 CGPoint point=[touch locationInView:view];
 if(CGRectGetMaxX(view.bounds)-point.x>26)return NO;
 for(UIView *control=touch.view;control&&control!=view;control=control.superview)
  if([control isKindOfClass:UISlider.class])return NO;
 _startY=point.y;
 return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIPanGestureRecognizer *)gesture {
 CGPoint velocity=[gesture velocityInView:gesture.view];
 if(_returnQueued||velocity.x>=-fabs(velocity.y)*.50||!self.canReturn())return NO;
 UIViewController *owner=self.owner;
 UINavigationController *nav=[owner isKindOfClass:UINavigationController.class]?(UINavigationController *)owner:nil;
 _returnPage=nav?nav.topViewController:owner;
 _returnWindow=gesture.view.window;
 return _returnPage&&_returnWindow;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
 if(![NSUserDefaults.standardUserDefaults boolForKey:@"douglass.navigation.rightBack"])return NO;
 return [other.view isKindOfClass:UIScrollView.class]&&other==((UIScrollView *)other.view).panGestureRecognizer;
}
- (void)pan:(UIPanGestureRecognizer *)gesture {
 UIView *view=gesture.view;
 const CGFloat distance=MAX(0,-[gesture translationInView:view].x);
 const CGFloat threshold=MIN(96,view.bounds.size.width*.25);
 if(gesture.state==UIGestureRecognizerStateBegan){
  _furthest=0;
  _surface=[CAShapeLayer layer];
  _surface.frame=view.bounds;
  _surface.fillColor=[UIColor colorWithWhite:.10 alpha:.82].CGColor;
  [view.layer addSublayer:_surface];
  _arrow=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"chevron.left"]];
  _arrow.tintColor=UIColor.whiteColor;
  _arrow.contentMode=UIViewContentModeCenter;
  _arrow.userInteractionEnabled=NO;
  _arrow.bounds=CGRectMake(0,0,26,32);
  [view addSubview:_arrow];
 }
 if(gesture.state==UIGestureRecognizerStateBegan||gesture.state==UIGestureRecognizerStateChanged){
  if(_furthest<threshold&&distance>=threshold)DGHaptic();
  _furthest=MAX(_furthest,distance);
  const CGFloat reveal=MIN(1,distance/MAX(1,threshold));
  const CGFloat width=48*reveal,right=CGRectGetMaxX(view.bounds);
  const CGFloat center=std::clamp(_startY,44.,MAX(44.,CGRectGetMaxY(view.bounds)-44.));
  UIBezierPath *shape=[UIBezierPath bezierPath];
  [shape moveToPoint:CGPointMake(right,center-43)];
  [shape addQuadCurveToPoint:CGPointMake(right-width,center) controlPoint:CGPointMake(right-width,center-32)];
  [shape addQuadCurveToPoint:CGPointMake(right,center+43) controlPoint:CGPointMake(right-width,center+32)];
  [shape closePath];
  [CATransaction begin];[CATransaction setDisableActions:YES];
  _surface.path=shape.CGPath;
  [CATransaction commit];
  _arrow.center=CGPointMake(right-width*.5,center);
  _arrow.alpha=reveal;
  return;
 }
 [_surface removeFromSuperlayer];_surface=nil;
 [_arrow removeFromSuperview];_arrow=nil;
 if(gesture.state!=UIGestureRecognizerStateEnded||distance<threshold||
    _furthest-distance>14||[gesture velocityInView:view].x>=100)return;
 _returnQueued=YES;
 _returnDeadline=CACurrentMediaTime()+MAX(1.,DGDuration(.5)+.5);
 dispatch_async(dispatch_get_main_queue(),^{[self finishQueuedReturn];});
}
- (void)finishQueuedReturn {
 UIViewController *owner=self.owner;
 UINavigationController *nav=[owner isKindOfClass:UINavigationController.class]?(UINavigationController *)owner:nil;
 UIViewController *page=_returnPage;
 UIWindow *window=_returnWindow;
 if(!owner||!page||!window||owner.viewIfLoaded.window!=window||
    (nav&&nav.topViewController!=page)||owner.isBeingDismissed||page.isBeingDismissed||
    page.isMovingFromParentViewController||CACurrentMediaTime()>=_returnDeadline){
  _returnQueued=NO;
  return;
 }
 if(![NSUserDefaults.standardUserDefaults boolForKey:@"douglass.navigation.rightBack"]||!self.canReturn()){
  _returnQueued=NO;
  return;
 }
 if(DGReversePresentation(owner)){
  DGDiagnostic(@"navigation.right_edge.reverse",NSStringFromClass(owner.class));
  _returnQueued=NO;
  return;
 }
 id<UIViewControllerTransitionCoordinator> transition=nav.transitionCoordinator?:page.transitionCoordinator;
 if(transition.isInteractive){_returnQueued=NO;return;}
 UIViewController *incoming=[transition viewControllerForKey:UITransitionContextToViewControllerKey];
 const BOOL zoomPush=nav.viewControllers.count>1&&incoming==page&&page.preferredTransition;
 if(zoomPush){
  DGDiagnostic(@"navigation.right_edge.reverse_zoom",NSStringFromClass(page.class));
  self.returnAction();
  _returnQueued=NO;
  return;
 }
 for(UIViewController *controller=page;controller;controller=controller.parentViewController){
  if(controller.isBeingPresented||controller.isMovingToParentViewController||controller.transitionCoordinator){
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,24*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self finishQueuedReturn];});
   return;
  }
 }
 DGDiagnostic(@"navigation.right_edge.return",NSStringFromClass(page.class));
 self.returnAction();
 _returnQueued=NO;
}
@end
void DGInstallRightEdgeBack(UIViewController *owner,UIView *view,BOOL (^canReturn)(void),dispatch_block_t returnAction) {
 static char key;
 DGRightEdgeBack *edge=[DGRightEdgeBack new];
 edge.owner=owner;
 edge.canReturn=canReturn;
 edge.returnAction=returnAction;
 [edge installInView:view];
 objc_setAssociatedObject(view,&key,edge,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@interface DGNavigationController()<UIGestureRecognizerDelegate>
- (BOOL)canPopFromEdgeAllowingTransition:(BOOL)allowTransition;
@end
@implementation DGNavigationController{
 UIScreenEdgePanGestureRecognizer *_rootBack;
 __weak UIViewController *_inPageBackSource;
}
- (void)trackTransition:(uint64_t)priority started:(CFTimeInterval)started operation:(NSString *)operation{
 id<UIViewControllerTransitionCoordinator> transition=self.transitionCoordinator;if(!transition){DGEndAnimationPriority(priority);return;}
 DGTransitionClock *probe=nil;if(DGDiagnosticEnabled()){probe=[DGTransitionClock new];probe.link=[CADisplayLink displayLinkWithTarget:probe selector:@selector(tick:)];DGApplyDisplayLinkRate(probe.link,self.view);[probe.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];DGDiagnostic(@"transition.prepared",[NSString stringWithFormat:@"operation=%@ preparation_ms=%.1f",operation,(CACurrentMediaTime()-started)*1000]);}
 BOOL registered=[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){DGEndAnimationPriority(priority);[probe.link invalidate];probe.link=nil;if(probe)DGDiagnostic(@"transition.finished",[NSString stringWithFormat:@"operation=%@ elapsed_ms=%.1f frames=%lu max_gap_ms=%.1f long_frames=%lu cancelled=%d",operation,(CACurrentMediaTime()-started)*1000,(unsigned long)probe.frames,probe.maxGap*1000,(unsigned long)probe.longFrames,context.isCancelled]);}];
 if(!registered){DGEndAnimationPriority(priority);[probe.link invalidate];probe.link=nil;}else if(probe){__weak DGTransitionClock *weak=probe;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{DGTransitionClock *clock=weak;[clock.link invalidate];clock.link=nil;});}
}
- (void)pushViewController:(UIViewController *)controller animated:(BOOL)animated{CFTimeInterval start=CACurrentMediaTime();uint64_t priority=animated?DGBeginAnimationPriority(3):0;[super pushViewController:controller animated:animated];if(priority)[self trackTransition:priority started:start operation:@"push"];}
- (UIViewController *)popViewControllerAnimated:(BOOL)animated{CFTimeInterval start=CACurrentMediaTime();uint64_t priority=animated?DGBeginAnimationPriority(3):0;UIViewController *page=[super popViewControllerAnimated:animated];if(priority)[self trackTransition:priority started:start operation:@"pop"];return page;}
- (NSArray<UIViewController *> *)popToViewController:(UIViewController *)controller animated:(BOOL)animated{CFTimeInterval start=CACurrentMediaTime();uint64_t priority=animated?DGBeginAnimationPriority(3):0;NSArray *pages=[super popToViewController:controller animated:animated];if(priority)[self trackTransition:priority started:start operation:@"pop_to"];return pages;}
- (void)viewDidLoad{
 [super viewDidLoad];DGStyleSurface(self.view,NO,1);self.navigationBar.tintColor=UIColor.labelColor;self.interactivePopGestureRecognizer.enabled=YES;self.interactivePopGestureRecognizer.delegate=self;
 _rootBack=[[UIScreenEdgePanGestureRecognizer alloc]initWithTarget:self action:@selector(rootBack:)];_rootBack.edges=UIRectEdgeLeft;_rootBack.delegate=self;[self.view addGestureRecognizer:_rootBack];
 __weak DGNavigationController *weak=self;
 DGInstallRightEdgeBack(self,self.view,^BOOL{
  DGNavigationController *nav=weak;
  if(!nav)return NO;
  if(InPageBackTarget(nav.topViewController))
   return !nav.presentedViewController&&!nav.isBeingDismissed&&!DGHasInlineImagePreview(nav.topViewController);
  if(nav.viewControllers.count==1)return CanDismissNavigationRoot(nav,YES);
  return [nav canPopFromEdgeAllowingTransition:YES];
 },^{[weak returnFromRightEdge];});
}
- (UIViewController *)childViewControllerForStatusBarStyle{return self.topViewController;}
- (UIViewController *)childViewControllerForStatusBarHidden{return self.topViewController;}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];if([previous hasDifferentColorAppearanceComparedToTraitCollection:self.traitCollection])[self setNeedsStatusBarAppearanceUpdate];}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture{
 if(gesture==_rootBack){
  if(InPageBackTarget(self.topViewController))
   return !self.presentedViewController&&!self.transitionCoordinator&&!DGHasInlineImagePreview(self.topViewController);
  return [objc_getAssociatedObject(self,DGPageKey)isKindOfClass:DGPageTransition.class]&&
      DGCanSwipeToDismissNavigationRoot(self);
 }
 if(gesture!=self.interactivePopGestureRecognizer)return YES;
 return [self canPopFromEdgeAllowingTransition:NO];
}
- (BOOL)canPopFromEdgeAllowingTransition:(BOOL)allowTransition {
 UIViewController *top=self.topViewController;
 if(!DGWorkAllowsReturnGesture(top)||DGHasInlineImagePreview(top))return NO;
 if(self.presentedViewController)return NO;
 if(self.isBeingDismissed||(!allowTransition&&self.transitionCoordinator&&!top.preferredTransition))return NO;
 if(self.modalInPresentation||top.modalInPresentation)return NO;
 if([top conformsToProtocol:@protocol(DGInPageBack)]&&[(id<DGInPageBack>)top dgHasPreviousPage])return NO;
 return self.viewControllers.count>1;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
 if(gesture!=_rootBack||!InPageBackTarget(self.topViewController))return NO;
 UIScrollView *scroll=[other.view isKindOfClass:UIScrollView.class]?(UIScrollView *)other.view:nil;
 return other==scroll.panGestureRecognizer;
}
- (void)returnFromRightEdge {
 UIViewController *top=self.topViewController;
 id<UIViewControllerTransitionCoordinator> transition=self.transitionCoordinator?:top.transitionCoordinator;
 const BOOL zoomPush=top.preferredTransition&&!transition.isInteractive&&
     [transition viewControllerForKey:UITransitionContextToViewControllerKey]==top;
 if(transition&&!zoomPush)return;
 if([InPageBackTarget(top) dgHandleBackGesture])return;
 if([self canPopFromEdgeAllowingTransition:zoomPush]){[self popViewControllerAnimated:YES];return;}
 if(DGCanSwipeToDismissNavigationRoot(self)){
  UIViewController *page=self.topViewController;
  [self dismissViewControllerAnimated:YES completion:^{
   if(!self.presentingViewController&&[page respondsToSelector:@selector(dgDidReturnToPreviousPage)])
    [(id<DGInPageBack>)page dgDidReturnToPreviousPage];
  }];
 }
}
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews];
 if(@available(iOS 26.0,*)){
  self.interactiveContentPopGestureRecognizer.enabled=DGWorkAllowsReturnGesture(self.topViewController,YES)&&!InPageBackTarget(self.topViewController);
 }
}
- (void)rootBack:(UIScreenEdgePanGestureRecognizer *)gesture{
 if(gesture.state==UIGestureRecognizerStateBegan)
  _inPageBackSource=InPageBackTarget(self.topViewController)?self.topViewController:nil;
 if(UIViewController *page=_inPageBackSource){
  if(gesture.state==UIGestureRecognizerStateEnded){
   CGPoint move=[gesture translationInView:self.view],velocity=[gesture velocityInView:self.view];
   if(page==self.topViewController&&move.x>20&&(move.x>=MIN(90,self.view.bounds.size.width*.22)||velocity.x>600))
    [InPageBackTarget(page) dgHandleBackGesture];
   _inPageBackSource=nil;
  }else if(gesture.state==UIGestureRecognizerStateCancelled||gesture.state==UIGestureRecognizerStateFailed)_inPageBackSource=nil;
  return;
 }
 DGPageTransition *transition=objc_getAssociatedObject(self,DGPageKey);if(!transition)return;
 CGFloat fraction=MIN(1,MAX(0,[gesture translationInView:self.view].x/MAX(1,self.view.bounds.size.width)));
 switch(gesture.state){
  case UIGestureRecognizerStateBegan:
   if(!DGCanSwipeToDismissNavigationRoot(self))return;
   transition.interaction=[UIPercentDrivenInteractiveTransition new];transition.interaction.completionCurve=UIViewAnimationCurveEaseOut;
   {UIViewController *page=self.topViewController;[self dismissViewControllerAnimated:YES completion:^{if(!self.presentingViewController&&[page respondsToSelector:@selector(dgDidReturnToPreviousPage)])[(id<DGInPageBack>)page dgDidReturnToPreviousPage];}];}break;
  case UIGestureRecognizerStateChanged:[transition.interaction updateInteractiveTransition:fraction];break;
  case UIGestureRecognizerStateEnded:
   if(fraction>.35||[gesture velocityInView:self.view].x>650)[transition.interaction finishInteractiveTransition];else[transition.interaction cancelInteractiveTransition];transition.interaction=nil;break;
  case UIGestureRecognizerStateCancelled:case UIGestureRecognizerStateFailed:[transition.interaction cancelInteractiveTransition];transition.interaction=nil;break;
  default:break;
 }
}
@end
