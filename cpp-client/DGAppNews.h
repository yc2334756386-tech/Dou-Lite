#pragma once
#import <UIKit/UIKit.h>

extern NSNotificationName const DGAppNewsChanged;

void DGRefreshAppNews(void);
BOOL DGPresentAppNewsIfNeeded(UIViewController *host);
void DGShowAppNews(UIViewController *host);
