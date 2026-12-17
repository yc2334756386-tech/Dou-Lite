#pragma once
#import <UIKit/UIKit.h>

extern NSNotificationName const DGAppNewsChanged;
extern NSNotificationName const DGAppNewsWillPresent;

void DGStartAppNews(UIWindow *window);
void DGStopAppNews(void);
BOOL DGAppNewsIsPresented(void);
BOOL DGHasPendingAnnouncement(void);
BOOL DGHasAppUpdate(void);
UIViewController *DGAppNewsPresentationHost(void);
BOOL DGPresentAppNewsIfNeeded(UIViewController *host);
void DGPresentSettingsUpdate(UIViewController *host);
void DGAppNewsTestChanged(NSString *key,UIViewController *host);
void DGShowCurrentChangelog(UIViewController *host);
void DGSyncAnnouncement(UIViewController *host);
void DGCheckAppUpdate(UIViewController *host);
