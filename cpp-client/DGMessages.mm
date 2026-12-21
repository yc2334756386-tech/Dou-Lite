#import "DGCommon.h"
#import "DGInboxCache.h"
#import "DGFeedCache.h"
#import "DGDiagnostics.h"
#import "DGChatAttachments.h"
#import "DGSeasonalTheme.h"
#import "DGSpiderEffect.h"
#import <QuartzCore/QuartzCore.h>
@interface DGChatScriptHandler : NSObject <WKScriptMessageHandler>
@property(nonatomic, weak) id<WKScriptMessageHandler> recipient;
@end

@implementation DGChatScriptHandler
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
 [self.recipient userContentController:controller didReceiveScriptMessage:message];
}
@end

@interface DGChatService:NSObject<WKNavigationDelegate,WKUIDelegate,WKScriptMessageHandler>
@property(nonatomic,strong) WKWebView *web;
@property(nonatomic,strong) UIView *mount;
@property(nonatomic) BOOL ready,loading;
@property(nonatomic,copy) NSString *failure;
@property(nonatomic,weak) UIView *syncHost;
@property(nonatomic,weak) UIView *threadHost;
@property(nonatomic) NSUInteger pageRevision;
- (void)showThreadIn:(UIView *)host;
- (void)closeThreadIn:(UIView *)host;
- (void)attach:(UIView *)host;
- (void)detach;
- (void)reload;
- (void)call:(NSString *)action parameters:(NSDictionary *)parameters completion:(DGResult)completion;
@end
@implementation DGChatService {
 DGChatAttachments *_attachments;
}
- (instancetype)init {
 if ((self = [super init])) {
  WKWebViewConfiguration *config = [WKWebViewConfiguration new];
  DGSessionConfigure(config);
  config.allowsInlineMediaPlayback = YES;
  config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
  NSString *script = DGWebScript(@"messages") ?: @"";
  [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:script
     injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES]];
  DGChatScriptHandler *handler = [DGChatScriptHandler new];
  handler.recipient = self;
  [config.userContentController addScriptMessageHandler:handler name:@"dgOutgoingSpider"];
  _web = [[WKWebView alloc] initWithFrame:CGRectMake(0,0,1280,900) configuration:config];
  _web.customUserAgent = DGUserAgent();
  _web.navigationDelegate = self;
  _web.userInteractionEnabled = NO;
  _mount = [[UIView alloc] initWithFrame:CGRectMake(0,0,1,1)];
  _mount.clipsToBounds = YES;
  _mount.alpha = .01;
  _mount.userInteractionEnabled = NO;
  _mount.accessibilityElementsHidden = YES;
  [_mount addSubview:_web];
 }
 return self;
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
 WKSecurityOrigin *origin = message.frameInfo.securityOrigin;
 if (![message.name isEqualToString:@"dgOutgoingSpider"] || message.webView != _web ||
     !message.frameInfo.mainFrame || ![origin.protocol isEqualToString:@"https"] ||
     ![origin.host isEqualToString:@"www.douyin.com"] || ![_web.URL.path hasPrefix:@"/chat"] ||
     !_web.userInteractionEnabled || _web.superview != _threadHost || _threadHost.hidden ||
     ![message.body isKindOfClass:NSString.class]) return;
 DGPlaySpiderEffect(_threadHost, message.body);
}
- (void)attach:(UIView *)host {
 UIView *target=_syncHost?:host;
 if(_mount.superview!=target){[_mount removeFromSuperview];[target addSubview:_mount];}
 if(!_loading&&!_ready)[self reload];
}
- (void)detach{_syncHost=nil;[_mount removeFromSuperview];}
- (void)showThreadIn:(UIView *)host {
 if(host!=_threadHost)return;
 _web.scrollView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
 _web.frame=host.bounds;
 _web.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 _web.userInteractionEnabled=YES;
 _web.UIDelegate=self;
 [host addSubview:_web];
 [_web evaluateJavaScript:@"window.dispatchEvent(new Event('resize'));true" completionHandler:nil];
}
- (void)closeThreadIn:(UIView *)host {
 if(host!=_threadHost)return;
 [_attachments cancel];
 _web.UIDelegate=nil;
 _threadHost=nil;
 [_web endEditing:YES];
 [_web evaluateJavaScript:@"window.DGChat?.close();true" completionHandler:nil];
 _web.userInteractionEnabled=NO;
 _web.autoresizingMask=UIViewAutoresizingNone;
 [_mount addSubview:_web];
 _web.frame=CGRectMake(0,0,1280,900);
}
- (void)reload {
 if(_loading)return;
 const NSUInteger revision=++_pageRevision;
 _loading=YES;_ready=NO;_failure=nil;
 __weak DGChatService *weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_main_queue(),^{
  DGChatService *service=weak;
  if(!service.loading||service.pageRevision!=revision)return;
  ++service.pageRevision;
  service.loading=NO;
  service.failure=@"私信连接超时，点右上角刷新";
  [service.web stopLoading];
  DGDiagnostic(@"inbox.timeout",@"navigation");
 });
 DGSessionPrepare(_web,NO,^{
  if(revision!=self->_pageRevision||!self->_loading)return;
  NSURL *url=[NSURL URLWithString:@"https://www.douyin.com/chat"];
  [self->_web loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadRevalidatingCacheData timeoutInterval:25]];
 });
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation{_ready=YES;_loading=NO;_failure=nil;}
- (void)webView:(WKWebView *)web runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSArray<NSURL *> *))completion API_AVAILABLE(ios(18.4)) {
 if(web!=_web||!_threadHost.window||!frame.mainFrame||
    ![frame.securityOrigin.protocol isEqualToString:@"https"]||
    ![frame.securityOrigin.host isEqualToString:@"www.douyin.com"]){completion(nil);return;}
 UIResponder *owner=_threadHost;
 while(owner&&![owner isKindOfClass:UIViewController.class])owner=owner.nextResponder;
 if(!_attachments)_attachments=[DGChatAttachments new];
 [_attachments chooseFrom:(UIViewController *)owner multiple:parameters.allowsMultipleSelection completion:completion];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web {
 ++_pageRevision;
 _ready=NO;_loading=NO;_failure=nil;
 DGDiagnostic(@"inbox.web_terminated",nil);
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
 if(error.code==NSURLErrorCancelled)return;
 _ready=NO;_loading=NO;
 _failure=error.code==NSURLErrorTimedOut?@"私信连接超时":@"私信连接失败，点右上角刷新";
 DGDiagnostic(@"inbox.navigation",[NSString stringWithFormat:@"code=%ld",(long)error.code]);
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error{[self webView:web didFailProvisionalNavigation:navigation withError:error];}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision{decision([@[@"http",@"https",@"about",@"blob",@"data"]containsObject:action.request.URL.scheme.lowercaseString]?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);}
- (void)call:(NSString *)action parameters:(NSDictionary *)parameters completion:(DGResult)completion{
 if(!_ready){completion(nil,_failure?:@"正在连接消息服务…");return;}
 const NSUInteger revision=_pageRevision;
 __block DGResult pending=[completion copy];
 void (^deliver)(NSDictionary *,NSString *)=^(NSDictionary *value,NSString *error){
  DGResult callback=pending;pending=nil;
  if(callback)callback(value,error);
 };
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,14*NSEC_PER_SEC),dispatch_get_main_queue(),^{
  if(!pending)return;
  DGDiagnostic(@"inbox.timeout",action);
  deliver(nil,@"私信读取超时，请刷新");
 });
 [_web callAsyncJavaScript:@"return window.DGChat ? await window.DGChat.request(action,params) : {error:'私信页面尚未就绪',reason:'script_missing'};"
                  arguments:@{@"action":action,@"params":parameters} inFrame:nil inContentWorld:WKContentWorld.pageWorld
          completionHandler:^(id value,NSError *error){
  if(!pending)return;
  if(revision!=self->_pageRevision){deliver(nil,@"私信连接已重建");return;}
  NSDictionary *result=[value isKindOfClass:NSDictionary.class]?value:nil;
  NSString *message=[result[@"error"] isKindOfClass:NSString.class]?result[@"error"]:nil;
  if(error||!result)message=@"私信页面读取失败，请刷新";
  if(message){
   NSString *reason=result[@"reason"];
   if(!reason||![@[@"row_missing",@"identity_unconfirmed",@"header_missing",@"chat_changed",@"script_missing"] containsObject:reason])
    reason=[result[@"requiresLogin"] boolValue]?@"login":@"unavailable";
   DGDiagnostic(@"inbox.read",[NSString stringWithFormat:@"action=%@ code=%ld reason=%@",action,(long)error.code,reason]);
  }
  deliver(result,message);
 }];
}
@end
@interface DGConversationCell:UITableViewCell
- (void)record:(NSDictionary *)record;
@end
@implementation DGConversationCell{DGImage *_avatar;UILabel *_name,*_preview,*_time,*_badge;BOOL _dotOnly;}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier{if((self=[super initWithStyle:style reuseIdentifier:identifier])){self.backgroundColor=UIColor.clearColor;_avatar=[DGImage new];_avatar.layer.cornerRadius=25;_avatar.clipsToBounds=YES;_avatar.contentMode=UIViewContentModeScaleAspectFill;_name=Label(16,UIFontWeightSemibold);_preview=Label(13,UIFontWeightRegular);_preview.textColor=UIColor.secondaryLabelColor;_time=Label(11,UIFontWeightRegular);_time.textColor=UIColor.tertiaryLabelColor;_time.textAlignment=NSTextAlignmentRight;_badge=Label(11,UIFontWeightSemibold);_badge.textAlignment=NSTextAlignmentCenter;_badge.textColor=UIColor.whiteColor;_badge.backgroundColor=UIColor.systemRedColor;_badge.layer.cornerRadius=10;_badge.clipsToBounds=YES;for(UIView *view in @[_avatar,_name,_preview,_time,_badge])[self.contentView addSubview:view];}return self;}
- (void)layoutSubviews{[super layoutSubviews];CGFloat w=self.contentView.bounds.size.width;_avatar.frame=CGRectMake(18,16,50,50);_name.frame=CGRectMake(82,15,w-170,24);_preview.frame=CGRectMake(82,45,w-130,22);_time.frame=CGRectMake(w-92,16,74,20);_badge.frame=_dotOnly?CGRectMake(17,14,9,9):CGRectMake(w-48,47,30,20);_badge.layer.cornerRadius=_dotOnly?4.5:10;}
- (void)record:(NSDictionary *)record{[_avatar remote:Text(String(record[@"avatar"]))];_name.text=Text(String(record[@"name"]));_preview.text=Text(String(record[@"preview"]));_time.text=Text(String(record[@"time"]));_badge.text=Text(String(record[@"badge"]));BOOL unread=DGInboxConversationUnread(record);_dotOnly=YES;_badge.text=nil;_badge.hidden=!unread||!DGInboxBadgesEnabled();self.accessibilityValue=unread?@"有未读私信":nil;[self setNeedsLayout];}
@end
@interface DGChatBubble:UITableViewCell
- (void)record:(NSDictionary *)record;
@end
@implementation DGChatBubble{UIStackView *_stack;UIView *_bubble;UILabel *_text;DGImage *_image;NSLayoutConstraint *_left,*_right,*_imageHeight;}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier{if((self=[super initWithStyle:style reuseIdentifier:identifier])){self.selectionStyle=UITableViewCellSelectionStyleNone;self.backgroundColor=UIColor.clearColor;_bubble=[UIView new];_bubble.layer.cornerRadius=18;_text=Label(16,UIFontWeightRegular);_text.numberOfLines=0;_image=[DGImage new];_image.contentMode=UIViewContentModeScaleAspectFit;_image.clipsToBounds=YES;_image.layer.cornerRadius=12;_stack=[[UIStackView alloc]initWithArrangedSubviews:@[_text,_image]];_stack.axis=UILayoutConstraintAxisVertical;_stack.spacing=8;_bubble.translatesAutoresizingMaskIntoConstraints=NO;_stack.translatesAutoresizingMaskIntoConstraints=NO;[self.contentView addSubview:_bubble];[_bubble addSubview:_stack];_left=[_bubble.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16];_right=[_bubble.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16];_imageHeight=[_image.heightAnchor constraintEqualToConstant:0];[NSLayoutConstraint activateConstraints:@[[_bubble.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],[_bubble.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6],[_bubble.widthAnchor constraintLessThanOrEqualToAnchor:self.contentView.widthAnchor multiplier:.78],[_stack.leadingAnchor constraintEqualToAnchor:_bubble.leadingAnchor constant:13],[_stack.trailingAnchor constraintEqualToAnchor:_bubble.trailingAnchor constant:-13],[_stack.topAnchor constraintEqualToAnchor:_bubble.topAnchor constant:10],[_stack.bottomAnchor constraintEqualToAnchor:_bubble.bottomAnchor constant:-10],_imageHeight]];}return self;}
- (void)record:(NSDictionary *)record{BOOL mine=[record[@"mine"]boolValue];_left.active=!mine;_right.active=mine;UIColor *mineColor=[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){return traits.userInterfaceStyle==UIUserInterfaceStyleDark?[UIColor colorWithRed:.08 green:.36 blue:.38 alpha:1]:[UIColor colorWithRed:.81 green:.95 blue:.93 alpha:1];}];if(mine)_bubble.backgroundColor=mineColor;else DGStyleSurface(_bubble,YES,1);_text.textColor=UIColor.labelColor;_text.text=Text(String(record[@"text"]));_text.hidden=!_text.text.length;NSString *url=Text(String(record[@"image"]));_image.hidden=!url.length;_imageHeight.constant=url.length?170:0;if([url hasPrefix:@"data:image/"]){NSString *base64=[url componentsSeparatedByString:@","].lastObject;_image.image=[UIImage imageWithData:[[NSData alloc]initWithBase64EncodedString:base64 options:0]];}else[_image remote:url];}
@end
@interface DGMessages:UIViewController<UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,strong) DGChatService *service;
@property(nonatomic,strong) DGBridge *bridge;
@property(nonatomic,strong) NSDictionary *conversation;
@property(nonatomic,copy) NSString *uid;
@property(nonatomic) BOOL embedded;
@property(nonatomic,copy) void (^navigate)(UIViewController *);
@end
@implementation DGMessages{UITableView *_table;NSArray *_rows;NSTimer *_timer;UILabel *_empty,*_syncLabel;UIStackView *_syncStatus;UIActivityIndicatorView *_syncSpinner;NSDate *_lastSynced;NSString *_syncError,*_noticeError;UIRefreshControl *_refresh;UIView *_threadView;BOOL _busy,_opened,_visible,_positioned,_noticeBusy,_waitingForInbox;NSArray<UIView *> *_noticeDots;BOOL _syncActive;__weak UIView *_syncHost;NSUInteger _listRetry;
 NSString *_scope;
 NSUInteger _openFailures,_retryRevision;
 CFTimeInterval _snapshotAt;
 BOOL _pollPaused;
 DGSeasonalSnowView *_messageSnow;
}
- (void)viewDidLoad{
 _scope=[DGCurrentFeedScope() copy];
 [super viewDidLoad];if(self.embedded)self.view.backgroundColor=UIColor.clearColor;else DGStyleSurface(self.view,NO,1);if(!_service)_service=[DGChatService new];_rows=Array(DGReadInboxCache([self cacheKey])[@"items"]);self.title=self.conversation?Text(String(self.conversation[@"name"])):@"信息";
 _table=[[UITableView alloc]initWithFrame:self.view.bounds style:UITableViewStylePlain];_table.backgroundColor=UIColor.clearColor;_table.separatorStyle=UITableViewCellSeparatorStyleNone;_table.rowHeight=self.conversation?UITableViewAutomaticDimension:82;_table.estimatedRowHeight=72;_table.dataSource=self;_table.delegate=self;_table.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;[_table registerClass:DGConversationCell.class forCellReuseIdentifier:@"conversation"];[_table registerClass:DGChatBubble.class forCellReuseIdentifier:@"message"];[self.view addSubview:_table];
 _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;_syncSpinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];_syncSpinner.color=UIColor.secondaryLabelColor;_syncSpinner.hidesWhenStopped=YES;_syncLabel=Label(12,UIFontWeightRegular);_syncLabel.textColor=UIColor.secondaryLabelColor;_syncStatus=[[UIStackView alloc]initWithArrangedSubviews:@[_syncSpinner,_syncLabel]];_syncStatus.axis=UILayoutConstraintAxisHorizontal;_syncStatus.alignment=UIStackViewAlignmentCenter;_syncStatus.spacing=7;[self.view addSubview:_syncStatus];[self updateSyncStatus];
 _empty=Label(14,UIFontWeightRegular);_empty.textColor=UIColor.secondaryLabelColor;_empty.textAlignment=NSTextAlignmentCenter;_empty.numberOfLines=0;_empty.text=@"正在同步消息…";_table.backgroundView=_empty;_refresh=[UIRefreshControl new];[_refresh addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];_table.refreshControl=_refresh;
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refresh)];
 if(self.conversation){
  _threadView=[UIView new];
  _threadView.translatesAutoresizingMaskIntoConstraints=NO;
  _threadView.hidden=YES;
  _threadView.clipsToBounds=YES;
  [self.view addSubview:_threadView];
  [NSLayoutConstraint activateConstraints:@[
   [_threadView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
   [_threadView.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
   [_threadView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
   [_threadView.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor]
  ]];
 }
 else{UIView *header=[[UIView alloc]initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,154)];NSMutableArray *dots=[NSMutableArray array];NSArray *titles=@[@"新的关注",@"互动消息"],*subtitles=@[@"查看新粉丝与关注动态",@"评论、赞与提到我的消息"],*icons=@[@"person.2.fill",@"bubble.left.and.bubble.right.fill"];for(NSInteger index=0;index<2;index++){UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];button.tag=index;button.frame=CGRectMake(0,index*76,self.view.bounds.size.width,76);button.autoresizingMask=UIViewAutoresizingFlexibleWidth;[button addTarget:self action:@selector(noticeCategory:) forControlEvents:UIControlEventTouchUpInside];UIView *circle=[[UIView alloc]initWithFrame:CGRectMake(18,13,50,50)];circle.backgroundColor=index?UIColor.systemPinkColor:UIColor.systemBlueColor;circle.layer.cornerRadius=25;circle.userInteractionEnabled=NO;UIImageView *icon=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:icons[index]]];icon.tintColor=UIColor.whiteColor;icon.contentMode=UIViewContentModeScaleAspectFit;icon.frame=CGRectMake(12,12,26,26);[circle addSubview:icon];[button addSubview:circle];UILabel *title=Label(16,UIFontWeightSemibold);title.frame=CGRectMake(82,13,self.view.bounds.size.width-120,24);title.text=titles[index];[button addSubview:title];UILabel *subtitle=Label(12,UIFontWeightRegular);subtitle.textColor=UIColor.secondaryLabelColor;subtitle.frame=CGRectMake(82,42,self.view.bounds.size.width-120,20);subtitle.text=subtitles[index];[button addSubview:subtitle];UIView *dot=[[UIView alloc]initWithFrame:CGRectMake(17,12,9,9)];dot.backgroundColor=UIColor.systemRedColor;dot.layer.cornerRadius=4.5;dot.userInteractionEnabled=NO;dot.hidden=YES;dot.isAccessibilityElement=YES;dot.accessibilityLabel=index?@"有新的互动消息":@"有新的关注";[button addSubview:dot];[dots addObject:dot];[header addSubview:button];}_noticeDots=dots;_table.tableHeaderView=header;self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];__weak DGMessages *weak=self;[_bridge request:@"profile" parameters:@{} completion:^(NSDictionary *result,NSString *error){if(!error)weak.uid=Text(String(result[@"uid"]));}];}
 if(_rows.count)_empty.text=@"";
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateUnreadIndicators) name:@"DGInboxUnreadChanged" object:nil];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(inboxPreferencesChanged) name:@"DGInboxPreferencesChanged" object:nil];[self updateUnreadIndicators];
 if(!self.embedded){
  NSNotificationCenter *notifications=NSNotificationCenter.defaultCenter;
  [notifications addObserver:self selector:@selector(updateMessageSnow) name:DGSeasonalThemeChanged object:nil];
  [notifications addObserver:self selector:@selector(updateMessageSnow) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
  [notifications addObserver:self selector:@selector(updateMessageSnow) name:UIApplicationDidBecomeActiveNotification object:nil];
  [notifications addObserver:self selector:@selector(stopMessageSnow) name:UIApplicationWillResignActiveNotification object:nil];
 }
}
- (void)stopMessageSnow {
 [_messageSnow setSnowIntensity:0 fullScreen:YES];
}
- (void)updateMessageSnow {
 if(self.embedded)return;
 const BOOL animate=_visible&&UIApplication.sharedApplication.applicationState==UIApplicationStateActive&&!UIAccessibilityIsReduceMotionEnabled();
 const NSInteger intensity=animate?DGCurrentSeasonalTheme().snow:0;
 if(intensity&&!_messageSnow){
  _messageSnow=[[DGSeasonalSnowView alloc] initWithFrame:self.view.bounds];
  _messageSnow.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
  _messageSnow.userInteractionEnabled=NO;
  _messageSnow.accessibilityElementsHidden=YES;
  [self.view addSubview:_messageSnow];
 }
 [_messageSnow setSnowIntensity:intensity fullScreen:YES];
}
- (NSString *)cacheKey{return self.conversation?[@"thread:" stringByAppendingString:Text(String(self.conversation[@"id"]))]:@"conversations";}
- (void)noticeCategory:(UIButton *)button{UIViewController *page=DGMakeNoticesGroup(self.bridge,button.tag?0:4);if(self.navigate)self.navigate(page);else[self.navigationController pushViewController:page animated:YES];}
- (void)setChannelVisible:(BOOL)visible{
 if(_visible==visible)return;
 _visible=visible;
 [self updateMessageSnow];
 if(!self.embedded){[_timer invalidate];_timer=nil;}
 if(!visible){[self updateSyncStatus];return;}
 [self updateUnreadIndicators];
 if(self.embedded){
  if(_syncActive)[_service attach:_syncHost?:self.view];
  if(!_lastSynced||_service.failure||_syncError||!_service.ready)[self refresh];
  return;
 }
 if(self.conversation)_service.threadHost=_threadView;
 [_service attach:self.view];[self poll];
 __weak DGMessages *weak=self;
 _timer=[NSTimer scheduledTimerWithTimeInterval:self.conversation?2:DGInboxSyncInterval() repeats:YES block:^(NSTimer *timer){[weak poll];}];
}
- (void)setSyncHost:(UIView *)host active:(BOOL)active {
 if(_syncActive==active&&_syncHost==host)return;
 _syncActive=active;
 _syncHost=host;
 [_timer invalidate];_timer=nil;
 if(!active){_listRetry=0;[_service detach];return;}
 [self loadViewIfNeeded];
 _service.syncHost=host;
 [_service attach:host];
 [self restartSyncTimer];
 [self refresh];
}
- (void)restartSyncTimer {
 if(!self.embedded||!_syncActive)return;
 [_timer invalidate];
 __weak DGMessages *weak=self;
 _timer=[NSTimer scheduledTimerWithTimeInterval:DGInboxSyncInterval() repeats:YES block:^(NSTimer *timer){[weak refresh];}];
 _timer.tolerance=MIN(15,DGInboxSyncInterval()/20);
}
- (void)inboxPreferencesChanged {
 [self restartSyncTimer];
 [self updateUnreadIndicators];
 [_table reloadData];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self setChannelVisible:YES];}
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];if(self.conversation&&!_positioned&&_rows.count){_positioned=YES;[_table layoutIfNeeded];[_table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:_rows.count-1 inSection:0] atScrollPosition:UITableViewScrollPositionBottom animated:NO];}}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self setChannelVisible:NO];}
- (void)viewDidDisappear:(BOOL)animated {
 [super viewDidDisappear:animated];
 if(!self.conversation||_visible||self.presentedViewController||self.navigationController.presentedViewController)return;
 ++_retryRevision;
 _busy=NO;
 [self hideThread];
}
- (void)hideThread {
 if(!_threadView)return;
 [_service closeThreadIn:_threadView];
 _opened=NO;
 _threadView.hidden=YES;
 _table.hidden=NO;
 _syncStatus.hidden=NO;
}
- (void)viewDidLayoutSubviews {
 [super viewDidLayoutSubviews];
 const CGFloat top=self.embedded?0:self.view.safeAreaInsets.top;
 const CGSize size=self.view.bounds.size;
 _syncStatus.frame=CGRectMake(18,top,MAX(0,size.width-36),30);
 _table.frame=CGRectMake(0,top+30,size.width,MAX(0,size.height-top-30));
 _table.contentInset=UIEdgeInsetsMake(0,0,self.view.safeAreaInsets.bottom,0);
}
- (void)updateSyncStatus{
 BOOL active=(_visible||_syncActive)&&UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
 BOOL signedOut=!self.conversation&&[DGCurrentFeedScope() isEqualToString:@"anonymous"];
 BOOL connecting=!_service.ready&&!_service.failure;
 BOOL syncing=active&&!signedOut&&!_pollPaused&&(connecting||_service.loading||(_busy&&!_opened)||_noticeBusy||_waitingForInbox);
 NSString *text;
 if(signedOut)text=@"登录后同步消息";
 else if(!active)text=@"同步已暂停";
 else if(_pollPaused)text=_syncError;
 else if(connecting)text=_rows.count?@"正在连接消息服务…（已显示缓存）":@"正在连接消息服务…";
 else if(syncing)text=_rows.count&&!_lastSynced?@"正在同步…（已显示缓存）":@"正在同步…";
 else if(_service.failure||_syncError)text=_service.failure?:_syncError;
 else if(_noticeError)text=[@"互动通知：" stringByAppendingString:_noticeError];
 else if(_lastSynced){NSDateFormatter *format=[NSDateFormatter new];format.dateFormat=@"HH:mm";text=[@"已同步 · " stringByAppendingString:[format stringFromDate:_lastSynced]];}
 else text=_rows.count?@"已显示缓存，等待同步":@"等待同步";
 if(![_syncLabel.text isEqualToString:text])_syncLabel.text=text;
 _syncSpinner.hidden=!syncing;if(syncing)[_syncSpinner startAnimating];else[_syncSpinner stopAnimating];
}
- (void)close{[self dismissViewControllerAnimated:YES completion:^{[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];}];}
- (void)refresh {
 if(_busy){[_refresh endRefreshing];return;}
 if(![self checkScope])return;
 if(self.conversation){
  [self hideThread];
  _service.threadHost=_threadView;
  if(_pollPaused)[_service reload];
 }
 ++_retryRevision;
 _pollPaused=NO;
 _openFailures=0;
 _listRetry=0;
 _syncError=nil;
 if(self.conversation){[self poll];return;}
 if(self.embedded&&!_syncActive&&!_visible)return;
 if([DGCurrentFeedScope() isEqualToString:@"anonymous"]){[_refresh endRefreshing];return;}
 if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 [self pollNoticeCounts];
 [self poll];
}
- (void)updateUnreadIndicators{
 if(self.conversation)return;
 if(_noticeDots.count==2){_noticeDots[0].hidden=!DGInboxBadgesEnabled()||!DGInboxCategoryUnread(YES);_noticeDots[1].hidden=!DGInboxBadgesEnabled()||!DGInboxCategoryUnread(NO);}
 NSArray *rows=Array(DGReadInboxCache(@"conversations")[@"items"]);if(![_rows isEqual:rows]){NSArray *old=_rows;_rows=rows;DGReloadInboxRows(_table,old,rows);_empty.text=rows.count?@"":@"暂时没有会话";}
}
- (void)pollNoticeCounts{
 if(self.conversation||_noticeBusy||[DGCurrentFeedScope() isEqualToString:@"anonymous"])return;
 _noticeBusy=YES;_noticeError=nil;[self updateSyncStatus];NSString *scope=DGCurrentFeedScope();__weak DGMessages *weak=self;
 [_bridge request:@"noticeCounts" parameters:@{@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
  DGMessages *self=weak;if(!self)return;self->_noticeBusy=NO;self->_noticeError=error;
  if(!error&&[scope isEqual:DGCurrentFeedScope()]){
   NSArray *counts=Array(result[@"items"]);
   DGInboxUpdateNoticeCounts(counts);
   if(UIApplication.sharedApplication.applicationState==UIApplicationStateActive)[self cacheNewNoticesForScope:scope];
  }
  [self updateSyncStatus];
 }];
}
- (void)cacheNewNoticesForScope:(NSString *)scope {
 for(NSNumber *index in @[@0,@4]){
  if(!DGInboxCategoryUnread(index.integerValue==4))continue;
  NSNumber *group=index.integerValue==4?@401:@700;
  NSString *key=[NSString stringWithFormat:@"notices:%@",index];
  NSDictionary *cached=DGReadInboxCache(key);
  long long since=0;
  for(NSDictionary *item in Array(cached[@"items"]))since=MAX(since,Number(item[@"time"]));
  __weak DGMessages *weak=self;
  [_bridge request:@"notices" parameters:@{@"group":group,@"cursor":@"0",@"since":@(MAX(0,since-1)),@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
   DGMessages *self=weak;
   if(!self||error||![scope isEqualToString:DGCurrentFeedScope()])return;
   NSArray *cached=Array(DGReadInboxCache(key)[@"items"]);
   NSArray *next=DGMergeNoticeRows(cached,Array(result[@"items"]),300);
   if(![cached isEqual:next])DGWriteInboxCache(key,@{@"items":next});
  }];
 }
}
- (void)pausePolling:(NSString *)reason {
 ++_retryRevision;
 _pollPaused=YES;
 [self hideThread];
 _waitingForInbox=NO;
 _opened=NO;
 _syncError=reason;
 if(!_rows.count)_empty.text=reason;
 [_refresh endRefreshing];
 [self updateSyncStatus];
}
- (BOOL)checkScope {
 if([_scope isEqualToString:DGCurrentFeedScope()])return YES;
 _rows=@[];
 [_table reloadData];
 [self pausePolling:@"账号已切换，请返回消息页重新打开"];
 return NO;
}
- (void)poll {
 if(![self checkScope]||_pollPaused)return;
 if((!_visible&&!_syncActive)||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive){[self updateSyncStatus];return;}
 if(!self.conversation&&[DGCurrentFeedScope() isEqualToString:@"anonymous"])return;
 if(_busy)return;
 if(!self.conversation&&_service.threadHost){[_refresh endRefreshing];[self updateSyncStatus];return;}
 if(self.conversation&&_service.threadHost!=_threadView)return;
 if(_service.failure){
  if(_listRetry){[self pausePolling:_service.failure];return;}
  ++_listRetry;
  [_service reload];
 }
 if(!_service.ready){
  if(_opened){[self hideThread];_service.threadHost=_threadView;}
  if(!_service.loading&&!_service.failure)[_service attach:self.embedded?(_syncHost?:self.view):self.view];
  if(self.conversation){
   if(++_listRetry>12){[self pausePolling:@"会话连接超时，点右上角刷新"];return;}
  }else [self retryListWhenReady];
  [self updateSyncStatus];
  return;
 }
 // The live message list receives new messages itself. Only snapshot for the offline cache.
 if(_opened&&CACurrentMediaTime()-_snapshotAt<12)return;
 [self query:self.conversation?(_opened?@"messages":@"open"):@"list"];
}
- (void)retryListWhenReady {
 if(_listRetry>=12){
  [self pausePolling:@"私信列表加载超时，点右上角刷新"];return;
 }
 ++_listRetry;
 const NSUInteger revision=++_retryRevision;
 __weak DGMessages *weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
  DGMessages *page=weak;
  if(page&&page->_retryRevision==revision)[page poll];
 });
}
- (void)query:(NSString *)action{
 if(_busy)return;
 const NSUInteger revision=++_retryRevision;
 _busy=YES;_syncError=nil;[self updateSyncStatus];__weak DGMessages *weak=self;
 [_service call:action parameters:@{@"id":self.conversation[@"id"]?:@"",@"name":self.conversation[@"name"]?:@"",@"avatar":self.conversation[@"avatar"]?:@"",@"uid":self.uid?:@""} completion:^(NSDictionary *result,NSString *error){
  DGMessages *self=weak;if(!self||revision!=self->_retryRevision)return;self->_busy=NO;[self->_refresh endRefreshing];if(![self checkScope])return;
  if(error){
   self->_syncError=error;self->_waitingForInbox=NO;
   if([result[@"requiresLogin"] boolValue]){[self pausePolling:error];return;}
   if(self.conversation){
    if(self->_opened){
     [self hideThread];
     self->_service.threadHost=self->_threadView;
    }
    if(++self->_openFailures==1){[self->_service reload];[self updateSyncStatus];return;}
    if(self->_openFailures>=3){[self pausePolling:error];return;}
   }
   if(!self->_rows.count)self->_empty.text=error;
   if(!self.conversation&&self->_listRetry<3){
    if([error containsString:@"页面"])[self->_service reload];
    [self retryListWhenReady];
   }
   [self updateSyncStatus];return;
  }
  self->_waitingForInbox=!self.conversation&&![result[@"ready"]boolValue];if(!self->_waitingForInbox)self->_lastSynced=NSDate.date;[self updateSyncStatus];
  if(self->_waitingForInbox){[self retryListWhenReady];return;}
  self->_listRetry=0;
  self->_openFailures=0;
  if(self.conversation){
   if([result[@"cancelled"] boolValue]||self->_service.threadHost!=self->_threadView)return;
   if([action isEqualToString:@"open"]&&[result[@"live"] boolValue]){
    self->_opened=YES;
    self.title=[result[@"verified"] boolValue]?Text(String(self.conversation[@"name"])):@"私信";
    [self.view layoutIfNeeded];
    [self->_service showThreadIn:self->_threadView];
    self->_threadView.hidden=NO;
    self->_table.hidden=YES;
    self->_syncStatus.hidden=YES;
    if([result[@"verified"] boolValue])DGInboxMarkConversationRead(Text(String(self.conversation[@"id"])));
    DGDiagnostic(@"inbox.open",[result[@"verified"] boolValue]?@"panel=live identity=matched":@"panel=live identity=web");
   }
   self->_snapshotAt=CACurrentMediaTime();
   if(![result[@"verified"] boolValue])return;
  }
  NSArray *previous=self.conversation?self->_rows:Array(DGReadInboxCache(@"conversations")[@"items"]);
  NSArray *incoming=Array(result[@"items"]);
  if(!self.conversation)incoming=DGInboxPreserveConversationUnread(previous,incoming);
  NSArray *rows=DGMergeInboxRows(previous,incoming,!self.conversation,self.conversation?200:100);
  self->_empty.text=rows.count?@"":self.conversation?@"还没有可显示的消息":[result[@"ready"]boolValue]?@"暂时没有会话":@"正在同步会话；若长时间无内容，请返回完成登录后刷新";
  if([self->_rows isEqual:rows])return;
  NSArray *displayed=self->_rows;
  self->_rows=rows;DGWriteInboxCache([self cacheKey],@{@"items":rows});DGReloadInboxRows(self->_table,displayed,rows);
  if(!self.conversation)[NSNotificationCenter.defaultCenter postNotificationName:@"DGInboxUnreadChanged" object:nil];
 }];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return _rows.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath{if(self.conversation){DGChatBubble *cell=[tableView dequeueReusableCellWithIdentifier:@"message" forIndexPath:indexPath];[cell record:_rows[indexPath.row]];return cell;}DGConversationCell *cell=[tableView dequeueReusableCellWithIdentifier:@"conversation" forIndexPath:indexPath];[cell record:_rows[indexPath.row]];return cell;}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath{[tableView deselectRowAtIndexPath:indexPath animated:YES];if(self.conversation)return;DGMessages *thread=[DGMessages new];thread.service=_service;thread.bridge=_bridge;thread.conversation=_rows[indexPath.row];thread.uid=self.uid;if(self.navigate)self.navigate(thread);else[self.navigationController pushViewController:thread animated:YES];}
- (void)dealloc{[_timer invalidate];[NSNotificationCenter.defaultCenter removeObserver:self];}
@end
UIViewController *DGMakeMessages(DGBridge *bridge){DGMessages *messages=[DGMessages new];messages.bridge=bridge;return messages;}


UIViewController *DGMakeEmbeddedMessages(DGBridge *bridge,void (^navigate)(UIViewController *)){DGMessages *messages=[DGMessages new];messages.bridge=bridge;messages.embedded=YES;messages.navigate=navigate;return messages;}

void DGRefreshEmbeddedMessages(UIViewController *page){if([page isKindOfClass:DGMessages.class])[(DGMessages *)page refresh];}

void DGSetEmbeddedMessagesVisible(UIViewController *page,BOOL visible){if([page isKindOfClass:DGMessages.class])[(DGMessages *)page setChannelVisible:visible];}

void DGSetEmbeddedMessagesActive(UIViewController *page,UIView *host,BOOL active){if([page isKindOfClass:DGMessages.class])[(DGMessages *)page setSyncHost:host active:active];}
