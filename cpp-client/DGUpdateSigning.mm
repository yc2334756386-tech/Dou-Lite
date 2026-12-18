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
NSString *const SignedUpdateName=@"Dou Lite 已签名.ipa";
NSString *const SignedTestName=@"Dou Lite 测试更新已签名.ipa";

NSDictionary *CredentialsQuery() {
 return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
          (__bridge id)kSecAttrService:@"douglass.update.signing",
          (__bridge id)kSecAttrAccount:@"identity"};
}
NSDictionary *LoadCredentials() {
 NSMutableDictionary *query=[CredentialsQuery() mutableCopy];
 query[(__bridge id)kSecReturnData]=@YES;
 CFTypeRef result=nullptr;
 if(SecItemCopyMatching((__bridge CFDictionaryRef)query,&result)!=errSecSuccess)return nil;
 NSData *data=CFBridgingRelease(result);
 return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nullptr error:nil];
}
BOOL SaveCredentials(NSDictionary *value) {
 NSData *data=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
 if(!data)return NO;
 NSDictionary *attributes=@{(__bridge id)kSecValueData:data};
 NSDictionary *query=CredentialsQuery();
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
NSDictionary *ProfileContents(NSData *profile) {
 if(!profile.length)return nil;
 sayo_buf decoded{};
 const int status=sayo_provision_plist_xml(static_cast<const uint8_t *>(profile.bytes),profile.length,&decoded);
 NSData *data=status==0?[NSData dataWithBytes:decoded.data length:decoded.len]:nil;
 sayo_buf_free(&decoded);
 id value=data?[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nullptr error:nil]:nil;
 return [value isKindOfClass:NSDictionary.class]?value:nil;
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
NSString *ValidateProfile(NSDictionary *profile,NSData *certificate,NSString *bundle) {
 NSString *pattern=ProfileBundlePattern(profile);
 NSDate *expires=profile[@"ExpirationDate"];
 if(![expires isKindOfClass:NSDate.class]||[expires timeIntervalSinceNow]<=0)return @"描述文件无效或已过期";
 if(![Array(profile[@"DeveloperCertificates"]) containsObject:certificate])return @"证书与描述文件不匹配";
 if(!pattern)return @"描述文件缺少应用标识";
 if(!douglass::profileAllowsBundle(String(pattern),String(bundle)))
  return [NSString stringWithFormat:@"描述文件允许 %@，无法为 %@ 签名。",pattern,bundle];
 NSString *newTeam=[Array(profile[@"TeamIdentifier"]) firstObject];
 if(![newTeam isKindOfClass:NSString.class]||!newTeam.length)return @"描述文件缺少签名团队";
 if([bundle isEqualToString:NSBundle.mainBundle.bundleIdentifier]){
  NSURL *embedded=[NSBundle.mainBundle URLForResource:@"embedded" withExtension:@"mobileprovision"];
  NSDictionary *installed=embedded?ProfileContents([NSData dataWithContentsOfURL:embedded]):nil;
  NSString *team=[Array(installed[@"TeamIdentifier"]) firstObject];
  if(team.length&&![team isEqualToString:newTeam])return @"签名团队与当前应用不同，请换用原签名团队的描述文件";
  NSString *installedID=ProfileAppID(installed);
  NSString *newID=ProfileAppID(profile);
  if(installedID){
   NSString *installedPrefix=[installedID substringToIndex:[installedID rangeOfString:@"."].location];
   NSString *newPrefix=[newID substringToIndex:[newID rangeOfString:@"."].location];
   if(![installedPrefix isEqualToString:newPrefix])return @"覆盖安装需要沿用当前应用的 App ID 前缀";
  }
 }
 sayo_cert_info details{};
 if(sayo_cert_parse(static_cast<const uint8_t *>(certificate.bytes),certificate.length,&details)!=0||
    details.not_before>NSDate.date.timeIntervalSince1970||details.not_after<=NSDate.date.timeIntervalSince1970)return @"签名证书无效或已过期";
 return nil;
}
}

@interface DGSigningJob:NSObject
@property(nonatomic,copy) NSString *status;
@property(nonatomic,strong) NSURL *signedIPA;
@property(nonatomic,strong) NSURL *signedTestIPA;
@property(nonatomic,strong) NSURL *package;
@property(nonatomic,copy) NSString *tag;
@property(nonatomic) BOOL active;
- (void)start;
- (void)startWithTestPackage:(NSURL *)testPackage bundle:(NSString *)bundle;
@end

namespace {
DGSigningJob *SigningJob() {
 static DGSigningJob *job;
 static dispatch_once_t once;
 dispatch_once(&once,^{
  job=[DGSigningJob new];
  NSURL *folder=SigningFolder();
  NSURL *file=[folder URLByAppendingPathComponent:SignedUpdateName];
  if([NSFileManager.defaultManager fileExistsAtPath:file.path])job.signedIPA=file;
  file=[folder URLByAppendingPathComponent:SignedTestName];
  if([NSFileManager.defaultManager fileExistsAtPath:file.path])job.signedTestIPA=file;
 });
 return job;
}
void SigningProgress(void *context,double fraction,const char *stage) {
 if(!stage||strcmp(stage,"sign")!=0||fraction<.89)return;
 DGSigningJob *job=(__bridge DGSigningJob *)context;
 dispatch_async(dispatch_get_main_queue(),^{job.status=@"正在打包已签名 IPA…";});
}
NSString *SignPackage(NSURL *input,NSURL *output,NSURL *directory,NSString *version,NSString *bundle,NSDictionary *credentials,DGSigningJob *job) {
 NSURL *extracted=[directory URLByAppendingPathComponent:@"extracted" isDirectory:YES];
 if(sayo_unzip(input.fileSystemRepresentation,extracted.fileSystemRepresentation,nullptr,nullptr)!=0)return @"更新包解压失败";
 NSURL *app=[extracted URLByAppendingPathComponent:@"Payload/DouGlass.app" isDirectory:YES];
 NSDictionary *info=[NSDictionary dictionaryWithContentsOfURL:[app URLByAppendingPathComponent:@"Info.plist"]];
 if(![info[@"CFBundleIdentifier"] isEqual:OriginalBundleID]||![info[@"CFBundleShortVersionString"] isEqual:version])
  return @"更新包的应用标识或版本不匹配";
 NSData *certificate=nil;
 SecKeyRef key=nullptr;
 if(!ImportIdentity(credentials[@"p12"],credentials[@"password"],&key,&certificate))return @"无法读取证书或证书密码错误";
 NSData *profile=credentials[@"profile"];
 NSString *problem=ValidateProfile(ProfileContents(profile),certificate,bundle);
 if(problem){CFRelease(key);return problem;}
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
 if(![bundle isEqualToString:NSBundle.mainBundle.bundleIdentifier])options.display_name="Dou Lite 测试";
 options.compression_level=1;
 const int signStatus=sayo_sign_app(app.fileSystemRepresentation,static_cast<const uint8_t *>(profile.bytes),profile.length,&identity,&options,SigningProgress,(__bridge void *)job);
 CFRelease(key);
 if(signStatus!=0)return @"IPA 签名失败，请检查证书和描述文件";
 NSDictionary *signedInfo=[NSDictionary dictionaryWithContentsOfURL:[app URLByAppendingPathComponent:@"Info.plist"]];
 if(![signedInfo[@"CFBundleIdentifier"] isEqual:bundle]||![signedInfo[@"CFBundleShortVersionString"] isEqual:version])
  return @"已签名应用的标识或版本不匹配";
 return sayo_zip_dir(extracted.fileSystemRepresentation,output.fileSystemRepresentation,options.compression_level,nullptr,nullptr)==0?nil:@"签名完成，但 IPA 打包失败";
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
- (void)start {
 [self startWithTestPackage:nil bundle:NSBundle.mainBundle.bundleIdentifier];
}
- (void)startWithTestPackage:(NSURL *)testPackage bundle:(NSString *)bundle {
 BOOL testing=testPackage!=nil;
 NSURL *package=testing?testPackage:self.package;
 NSString *tag=testing?[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]:self.tag;
 if(self.active||!package||!tag.length||!bundle.length)return;
 NSDictionary *credentials=LoadCredentials();
 if(![credentials[@"p12"] length]||![credentials[@"profile"] length]){
  self.status=@"先导入 .p12 证书和 .mobileprovision 描述文件";
  return;
 }
 NSString *pattern=ProfileBundlePattern(ProfileContents(credentials[@"profile"]));
 if(!douglass::profileAllowsBundle(String(pattern),String(bundle))){
  self.status=pattern.length?[NSString stringWithFormat:@"描述文件允许 %@，无法为 %@ 签名。",pattern,bundle]:@"描述文件缺少应用标识";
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
    NSURL *output=[folder URLByAppendingPathComponent:@"signed.ipa"];
    NSString *message=testing||PackageMatches(input,expected)
     ?SignPackage(input,output,folder,version,bundle,credentials,self):@"IPA 的 SHA-256 校验失败";
    dispatch_async(dispatch_get_main_queue(),^{
     NSString *result=message;
     if(!result&&!expired){
      NSURL *dest=[root URLByAppendingPathComponent:testing?SignedTestName:SignedUpdateName];
      BOOL exists=[files fileExistsAtPath:dest.path];
      BOOL saved=exists?[files replaceItemAtURL:dest withItemAtURL:output backupItemName:nil options:0 resultingItemURL:nullptr error:nil]:
                        [files moveItemAtURL:output toURL:dest error:nil];
      if(!saved)result=@"无法保存已签名的 IPA";
      else if(testing)self.signedTestIPA=dest;
      else self.signedIPA=dest;
     }
     dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{[files removeItemAtURL:folder error:nil];});
     finish(result?:@"IPA 已签名，可以导出后手动安装");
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
@property(nonatomic,copy) NSString *testBundle;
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
 NSURL *signedFile=self.testing?job.signedTestIPA:job.signedIPA;
 UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 cell.detailTextLabel.numberOfLines=0;
 switch(path.row){
  case 0:cell.textLabel.text=@"导入 .p12 证书";cell.detailTextLabel.text=credentials[@"p12"]?@"已保存在本机钥匙串":@"选择含私钥的签名证书";break;
  case 1:{
   cell.textLabel.text=@"导入描述文件";
   NSString *pattern=ProfileBundlePattern(ProfileContents(credentials[@"profile"]));
   NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
   cell.detailTextLabel.text=pattern?[NSString stringWithFormat:@"描述文件允许 %@\n当前应用 %@",pattern,bundle]:@"选择匹配的 .mobileprovision 文件";
   break;
  }
  case 2:cell.textLabel.text=self.testing?@"选择当前版本 IPA":@"立刻更新";cell.detailTextLabel.text=job.status?:(self.testing?@"从「文件」选择已安装版本对应的 Dou Lite IPA":@"发现新版后可下载并签名");break;
  case 3:cell.textLabel.text=@"导出 IPA 手动安装";cell.detailTextLabel.text=signedFile?@"将已签名的 IPA 交给安装工具":@"签名完成后可用";break;
  case 4:cell.textLabel.text=@"移除签名资料";cell.textLabel.textColor=UIColor.systemRedColor;break;
 }
 BOOL enabled=path.row==3?signedFile!=nil:!job.active&&(path.row!=2||self.testing||job.package!=nil);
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
   if(!credentials[@"p12"]||!credentials[@"profile"]){
    SigningJob().status=@"先导入 .p12 证书和 .mobileprovision 描述文件";
    break;
   }
   NSString *installed=NSBundle.mainBundle.bundleIdentifier;
   NSString *pattern=ProfileBundlePattern(ProfileContents(credentials[@"profile"]));
   NSString *target=Text(douglass::testSigningBundle(String(pattern),String(installed)));
   if(!target.length){SigningJob().status=@"描述文件缺少可用的应用标识，请重新导入";break;}
   if([target isEqualToString:installed]){[self pickTestIPA:target];break;}
   if([target caseInsensitiveCompare:installed]==NSOrderedSame){
    SigningJob().status=@"描述文件中的应用标识大小写与当前应用不一致，请换用匹配的描述文件";
    break;
   }
   NSString *message=[NSString stringWithFormat:@"描述文件允许 %@。将使用 %@ 生成可独立安装的测试包，现有 Dou Lite 的数据不会继承。",pattern,target];
   UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"签成独立测试包？" message:message preferredStyle:UIAlertControllerStyleAlert];
   [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
   [alert addAction:[UIAlertAction actionWithTitle:@"选择 IPA" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
    [self pickTestIPA:target];
   }]];
   [self presentViewController:alert animated:YES completion:nil];
   break;
  }
  case 3:{
   NSURL *file=self.testing?SigningJob().signedTestIPA:SigningJob().signedIPA;
   if(!file)return;
   UIActivityViewController *share=[[UIActivityViewController alloc]initWithActivityItems:@[file] applicationActivities:nil];
   share.popoverPresentationController.sourceView=tableView;
   share.popoverPresentationController.sourceRect=[tableView rectForRowAtIndexPath:path];
   [self presentViewController:share animated:YES completion:nil];
   break;
  }
  case 4:{
   OSStatus status=SecItemDelete((__bridge CFDictionaryRef)CredentialsQuery());
   SigningJob().status=(status==errSecSuccess||status==errSecItemNotFound)?@"已移除本机签名资料":@"无法移除签名资料";
   break;
  }
 }
}
- (void)pickTestIPA:(NSString *)bundle {
 self.testBundle=bundle;
 UTType *type=[UTType typeWithFilenameExtension:@"ipa"]?:UTTypeData;
 UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[type] asCopy:YES];
 picker.delegate=self;
 [self presentViewController:picker animated:YES completion:nil];
}
- (void)saveValue:(NSData *)data key:(NSString *)key password:(NSString *)password {
 NSMutableDictionary *credentials=[LoadCredentials() mutableCopy]?:[NSMutableDictionary dictionary];
 credentials[key]=data;
 if(password)credentials[@"password"]=password;
 if(!SaveCredentials(credentials)){DGToast(self,@"无法将签名资料保存到钥匙串");return;}
 [self refresh];
 if(self.package&&credentials[@"p12"]&&credentials[@"profile"])[SigningJob() start];
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
 NSURL *url=urls.firstObject;
 if(!url)return;
 if(self.testing&&[url.pathExtension.lowercaseString isEqualToString:@"ipa"]){
  [SigningJob() startWithTestPackage:url bundle:self.testBundle];
  self.testBundle=nil;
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
