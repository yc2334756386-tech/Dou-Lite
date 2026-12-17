#pragma once
#import <UIKit/UIKit.h>

extern NSNotificationName const DGAppNewsChanged;

void DGStartAppNews(void);
void DGStopAppNews(void);
BOOL DGPresentAppNewsIfNeeded(UIViewController *host);
void DGAppNewsTestChanged(NSString *key,UIViewController *host);
void DGShowCurrentChangelog(UIViewController *host);
void DGSyncAnnouncement(UIViewController *host);
void DGCheckAppUpdate(UIViewController *host);
