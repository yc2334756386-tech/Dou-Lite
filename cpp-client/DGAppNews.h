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
void DGShowCurrentChangelog(UIViewController *host);
void DGPrepareProjectPrompt(BOOL firstInstall);
void DGOpenProjectPage(void);
void DGPreviewProjectPrompt(UIViewController *host);
void DGPreviewAnnouncement(UIViewController *host);
