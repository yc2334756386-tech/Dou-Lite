#import "DGAppearance.h"
#import "DGCommon.h"
#import "DouLiteSwift-Swift.h"
#import <objc/runtime.h>
#include <cmath>
static NSString *const DGLightLevel=@"douglass.appearance.light";
static NSString *const DGDarkLevel=@"douglass.appearance.dark";
static NSString *const DGGlassLevel=@"douglass.appearance.glass";
static NSString *const DGSelectionLevel=@"douglass.appearance.selection";
static NSString *const DGAppearanceMode=@"douglass.appearance";
static constexpr CGFloat DGLightDefault=1,DGDarkDefault=0,DGGlassDefault=.38,DGSelectionDefault=.50;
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

UIViewController *DGMakeAppearanceSettings(NSDictionary *profile, DGBridge *bridge) {
    return [DGAppearanceSettings makeWithProfile:profile bridge:bridge];
}
