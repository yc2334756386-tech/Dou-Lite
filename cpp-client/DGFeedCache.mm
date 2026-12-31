#import "DGFeedCache.h"
#import "DGDiagnostics.h"
#include "CachePolicy.hpp"
#include "PlaybackResources.hpp"
#include <memory>
NSNotificationName const DGListVideoCached=@"DGListVideoCached";

namespace {
using douglass::VideoCacheBudget;
NSString *SafeKey(NSString *key){
 return douglass::safeCacheKey(String(key))?key:nil;
}
NSURL *Root(){return [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"Unwatched" isDirectory:YES];}
dispatch_queue_t Disk(){static dispatch_queue_t queue;static dispatch_once_t once;dispatch_once(&once,^{queue=dispatch_queue_create("com.douglass.feed-cache",DISPATCH_QUEUE_SERIAL);});return queue;}
dispatch_queue_t Transfers(){
 static dispatch_queue_t queue;static dispatch_once_t once;
 dispatch_once(&once,^{queue=dispatch_queue_create("com.douglass.feed-cache-transfers",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));});
 return queue;
}
void Remove(NSURL *file){if(file)dispatch_async(Disk(),^{[NSFileManager.defaultManager removeItemAtURL:file error:nil];});}
BOOL LooksLikeVideo(NSURL *file){
 NSFileHandle *handle=[NSFileHandle fileHandleForReadingFromURL:file error:nil];if(!handle)return NO;
 NSData *head=[handle readDataUpToLength:64 error:nil];[handle closeAndReturnError:nil];
 return douglass::looksLikeMP4({static_cast<const unsigned char *>(head.bytes),head.length});
}
}
@interface DGUnwatchedCache:NSObject<NSURLSessionDownloadDelegate>
- (instancetype)initForWorkList:(BOOL)workList;
- (void)setScope:(NSString *)scope;
- (NSArray<NSDictionary *> *)ready;
- (void)ingest:(NSArray<NSDictionary *> *)records;
- (void)select:(NSString *)identifier;
- (void)consume:(NSString *)identifier;
- (NSURL *)urlFor:(NSString *)identifier;
- (void)setIdle:(BOOL)idle;
- (void)cancelPrefetch;
- (void)prefetch:(NSArray<NSDictionary *> *)works enableTransfers:(BOOL)enableTransfers;
- (NSURL *)urlFor:(NSString *)identifier source:(NSString *)source;
@end
@implementation DGUnwatchedCache {
 NSString *_scope,*_current;
 NSURL *_folder;
 douglass::VideoCacheQueue _queue;
 std::unique_ptr<douglass::ByteCacheBudget> _recent;
 NSMutableDictionary<NSString *,NSDictionary *> *_records;
 douglass::VideoCacheBudget _budget;
 NSMutableSet<NSString *> *_failed,*_staging;
 NSURLSession *_session;
 NSMutableDictionary<NSString *,NSURLSessionDownloadTask *> *_tasks;
 BOOL _idle,_persistQueued,_workList;
 NSUInteger _generation;
}
- (instancetype)initForWorkList:(BOOL)workList {
 if((self=[super init])){
  _workList=workList;_tasks=[NSMutableDictionary dictionary];
  if(!workList)_recent=std::make_unique<douglass::ByteCacheBudget>(VideoCacheBudget::diskLimit,douglass::PlaybackWindow::capacity);
  NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
  config.URLCache=nil;config.HTTPCookieStorage=nil;config.HTTPShouldSetCookies=NO;
  config.timeoutIntervalForRequest=25;config.timeoutIntervalForResource=60;config.HTTPMaximumConnectionsPerHost=workList?1:3;
  config.allowsConstrainedNetworkAccess=NO;config.allowsExpensiveNetworkAccess=NO;
  NSOperationQueue *delegate=[NSOperationQueue new];delegate.qualityOfService=NSQualityOfServiceUtility;delegate.maxConcurrentOperationCount=1;
  _session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:delegate];
 }
 return self;
}
- (uint64_t)fileLimit {
 return VideoCacheBudget::fileLimit;
}
- (NSURL *)file:(NSString *)identifier {
 NSString *safe=SafeKey(identifier);return safe?[_folder URLByAppendingPathComponent:[safe stringByAppendingPathExtension:@"mp4"]]:nil;
}
- (void)setScope:(NSString *)scope {
 scope=SafeKey(scope)?:@"anonymous";
 if([_scope isEqualToString:scope])return;
 ++_generation;NSURL *oldFolder=_folder;[self cancelPrefetch];_persistQueued=NO;_current=nil;
 NSURL *root=_workList?[Root().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"WorkLists" isDirectory:YES]:Root();
 _scope=scope.copy;_folder=[root URLByAppendingPathComponent:scope isDirectory:YES];
 _queue.clear();_records=[NSMutableDictionary dictionary];_budget.reset();_failed=[NSMutableSet set];_staging=[NSMutableSet set];
 if(_recent)_recent->clear();
 NSData *manifest=_workList?nil:[NSData dataWithContentsOfURL:[_folder URLByAppendingPathComponent:@"unwatched.json"]];
 NSDictionary *saved=manifest.length?[NSJSONSerialization JSONObjectWithData:manifest options:0 error:nil]:nil;
 NSMutableSet *cachedFiles=[NSMutableSet set];
 if([saved isKindOfClass:NSDictionary.class])for(NSDictionary *row in Array(saved[@"records"])){
  if(![row isKindOfClass:NSDictionary.class])continue;
  Work work=ReadWorkSummary(row);
  work.videoSource=!DGReadPlaybackSources(row).first.empty();
  NSString *identifier=SafeKey(Text(work.id));
  if(!identifier.length||DGIsSeenWork(work)||!_queue.enqueue(work))continue;
  _records[identifier]=row;NSURL *file=[self file:identifier];
  NSNumber *bytes=nil;[file getResourceValue:&bytes forKey:NSURLFileSizeKey error:nil];
  if(_budget.insert(work.id,bytes.unsignedLongLongValue))[cachedFiles addObject:identifier];
  if(_queue.works().size()==VideoCacheBudget::queueLimit)break;
 }
 NSURL *folder=_folder;NSSet *files=cachedFiles.copy;
 dispatch_async(Disk(),^{
  NSFileManager *manager=NSFileManager.defaultManager;
  if(oldFolder&&![oldFolder isEqual:folder])[manager removeItemAtURL:oldFolder error:nil];
  [manager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
  for(NSURL *file in [manager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil])
   if([file.pathExtension isEqualToString:@"mp4"]&&![files containsObject:file.lastPathComponent.stringByDeletingPathExtension])[manager removeItemAtURL:file error:nil];
 });
}
- (NSArray<NSDictionary *> *)ready {
 NSMutableArray *items=[NSMutableArray array];
 for(const Work &work:_queue.works()){
  if(!_budget.contains(work.id)||!DGContentAllowed(work))continue;
  [items addObject:_records[Text(work.id)]];
 }
 return items;
}
- (void)persist {
 if(_persistQueued||!_folder)return;_persistQueued=YES;NSUInteger generation=_generation;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,120*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
  if(generation!=self->_generation)return;self->_persistQueued=NO;
  NSMutableArray *snapshot=[NSMutableArray arrayWithCapacity:self->_queue.works().size()];
  for(const Work &work:self->_queue.works())[snapshot addObject:self->_records[Text(work.id)]];
  NSURL *folder=self->_folder;
  dispatch_async(Disk(),^{
   NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"records":snapshot} options:0 error:nil];if(data)[data writeToURL:[folder URLByAppendingPathComponent:@"unwatched.json"] options:NSDataWritingAtomic error:nil];
  });
 });
}
- (void)ingest:(NSArray<NSDictionary *> *)records {
 if(!_folder)return;
 std::vector<std::string> failed;
 for(const Work &work:_queue.works()){
  if(_budget.contains(work.id))continue;
  NSString *key=Text(work.id);
  if([_failed containsObject:key]&&!_tasks[key])failed.push_back(work.id);
 }
 for(const auto &identifier:failed){_queue.erase(identifier);[_records removeObjectForKey:Text(identifier)];}
 BOOL changed=!failed.empty();
 for(NSDictionary *row in records){
  if(_queue.works().size()>=VideoCacheBudget::queueLimit)break;
  auto key=String(row[@"id"]);
  if(!douglass::safeCacheKey(key)||_queue.contains(key))continue;
  NSString *identifier=Text(key);
  if(_budget.contains(key))continue;
  if([_failed containsObject:identifier])continue;
  Work work=ReadWorkSummary(row);
  if(work.photo()||work.isLive||!DGContentAllowed(work))continue;
  work.videoSource=douglass::isProgressiveCacheSource(DGReadPlaybackSources(row).first);
  if(!work.videoSource||!_queue.enqueue(std::move(work)))continue;
  _records[identifier]=row;changed=YES;
 }
 if(changed)[self persist];[self pump];
}
- (void)select:(NSString *)identifier {
 _current=identifier.copy;
 if(_recent)_recent->touch(String(identifier));
}
- (void)consume:(NSString *)identifier {
 if(!identifier.length)return;
 const auto key=String(identifier);
 if(!_queue.erase(key))return;
 if(_budget.contains(key)){
  const auto recent=_recent->insert(key,_budget.sizeOf(key));
  if(!recent.accepted){
   _budget.remove(key);
   Remove([self file:identifier]);
  }
  for(const auto &evicted:recent.evicted){
   _budget.remove(evicted);
   Remove([self file:Text(evicted)]);
  }
 }
 [_records removeObjectForKey:identifier];
 NSURLSessionTask *task=_tasks[identifier];
 [_tasks removeObjectForKey:identifier];
 if(task)dispatch_async(Transfers(),^{[task cancel];});
 [self persist];DGDiagnostic(@"cache.consume",[NSString stringWithFormat:@"queued=%lu ready=%lu",(unsigned long)_queue.works().size(),(unsigned long)_budget.count()]);[self pump];
}
- (NSURL *)urlFor:(NSString *)identifier {
 const auto key=String(identifier);
 if(_recent)_recent->touch(key);
 return _budget.contains(key)?[self file:identifier]:nil;
}
- (NSURL *)urlFor:(NSString *)identifier source:(NSString *)source {
 return [_records[identifier][@"play"] isEqualToString:source]?[self urlFor:identifier]:nil;
}
- (void)prefetch:(NSArray<NSDictionary *> *)works enableTransfers:(BOOL)enableTransfers {
 NSMutableDictionary *records=[NSMutableDictionary dictionary];
 _queue.clear();
 for(NSDictionary *row in works){
  Work work=ReadWorkSummary(row);
  auto source=DGReadPlaybackSources(row).first;
  work.videoSource=douglass::isProgressiveCacheSource(source);
  if(work.photo()||work.isLive||!work.videoSource||!_queue.enqueue(work))continue;
  NSString *identifier=Text(work.id);
  records[identifier]=@{@"play":Text(source)};
 }
 if([_records isEqualToDictionary:records]){[self setIdle:enableTransfers];return;}
 for(NSString *identifier in _records){
  if([_records[identifier] isEqual:records[identifier]])continue;
  if(_budget.remove(String(identifier)))Remove([self file:identifier]);
  [_failed removeObject:identifier];
 }
 for(NSString *identifier in _tasks.allKeys){
  if([_records[identifier] isEqual:records[identifier]])continue;
  NSURLSessionTask *task=_tasks[identifier];
  [_tasks removeObjectForKey:identifier];
  dispatch_async(Transfers(),^{[task cancel];});
 }
 _records=records;
 [self setIdle:enableTransfers];
}
- (void)setIdle:(BOOL)idle {
 idle=idle&&!NSProcessInfo.processInfo.lowPowerModeEnabled;
 if(_idle!=idle){
  _idle=idle;
  NSArray *tasks=_tasks.allValues;
  dispatch_async(Transfers(),^{for(NSURLSessionDownloadTask *task in tasks){if(idle)[task resume];else[task suspend];}});
 }
 if(idle)[self pump];
}
- (void)cancelPrefetch {
 _idle=NO;
 NSArray *tasks=_tasks.allValues;
 [_tasks removeAllObjects];
 dispatch_async(Transfers(),^{for(NSURLSessionDownloadTask *task in tasks)[task cancel];});
}
- (void)pump {
 if(!_idle||!_folder||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 const NSUInteger concurrency=_workList?1:2;
 if(_budget.bytes()>=VideoCacheBudget::diskLimit)return;
 for(const Work &work:_queue.works()){
  if(_tasks.count>=concurrency||_staging.count>=concurrency)break;
  if(_budget.contains(work.id))continue;
  NSString *identifier=Text(work.id);
  if(_tasks[identifier]||[_staging containsObject:identifier]||[_failed containsObject:identifier]||[_current isEqualToString:identifier]||(!_workList&&DGIsSeenWork(work)))continue;
  const auto play=_workList?String(_records[identifier][@"play"]):DGReadPlaybackSources(_records[identifier]).first;
  if(!douglass::isProgressiveCacheSource(play))continue;
  NSURL *url=[NSURL URLWithString:Text(play)];
  if(![@[@"https",@"http"] containsObject:url.scheme.lowercaseString?:@""])continue;
  NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:25];
  [request setValue:DGUserAgent() forHTTPHeaderField:@"User-Agent"];
  [request setValue:@"https://www.douyin.com/" forHTTPHeaderField:@"Referer"];
  NSURLSessionDownloadTask *task=[_session downloadTaskWithRequest:request];
  task.taskDescription=identifier;
  task.priority=NSURLSessionTaskPriorityLow;
  _tasks[identifier]=task;
  [task resume];
 }
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)written totalBytesExpectedToWrite:(int64_t)expected {
 const int64_t limit=[self fileLimit];
 if(written>limit||expected>limit)[task cancel];
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
 NSInteger status=[task.response isKindOfClass:NSHTTPURLResponse.class]?((NSHTTPURLResponse *)task.response).statusCode:0;
 NSNumber *size=nil;[location getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
 if(status!=200||size.unsignedLongLongValue==0||size.unsignedLongLongValue>[self fileLimit]||!LooksLikeVideo(location)){
  dispatch_async(dispatch_get_main_queue(),^{if(task==self->_tasks[task.taskDescription])[self->_failed addObject:task.taskDescription];});return;
 }
 NSFileManager *files=NSFileManager.defaultManager;NSURL *stage=[[files temporaryDirectory] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
 if(![files moveItemAtURL:location toURL:stage error:nil]){dispatch_async(dispatch_get_main_queue(),^{if(task==self->_tasks[task.taskDescription])[self->_failed addObject:task.taskDescription];});return;}
 dispatch_async(dispatch_get_main_queue(),^{
  if(task!=self->_tasks[task.taskDescription]){Remove(stage);return;}
  NSString *identifier=task.taskDescription;NSURL *destination=[self file:identifier];NSUInteger generation=self->_generation;
  NSDictionary *record=self->_records[identifier];
  if(!self->_budget.canFit(size.unsignedLongLongValue)||!destination){[self->_failed addObject:identifier];Remove(stage);return;}
  [self->_staging addObject:identifier];
  dispatch_async(Disk(),^{
   BOOL moved=[NSFileManager.defaultManager moveItemAtURL:stage toURL:destination error:nil];if(!moved)Remove(stage);
   dispatch_async(dispatch_get_main_queue(),^{
    // The disk queue removes the previous account's folder after its pending moves.
    if(generation!=self->_generation)return;
    [self->_staging removeObject:identifier];
    if(!moved){[self->_failed addObject:identifier];[self pump];return;}
    BOOL retained=self->_workList?[record isEqual:self->_records[identifier]]:self->_queue.contains(String(identifier));
    if(!retained){Remove(destination);[self pump];return;}
    if(!self->_budget.insert(String(identifier),size.unsignedLongLongValue)){
     [self->_failed addObject:identifier];Remove(destination);[self pump];return;
    }
    DGDiagnostic(@"cache.ready",[NSString stringWithFormat:@"files=%lu bytes=%llu",(unsigned long)self->_budget.count(),(unsigned long long)self->_budget.bytes()]);
    if(self->_workList)[NSNotificationCenter.defaultCenter postNotificationName:DGListVideoCached object:identifier];
    [self pump];
   });
  });
 });
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
 dispatch_async(dispatch_get_main_queue(),^{
  NSString *identifier=task.taskDescription;
  if(task!=self->_tasks[identifier])return;
  if(error)[self->_failed addObject:identifier];
  [self->_tasks removeObjectForKey:identifier];
  if(error)DGDiagnostic(@"cache.download.error",[NSString stringWithFormat:@"code=%ld",(long)error.code]);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,280*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self pump];});
 });
}
@end

static DGUnwatchedCache *Cache(){static DGUnwatchedCache *cache;static dispatch_once_t once;dispatch_once(&once,^{cache=[[DGUnwatchedCache alloc] initForWorkList:NO];});return cache;}
static DGUnwatchedCache *ListCache;
void DGCacheSetScope(NSString *scope){[Cache() setScope:scope];[ListCache setScope:scope];}
NSArray<NSDictionary *> *DGCacheReadyItems(void){return [Cache() ready];}
void DGCacheIngest(NSArray<NSDictionary *> *records){[Cache() ingest:records];}
void DGCacheSelectWork(NSString *identifier){[Cache() select:identifier];}
void DGCacheConsume(NSString *identifier){[Cache() consume:identifier];}
NSURL *DGCacheLocalVideo(NSString *identifier){return [Cache() urlFor:identifier];}
NSURL *DGListCacheLocalVideo(NSString *identifier,NSString *source){return [ListCache urlFor:identifier source:source];}
void DGListCachePrefetch(NSArray<NSDictionary *> *works,BOOL enableTransfers,BOOL prefetchRecommendation){
 [Cache() setIdle:enableTransfers&&prefetchRecommendation];
 if(!ListCache){
  ListCache=[[DGUnwatchedCache alloc] initForWorkList:YES];
  [ListCache setScope:DGCurrentFeedScope()];
 }
 [ListCache prefetch:works enableTransfers:enableTransfers];
}
void DGCacheSetIdle(BOOL idle){[ListCache setIdle:NO];[Cache() setIdle:idle];}

void DGCacheCancelPrefetch(void){[ListCache cancelPrefetch];[Cache() cancelPrefetch];}
