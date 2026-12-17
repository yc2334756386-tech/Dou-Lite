#pragma once
#import <UIKit/UIKit.h>

extern NSNotificationName const DGAppNewsChanged;
extern NSString *const DGNewsMirrorKey;

void DGStartAppNews(void);
void DGStopAppNews(void);
BOOL DGPresentAppNewsIfNeeded(UIViewController *host);
void DGShowAnnouncement(UIViewController *host);
void DGCheckAppUpdate(UIViewController *host);
