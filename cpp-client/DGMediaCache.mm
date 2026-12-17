#import "DGMediaCache.h"
#import "DGCommon.h"
#import "DGDiagnostics.h"
#import <CommonCrypto/CommonDigest.h>
#include "CachePolicy.hpp"

namespace {
constexpr NSUInteger ImageFileLimit=24*1024*1024;
constexpr NSUInteger ImageLimit=96*1024*1024;
constexpr NSUInteger VideoLimit=192*1024*1024;
constexpr NSUInteger VideoFileLimit=douglass::VideoCacheBudget::fileLimit;

dispatch_queue_t MediaDisk() {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once,^{queue=dispatch_queue_create("io.douglass.media-cache",DISPATCH_QUEUE_SERIAL);});
    return queue;
}
NSURL *File(NSString *source, NSString *folder, NSString *extension) {
    NSURL *address=[NSURL URLWithString:source?:@""];
    NSString *scheme=address.scheme.lowercaseString;
    if(![scheme isEqualToString:@"https"]&&![scheme isEqualToString:@"http"])return nil;
    NSData *key=[source dataUsingEncoding:NSUTF8StringEncoding];
    if(key.length>65536)return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(key.bytes,(CC_LONG)key.length,digest);
    NSMutableString *name=[NSMutableString stringWithCapacity:64];
    for(unsigned char byte:digest)[name appendFormat:@"%02x",byte];
    NSURL *root=[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [[root URLByAppendingPathComponent:folder isDirectory:YES]
        URLByAppendingPathComponent:[name stringByAppendingPathExtension:extension]];
}
void Touch(NSURL *file) {
    [NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:NSDate.date} ofItemAtPath:file.path error:nil];
}
void Trim(NSURL *folder, NSUInteger limit) {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSArray *keys=@[NSURLContentModificationDateKey,NSURLFileSizeKey];
    NSMutableArray<NSDictionary *> *entries=[NSMutableArray array];
    NSUInteger total=0;
    for(NSURL *file in [fm contentsOfDirectoryAtURL:folder includingPropertiesForKeys:keys options:NSDirectoryEnumerationSkipsHiddenFiles error:nil]){
        NSDictionary *resources=[file resourceValuesForKeys:keys error:nil];
        const NSUInteger bytes=[resources[NSURLFileSizeKey] unsignedIntegerValue];
        if(!bytes)continue;
        total+=bytes;
        [entries addObject:@{@"file":file,@"date":resources[NSURLContentModificationDateKey]?:NSDate.distantPast,@"bytes":@(bytes)}];
    }
    if(total<=limit)return;
    [entries sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"date" ascending:YES]]];
    for(NSDictionary *entry in entries){
        if(total<=limit)break;
        if([fm removeItemAtURL:entry[@"file"] error:nil])total-=[entry[@"bytes"]unsignedIntegerValue];
    }
}
BOOL VideoFileValid(NSURL *file) {
    NSNumber *size=nil;
    [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if(!size.unsignedIntegerValue||size.unsignedIntegerValue>VideoFileLimit)return NO;
    NSFileHandle *handle=[NSFileHandle fileHandleForReadingFromURL:file error:nil];
    NSData *header=[handle readDataUpToLength:64 error:nil];
    [handle closeAndReturnError:nil];
    return douglass::looksLikeMP4({static_cast<const unsigned char *>(header.bytes),header.length});
}
}

@interface DGRecentVideoDownload : NSObject <NSURLSessionDownloadDelegate>
- (void)rememberSource:(NSString *)source localFile:(NSURL *)local;
@end
@implementation DGRecentVideoDownload {
    NSURLSession *_session;
    NSURLSessionDownloadTask *_active;
    NSString *_pendingSource;
}
- (instancetype)init {
    if((self=[super init])){
        NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPShouldSetCookies=NO;
        config.HTTPCookieStorage=nil;
        config.URLCache=nil;
        config.HTTPMaximumConnectionsPerHost=1;
        config.timeoutIntervalForResource=60;
        config.allowsConstrainedNetworkAccess=NO;
        NSOperationQueue *callbacks=[NSOperationQueue new];
        callbacks.maxConcurrentOperationCount=1;
        callbacks.qualityOfService=NSQualityOfServiceUtility;
        _session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:callbacks];
    }
    return self;
}
- (void)rememberSource:(NSString *)source localFile:(NSURL *)local {
    if(!douglass::isProgressiveCacheSource(String(source)))return;
    NSURL *target=File(source,@"RecentVideo",@"mp4");
    if(!target||[NSFileManager.defaultManager fileExistsAtPath:target.path])return;
    if(local.fileURL){
        dispatch_async(MediaDisk(),^{
            if(!VideoFileValid(local))return;
            NSFileManager *files=NSFileManager.defaultManager;
            NSURL *folder=target.URLByDeletingLastPathComponent;
            [files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
            if([files linkItemAtURL:local toURL:target error:nil]){
                Touch(target);Trim(folder,VideoLimit);
            }
        });
        return;
    }
    if(NSProcessInfo.processInfo.lowPowerModeEnabled||
       UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    if(_active){
        if(![_active.taskDescription isEqualToString:source])_pendingSource=source.copy;
        return;
    }
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:source]
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    [request setValue:DGUserAgent() forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"https://www.douyin.com/" forHTTPHeaderField:@"Referer"];
    _active=[_session downloadTaskWithRequest:request];
    _active.taskDescription=source;
    _active.priority=NSURLSessionTaskPriorityLow;
    [_active resume];
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
      didWriteData:(int64_t)written totalBytesWritten:(int64_t)total totalBytesExpectedToWrite:(int64_t)expected {
    if(total>(int64_t)VideoFileLimit||expected>(int64_t)VideoFileLimit)[task cancel];
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)temporary {
    if(![task.response isKindOfClass:NSHTTPURLResponse.class]||((NSHTTPURLResponse *)task.response).statusCode!=200||!VideoFileValid(temporary))return;
    NSURL *target=File(task.taskDescription,@"RecentVideo",@"mp4");
    if(!target)return;
    dispatch_sync(MediaDisk(),^{
        NSFileManager *files=NSFileManager.defaultManager;
        NSURL *folder=target.URLByDeletingLastPathComponent;
        [files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        if([files moveItemAtURL:temporary toURL:target error:nil]){
            Touch(target);Trim(folder,VideoLimit);
            DGDiagnostic(@"cache.recent_video.ready",nil);
        }
    });
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(),^{
        if(task!=self->_active)return;
        self->_active=nil;
        NSString *pending=self->_pendingSource;
        self->_pendingSource=nil;
        if(pending.length)[self rememberSource:pending localFile:nil];
    });
}
@end

NSURL *DGRecentVideo(NSString *source) {
    NSURL *file=File(source,@"RecentVideo",@"mp4");
    if(!file||![NSFileManager.defaultManager fileExistsAtPath:file.path])return nil;
    dispatch_async(MediaDisk(),^{Touch(file);});
    return file;
}
void DGRememberVideo(NSString *source, NSURL *existingFile) {
    if(!source.length)return;
    static DGRecentVideoDownload *downloads;
    static dispatch_once_t once;
    dispatch_once(&once,^{downloads=[DGRecentVideoDownload new];});
    [downloads rememberSource:source localFile:existingFile];
}
NSData *DGReadImageBytes(NSString *source) {
    NSURL *file=File(source,@"RecentImages",@"image");
    NSData *data=file?[NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil]:nil;
    if(data.length&&data.length<=ImageFileLimit){
        dispatch_async(MediaDisk(),^{Touch(file);});
        return data;
    }
    return nil;
}
void DGRememberImageBytes(NSString *source, NSData *data) {
    if(!data.length||data.length>ImageFileLimit)return;
    NSURL *file=File(source,@"RecentImages",@"image");
    if(!file)return;
    dispatch_async(MediaDisk(),^{
        NSURL *folder=file.URLByDeletingLastPathComponent;
        [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        if([data writeToURL:file options:NSDataWritingAtomic error:nil])Trim(folder,ImageLimit);
    });
}
