#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreText/CoreText.h>
#import <Security/Security.h>
#import "DGAnimation.h"
#import "DGFeedCache.h"
#import "DGDiagnostics.h"
#import "DGAppearance.h"
#import "DGNavigationResume.h"
#import "DGAppNews.h"
#include <cmath>
UIViewController *DGMakeFeedController(void);

static void DGRemoveRetiredInstallerData() {
    NSUserDefaults *preferences=NSUserDefaults.standardUserDefaults;
    NSString *migration=@"douglass.migration.retiredInstaller";
    if([preferences boolForKey:migration])return;

    for(NSString *account in @[@"identity",@"install-code"]){
        NSDictionary *query=@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                              (__bridge id)kSecAttrService:@"douglass.update.signing",
                              (__bridge id)kSecAttrAccount:account};
        OSStatus status=SecItemDelete((__bridge CFDictionaryRef)query);
        if(status!=errSecSuccess&&status!=errSecItemNotFound)return;
    }

    NSFileManager *files=NSFileManager.defaultManager;
    NSURL *support=[files URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder=[support URLByAppendingPathComponent:@"DouLiteUpdates" isDirectory:YES];
    if(!folder)return;
    NSError *error=nil;
    if(![files removeItemAtURL:folder error:&error]&&
       !([error.domain isEqualToString:NSCocoaErrorDomain]&&error.code==NSFileNoSuchFileError))return;
    [preferences setBool:YES forKey:migration];
}

@interface DGScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation DGScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.overrideUserInterfaceStyle=DGPreferredStyle();
    DGStyleSurface(self.window,NO,1);
    self.window.rootViewController = DGMakeFeedController();
    [self.window makeKeyAndVisible];DGRefreshRateApply();
}
- (void)sceneWillResignActive:(UIScene *)scene {DGSaveNavigationResume(self.window);DGDiagnostic(@"scene.inactive",nil);}
- (void)sceneDidEnterBackground:(UIScene *)scene {DGStopAppNews();DGDiagnostic(@"scene.background",nil);}
- (void)sceneWillEnterForeground:(UIScene *)scene {DGDiagnostic(@"scene.entering_foreground",nil);}
- (void)sceneDidBecomeActive:(UIScene *)scene {DGDiagnostic(@"scene.active",nil);DGStartAppNews(self.window);}
- (void)sceneDidDisconnect:(UIScene *)scene {DGStopAppNews();DGDiagnostic(@"scene.disconnected",nil);}
@end

@interface DGApplication : UIResponder <UIApplicationDelegate>
@end
@implementation DGApplication
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    DGRemoveRetiredInstallerData();
    [UISegmentedControl appearance].selectedSegmentTintColor=DGSelectedControlBackground();
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:@"douglass.account.preview"];
    DGPrepareProjectPrompt(![prefs boolForKey:@"douglass.migration.v07refit"]);
    if(![prefs boolForKey:@"douglass.migration.v07refit"]){
        NSArray *oldPoints=[prefs arrayForKey:@"douglass.animation.points"];
        if(!oldPoints||[oldPoints isEqualToArray:@[@.25,@.1,@.25,@1]])[prefs setObject:@[@.16,@1,@.3,@1] forKey:@"douglass.animation.points"];
        double speed=[prefs doubleForKey:@"douglass.animation.speed"];
        if(![prefs objectForKey:@"douglass.animation.speed"]||fabs(speed-1)<.001||fabs(speed-.9)<.001)[prefs setDouble:.8 forKey:@"douglass.animation.speed"];
        [prefs removeObjectForKey:@"douglass.comments.write"];
        [prefs setBool:YES forKey:@"douglass.migration.v07refit"];
    }
    DGDiagnosticStart();DGRestoreFeedScope();
    [NSURLCache setSharedURLCache:[[NSURLCache alloc] initWithMemoryCapacity:12*1024*1024 diskCapacity:256*1024*1024 diskPath:@"douglass-images"]];
    DGConfigureVideoAudioSession();
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    NSURL *fontDirectory=[[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"Fonts"];for(NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:fontDirectory includingPropertiesForKeys:nil options:0 error:nil])CTFontManagerRegisterFontsForURL((__bridge CFURLRef)file,kCTFontManagerScopeProcess,NULL);return YES;
}
- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *configuration = [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:session.role];
    configuration.delegateClass = DGScene.class;
    return configuration;
}
- (void)applicationWillTerminate:(UIApplication *)application {DGDiagnostic(@"app.terminate_callback",nil);}
@end
int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(DGApplication.class)); }
}
