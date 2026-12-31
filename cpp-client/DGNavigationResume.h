#pragma once
#import <UIKit/UIKit.h>
@class DGBridge;
@protocol DGPageResume <NSObject>
- (NSDictionary * _Nullable)dgResumeState;
@end
void DGSaveNavigationResume(UIWindow *window);
BOOL DGRestoreNavigationResume(UIViewController *root,DGBridge *bridge);
void DGClearNavigationResume(void);
UIViewController * _Nullable DGMakeResumedExplore(DGBridge * _Nonnull bridge,NSDictionary * _Nonnull state);
UIViewController * _Nullable DGMakeResumedWorkPlayer(DGBridge * _Nonnull bridge,NSDictionary * _Nonnull state);
