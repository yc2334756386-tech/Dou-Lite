#import "DGSession.h"
#import "DGInboxCache.h"
#import "DouLiteSwift-Swift.h"

BOOL DGSessionMayBeSignedIn(void){return DGSwiftSession.shared.mayBeSignedIn;}
BOOL DGBackgroundAudioEnabled(void){return [NSUserDefaults.standardUserDefaults boolForKey:@"douglass.backgroundAudio"];}
void DGSessionConfigure(WKWebViewConfiguration *configuration){
 configuration.websiteDataStore=WKWebsiteDataStore.defaultDataStore;
 NSString *trust=@"(()=>{if(window.__dgTrust)return;window.__dgTrust=1;const tick=()=>{const b=document.querySelector('.trust-login-dialog-button-confirm')||[...document.querySelectorAll('[class*=trust-login-menu] button,[class*=trust-login-menu] [class*=confirm]')].find(e=>(e.innerText||'').trim()==='保存');if(b&&!b.__dgSaved){b.__dgSaved=1;b.click();window.__dgTrustSaved=Date.now()}};const start=()=>{tick();let pending=false;new MutationObserver(()=>{if(pending)return;pending=true;setTimeout(()=>{pending=false;tick()},200)}).observe(document.documentElement,{childList:true,subtree:true})};if(document.documentElement)start();else document.addEventListener('DOMContentLoaded',start)})();";
 [configuration.userContentController addUserScript:[[WKUserScript alloc]initWithSource:trust injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
}
void DGSessionPrepare(WKWebView *web,BOOL blockMedia,void (^completion)(void)){
 NSString *identifier=blockMedia?@"douglass-session-media-v3":@"douglass-session-v3";
 NSString *rules=blockMedia?@"[{\"trigger\":{\"url-filter\":\"douyin[.]com/passport/web/logout\"},\"action\":{\"type\":\"block\"}},{\"trigger\":{\"url-filter\":\".*\",\"resource-type\":[\"media\"]},\"action\":{\"type\":\"block\"}}]":@"[{\"trigger\":{\"url-filter\":\"douyin[.]com/passport/web/logout\"},\"action\":{\"type\":\"block\"}}]";
 dispatch_group_t preparation=dispatch_group_create();
 dispatch_group_enter(preparation);
 DGSessionRestore(^{dispatch_group_leave(preparation);});
 dispatch_group_enter(preparation);
 static NSMutableDictionary<NSString *,WKContentRuleList *> *cached;
 static NSMutableDictionary<NSString *,NSMutableArray *> *pending;
 static dispatch_once_t once;
 dispatch_once(&once,^{cached=[NSMutableDictionary dictionary];pending=[NSMutableDictionary dictionary];});
 void (^apply)(WKContentRuleList *)=^(WKContentRuleList *list){
  if(list)[web.configuration.userContentController addContentRuleList:list];
  dispatch_group_leave(preparation);
 };
 if(cached[identifier])apply(cached[identifier]);
 else if(pending[identifier])[pending[identifier] addObject:[apply copy]];
 else{
  pending[identifier]=[NSMutableArray arrayWithObject:[apply copy]];
  void (^finish)(WKContentRuleList *)=^(WKContentRuleList *list){
   if(list)cached[identifier]=list;
   NSArray *callbacks=pending[identifier].copy;
   [pending removeObjectForKey:identifier];
   for(void (^callback)(WKContentRuleList *) in callbacks)callback(list);
  };
  [WKContentRuleListStore.defaultStore lookUpContentRuleListForIdentifier:identifier completionHandler:^(WKContentRuleList *list,NSError *error){
   if(list){finish(list);return;}
   [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:identifier encodedContentRuleList:rules completionHandler:^(WKContentRuleList *compiled,NSError *failure){finish(compiled);}];
  }];
 }
 if(completion)dispatch_group_notify(preparation,dispatch_get_main_queue(),completion);
}
void DGSessionCapture(void (^completion)(void)){
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{DGSessionCapture(completion);});return;}
 [DGSwiftSession.shared captureWithCompletion:completion];
}
void DGSessionRestore(void (^completion)(void)){
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{DGSessionRestore(completion);});return;}
 [DGSwiftSession.shared restoreWithCompletion:completion];
}
void DGSessionInvalidate(void){
 [DGSwiftSession.shared invalidate];
}
void DGSessionRejectBackup(void){
 [DGSwiftSession.shared rejectBackup];
}
void DGSessionForget(void){
 [DGSwiftSession.shared forget];
 DGClearInboxCache();
}
