#pragma once
#import <UIKit/UIKit.h>

extern NSNotificationName const DGAppNewsChanged;
extern NSNotificationName const DGAppNewsWillPresent;

void DGStartAppNews(void);
void DGStopAppNews(void);
BOOL DGAppNewsIsPresented(void);
BOOL DGPresentAppNewsIfNeeded(UIViewController *host);
void DGAppNewsTestChanged(NSString *key,UIViewController *host);
void DGShowCurrentChangelog(UIViewController *host);
void DGSyncAnnouncement(UIViewController *host);
void DGCheckAppUpdate(UIViewController *host);
