#import "DGCommentUpload.h"
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonHMAC.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <zlib.h>

// ImageX comment upload follows the apply, upload and commit sequence in DouDuo.
@interface DGCommentUploadSession : NSObject <NSURLSessionTaskDelegate>
@end

@implementation DGCommentPhoto
@end

DGCommentPhoto *DGReadCommentPhoto(NSData *data) {
    if(!data.length)return nil;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,nullptr);
    if(!source)return nil;
    NSDictionary *options=@{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@2048};
    CGImageRef resized=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)options);
    DGCommentPhoto *photo=nil;
    if(resized){
        photo=[DGCommentPhoto new];
        photo.size=CGSizeMake(CGImageGetWidth(resized),CGImageGetHeight(resized));
        photo.format=@"jpeg";
        if([(__bridge NSString *)CGImageSourceGetType(source) isEqualToString:UTTypeGIF.identifier]){
            NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,nullptr));
            const double width=Number(properties[(__bridge NSString *)kCGImagePropertyPixelWidth]);
            const double height=Number(properties[(__bridge NSString *)kCGImagePropertyPixelHeight]);
            if(data.length>10*1024*1024||width<=0||height<=0||width>10000||height>10000){
                CGImageRelease(resized);CFRelease(source);return nil;
            }
            photo.format=@"gif";
            photo.size=CGSizeMake(width,height);
            photo.data=data;
        }else photo.data=UIImageJPEGRepresentation([UIImage imageWithCGImage:resized],.85);
        CGImageRelease(resized);
        NSMutableDictionary *small=options.mutableCopy;
        small[(__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize]=@120;
        CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)small);
        if(thumb){photo.preview=[UIImage imageWithCGImage:thumb];CGImageRelease(thumb);}
    }
    CFRelease(source);
    return photo.data.length&&photo.preview?photo:nil;
}
@implementation DGCommentUploadSession
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
@end

namespace {
NSString *Field(id value) {
    return [value isKindOfClass:NSString.class]?value:nil;
}
NSDictionary *Object(id value) {
    return [value isKindOfClass:NSDictionary.class]?value:nil;
}
NSData *UTF8(NSString *value) {
    return [value dataUsingEncoding:NSUTF8StringEncoding];
}
NSString *Hex(const unsigned char *bytes,NSUInteger size) {
    NSMutableString *hex=[NSMutableString stringWithCapacity:size*2];
    for(NSUInteger i=0;i<size;++i)[hex appendFormat:@"%02x",static_cast<unsigned>(bytes[i])];
    return hex;
}
NSString *SHA256(NSData *data) {
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,bytes);
    return Hex(bytes,sizeof(bytes));
}
NSData *HMAC(NSData *key,NSString *value) {
    NSData *message=UTF8(value);
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256,key.bytes,key.length,message.bytes,message.length,bytes);
    return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}
NSString *Encode(NSString *value) {
    static NSCharacterSet *allowed;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~"];
    });
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}
NSMutableURLRequest *Gateway(NSString *action,NSDictionary *extra,NSData *body,NSDictionary *auth) {
    NSMutableDictionary *query=[@{@"Action":action,@"Version":@"2018-08-01",@"ServiceId":auth[@"serviceID"]} mutableCopy];
    [query addEntriesFromDictionary:extra];
    NSMutableArray *parameters=[NSMutableArray arrayWithCapacity:query.count];
    for(NSString *name in [query.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [parameters addObject:[NSString stringWithFormat:@"%@=%@",Encode(name),Encode(query[name])]];
    NSString *canonicalQuery=[parameters componentsJoinedByString:@"&"];
    NSString *method=body?@"POST":@"GET";
    NSTimeInterval now=NSDate.date.timeIntervalSince1970,server=[auth[@"serverTime"] doubleValue];
    NSDate *stamp=server>0&&fabs(server-now)>60?[NSDate dateWithTimeIntervalSince1970:server]:NSDate.date;
    NSDateFormatter *formatter=[NSDateFormatter new];
    formatter.locale=[[NSLocale alloc]initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];
    formatter.dateFormat=@"yyyyMMdd'T'HHmmss'Z'";
    NSString *date=[formatter stringFromDate:stamp],*day=[date substringToIndex:8];
    NSString *scope=[day stringByAppendingString:@"/cn-north-1/imagex/aws4_request"];
    NSString *digest=SHA256(body);
    NSMutableDictionary *headers=[@{@"x-amz-date":date,@"x-amz-security-token":auth[@"sessionToken"]} mutableCopy];
    if(body)headers[@"x-amz-content-sha256"]=digest;
    NSArray *names=[headers.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableString *canonicalHeaders=[NSMutableString string];
    for(NSString *name in names)[canonicalHeaders appendFormat:@"%@:%@\n",name,headers[name]];
    NSString *signedHeaders=[names componentsJoinedByString:@";"];
    NSString *canonical=[NSString stringWithFormat:@"%@\n/\n%@\n%@\n%@\n%@",method,canonicalQuery,canonicalHeaders,signedHeaders,digest];
    NSString *toSign=[NSString stringWithFormat:@"AWS4-HMAC-SHA256\n%@\n%@\n%@",date,scope,SHA256(UTF8(canonical))];
    NSData *key=UTF8([@"AWS4" stringByAppendingString:auth[@"secretKey"]]);
    for(NSString *part in @[day,@"cn-north-1",@"imagex",@"aws4_request"])key=HMAC(key,part);
    NSData *signature=HMAC(key,toSign);
    headers[@"Authorization"]=[NSString stringWithFormat:@"AWS4-HMAC-SHA256 Credential=%@/%@, SignedHeaders=%@, Signature=%@",
        auth[@"accessKey"],scope,signedHeaders,Hex(static_cast<const unsigned char *>(signature.bytes),signature.length)];
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:
        [@"https://imagex.bytedanceapi.com/?" stringByAppendingString:canonicalQuery]]];
    request.HTTPMethod=method;
    request.HTTPBody=body;
    for(NSString *name in headers)[request setValue:headers[name] forHTTPHeaderField:name];
    if(body)[request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    return request;
}
void Send(NSMutableURLRequest *request,NSString *stage,DGResult completion) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPShouldSetCookies=NO;
        config.HTTPCookieStorage=nil;
        config.URLCache=nil;
        config.timeoutIntervalForRequest=30;
        config.timeoutIntervalForResource=90;
        session=[NSURLSession sessionWithConfiguration:config delegate:[DGCommentUploadSession new] delegateQueue:nil];
    });
    [request setValue:@"https://www.douyin.com" forHTTPHeaderField:@"Origin"];
    [request setValue:@"https://www.douyin.com/" forHTTPHeaderField:@"Referer"];
    [request setValue:DGUserAgent() forHTTPHeaderField:@"User-Agent"];
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSInteger status=[response isKindOfClass:NSHTTPURLResponse.class]?((NSHTTPURLResponse *)response).statusCode:0;
        NSDictionary *object=!error&&status>=200&&status<300&&data.length?
            Object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]):nil;
        if(Object(Object(object[@"ResponseMetadata"])[@"Error"]))object=nil;
        completion(object,object?nil:[NSString stringWithFormat:@"评论图片%@失败，请重试",stage]);
    }] resume];
}
void UploadPhoto(DGCommentPhoto *photo,NSDictionary *auth,DGResult finish) {
    NSData *image=photo.data;
    CGSize size=photo.size;
    if(!image.length||image.length>10*1024*1024){finish(nil,@"评论图片大小无效");return;}
        NSDictionary *query=@{@"NeedFallback":@"true",@"FileSize":@(image.length).stringValue,@"s":NSUUID.UUID.UUIDString};
        Send(Gateway(@"ApplyImageUpload",query,nil,auth),@"申请",^(NSDictionary *applied,NSString *failure){
            if(failure){finish(nil,failure);return;}
            NSDictionary *address=Object(Object(applied[@"Result"])[@"UploadAddress"]);
            NSDictionary *store=Object(Array(address[@"StoreInfos"]).firstObject);
            NSString *host=Field(Array(address[@"UploadHosts"]).firstObject),*uri=Field(store[@"StoreUri"]);
            NSString *uploadAuth=Field(store[@"Auth"]),*sessionKey=Field(address[@"SessionKey"]);
            BOOL validHost=host.length&&[host rangeOfString:@"^[a-zA-Z0-9-]+(?:\\.[a-zA-Z0-9-]+)+$" options:NSRegularExpressionSearch].location!=NSNotFound;
            BOOL validURI=uri.length&&[uri rangeOfString:@"^[a-zA-Z0-9._~/-]+$" options:NSRegularExpressionSearch].location!=NSNotFound&&![uri containsString:@".."]&&![uri hasPrefix:@"/"];
            if(!validHost||!validURI||!sessionKey.length||!uploadAuth.length){finish(nil,@"平台未返回有效图片上传地址");return;}
            NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"https://%@/upload/v1/%@",host,uri]];
            NSMutableURLRequest *upload=[NSMutableURLRequest requestWithURL:url];
            upload.HTTPMethod=@"POST";upload.HTTPBody=image;upload.timeoutInterval=60;
            NSDictionary *headers=Object(address[@"UploadHeader"]);
            for(NSString *name in headers)if(Field(headers[name]))[upload setValue:headers[name] forHTTPHeaderField:name];
            [upload setValue:uploadAuth forHTTPHeaderField:@"Authorization"];
            [upload setValue:[NSString stringWithFormat:@"%08lx",crc32(0,static_cast<const Bytef *>(image.bytes),(uInt)image.length)] forHTTPHeaderField:@"Content-CRC32"];
            [upload setValue:auth[@"uid"] forHTTPHeaderField:@"X-Storage-U"];
            [upload setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
            [upload setValue:[NSString stringWithFormat:@"attachment; filename=\"comment.%@\"",photo.format] forHTTPHeaderField:@"Content-Disposition"];
            Send(upload,@"上传",^(NSDictionary *uploaded,NSString *uploadError){
                if(uploadError||Number(uploaded[@"code"])!=2000){finish(nil,uploadError?:@"平台未确认评论图片上传");return;}
                NSData *body=[NSJSONSerialization dataWithJSONObject:@{@"SessionKey":sessionKey} options:0 error:nil];
                Send(Gateway(@"CommitImageUpload",@{},body,auth),@"提交",^(NSDictionary *committed,NSString *commitError){
                    if(commitError){finish(nil,commitError);return;}
                    NSDictionary *result=Object(committed[@"Result"]),*status=Object(Array(result[@"Results"]).firstObject);
                    NSDictionary *info=Object(Array(result[@"PluginResult"]).firstObject);
                    NSString *identifier=Field(info[@"ImageUri"])?:Field(status[@"Uri"]);
                    if(!identifier.length||(status[@"UriStatus"]&&Number(status[@"UriStatus"])!=2000)){
                        finish(nil,@"未取得已上传图片标识");return;
                    }
                    const long long width=Number(info[@"ImageWidth"]),height=Number(info[@"ImageHeight"]);
                    NSString *format=Field(info[@"ImageFormat"]);
                    finish(@{@"uri":identifier,@"width":width>0?@(width):@((NSInteger)size.width),
                        @"height":height>0?@(height):@((NSInteger)size.height),@"format":format.length?format:photo.format},nil);
                });
            });
        });
}
void UploadRemaining(NSArray<DGCommentPhoto *> *photos,NSDictionary *auth,DGResult completion){
    NSMutableArray *images=[NSMutableArray arrayWithCapacity:photos.count];
    for(DGCommentPhoto *photo in photos){
        if(photo.uploaded){[images addObject:photo.uploaded];continue;}
        UploadPhoto(photo,auth,^(NSDictionary *image,NSString *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if(error){completion(nil,error);return;}
                photo.uploaded=image;
                UploadRemaining(photos,auth,completion);
            });
        });
        return;
    }
    completion(@{@"images":images},nil);
}
}
void DGUploadCommentPhotos(NSArray<DGCommentPhoto *> *photos,DGBridge *bridge,DGResult completion) {
    if(!photos.count||photos.count>9){completion(nil,@"评论最多可添加 9 张图片");return;}
    if([photos indexOfObjectPassingTest:^BOOL(DGCommentPhoto *photo,NSUInteger index,BOOL *stop){return !photo.uploaded;}]==NSNotFound){
        UploadRemaining(photos,nil,completion);
        return;
    }
    [bridge request:@"commentUploadAuth" parameters:@{} completion:^(NSDictionary *auth,NSString *error){
        if(error){
            NSDictionary *status=[auth[@"verificationRequired"] boolValue]?@{@"verificationRequired":@YES}:nil;
            completion(status,error);
            return;
        }
        for(NSString *field in @[@"accessKey",@"secretKey",@"sessionToken",@"serviceID",@"uid"]){
            if(!Field(auth[field]).length){completion(nil,@"平台未返回评论图片上传凭证");return;}
        }
        UploadRemaining(photos,auth,completion);
    }];
}
