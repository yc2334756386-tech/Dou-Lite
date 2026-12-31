#import "DGAnimation.h"
#import "DGAppearance.h"
#import "DGDiagnostics.h"
#import "DGSwiftInterop.h"
#import "DouLiteSwift-Swift.h"
#import <objc/runtime.h>
#include "RenderBudget.hpp"
#include <atomic>
static douglass::RenderBudget renderBudget;
static std::atomic<double> processingDeadline{0};
uint64_t DGBeginAnimationPriority(NSTimeInterval duration){CFTimeInterval now=CACurrentMediaTime();uint64_t token=renderBudget.begin(now,duration);processingDeadline.store(renderBudget.deadline(now),std::memory_order_relaxed);return token;}
void DGEndAnimationPriority(uint64_t token){renderBudget.end(token);processingDeadline.store(renderBudget.deadline(CACurrentMediaTime()),std::memory_order_relaxed);}
BOOL DGAnimationPriorityActive(void){double deadline=renderBudget.deadline(CACurrentMediaTime());processingDeadline.store(deadline,std::memory_order_relaxed);return deadline>0;}
BOOL DGAnimationProcessingDeferred(void){return processingDeadline.load(std::memory_order_relaxed)>CACurrentMediaTime();}
void DGAfterAnimations(dispatch_block_t action){if(!action)return;if(DGAnimationPriorityActive()){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{DGAfterAnimations(action);});return;}action();}
static NSArray *Points(){NSArray *points=[NSUserDefaults.standardUserDefaults arrayForKey:@"douglass.animation.points"];return points.count==4?points:@[@.16,@1,@.3,@1];}
NSArray<NSNumber *> *DGSwiftAnimationPoints(void){return Points();}
NSTimeInterval DGDuration(NSTimeInterval base){double speed=[NSUserDefaults.standardUserDefaults doubleForKey:@"douglass.animation.speed"];return base/(speed>=.2&&speed<=4?speed:.8);}
CAMediaTimingFunction *DGTiming(void){NSArray *p=Points();return [CAMediaTimingFunction functionWithControlPoints:[p[0]floatValue]:[p[1]floatValue]:[p[2]floatValue]:[p[3]floatValue]];}
UIViewPropertyAnimator *DGAnimate(NSTimeInterval duration,void (^changes)(void),void (^done)(BOOL)){NSArray *p=Points();UICubicTimingParameters *timing=[[UICubicTimingParameters alloc]initWithControlPoint1:CGPointMake([p[0]doubleValue],[p[1]doubleValue]) controlPoint2:CGPointMake([p[2]doubleValue],[p[3]doubleValue])];NSTimeInterval actual=DGDuration(duration);uint64_t priority=DGBeginAnimationPriority(actual);UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc]initWithDuration:actual timingParameters:timing];animator.userInteractionEnabled=YES;animator.interruptible=YES;[animator addAnimations:changes];[animator addCompletion:^(UIViewAnimatingPosition position){DGEndAnimationPriority(priority);if(done)done(position==UIViewAnimatingPositionEnd);}];[animator startAnimation];return animator;}
UIViewPropertyAnimator *DGSwiftAnimate(NSTimeInterval duration,void (^changes)(void)){return DGAnimate(duration,changes,nil);}
static char PresentationAnimatorKey;
void DGAnimatePresentation(UIViewController *owner,NSTimeInterval duration,dispatch_block_t changes,void (^done)(BOOL)){
    if(!owner){DGAnimate(duration,changes,done);return;}
    __weak UIViewController *presented=owner;
    UIViewPropertyAnimator *animator=DGAnimate(duration,changes,^(BOOL completed){
        UIViewController *controller=presented;
        if(controller)objc_setAssociatedObject(controller,&PresentationAnimatorKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        done(completed);
    });
    objc_setAssociatedObject(owner,&PresentationAnimatorKey,animator,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
BOOL DGReversePresentation(UIViewController *owner){
    UIViewPropertyAnimator *animator=objc_getAssociatedObject(owner,&PresentationAnimatorKey);
    if(animator.state!=UIViewAnimatingStateActive||!animator.running)return NO;
    animator.reversed=YES;
    return YES;
}
UIViewController *DGMakeAnimationSettings(void){return [DGAnimationSettings make];}
// A tiny, noninteractive foreground surface performs a real update on every
// requested frame. A fully hidden view would be discarded by the compositor.
@interface DGRefreshPulse:UIView
@property(nonatomic) CFTimeInterval stamp;
@end
@implementation DGRefreshPulse
- (void)drawRect:(CGRect)rect{
 CGContextRef context=UIGraphicsGetCurrentContext();unsigned tick=(unsigned)fmod(_stamp*1000,256);CGFloat value=(tick&1)?.9:.1;CGContextSetGrayFillColor(context,value,1);CGContextFillRect(context,self.bounds);
}
@end
static UIWindow *DGRefreshWindow(){
 for(UIScene *scene in UIApplication.sharedApplication.connectedScenes)if([scene isKindOfClass:UIWindowScene.class]&&scene.activationState==UISceneActivationStateForegroundActive){for(UIWindow *window in ((UIWindowScene *)scene).windows)if(window.isKeyWindow)return window;}return nil;
}
void DGApplyDisplayLinkRate(CADisplayLink *link,UIView *view){
 if(!link)return;UIScreen *screen=view.window.windowScene.screen?:DGRefreshWindow().windowScene.screen?:UIScreen.mainScreen;
 const BOOL force=[NSUserDefaults.standardUserDefaults boolForKey:@"douglass.force120"]&&screen.maximumFramesPerSecond>=120;
 const float maximum=MIN(force?120:80,screen.maximumFramesPerSecond);
 const float minimum=force?maximum:MIN(30,maximum);
 link.preferredFrameRateRange=CAFrameRateRangeMake(minimum,maximum,maximum);
}
@interface DGRefreshRate:NSObject
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic,strong) DGRefreshPulse *pulse;
@property(nonatomic) double observedFPS;
@property(nonatomic) CFTimeInterval sampleStart,lastLog;
@property(nonatomic) NSUInteger frames;
@end
@implementation DGRefreshRate
- (void)tick:(CADisplayLink *)link{
 self.pulse.stamp=link.timestamp;[self.pulse setNeedsDisplay];
 if(!_sampleStart){_sampleStart=link.timestamp;_frames=0;return;}++_frames;double elapsed=link.timestamp-_sampleStart;
 if(elapsed>=1){_observedFPS=_frames/elapsed;_frames=0;_sampleStart=link.timestamp;if(DGDiagnosticEnabled()&&link.timestamp-_lastLog>=15){_lastLog=link.timestamp;DGDiagnostic(@"refresh.callback",[NSString stringWithFormat:@"observed_fps=%.1f maximum=%ld low_power=%d thermal=%ld",_observedFPS,(long)(self.pulse.window.windowScene.screen?:UIScreen.mainScreen).maximumFramesPerSecond,NSProcessInfo.processInfo.lowPowerModeEnabled,(long)NSProcessInfo.processInfo.thermalState]);}}
}
@end
static DGRefreshRate *refresh;
void DGRefreshRateSuspend(void){[refresh.link invalidate];refresh.link=nil;[refresh.pulse removeFromSuperview];refresh.pulse=nil;refresh.sampleStart=0;refresh.frames=0;refresh.observedFPS=0;}
NSString *DGRefreshRateStatus(void){
 UIScreen *screen=DGRefreshWindow().windowScene.screen?:UIScreen.mainScreen;NSInteger maximum=screen.maximumFramesPerSecond;
 if(maximum<120)return [NSString stringWithFormat:@"此屏幕上限 %ldHz",(long)maximum];
 if(![NSUserDefaults.standardUserDefaults boolForKey:@"douglass.force120"])return @"应用界面最高请求 80Hz";
 NSString *rate=refresh.observedFPS>0?[NSString stringWithFormat:@"界面回调约 %.0ffps",refresh.observedFPS]:@"界面回调测量中";
 return [NSString stringWithFormat:@"%@%@",rate,NSProcessInfo.processInfo.lowPowerModeEnabled?@" · 省电模式可能限频":@""];
}
void DGRefreshRateApply(void){
 static dispatch_once_t once;dispatch_once(&once,^{refresh=[DGRefreshRate new];});
 UIWindow *window=DGRefreshWindow();
 BOOL enabled=UIApplication.sharedApplication.applicationState==UIApplicationStateActive&&
    (window.windowScene.screen?:UIScreen.mainScreen).maximumFramesPerSecond>=120&&
    [NSUserDefaults.standardUserDefaults boolForKey:@"douglass.force120"];
 if(!enabled)DGRefreshRateSuspend();else{
  if(window&&!refresh.pulse){refresh.pulse=[[DGRefreshPulse alloc]initWithFrame:CGRectMake(2,window.safeAreaInsets.top+2,2,2)];refresh.pulse.userInteractionEnabled=NO;refresh.pulse.isAccessibilityElement=NO;refresh.pulse.accessibilityElementsHidden=YES;refresh.pulse.backgroundColor=UIColor.clearColor;refresh.pulse.opaque=NO;refresh.pulse.alpha=.005;refresh.pulse.contentScaleFactor=1;}
  if(window&&refresh.pulse.superview!=window)[window addSubview:refresh.pulse];
  if(!refresh.link){refresh.link=[CADisplayLink displayLinkWithTarget:refresh selector:@selector(tick:)];[refresh.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];}
  DGApplyDisplayLinkRate(refresh.link,refresh.pulse);
  if(DGDiagnosticEnabled())DGDiagnostic(@"refresh.request",[NSString stringWithFormat:@"maximum=%ld foreground_surface=%d low_power=%d",(long)(window.windowScene.screen?:UIScreen.mainScreen).maximumFramesPerSecond,refresh.pulse.window!=nil,NSProcessInfo.processInfo.lowPowerModeEnabled]);
 }
 [NSNotificationCenter.defaultCenter postNotificationName:@"DGRefreshRateChanged" object:nil];
}
