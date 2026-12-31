#pragma once
#import "DGCommon.h"
NSString *DGCurrentFeedScope(void);
void DGRestoreFeedScope(void);
BOOL DGIsSeenWork(const Work &work);
NSUInteger DGSeenRevision(void);
void DGRecordViewed(const Work &work);
void DGLearnRecommendation(NSDictionary *work, int strength);
std::vector<std::size_t> DGRecommendationOrder(NSArray<NSDictionary *> *works);
void DGSeedDiscoveryRecommendations(NSArray<NSDictionary *> *records);
NSArray<NSDictionary *> *DGDiscoveryRecommendations(void);
void DGPrefetchDiscoveryRecommendations(DGBridge *bridge);
void DGFlushSeen(void);

void DGCacheSetScope(NSString *scope);
NSArray<NSDictionary *> *DGCacheReadyItems(void);
void DGCacheIngest(NSArray<NSDictionary *> *records);
void DGCacheSelectWork(NSString *identifier);
void DGCacheConsume(NSString *identifier);
NSURL *DGCacheLocalVideo(NSString *identifier);
NSURL *DGListCacheLocalVideo(NSString *identifier, NSString *source);
extern NSNotificationName const DGListVideoCached;
void DGListCachePrefetch(NSArray<NSDictionary *> *works, BOOL enableTransfers, BOOL prefetchRecommendation);
void DGCacheSetIdle(BOOL idle);

void DGCacheCancelPrefetch(void);
