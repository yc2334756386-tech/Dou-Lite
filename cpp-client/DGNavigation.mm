#import "DGAnimation.h"
#import "DGCommon.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "DGDiagnostics.h"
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
@property(nonatomic) BOOL anchored;
@property(nonatomic,weak) UIView *searchSource,*searchDestination;
@property(nonatomic,weak) UIView *anchor;
@property(nonatomic,copy) dispatch_block_t reveal;
@property(nonatomic,copy) void (^finished)(BOOL);
@property(nonatomic,strong) UIViewPropertyAnimator *activeAnimator;
@end
@implementation DGPageAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context{return DGDuration(self.anchored?.46:.32);}
- (void)animateSearch:(id<UIViewControllerContextTransitioning>)context {
 UIView *container=context.containerView;
 UIView *from=[context viewForKey:UITransitionContextFromViewKey];
 UIViewController *destination=[context viewControllerForKey:UITransitionContextToViewControllerKey];
 UIView *to=[context viewForKey:UITransitionContextToViewKey]?:destination.view;
 if(self.presenting){
  CGRect frame=[context finalFrameForViewController:destination];
  to.frame=CGRectIsEmpty(frame)?container.bounds:frame;
  [container addSubview:to];
 }else if(!to.superview)[container insertSubview:to belowSubview:from];
 [to setNeedsLayout];[to layoutIfNeeded];
 UIView *front=self.presenting?to:from;
 UIView *origin=self.presenting?self.searchSource:self.searchDestination;
 UIView *target=self.presenting?self.searchDestination:self.searchSource;
 UIView *bar=origin.window&&target.window?[origin snapshotViewAfterScreenUpdates:NO]:nil;
 if(bar){
  bar.frame=[origin convertRect:origin.bounds toView:container];
  origin.hidden=target.hidden=YES;
 }
 UIVisualEffectView *blur=[[UIVisualEffectView alloc]initWithEffect:nil];
 blur.frame=container.bounds;
 blur.userInteractionEnabled=NO;
 [container insertSubview:blur belowSubview:front];
 if(bar)[container addSubview:bar];
 if(self.presenting)front.alpha=0;
 DGAnimate(.32,^{
  if(!UIAccessibilityIsReduceMotionEnabled())blur.effect=[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
  front.alpha=self.presenting?1:0;
  if(bar)bar.frame=[target convertRect:target.bounds toView:container];
 },^(BOOL done){
  const BOOL completed=!context.transitionWasCancelled;
  if(bar){origin.hidden=target.hidden=NO;[bar removeFromSuperview];}
  [blur removeFromSuperview];
  [context completeTransition:completed];
  front.alpha=1;
  if(completed&&!self.presenting)[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
 });
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context{
 if(self.search&&self.presenting){[self animateSearch:context];return;}
 UIView *container=context.containerView,*from=[context viewForKey:UITransitionContextFromViewKey],*to=[context viewForKey:UITransitionContextToViewKey];
 UIViewController *destination=[context viewControllerForKey:UITransitionContextToViewControllerKey];if(!to)to=destination.view;CGRect frame=[context finalFrameForViewController:destination];if(CGRectIsEmpty(frame))frame=container.bounds;to.frame=frame;CGFloat width=container.bounds.size.width;
 if(self.presenting){[container addSubview:to];to.transform=CGAffineTransformMakeTranslation(width,0);}else{to.hidden=NO;to.alpha=1;if(!to.superview)[container insertSubview:to belowSubview:from];if(to.superview==container)to.transform=CGAffineTransformMakeTranslation(-width*.24,0);}
 DGAnimate(.32,^{to.transform=CGAffineTransformIdentity;from.transform=CGAffineTransformMakeTranslation(self.presenting?-width*.24:width,0);},^(BOOL done){BOOL completed=!context.transitionWasCancelled;from.transform=CGAffineTransformIdentity;to.transform=CGAffineTransformIdentity;[context completeTransition:completed];if(completed&&!self.presenting)[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];});
}
@end
@interface DGAnchoredPageAnimator:DGPageAnimator
@end
@implementation DGAnchoredPageAnimator
- (id<UIViewImplicitlyAnimating>)interruptibleAnimatorForTransition:(id<UIViewControllerContextTransitioning>)context {
 if(self.activeAnimator)return self.activeAnimator;
 UIView *container=context.containerView;
 UIView *front=[context viewForKey:self.presenting?UITransitionContextToViewKey:UITransitionContextFromViewKey];
 UIViewController *destination=[context viewControllerForKey:UITransitionContextToViewControllerKey];
 if(!front)front=[context viewControllerForKey:self.presenting?UITransitionContextToViewControllerKey:UITransitionContextFromViewControllerKey].view;
 if(self.presenting){
  const CGRect frame=[context finalFrameForViewController:destination];
  front.frame=CGRectIsEmpty(frame)?container.bounds:frame;
  [container addSubview:front];
 }else{
  UIView *under=[context viewForKey:UITransitionContextToViewKey];
  if(under&&!under.superview)[container insertSubview:under belowSubview:front];
  if(self.reveal)self.reveal();
 }
 UIVisualEffectView *blur=[[UIVisualEffectView alloc]initWithEffect:nil];
 blur.frame=container.bounds;blur.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 blur.userInteractionEnabled=NO;
 [container insertSubview:blur belowSubview:front];
 const BOOL animateMotion=!UIAccessibilityIsReduceMotionEnabled();
 CGPoint center=front.center;
 CGPoint anchor=self.anchor.window?[self.anchor convertPoint:CGPointMake(CGRectGetMidX(self.anchor.bounds),CGRectGetMidY(self.anchor.bounds)) toView:container]:center;
 const CGFloat scale=animateMotion?(self.anchor?.83:.94):1;
 CGAffineTransform folded=CGAffineTransformMake(scale,0,0,scale,(anchor.x-center.x)*.32,(anchor.y-center.y)*.32);
 UIBlurEffect *effect=animateMotion?[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]:nil;
 front.transform=self.presenting?folded:CGAffineTransformIdentity;
 front.alpha=self.presenting?0:1;
 blur.effect=self.presenting?nil:effect;
 UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc]initWithDuration:[self transitionDuration:context] curve:UIViewAnimationCurveEaseInOut animations:^{
  front.transform=self.presenting?CGAffineTransformIdentity:folded;
  front.alpha=self.presenting?1:0;
  blur.effect=self.presenting?effect:nil;
 }];
 animator.interruptible=YES;
 animator.userInteractionEnabled=YES;
 __weak DGPageAnimator *weak=self;
 const BOOL presenting=self.presenting;
 void (^finished)(BOOL)=[self.finished copy];
 [animator addCompletion:^(UIViewAnimatingPosition position){
  const BOOL complete=!context.transitionWasCancelled;
  if((presenting&&!complete)||(!presenting&&complete))[front removeFromSuperview];
  front.transform=CGAffineTransformIdentity;
  front.alpha=1;
  [blur removeFromSuperview];
  [context completeTransition:complete];
  weak.activeAnimator=nil;
  if(!presenting&&finished)finished(complete);
 }];
 self.activeAnimator=animator;
 return animator;
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
 [[self interruptibleAnimatorForTransition:context] startAnimation];
}
@end
@interface DGPageTransition:NSObject<UIViewControllerTransitioningDelegate>
@property(nonatomic,strong) UIPercentDrivenInteractiveTransition *interaction;
@property(nonatomic,weak) UIView *searchSource,*searchDestination;
@property(nonatomic,weak) UIView *anchor;
@property(nonatomic) BOOL anchored;
@property(nonatomic,copy) dispatch_block_t reveal;
@property(nonatomic,copy) void (^finished)(BOOL);
@end
@implementation DGPageTransition
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source{
 DGPageAnimator *animation=self.anchored?[DGAnchoredPageAnimator new]:[DGPageAnimator new];animation.presenting=YES;
 animation.anchored=self.anchored;animation.anchor=self.anchor;
 animation.search=self.searchSource!=nil;
 animation.searchSource=self.searchSource;
 animation.searchDestination=self.searchDestination;
 return animation;
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed{
 DGPageAnimator *animation=self.anchored?[DGAnchoredPageAnimator new]:[DGPageAnimator new];
 animation.anchored=self.anchored;animation.anchor=self.anchor;
 animation.reveal=self.reveal;animation.finished=self.finished;
 return animation;
}
- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForDismissal:(id<UIViewControllerAnimatedTransitioning>)animator{return self.interaction;}
- (UIPresentationController *)presentationControllerForPresentedViewController:(UIViewController *)presented presentingViewController:(UIViewController *)presenting sourceViewController:(UIViewController *)source{return [[DGPagePresentation alloc]initWithPresentedViewController:presented presentingViewController:presenting];}
@end
static const void *DGPageKey=&DGPageKey;
void DGConfigurePageTransition(UIViewController *controller){DGPageTransition *transition=[DGPageTransition new];objc_setAssociatedObject(controller,DGPageKey,transition,OBJC_ASSOCIATION_RETAIN_NONATOMIC);controller.transitioningDelegate=transition;controller.modalPresentationStyle=UIModalPresentationCustom;controller.modalPresentationCapturesStatusBarAppearance=YES;}
void DGConfigureSearchTransition(UIViewController *controller,UIView *source,UIView *destination){
 DGConfigurePageTransition(controller);
 DGPageTransition *transition=objc_getAssociatedObject(controller,DGPageKey);
 transition.searchSource=source;
 transition.searchDestination=destination;
}
void DGConfigureAnchoredTransition(UIViewController *controller,UIView *source,dispatch_block_t reveal,void (^finished)(BOOL)){
 DGConfigurePageTransition(controller);
 DGPageTransition *transition=objc_getAssociatedObject(controller,DGPageKey);
 transition.anchored=YES;transition.anchor=source;transition.reveal=reveal;transition.finished=finished;
}
@interface DGNavigationController()<UIGestureRecognizerDelegate>
@end
@implementation DGNavigationController{
 UIScreenEdgePanGestureRecognizer *_rootBack;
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
}
- (UIViewController *)childViewControllerForStatusBarStyle{return self.topViewController;}
- (UIViewController *)childViewControllerForStatusBarHidden{return self.topViewController;}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];if([previous hasDifferentColorAppearanceComparedToTraitCollection:self.traitCollection])[self setNeedsStatusBarAppearanceUpdate];}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture{
 if(gesture!=self.interactivePopGestureRecognizer&&gesture!=_rootBack)return YES;
 UIViewController *top=self.topViewController;
 if(!DGWorkAllowsReturnGesture(top)||DGHasInlineImagePreview(top))return NO;
 if(self.presentedViewController)return NO;
 if(self.transitionCoordinator&&!(gesture==self.interactivePopGestureRecognizer&&top.preferredTransition))return NO;
 if(self.modalInPresentation||top.modalInPresentation)return NO;
 if([top conformsToProtocol:@protocol(DGInPageBack)]&&[(id<DGInPageBack>)top dgHasPreviousPage])return NO;
 if(gesture==self.interactivePopGestureRecognizer)return self.viewControllers.count>1;
 return self.viewControllers.count==1&&self.presentingViewController&&[objc_getAssociatedObject(self,DGPageKey)isKindOfClass:DGPageTransition.class];
}
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews];
 if(@available(iOS 26.0,*)){
  self.interactiveContentPopGestureRecognizer.enabled=DGWorkAllowsReturnGesture(self.topViewController,YES);
 }
}
- (void)rootBack:(UIScreenEdgePanGestureRecognizer *)gesture{
 DGPageTransition *transition=objc_getAssociatedObject(self,DGPageKey);if(!transition)return;
 CGFloat fraction=MIN(1,MAX(0,[gesture translationInView:self.view].x/MAX(1,self.view.bounds.size.width)));
 switch(gesture.state){
  case UIGestureRecognizerStateBegan:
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
