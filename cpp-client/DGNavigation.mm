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
@property(nonatomic,weak) UIView *searchSource,*searchDestination;
@end
@implementation DGPageAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context{return DGDuration(self.search?.48:.32);}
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
 const BOOL reduceMotion=UIAccessibilityIsReduceMotionEnabled();
 UIVisualEffect *effect=reduceMotion?nil:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
 UIView *shade=[[UIView alloc]initWithFrame:container.bounds];
 shade.backgroundColor=UIColor.blackColor;
 shade.userInteractionEnabled=NO;
 shade.alpha=opening?0:.16;
 [container insertSubview:shade aboveSubview:blur];
 blur.effect=opening?nil:effect;
 front.alpha=opening?0:1;
 NSTimeInterval duration=[self transitionDuration:context];
 const uint64_t priority=DGBeginAnimationPriority(duration);
 UIViewPropertyAnimator *animation=[[UIViewPropertyAnimator alloc]initWithDuration:duration curve:UIViewAnimationCurveEaseInOut animations:^{
  blur.effect=opening?effect:nil;
  shade.alpha=opening?.16:0;
  if(morph)DGLayoutSearchTransitionBar(header,opening?expanded:compact,opening?progress:1);
 }];
 animation.userInteractionEnabled=YES;
 [animation addAnimations:^{front.alpha=opening?1:0;} delayFactor:opening&&!reduceMotion?.32:0];
 [animation addCompletion:^(UIViewAnimatingPosition position){
  DGEndAnimationPriority(priority);
  const BOOL completed=!context.transitionWasCancelled;
  [UIView performWithoutAnimation:^{
   if(morph){
    [header insertSubview:bar atIndex:MIN(index,header.subviews.count)];
    [header setNeedsLayout];
    [header layoutIfNeeded];
    source.hidden=NO;
   }
   if(opening!=completed)[front removeFromSuperview];
   [shade removeFromSuperview];
   [blur removeFromSuperview];
   front.alpha=1;
  }];
  [context completeTransition:completed];
  if(completed&&!opening)[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
 }];
 [animation startAnimation];
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context{
 if(self.search){[self animateSearch:context];return;}
 UIView *container=context.containerView,*from=[context viewForKey:UITransitionContextFromViewKey],*to=[context viewForKey:UITransitionContextToViewKey];
 UIViewController *destination=[context viewControllerForKey:UITransitionContextToViewControllerKey];if(!to)to=destination.view;CGRect frame=[context finalFrameForViewController:destination];if(CGRectIsEmpty(frame))frame=container.bounds;to.frame=frame;CGFloat width=container.bounds.size.width;
 if(self.presenting){[container addSubview:to];to.transform=CGAffineTransformMakeTranslation(width,0);}else{to.hidden=NO;to.alpha=1;if(!to.superview)[container insertSubview:to belowSubview:from];if(to.superview==container)to.transform=CGAffineTransformMakeTranslation(-width*.24,0);}
 DGAnimate(.32,^{to.transform=CGAffineTransformIdentity;from.transform=CGAffineTransformMakeTranslation(self.presenting?-width*.24:width,0);},^(BOOL done){BOOL completed=!context.transitionWasCancelled;from.transform=CGAffineTransformIdentity;to.transform=CGAffineTransformIdentity;[context completeTransition:completed];if(completed&&!self.presenting)[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];});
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
void DGConfigurePageTransition(UIViewController *controller){DGPageTransition *transition=[DGPageTransition new];objc_setAssociatedObject(controller,DGPageKey,transition,OBJC_ASSOCIATION_RETAIN_NONATOMIC);controller.transitioningDelegate=transition;controller.modalPresentationStyle=UIModalPresentationCustom;controller.modalPresentationCapturesStatusBarAppearance=YES;}
void DGConfigureSearchTransition(UIViewController *controller,UIView *source,UIView *destination){
 DGConfigurePageTransition(controller);
 DGPageTransition *transition=objc_getAssociatedObject(controller,DGPageKey);
 transition.searchSource=source;
 transition.searchDestination=destination;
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
