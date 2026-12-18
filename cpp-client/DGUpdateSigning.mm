#import "DGUpdateSigning.h"
#import "DGCommon.h"
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <cstring>
#include "SigningTarget.hpp"
#include "sayo.h"

namespace {
NSString *const SigningChanged=@"DGUpdateSigningChanged";
NSString *const OriginalBundleID=@"io.github.yc2334756386.douglass";
constexpr NSUInteger MaxPackageBytes=128*1024*1024;
NSString *const SignedUpdateName=@"Dou Lite.ipa";
NSString *const InstallBase=@"https://yuyunapi.online/dou-lite-install";

NSDictionary *CredentialsQuery(NSString *account=@"identity") {
 return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
          (__bridge id)kSecAttrService:@"douglass.update.signing",
          (__bridge id)kSecAttrAccount:account};
}
NSDictionary *LoadCredentials(NSString *account=@"identity") {
 NSMutableDictionary *query=[CredentialsQuery(account) mutableCopy];
 query[(__bridge id)kSecReturnData]=@YES;
 CFTypeRef result=nullptr;
 if(SecItemCopyMatching((__bridge CFDictionaryRef)query,&result)!=errSecSuccess)return nil;
 NSData *data=CFBridgingRelease(result);
 return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nullptr error:nil];
}
BOOL SaveCredentials(NSDictionary *value,NSString *account=@"identity") {
 NSData *data=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
 if(!data)return NO;
 NSDictionary *attributes=@{(__bridge id)kSecValueData:data};
 NSDictionary *query=CredentialsQuery(account);
 OSStatus status=SecItemUpdate((__bridge CFDictionaryRef)query,(__bridge CFDictionaryRef)attributes);
 if(status==errSecItemNotFound){
  NSMutableDictionary *item=[query mutableCopy];
  [item addEntriesFromDictionary:attributes];
  item[(__bridge id)kSecAttrAccessible]=(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
  status=SecItemAdd((__bridge CFDictionaryRef)item,nullptr);
 }
 return status==errSecSuccess;
}
NSURL *SigningFolder() {
 NSFileManager *files=NSFileManager.defaultManager;
 NSURL *folder=[[files URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"DouLiteUpdates" isDirectory:YES];
 if(![files createDirectoryAtURL:folder withIntermediateDirectories:YES
                       attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:nil])return nil;
 [folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
 return folder;
}
NSURL *SignedArtifactFolder(BOOL testing) {
 return [SigningFolder() URLByAppendingPathComponent:testing?@"signed-test":@"signed-update" isDirectory:YES];
}
BOOL ValidBuild(NSString *value) {
 return [value isKindOfClass:NSString.class]&&
        [value rangeOfString:@"^[0-9]{1,4}([.][0-9]{1,2}){0,2}$" options:NSRegularExpressionSearch].location!=NSNotFound;
}
NSDictionary *SignedMetadata(BOOL testing) {
 NSURL *folder=SignedArtifactFolder(testing);
 NSDictionary *metadata=[NSDictionary dictionaryWithContentsOfURL:[folder URLByAppendingPathComponent:@"install.plist"]];
 if(![metadata[@"bundle"] isEqual:NSBundle.mainBundle.bundleIdentifier]||!ValidBuild(metadata[@"build"]))return nil;
 if(testing){
  NSString *installed=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"];
  if(![metadata[@"version"] isEqual:[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]]||
     !ValidBuild(installed)||[metadata[@"build"] compare:installed options:NSNumericSearch]!=NSOrderedDescending)return nil;
 }
 NSURL *file=[folder URLByAppendingPathComponent:SignedUpdateName];
 return [NSFileManager.defaultManager fileExistsAtPath:file.path]?metadata:nil;
}
NSURL *InstallURL(NSURL *manifest) {
 if(![manifest.scheme isEqualToString:@"https"]||![manifest.host isEqualToString:@"yuyunapi.online"]||
    manifest.port||manifest.user||manifest.password||manifest.query||manifest.fragment)return nil;
 NSString *pattern=@"^/dou-lite-install/[a-f0-9]{32}/manifest[.]plist$";
 if([manifest.path rangeOfString:pattern options:NSRegularExpressionSearch].location==NSNotFound)return nil;
 NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
 NSString *encoded=[manifest.absoluteString stringByAddingPercentEncodingWithAllowedCharacters:allowed];
 return [NSURL URLWithString:[@"itms-services://?action=download-manifest&url=" stringByAppendingString:encoded]];
}
NSDictionary *ProfileContents(NSData *profile) {
 if(!profile.length)return nil;
 sayo_buf decoded{};
 const int status=sayo_provision_plist_xml(static_cast<const uint8_t *>(profile.bytes),profile.length,&decoded);
 NSData *data=status==0?[NSData dataWithBytes:decoded.data length:decoded.len]:nil;
 sayo_buf_free(&decoded);
 id value=data?[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nullptr error:nil]:nil;
 return [value isKindOfClass:NSDictionary.class]?value:nil;
}
NSData *InstalledProfileData() {
 NSURL *url=[NSBundle.mainBundle URLForResource:@"embedded" withExtension:@"mobileprovision"];
 return url?[NSData dataWithContentsOfURL:url]:nil;
}
BOOL ImportIdentity(NSData *p12,NSString *password,SecKeyRef *key,NSData **certificate) {
 if(!p12.length)return NO;
 CFArrayRef imported=nullptr;
 NSDictionary *options=@{(__bridge id)kSecImportExportPassphrase:password?:@""};
 if(SecPKCS12Import((__bridge CFDataRef)p12,(__bridge CFDictionaryRef)options,&imported)==errSecSuccess){
  NSArray *items=CFBridgingRelease(imported);
  for(NSDictionary *item in items){
   id identity=item[(__bridge id)kSecImportItemIdentity];
  if(!identity||CFGetTypeID((__bridge CFTypeRef)identity)!=SecIdentityGetTypeID())continue;
   SecCertificateRef cert=nullptr;
   if(SecIdentityCopyCertificate((__bridge SecIdentityRef)identity,&cert)!=errSecSuccess)continue;
   *certificate=CFBridgingRelease(SecCertificateCopyData(cert));
   CFRelease(cert);
   if(SecIdentityCopyPrivateKey((__bridge SecIdentityRef)identity,key)==errSecSuccess)return YES;
  }
 }else if(imported)CFRelease(imported);
 sayo_buf der{},privateKey{};
 const int status=sayo_p12_parse(static_cast<const uint8_t *>(p12.bytes),p12.length,password.UTF8String?:"",&der,&privateKey);
 if(status==0){
  *certificate=[NSData dataWithBytes:der.data length:der.len];
  NSData *keyData=[NSData dataWithBytesNoCopy:privateKey.data length:privateKey.len freeWhenDone:NO];
  NSDictionary *attrs=@{(__bridge id)kSecAttrKeyType:(__bridge id)kSecAttrKeyTypeRSA,
                        (__bridge id)kSecAttrKeyClass:(__bridge id)kSecAttrKeyClassPrivate};
  *key=SecKeyCreateWithData((__bridge CFDataRef)keyData,(__bridge CFDictionaryRef)attrs,nullptr);
 }
 if(privateKey.data){
  volatile uint8_t *bytes=privateKey.data;
  for(size_t index=0;index<privateKey.len;++index)bytes[index]=0;
 }
 sayo_buf_free(&privateKey);
 sayo_buf_free(&der);
 return *key!=nullptr;
}
int SignMessage(void *context,const uint8_t *message,size_t count,sayo_buf *result) {
 NSData *data=[NSData dataWithBytes:message length:count];
 CFDataRef signature=SecKeyCreateSignature(static_cast<SecKeyRef>(context),kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256,(__bridge CFDataRef)data,nullptr);
 if(!signature)return -1;
 const int status=sayo_buf_append(result,CFDataGetBytePtr(signature),CFDataGetLength(signature));
 CFRelease(signature);
 return status;
}
NSString *ProfileAppID(NSDictionary *profile) {
 NSDictionary *entitlements=profile[@"Entitlements"];
 if(![entitlements isKindOfClass:NSDictionary.class])return nil;
 NSString *allowed=entitlements[@"application-identifier"];
 if(![allowed isKindOfClass:NSString.class])return nil;
 const NSRange separator=[allowed rangeOfString:@"."];
 return separator.location!=NSNotFound&&separator.location>0&&NSMaxRange(separator)<allowed.length?allowed:nil;
}
NSString *ProfileBundlePattern(NSDictionary *profile) {
 NSString *appID=ProfileAppID(profile);
 if(!appID)return nil;
 return [appID substringFromIndex:NSMaxRange([appID rangeOfString:@"."])];
}
NSString *ValidateProfile(NSDictionary *profile,NSData *certificate,NSString *bundle,NSDictionary *installed) {
 NSString *pattern=ProfileBundlePattern(profile);
 if(!pattern)return @"描述文件缺少应用标识";
 if(!douglass::profileAllowsBundle(String(pattern),String(bundle)))
  return [NSString stringWithFormat:@"描述文件允许 %@。覆盖安装需要授权 %@。",pattern,bundle];
 NSDate *expires=profile[@"ExpirationDate"];
 if(![expires isKindOfClass:NSDate.class]||[expires timeIntervalSinceNow]<=0)return @"描述文件无效或已过期";
 if(![Array(profile[@"DeveloperCertificates"]) containsObject:certificate])return @"请导入与描述文件匹配的 .p12 证书";
 NSString *newTeam=[Array(profile[@"TeamIdentifier"]) firstObject];
 if(![newTeam isKindOfClass:NSString.class]||!newTeam.length)return @"描述文件缺少签名团队";
 NSString *team=[Array(installed[@"TeamIdentifier"]) firstObject];
 if(team.length&&![team isEqualToString:newTeam])return @"签名团队与当前应用不同，请换用原签名团队的描述文件";
 NSString *installedID=ProfileAppID(installed);
 if(installedID){
  NSString *newID=ProfileAppID(profile);
  NSString *installedPrefix=[installedID substringToIndex:[installedID rangeOfString:@"."].location];
  NSString *newPrefix=[newID substringToIndex:[newID rangeOfString:@"."].location];
  if(![installedPrefix isEqualToString:newPrefix])return @"覆盖安装需要沿用当前应用的 App ID 前缀";
 }
 return nil;
}
NSData *SelectProfile(NSData *importedData,NSData *certificate,NSString *bundle,NSString **problem) {
 sayo_cert_info details{};
 if(sayo_cert_parse(static_cast<const uint8_t *>(certificate.bytes),certificate.length,&details)!=0||
    details.not_before>NSDate.date.timeIntervalSince1970||details.not_after<=NSDate.date.timeIntervalSince1970){
  *problem=@"签名证书无效或已过期";
  return nil;
 }
 NSData *installedData=InstalledProfileData();
 NSDictionary *installed=ProfileContents(installedData);
 NSString *importProblem=nil;
 if(importedData.length){
  importProblem=ValidateProfile(ProfileContents(importedData),certificate,bundle,installed);
  if(!importProblem)return importedData;
 }
 if(installed){
  NSString *installedProblem=ValidateProfile(installed,certificate,bundle,installed);
  if(!installedProblem)return installedData;
  *problem=importProblem?[NSString stringWithFormat:@"%@\n随应用安装的描述文件也不可用。%@",importProblem,installedProblem]:installedProblem;
 }else{
  *problem=importProblem?:[NSString stringWithFormat:@"请导入授权 %@ 的描述文件。",bundle];
 }
 return nil;
}
}

@interface DGSigningJob:NSObject
@property(nonatomic,copy) NSString *status;
@property(nonatomic,strong) NSURL *package;
@property(nonatomic,copy) NSString *tag;
@property(nonatomic) BOOL active;
- (void)start;
- (void)startWithTestPackage:(NSURL *)testPackage;
- (void)install:(BOOL)testing code:(NSString *)code;
@end

namespace {
DGSigningJob *SigningJob() {
 static DGSigningJob *job;
 static dispatch_once_t once;
 dispatch_once(&once,^{job=[DGSigningJob new];});
 return job;
}
void SigningProgress(void *context,double fraction,const char *stage) {
 if(!stage||strcmp(stage,"sign")!=0||fraction<.89)return;
 DGSigningJob *job=(__bridge DGSigningJob *)context;
 dispatch_async(dispatch_get_main_queue(),^{job.status=@"正在打包已签名 IPA…";});
}
NSString *SignPackage(NSURL *input,NSURL *output,NSURL *directory,NSString *version,NSString *bundle,BOOL testing,NSDictionary *credentials,DGSigningJob *job) {
 NSURL *extracted=[directory URLByAppendingPathComponent:@"extracted" isDirectory:YES];
 if(sayo_unzip(input.fileSystemRepresentation,extracted.fileSystemRepresentation,nullptr,nullptr)!=0)return @"更新包解压失败";
 NSURL *app=[extracted URLByAppendingPathComponent:@"Payload/DouGlass.app" isDirectory:YES];
 NSDictionary *info=[NSDictionary dictionaryWithContentsOfURL:[app URLByAppendingPathComponent:@"Info.plist"]];
 NSString *sourceID=info[@"CFBundleIdentifier"];
 if((![sourceID isEqual:OriginalBundleID]&&!(testing&&[sourceID isEqual:bundle]))||![info[@"CFBundleShortVersionString"] isEqual:version])
  return @"更新包的应用标识或版本不匹配";
 NSData *certificate=nil;
 SecKeyRef key=nullptr;
 if(!ImportIdentity(credentials[@"p12"],credentials[@"password"],&key,&certificate))return @"无法读取证书或证书密码错误";
 NSString *problem=nil;
 NSData *profile=SelectProfile(credentials[@"profile"],certificate,bundle,&problem);
 if(!profile){CFRelease(key);return problem;}
 const uint8_t *chain[4]={};
 size_t chainLengths[4]={};
 const auto *der=static_cast<const uint8_t *>(certificate.bytes);
 size_t count=sayo_apple_chain(der,certificate.length,chain,chainLengths,4);
 if(!count||!SecKeyIsAlgorithmSupported(key,kSecKeyOperationTypeSign,kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256)){
  CFRelease(key);
  return @"证书无法用于 Apple 应用签名";
 }
 sayo_identity identity{der,certificate.length,chain,chainLengths,count,SignMessage,static_cast<void *>(key)};
 sayo_sign_options options{};
 options.bundle_id=bundle.UTF8String;
 NSString *build=info[@"CFBundleVersion"];
 if(!ValidBuild(build)){CFRelease(key);return @"IPA 构建号无效";}
 if(testing){
  NSString *installed=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"];
  if(!ValidBuild(installed)){CFRelease(key);return @"当前应用构建号无效";}
  if([build compare:installed options:NSNumericSearch]!=NSOrderedDescending){
   NSArray *parts=[installed componentsSeparatedByString:@"."];
   NSInteger major=installed.integerValue;
   NSInteger minor=parts.count>1?[parts[1] integerValue]:0;
   NSInteger patch=parts.count>2?[parts[2] integerValue]:0;
   if(patch<99)build=[NSString stringWithFormat:@"%ld.%ld.%ld",(long)major,(long)minor,(long)patch+1];
   else if(minor<99)build=[NSString stringWithFormat:@"%ld.%ld",(long)major,(long)minor+1];
   else if(major<9999)build=[NSString stringWithFormat:@"%ld",(long)major+1];
   else{CFRelease(key);return @"当前构建号已达到上限";}
  }
  options.version=build.UTF8String;
  options.display_name="Dou Lite";
 }
 options.compression_level=1;
 const int signStatus=sayo_sign_app(app.fileSystemRepresentation,static_cast<const uint8_t *>(profile.bytes),profile.length,&identity,&options,SigningProgress,(__bridge void *)job);
 CFRelease(key);
 if(signStatus!=0)return @"IPA 签名失败，请检查证书和描述文件";
 NSDictionary *signedInfo=[NSDictionary dictionaryWithContentsOfURL:[app URLByAppendingPathComponent:@"Info.plist"]];
 if(![signedInfo[@"CFBundleIdentifier"] isEqual:bundle]||![signedInfo[@"CFBundleShortVersionString"] isEqual:version]||
    ![signedInfo[@"CFBundleVersion"] isEqual:build])
  return @"已签名应用的标识或版本不匹配";
 NSURL *ipa=[output URLByAppendingPathComponent:SignedUpdateName];
 if(sayo_zip_dir(extracted.fileSystemRepresentation,ipa.fileSystemRepresentation,options.compression_level,nullptr,nullptr)!=0)
  return @"签名完成，但 IPA 打包失败";
 NSURL *metadata=[output URLByAppendingPathComponent:@"install.plist"];
 return [@{@"bundle":bundle,@"build":build,@"version":version} writeToURL:metadata error:nil]?nil:@"无法存储安装信息";
}
NSString *ExpectedHash(NSData *data) {
 NSString *line=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
 NSArray *parts=[line componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 NSString *hash=[parts firstObject];
 if(hash.length!=CC_SHA256_DIGEST_LENGTH*2)return nil;
 return [hash rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet]].location==NSNotFound?hash.lowercaseString:nil;
}
BOOL PackageMatches(NSURL *file,NSString *expected) {
 NSData *data=[NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:nil];
 if(!data.length||data.length>MaxPackageBytes)return NO;
 uint8_t digest[CC_SHA256_DIGEST_LENGTH];
 CC_SHA256(data.bytes,static_cast<CC_LONG>(data.length),digest);
 NSMutableString *hash=[NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH*2];
 for(uint8_t byte:digest)[hash appendFormat:@"%02x",byte];
 return [hash isEqualToString:expected];
}
}

@implementation DGSigningJob
- (void)setStatus:(NSString *)status {
 _status=[status copy];
 [NSNotificationCenter.defaultCenter postNotificationName:SigningChanged object:self];
}
- (void)finish:(NSString *)message {
 self.active=NO;
 self.status=message;
}
- (void)install:(BOOL)testing code:(NSString *)code {
 if(self.active)return;
 NSDictionary *metadata=SignedMetadata(testing);
 if(!metadata||!code.length)return;
 NSURL *file=[SignedArtifactFolder(testing) URLByAppendingPathComponent:SignedUpdateName];
 NSNumber *size=nil;
 [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
 if(!size.unsignedLongLongValue||size.unsignedLongLongValue>64ULL*1024*1024){
  self.status=@"已签名的 IPA 超出安装服务的大小限制";
  return;
 }
 self.active=YES;
 self.status=@"正在上传已签名 IPA，准备系统安装…";
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:[InstallBase stringByAppendingString:@"/upload"]]
     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:90];
 request.HTTPMethod=@"POST";
 [request setValue:[@"Bearer " stringByAppendingString:code] forHTTPHeaderField:@"Authorization"];
 [request setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
 [request setValue:size.stringValue forHTTPHeaderField:@"Content-Length"];
 [request setValue:metadata[@"bundle"] forHTTPHeaderField:@"X-App-Bundle"];
 [request setValue:metadata[@"build"] forHTTPHeaderField:@"X-App-Build"];
 [[NSURLSession.sharedSession uploadTaskWithRequest:request fromFile:file completionHandler:^(NSData *data,NSURLResponse *reply,NSError *error){
  NSInteger status=[reply isKindOfClass:NSHTTPURLResponse.class]?((NSHTTPURLResponse *)reply).statusCode:0;
  id value=status==201&&data.length<=4096?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
  NSString *manifest=[value isKindOfClass:NSDictionary.class]?value[@"manifest"]:nil;
  NSURL *url=[manifest isKindOfClass:NSString.class]?InstallURL([NSURL URLWithString:manifest]):nil;
  dispatch_async(dispatch_get_main_queue(),^{
   if(status==401){
    SecItemDelete((__bridge CFDictionaryRef)CredentialsQuery(@"install-code"));
    [self finish:@"安装码不正确，请重新输入"];
    return;
   }
   if(error||!url){[self finish:@"安装服务暂时不可用，请点安装重试"];return;}
   SaveCredentials(@{@"code":code},@"install-code");
   [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL opened){
    [self finish:opened?@"请在 iOS 安装提示中确认覆盖":@"iOS 未能打开安装链接"];
   }];
  });
 }]resume];
}
- (void)start {
 [self startWithTestPackage:nil];
}
- (void)startWithTestPackage:(NSURL *)testPackage {
 NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
 BOOL testing=testPackage!=nil;
 NSURL *package=testing?testPackage:self.package;
 NSString *tag=testing?[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]:self.tag;
 if(self.active||!package||!tag.length||!bundle.length)return;
 NSDictionary *credentials=LoadCredentials();
 if(![credentials[@"p12"] length]){
  self.status=@"先导入可用于当前应用的 .p12 证书";
  return;
 }
 self.active=YES;
 self.status=testing?@"正在读取当前版本 IPA…":@"正在获取更新包校验值…";
 NSString *version=[tag hasPrefix:@"v"]?[tag substringFromIndex:1]:tag;
 NSURL *checksum=[[package URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"SHA256.txt"];
 __block UIBackgroundTaskIdentifier lifetime=UIBackgroundTaskInvalid;
 __block NSURLSessionTask *currentTask=nil;
 __block BOOL expired=NO;
 void (^endLifetime)(void)=^{
  if(lifetime!=UIBackgroundTaskInvalid){
   [UIApplication.sharedApplication endBackgroundTask:lifetime];
   lifetime=UIBackgroundTaskInvalid;
  }
 };
 lifetime=[UIApplication.sharedApplication beginBackgroundTaskWithName:@"Dou Lite IPA update" expirationHandler:^{
  expired=YES;
  [currentTask cancel];
  endLifetime();
 }];
 void (^finish)(NSString *)=^(NSString *message){
  currentTask=nil;
  endLifetime();
  [self finish:expired?@"系统暂停了后台更新，请返回应用后重试":message];
 };
 void (^preparePackage)(NSURL *,NSString *)=^(NSURL *source,NSString *expected){
  NSFileManager *files=NSFileManager.defaultManager;
  NSURL *root=SigningFolder();
  NSURL *folder=[files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
  NSURL *input=[folder URLByAppendingPathComponent:@"unsigned.ipa"];
  BOOL scoped=testing&&[source startAccessingSecurityScopedResource];
  NSNumber *size=nil;
  [source getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
  BOOL stored=size.unsignedLongLongValue>0&&size.unsignedLongLongValue<=MaxPackageBytes&&root&&
   [files createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil];
  if(stored)stored=testing?[files copyItemAtURL:source toURL:input error:nil]:[files moveItemAtURL:source toURL:input error:nil];
  if(scoped)[source stopAccessingSecurityScopedResource];
  dispatch_async(dispatch_get_main_queue(),^{
   if(!stored||expired){
    [files removeItemAtURL:folder error:nil];
    finish(testing?@"无法读取当前版本 IPA":@"更新 IPA 下载失败");
    return;
   }
   self.status=testing?@"正在校验版本并签名…":@"正在校验并在后台签名…";
   dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
    NSURL *output=[folder URLByAppendingPathComponent:@"signed" isDirectory:YES];
    NSString *message=@"无法创建签名目录";
    if([files createDirectoryAtURL:output withIntermediateDirectories:NO attributes:nil error:nil]){
     message=testing||PackageMatches(input,expected)
      ?SignPackage(input,output,folder,version,bundle,testing,credentials,self):@"IPA 的 SHA-256 校验失败";
    }
    dispatch_async(dispatch_get_main_queue(),^{
     NSString *result=message;
     if(!result&&!expired){
      NSURL *dest=[root URLByAppendingPathComponent:testing?@"signed-test":@"signed-update" isDirectory:YES];
      BOOL exists=[files fileExistsAtPath:dest.path];
      BOOL saved=exists?[files replaceItemAtURL:dest withItemAtURL:output backupItemName:nil options:0 resultingItemURL:nullptr error:nil]:
                        [files moveItemAtURL:output toURL:dest error:nil];
      if(!saved)result=@"无法保存已签名的 IPA";
     }
     dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{[files removeItemAtURL:folder error:nil];});
     finish(result?:@"已签名，可以覆盖安装");
    });
   });
  });
 };
 if(testing){
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{preparePackage(package,nil);});
  return;
 }
 NSURLSession *session=NSURLSession.sharedSession;
 NSURLRequest *checkRequest=[NSURLRequest requestWithURL:checksum cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
 currentTask=[session dataTaskWithRequest:checkRequest completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
  const BOOL received=[response isKindOfClass:NSHTTPURLResponse.class]&&[(NSHTTPURLResponse *)response statusCode]==200;
  NSString *expected=!error&&received&&data.length<=4096?ExpectedHash(data):nil;
  dispatch_async(dispatch_get_main_queue(),^{
   if(!expected||expired){finish(@"获取更新包校验值失败");return;}
   self.status=@"正在下载更新 IPA…";
   NSURLRequest *request=[NSURLRequest requestWithURL:package cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:45];
   currentTask=[session downloadTaskWithRequest:request completionHandler:^(NSURL *temp,NSURLResponse *reply,NSError *downloadError){
    const BOOL received=[reply isKindOfClass:NSHTTPURLResponse.class]&&[(NSHTTPURLResponse *)reply statusCode]==200;
    if(!downloadError&&received&&temp)preparePackage(temp,expected);
    else dispatch_async(dispatch_get_main_queue(),^{finish(@"更新 IPA 下载失败");});
   }];
   [currentTask resume];
  });
 }];
 [currentTask resume];
}
@end

@interface DGUpdateSigningPage:UITableViewController<UIDocumentPickerDelegate>
@property(nonatomic,strong) NSURL *package;
@property(nonatomic,copy) NSString *tag;
@property(nonatomic) BOOL testing;
@end

@implementation DGUpdateSigningPage
- (void)viewDidLoad {
 [super viewDidLoad];
 self.title=self.testing?@"测试更新":@"更新与签名";
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
 DGStyleSurface(self.view,NO,1);
 self.tableView.rowHeight=UITableViewAutomaticDimension;
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:SigningChanged object:nil];
 if(self.package){
  DGSigningJob *job=SigningJob();
  job.package=self.package;
  job.tag=self.tag;
  [job start];
 }
}
- (void)refresh {[self.tableView reloadData];}
- (void)close {[self dismissViewControllerAnimated:YES completion:nil];}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {return 5;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
 DGSigningJob *job=SigningJob();
 NSDictionary *credentials=LoadCredentials();
 BOOL ready=SignedMetadata(self.testing)!=nil;
 UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 cell.detailTextLabel.numberOfLines=0;
 switch(path.row){
  case 0:cell.textLabel.text=@"导入 .p12 证书";cell.detailTextLabel.text=credentials[@"p12"]?@"已保存在本机钥匙串":@"选择含私钥的签名证书";break;
  case 1:{
   cell.textLabel.text=@"导入描述文件";
   NSString *pattern=ProfileBundlePattern(ProfileContents(credentials[@"profile"]));
   NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
   NSString *installedPattern=ProfileBundlePattern(ProfileContents(InstalledProfileData()));
   NSString *detail=pattern?[NSString stringWithFormat:@"已导入 %@\n当前应用 %@",pattern,bundle]:
    [NSString stringWithFormat:@"当前应用 %@",bundle];
   if(douglass::profileAllowsBundle(String(installedPattern),String(bundle))){
    detail=[detail stringByAppendingString:@"\n签名时也会检查随应用安装的描述文件"];
   }
   cell.detailTextLabel.text=detail;
   break;
  }
  case 2:cell.textLabel.text=self.testing?@"选择当前版本 IPA":@"立刻更新";cell.detailTextLabel.text=job.status?:(self.testing?@"选择相同版本的 IPA 签名，再覆盖安装":@"发现新版后可下载并签名");break;
  case 3:cell.textLabel.text=@"安装更新";cell.detailTextLabel.text=ready?@"上传已签名的 IPA，再由 iOS 确认覆盖":@"签名完成后可用";break;
  case 4:cell.textLabel.text=@"移除签名资料";cell.textLabel.textColor=UIColor.systemRedColor;break;
 }
 BOOL enabled=!job.active&&(path.row==3?ready:(path.row!=2||self.testing||job.package!=nil));
 cell.userInteractionEnabled=enabled;
 cell.textLabel.enabled=enabled;
 return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
 [tableView deselectRowAtIndexPath:path animated:YES];
 switch(path.row){
  case 0:
  case 1:{
   NSArray *extensions=path.row==0?@[@"p12",@"pfx"]:@[@"mobileprovision"];
   NSMutableArray *types=[NSMutableArray array];
   for(NSString *extension in extensions)[types addObject:[UTType typeWithFilenameExtension:extension]?:UTTypeData];
   UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:types asCopy:YES];
   picker.delegate=self;
   [self presentViewController:picker animated:YES completion:nil];
   break;
  }
  case 2:{
   if(!self.testing){[SigningJob() start];break;}
   NSDictionary *credentials=LoadCredentials();
   if(![credentials[@"p12"] length]){
    SigningJob().status=@"先导入可用于当前应用的 .p12 证书";
    break;
   }
   [self pickTestIPA];
   break;
  }
  case 3:{
   [self installSignedPackage];
   break;
  }
  case 4:{
   OSStatus status=SecItemDelete((__bridge CFDictionaryRef)CredentialsQuery());
   SigningJob().status=(status==errSecSuccess||status==errSecItemNotFound)?@"已移除本机签名资料":@"无法移除签名资料";
   break;
  }
 }
}
- (void)pickTestIPA {
 UTType *type=[UTType typeWithFilenameExtension:@"ipa"]?:UTTypeData;
 UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[type] asCopy:YES];
 picker.delegate=self;
 [self presentViewController:picker animated:YES completion:nil];
}
- (void)installSignedPackage {
 NSString *code=LoadCredentials(@"install-code")[@"code"];
 if(code.length){[SigningJob() install:self.testing code:code];return;}
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"输入安装码" message:@"首次使用需要授权上传已签名的 IPA。" preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){
  field.secureTextEntry=YES;
  field.autocapitalizationType=UITextAutocapitalizationTypeNone;
  field.autocorrectionType=UITextAutocorrectionTypeNo;
 }];
 __weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 [alert addAction:[UIAlertAction actionWithTitle:@"安装" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  NSString *value=[weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(!value.length||value.length>128||[value rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound){
   SigningJob().status=@"请输入有效的安装码";
   return;
  }
  [SigningJob() install:self.testing code:value];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)saveValue:(NSData *)data key:(NSString *)key password:(NSString *)password {
 NSMutableDictionary *credentials=[LoadCredentials() mutableCopy]?:[NSMutableDictionary dictionary];
 credentials[key]=data;
 if(password)credentials[@"password"]=password;
 if(!SaveCredentials(credentials)){DGToast(self,@"无法将签名资料保存到钥匙串");return;}
 [self refresh];
 if(self.package&&[credentials[@"p12"] length])[SigningJob() start];
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
 NSURL *url=urls.firstObject;
 if(!url)return;
 if(self.testing&&[url.pathExtension.lowercaseString isEqualToString:@"ipa"]){
  [SigningJob() startWithTestPackage:url];
  return;
 }
 BOOL scoped=[url startAccessingSecurityScopedResource];
 NSNumber *size=nil;
 [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
 NSData *data=size.unsignedLongLongValue>0&&size.unsignedLongLongValue<=1024*1024?[NSData dataWithContentsOfURL:url]:nil;
 if(scoped)[url stopAccessingSecurityScopedResource];
 if(!data.length){DGToast(self,@"无法读取签名文件，或文件超过 1 MB");return;}
 NSString *extension=url.pathExtension.lowercaseString;
 if([extension isEqualToString:@"mobileprovision"]){
  NSDictionary *profile=ProfileContents(data);
  if(!profile){DGToast(self,@"描述文件无法读取");return;}
  if(!ProfileBundlePattern(profile)){DGToast(self,@"描述文件缺少应用标识");return;}
  [self saveValue:data key:@"profile" password:nil];
  return;
 }
 if(![@[@"p12",@"pfx"] containsObject:extension]){DGToast(self,@"文件不是 .p12 证书");return;}
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"证书密码" message:@"没有密码时留空" preferredStyle:UIAlertControllerStyleAlert];
 [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.secureTextEntry=YES;}];
 [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"导入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  UITextField *field=weakAlert.textFields.firstObject;
  NSString *password=field.text?:@"";
  field.text=@"";
  SecKeyRef key=nullptr;
  NSData *certificate=nil;
  if(!ImportIdentity(data,password,&key,&certificate)){DGToast(self,@"证书无法读取或密码错误");return;}
  CFRelease(key);
  [self saveValue:data key:@"p12" password:password];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
@end

static void DGPresentSigningPage(UIViewController *host,NSURL *package,NSString *tag,BOOL testing) {
 if(!host||host.presentedViewController)return;
 DGUpdateSigningPage *page=[[DGUpdateSigningPage alloc]initWithStyle:UITableViewStyleInsetGrouped];
 page.package=package;
 page.tag=tag;
 page.testing=testing;
 DGNavigationController *nav=[[DGNavigationController alloc]initWithRootViewController:page];
 [host presentViewController:nav animated:YES completion:nil];
}
void DGShowUpdateSigning(UIViewController *host,NSURL *package,NSString *tag) {
 DGPresentSigningPage(host,package,tag,NO);
}
void DGShowUpdateSigningTest(UIViewController *host) {
 DGPresentSigningPage(host,nil,nil,YES);
}
