#pragma once
#import <UIKit/UIKit.h>
NSArray *DGInboxPreserveConversationUnread(NSArray *previous, NSArray *incoming);
NSDictionary *DGReadInboxCache(NSString *key);
void DGWriteInboxCache(NSString *key,NSDictionary *payload);
void DGClearInboxCache(void);
NSArray<NSDictionary *> *DGMergeInboxRows(NSArray *previous,NSArray *incoming,BOOL newestFirst,NSUInteger limit);
NSArray<NSDictionary *> *DGMergeNoticeRows(NSArray *previous,NSArray *incoming,NSUInteger limit);
void DGReloadInboxRows(UITableView *table,NSArray *previous,NSArray *next);
void DGInboxUpdateNoticeCounts(NSArray *counts);
void DGInboxMarkNoticesRead(NSInteger group);
BOOL DGInboxCategoryUnread(BOOL followers);
BOOL DGInboxHasUnread(void);
BOOL DGInboxConversationUnread(NSDictionary *row);
BOOL DGInboxBadgesEnabled(void);
NSTimeInterval DGInboxSyncInterval(void);
void DGInboxMarkConversationRead(NSString *identifier);
