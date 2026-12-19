#import "DGLive.h"
#import "DGDiagnostics.h"
#import "DGVideoPlayer.h"
#import "DGAnimation.h"
#import "DGFeedCache.h"
#include <string_view>

NSNotificationName const DGLiveRoomsChanged=@"DGLiveRoomsChanged";
NSNotificationName const DGLiveTestRequested=@"DGLiveTestRequested";

namespace {
NSString *const LiveHost=@"live.douyin.com";
NSString *const LiveIndex=@"https://live.douyin.com/hot_live";
NSArray<NSDictionary *> *FeaturedRooms;
NSArray<NSDictionary *> *LiveCategories;
CFTimeInterval FeaturedAt;
NSMutableArray<DGResult> *RoomWaiters;
NSMutableDictionary<NSString *,NSDictionary *> *AuthorRooms;
NSMutableDictionary<NSString *,NSMutableArray<DGResult> *> *PreviewWaiters;
void RememberRoom(NSDictionary *room);

NSString *LiveID(id value) {
    NSString *text=Text(String(value));
    const auto digits=String(text);
    if(digits.size()<3||digits.size()>24||
        !std::all_of(digits.begin(),digits.end(),[](char value){return value>='0'&&value<='9';}))return @"";
    return text;
}
NSDictionary *Dictionary(id value){return [value isKindOfClass:NSDictionary.class]?value:@{};}
NSString *MediaURL(id value) {
    if([value isKindOfClass:NSDictionary.class])value=Array(value[@"url_list"]).firstObject;
    if(![value isKindOfClass:NSString.class])return @"";
    NSURL *url=[NSURL URLWithString:value];
    if(!url.host.length||url.user.length||url.password.length)return @"";
    return [@[@"https",@"http"] containsObject:url.scheme.lowercaseString]?value:@"";
}
NSDictionary *ReadRoom(NSDictionary *entry) {
    NSDictionary *room=Dictionary(entry[@"room"]),*owner=Dictionary(room[@"owner"]);
    NSString *identifier=LiveID(room[@"id_str"]),*webID=LiveID(entry[@"web_rid"]);
    if(Number(room[@"status"])>=3)return nil;
    if(!identifier.length||!webID.length)return nil;
    NSDictionary *stream=Dictionary(room[@"stream_url"]),*hls=Dictionary(stream[@"hls_pull_url_map"]);
    NSString *play=MediaURL(entry[@"streamSrc"]);
    if(!play.length)play=MediaURL(stream[@"flv_pull_url"]);
    NSDictionary *flv=Dictionary(stream[@"flv_pull_url"]);
    if(!play.length)play=MediaURL(flv[@"HD1"]);
    if(!play.length)play=MediaURL(flv[@"FULL_HD1"]);
    if(!play.length)play=MediaURL(flv[@"SD1"]);
    NSString *backup=MediaURL(hls[@"HD1"]);
    if(!backup.length)backup=MediaURL(hls[@"SD1"]);
    if(!backup.length)backup=MediaURL(hls[@"FULL_HD1"]);
    if(!backup.length)backup=MediaURL(stream[@"hls_pull_url"]);
    if(!play.length)play=backup;
    if(!play.length)return nil;
    NSString *cover=MediaURL(entry[@"cover"]);
    if(!cover.length)cover=MediaURL(room[@"cover"]);
    NSString *avatar=MediaURL(entry[@"avatar"]);
    if(!avatar.length)avatar=MediaURL(owner[@"avatar_thumb"]);
    return @{@"id":[@"live_" stringByAppendingString:identifier],@"roomURL":[@"https://live.douyin.com/" stringByAppendingString:webID],
        @"isLive":@YES,@"online":@(MAX(Number(Dictionary(room[@"room_view_stats"])[@"display_value"]),Number(Dictionary(room[@"stats"])[@"total_user"]))),
        @"onlineText":Text(String(room[@"user_count_str"])),@"play":play,@"alternate":[backup isEqualToString:play]?@"":backup,
        @"caption":Text(String(room[@"title"])),@"author":Text(String(owner[@"nickname"])),
        @"authorID":Text(String(owner[@"sec_uid"])),@"authorUID":LiveID(owner[@"id_str"]),@"avatar":avatar,@"cover":cover};
}
void ReadCategories(NSArray *rows,NSString *prefix,NSMutableArray *result,NSUInteger depth=0) {
    if(depth>=6||result.count>=120)return;
    for(id value in rows){
        if(result.count>=120)return;
        NSDictionary *entry=Dictionary(value),*partition=Dictionary(entry[@"partition"]);
        NSString *identifier=Text(String(partition[@"id_str"]));
        const auto digits=String(identifier);
        NSInteger type=Number(partition[@"type"]);
        NSString *title=Text(String(partition[@"title"]));
        if(digits.empty()||digits.size()>24||!std::all_of(digits.begin(),digits.end(),[](char value){return value>='0'&&value<='9';})||
           type<=0||type>99||!title.length)continue;
        NSString *key=[NSString stringWithFormat:@"%@%ld_%@",prefix.length?[prefix stringByAppendingString:@"_"]:@"",(long)type,identifier];
        NSMutableArray *children=[NSMutableArray array];
        ReadCategories(Array(entry[@"sub_partition"]),key,children,depth+1);
        [result addObject:@{@"key":key,@"title":title,@"children":children.copy}];
    }
}
NSArray<NSDictionary *> *ReadLiveHTML(NSData *data,NSString *webID,NSArray **catalog=nullptr) {
    if(!data.length||data.length>4*1024*1024)return @[];
    const std::string_view html(static_cast<const char *>(data.bytes),data.length);
    const std::string_view marker="self.__pace_f.push([1,\"";
    NSMutableArray *rooms=[NSMutableArray array];
    NSMutableSet *identifiers=[NSMutableSet set];
    // Read JSON already embedded in the public HTML without evaluating page scripts.
    for(std::size_t start=html.find(marker);start!=std::string_view::npos;start=html.find(marker,start+marker.size())){
        const auto finish=html.find("</script>",start+marker.size());
        if(finish==std::string_view::npos)break;
        const auto encoded=html.substr(start,finish-start);
        if(encoded.find(webID.length?"roomStore":"roomsData")==std::string_view::npos&&
           (!catalog||encoded.find("categoryData")==std::string_view::npos))continue;
        const auto begin=encoded.find('['),end=encoded.rfind(']');
        if(end==std::string_view::npos||end<=begin)continue;
        NSData *wrapper=[NSData dataWithBytes:encoded.data()+begin length:end-begin+1];
        NSArray *parts=Array([NSJSONSerialization JSONObjectWithData:wrapper options:0 error:nil]);
        if(parts.count!=2||![parts[1] isKindOfClass:NSString.class])continue;
        for(NSString *line in [parts[1] componentsSeparatedByString:@"\n"]){
            if(![line containsString:webID.length?@"\"roomStore\"":@"\"roomsData\""]&&
               (!catalog||![line containsString:@"\"categoryData\""]))continue;
            NSRange delimiter=[line rangeOfString:@":"];
            if(delimiter.location==NSNotFound)continue;
            NSData *payload=[[line substringFromIndex:NSMaxRange(delimiter)] dataUsingEncoding:NSUTF8StringEncoding];
            NSArray *component=Array([NSJSONSerialization JSONObjectWithData:payload options:0 error:nil]);
            if(component.count<4)continue;
            NSDictionary *props=Dictionary(component[3]);
            if(catalog&&!*catalog){
                NSDictionary *state=Dictionary(props[@"state"]);
                NSArray *list=Array(props[@"categoryData"]);
                if(!list.count)list=Array(state[@"categoryData"]);
                if(!list.count)list=Array(Dictionary(state[@"appStore"])[@"categoryData"]);
                if(!list.count)list=Array(Dictionary(props[@"appStore"])[@"categoryData"]);
                if(list.count){NSMutableArray *items=[NSMutableArray array];ReadCategories(list,@"",items);*catalog=items.copy;}
            }
            if(webID.length){
                NSDictionary *state=Dictionary(props[@"state"]);
                NSDictionary *info=Dictionary(Dictionary(state[@"roomStore"])[@"roomInfo"]);
                NSDictionary *room=ReadRoom(@{@"room":Dictionary(info[@"room"]),@"web_rid":webID});
                if(room)return @[room];
                continue;
            }
            NSArray *entries=Array(Dictionary(props[@"roomsData"])[@"data"]);
            for(id entry in entries){
                NSDictionary *room=ReadRoom(Dictionary(entry));
                if(!room||[identifiers containsObject:room[@"id"]])continue;
                [identifiers addObject:room[@"id"]];
                [rooms addObject:room];
                if(rooms.count==30)return rooms.copy;
            }
        }
    }
    return rooms.copy;
}
void ReadLiveListing(NSString *path,DGResult reply) {
    NSURL *url=[NSURL URLWithString:[@"https://live.douyin.com/" stringByAppendingString:path]];
    NSURLRequest *request=[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        BOOL valid=!error&&[response.URL.host.lowercaseString isEqualToString:LiveHost]&&[(NSHTTPURLResponse *)response statusCode]==200;
        NSArray *categories=nil;
        NSArray *rooms=valid?ReadLiveHTML(data,nil,&categories):@[];
        dispatch_async(dispatch_get_main_queue(),^{
            if(categories.count)LiveCategories=categories;
            for(NSDictionary *room in rooms)RememberRoom(room);
            reply(@{@"items":rooms},valid?nil:@"暂时无法读取直播，轻点重试");
        });
    }] resume];
}
NSString *AuthorKey(NSString *sec,NSString *uid) {
    return sec.length?sec:uid.length?[@"uid:" stringByAppendingString:uid]:nil;
}
void RememberRoom(NSDictionary *room) {
    if(![room[@"isLive"] boolValue]||(!MediaURL(room[@"play"]).length&&!Text(String(room[@"roomURL"])).length))return;
    NSString *sec=Text(String(room[@"authorID"])),*uid=Text(String(room[@"authorUID"]));
    NSString *key=AuthorKey(sec,uid);
    if(!key)return;
    if(!AuthorRooms)AuthorRooms=[NSMutableDictionary dictionary];
    const CFTimeInterval now=CACurrentMediaTime();
    if(AuthorRooms.count>160){
        for(NSString *old in AuthorRooms.allKeys)
            if(Number(AuthorRooms[old][@"expires"])<=now)[AuthorRooms removeObjectForKey:old];
        if(AuthorRooms.count>160)[AuthorRooms removeObjectForKey:AuthorRooms.allKeys.firstObject];
    }
    NSDictionary *entry=@{@"room":room,@"expires":@(now+110)};
    AuthorRooms[key]=entry;
    if(sec.length&&uid.length)AuthorRooms[AuthorKey(nil,uid)]=entry;
}
NSURL *RoomURL(NSDictionary *room) {
    NSURL *url=[NSURL URLWithString:Text(String(room[@"roomURL"]))];
    NSString *rid=url.pathComponents.lastObject;
    if([url.scheme isEqualToString:@"https"]&&[url.host.lowercaseString isEqualToString:LiveHost]&&
        !url.user.length&&!url.password.length&&!url.port&&!url.query&&!url.fragment&&
        url.pathComponents.count==2&&LiveID(rid).length)return url;
    return nil;
}
}

NSArray<NSDictionary *> *DGCachedLiveRooms(void) {
    return CACurrentMediaTime()-FeaturedAt<105?FeaturedRooms?:@[]:@[];
}
void DGReadLiveRooms(BOOL refresh,DGResult completion) {
    NSArray *cached=DGCachedLiveRooms();
    if(!refresh&&cached.count&&CACurrentMediaTime()-FeaturedAt<55){completion(@{@"items":cached},nil);return;}
    if(RoomWaiters){[RoomWaiters addObject:[completion copy]];return;}
    RoomWaiters=[NSMutableArray arrayWithObject:[completion copy]];
    NSURL *url=[NSURL URLWithString:LiveIndex];
    NSURLRequest *request=[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadRevalidatingCacheData timeoutInterval:12];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        const BOOL valid=!error&&[response.URL.host.lowercaseString isEqualToString:LiveHost]&&
            [(NSHTTPURLResponse *)response statusCode]==200;
        NSArray *rooms=valid?ReadLiveHTML(data,nil):@[];
        dispatch_async(dispatch_get_main_queue(),^{
            if(rooms.count){
                FeaturedRooms=rooms;
                FeaturedAt=CACurrentMediaTime();
                for(NSDictionary *room in rooms)RememberRoom(room);
                [NSNotificationCenter.defaultCenter postNotificationName:DGLiveRoomsChanged object:nil];
            }
            NSArray *available=rooms.count?rooms:DGCachedLiveRooms();
            NSArray *waiters=RoomWaiters.copy;
            RoomWaiters=nil;
            DGDiagnostic(@"live.rooms",[NSString stringWithFormat:@"count=%lu fetched=%d",(unsigned long)available.count,rooms.count>0]);
            for(DGResult reply in waiters)reply(@{@"items":available,@"more":@NO},available.count?nil:@"暂时没有可播放的直播，轻点重试");
        });
    }] resume];
}
void DGRememberLiveRoom(NSDictionary *room) {
    NSString *sec=Text(String(room[@"authorID"])),*uid=Text(String(room[@"authorUID"]));
    if(!sec.length&&!uid.length)return;
    NSDictionary *previous=DGLiveRoomForAuthor(sec,uid);
    if(MediaURL(previous[@"play"]).length&&!MediaURL(room[@"play"]).length&&[previous[@"roomURL"] isEqual:room[@"roomURL"]])return;
    RememberRoom(room);
    if(![previous isEqual:room]&&[room[@"isLive"] boolValue]&&(MediaURL(room[@"play"]).length||Text(String(room[@"roomURL"])).length))
        [NSNotificationCenter.defaultCenter postNotificationName:DGLiveRoomsChanged object:nil];
}
NSDictionary *DGLiveRoomForAuthor(NSString *sec,NSString *uid) {
    NSString *key=AuthorKey(sec,uid);
    NSDictionary *entry=key?AuthorRooms[key]:nil;
    if(!entry&&sec.length&&uid.length)entry=AuthorRooms[AuthorKey(nil,uid)];
    return [entry[@"expires"] doubleValue]>CACurrentMediaTime()?entry[@"room"]:nil;
}

static void DGResolveLiveRoom(NSDictionary *room,DGResult completion) {
    NSURL *url=RoomURL(room);
    if(!url){completion(nil,@"暂无可用的直播地址");return;}
    NSURLRequest *request=[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSDictionary *fresh=nil;
        if(!error&&[response.URL.host.lowercaseString isEqualToString:LiveHost]&&[(NSHTTPURLResponse *)response statusCode]==200)
            fresh=ReadLiveHTML(data,url.lastPathComponent).firstObject;
        dispatch_async(dispatch_get_main_queue(),^{
            if(fresh)DGRememberLiveRoom(fresh);
            completion(fresh,fresh?nil:@"直播可能已结束，或当前网络无法连接");
        });
    }] resume];
}
void DGReadLiveRoomForPreview(NSDictionary *room,DGResult completion) {
    NSURL *url=RoomURL(room);
    if(!url){completion(nil,@"暂无可用的直播地址");return;}
    NSString *key=url.absoluteString;
    if(!PreviewWaiters)PreviewWaiters=[NSMutableDictionary dictionary];
    if(PreviewWaiters[key]){[PreviewWaiters[key] addObject:[completion copy]];return;}
    PreviewWaiters[key]=[NSMutableArray arrayWithObject:[completion copy]];
    DGResolveLiveRoom(room,^(NSDictionary *fresh,NSString *error){
        NSArray *waiters=PreviewWaiters[key].copy;
        [PreviewWaiters removeObjectForKey:key];
        for(DGResult waiter in waiters)waiter(fresh,error);
    });
}

@interface DGLiveChatHandler : NSObject <WKScriptMessageHandler>
@property(nonatomic,copy) dispatch_block_t ready;
@end
@implementation DGLiveChatHandler
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if(message.frameInfo.mainFrame&&[message.frameInfo.securityOrigin.host isEqualToString:LiveHost]&&self.ready)self.ready();
}
@end

@interface DGLiveRoomPage : UIViewController <WKNavigationDelegate>
@property(nonatomic,copy) NSDictionary *room;
@end
@implementation DGLiveRoomPage {
    DGVideoPlayer *_player;
    DGVideoLayer *_video;
    DGImage *_poster;
    DGImage *_hostAvatar;
    UILabel *_caption,*_status,*_viewerCount,*_hostName;
    UIButton *_closeButton,*_chatFallback;
    WKWebView *_chatWeb;
    UIActivityIndicatorView *_spinner;
    NSTimer *_monitor;
    NSArray<NSString *> *_streams;
    NSUInteger _streamIndex,_revision;
    CFTimeInterval _attemptAt;
    BOOL _visible,_refreshed,_chatReady,_navWasHidden;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.blackColor;
    self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    self.title=Text(String(self.room[@"author"]));
    if(!self.title.length)self.title=@"直播间";
    _poster=[DGImage new];_poster.clipsToBounds=YES;_poster.contentMode=UIViewContentModeScaleAspectFit;
    [_poster remote:Text(String(self.room[@"cover"]))];[self.view addSubview:_poster];
    _video=[DGVideoLayer layer];_video.videoGravity=AVLayerVideoGravityResizeAspect;
    [self.view.layer insertSublayer:_video above:_poster.layer];
    _caption=Label(15,UIFontWeightSemibold);_caption.textColor=UIColor.whiteColor;_caption.numberOfLines=2;
    _caption.text=Text(String(self.room[@"caption"]));_caption.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.38];
    _status=Label(14,UIFontWeightMedium);_status.textColor=UIColor.whiteColor;_status.textAlignment=NSTextAlignmentCenter;_status.numberOfLines=2;
    _status.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.58];_status.layer.cornerRadius=10;_status.clipsToBounds=YES;
    _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.hidesWhenStopped=YES;_spinner.color=UIColor.whiteColor;
    _hostAvatar=[DGImage new];_hostAvatar.contentMode=UIViewContentModeScaleAspectFill;_hostAvatar.layer.cornerRadius=17;_hostAvatar.clipsToBounds=YES;
    [_hostAvatar remote:Text(String(self.room[@"avatar"]))];
    _hostName=Label(16,UIFontWeightSemibold);_hostName.textColor=UIColor.whiteColor;_hostName.text=self.title;
    _viewerCount=Label(13,UIFontWeightSemibold);_viewerCount.textColor=UIColor.whiteColor;_viewerCount.textAlignment=NSTextAlignmentCenter;
    _viewerCount.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.38];_viewerCount.layer.cornerRadius=14;_viewerCount.clipsToBounds=YES;
    _closeButton=Symbol(@"xmark",self,@selector(close));_closeButton.tintColor=UIColor.whiteColor;_closeButton.accessibilityLabel=@"关闭直播间";
    _chatFallback=[UIButton buttonWithType:UIButtonTypeSystem];
    [_chatFallback setTitle:@"正在连接公屏…" forState:UIControlStateNormal];
    _chatFallback.tintColor=UIColor.whiteColor;
    [_chatFallback addTarget:self action:@selector(openOfficialChat) forControlEvents:UIControlEventTouchUpInside];
    UIControl *retry=[UIControl new];retry.translatesAutoresizingMaskIntoConstraints=NO;
    [retry addTarget:self action:@selector(retry) forControlEvents:UIControlEventTouchUpInside];
    _status.userInteractionEnabled=YES;[_status addSubview:retry];
    [NSLayoutConstraint activateConstraints:@[
        [retry.leadingAnchor constraintEqualToAnchor:_status.leadingAnchor],[retry.trailingAnchor constraintEqualToAnchor:_status.trailingAnchor],
        [retry.topAnchor constraintEqualToAnchor:_status.topAnchor],[retry.bottomAnchor constraintEqualToAnchor:_status.bottomAnchor]
    ]];
    for(UIView *view in @[_caption,_status,_spinner,_hostAvatar,_hostName,_viewerCount,_closeButton,_chatFallback])[self.view addSubview:view];
    [self updateViewerCount:self.room];
    [self connectChat];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameInactive) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playbackEnded:) name:DGVideoDidPlayToEnd object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds;
    const CGFloat width=CGRectGetWidth(bounds),height=CGRectGetHeight(bounds);
    const CGFloat top=self.view.safeAreaInsets.top,left=self.view.safeAreaInsets.left,right=self.view.safeAreaInsets.right;
    CGSize size=_player.presentationSize;
    BOOL landscape=size.width>=size.height;
    CGFloat videoY=top+61;
    CGFloat landscapeHeight=MIN(height*.44,width*(size.width>0?size.height/size.width:9./16.));
    CGRect video=landscape?CGRectMake(0,videoY,width,MAX(0,landscapeHeight)):bounds;
    _poster.frame=video;_video.frame=video;
    CGFloat middle=CGRectGetMidY(video);
    _spinner.center=CGPointMake(width/2,middle-24);
    _status.frame=CGRectMake(24,middle,MAX(0,width-48),52);
    _closeButton.frame=CGRectMake(width-right-46,top+4,38,38);
    _viewerCount.frame=CGRectMake(width-right-122,top+8,70,30);
    _hostAvatar.frame=CGRectMake(left+12,top+4,34,34);
    _hostName.frame=CGRectMake(left+53,top+3,MAX(0,width-left-right-181),21);
    _caption.frame=CGRectMake(left+53,top+24,MAX(0,width-left-right-181),17);
    _caption.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    _caption.numberOfLines=1;_caption.backgroundColor=UIColor.clearColor;
    CGFloat bottom=MIN(height-self.view.safeAreaInsets.bottom,CGRectGetMinY(self.view.keyboardLayoutGuide.layoutFrame));
    CGFloat chatTop=MAX(top+58,landscape?CGRectGetMaxY(video)+10:height*.55);
    if(bottom<chatTop+110)chatTop=MAX(top+48,bottom-160);
    _chatWeb.frame=CGRectMake(0,chatTop,width,MAX(0,bottom-chatTop));
    _chatFallback.frame=CGRectMake(left+15,MAX(chatTop,bottom-48),MAX(0,width-left-right-30),42);
}
- (UIStatusBarStyle)preferredStatusBarStyle{return UIStatusBarStyleLightContent;}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];_navWasHidden=self.navigationController.navigationBarHidden;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];_visible=YES;[self retry];}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];_visible=NO;[self stop];
    [self.navigationController setNavigationBarHidden:_navWasHidden animated:animated];
}
- (void)becameInactive {[self stop];}
- (void)becameActive {if(_visible)[self retry];}
- (void)playbackEnded:(NSNotification *)note {
    if(note.object!=_player||!_visible)return;
    _poster.hidden=NO;_status.hidden=NO;_status.text=@"正在重新连接直播…";[_spinner startAnimating];
    [self tryNextStream];
}
- (void)close {
    if(self.navigationController.viewControllers.firstObject!=self)[self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)updateViewerCount:(NSDictionary *)room {
    NSString *value=Text(String(room[@"onlineText"]));
    if(!value.length&&Number(room[@"online"])>0)value=Text(douglass::compact(Number(room[@"online"])));
    _viewerCount.text=value.length?value:@"—";
    _viewerCount.accessibilityLabel=value.length?[@"观看人数 " stringByAppendingString:value]:@"暂无观看人数";
}
- (void)connectChat {
    NSURL *url=RoomURL(self.room);
    if(!url){[_chatFallback setTitle:@"直播间暂未提供公屏入口" forState:UIControlStateNormal];_chatFallback.enabled=NO;return;}
    WKWebViewConfiguration *config=[WKWebViewConfiguration new];DGSessionConfigure(config);
    config.allowsInlineMediaPlayback=YES;config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeAll;
    NSString *source=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"live-chat" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    if(!source.length){[self chatUnavailable];return;}
    WKContentWorld *world=[WKContentWorld worldWithName:@"DouLiteLiveChat"];
    [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES inContentWorld:world]];
    DGLiveChatHandler *handler=[DGLiveChatHandler new];
    __weak DGLiveRoomPage *weak=self;
    handler.ready=^{
        DGLiveRoomPage *page=weak;if(!page)return;
        page->_chatReady=YES;page->_chatWeb.alpha=1;page->_chatWeb.userInteractionEnabled=YES;page->_chatFallback.hidden=YES;
    };
    [config.userContentController addScriptMessageHandler:handler contentWorld:world name:@"liveChatReady"];
    _chatWeb=[[WKWebView alloc]initWithFrame:CGRectZero configuration:config];
    _chatWeb.customUserAgent=DGUserAgent();_chatWeb.navigationDelegate=self;
    _chatWeb.opaque=NO;_chatWeb.backgroundColor=UIColor.clearColor;_chatWeb.underPageBackgroundColor=UIColor.clearColor;
    _chatWeb.scrollView.backgroundColor=UIColor.clearColor;_chatWeb.scrollView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _chatWeb.alpha=.01;_chatWeb.userInteractionEnabled=NO;
    [self.view insertSubview:_chatWeb belowSubview:_chatFallback];
    DGSessionPrepare(_chatWeb,NO,^{[weak loadOfficialChat:url];});
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DGLiveRoomPage *page=weak;if(page&&!page->_chatReady)[page chatUnavailable];
    });
}
- (void)loadOfficialChat:(NSURL *)url {
    [_chatWeb loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadRevalidatingCacheData timeoutInterval:12]];
}
- (void)chatUnavailable {
    _chatReady=NO;_chatWeb.alpha=.01;_chatWeb.userInteractionEnabled=NO;_chatFallback.hidden=NO;
    [_chatFallback setTitle:@"公屏暂不可用 · 打开官方直播间" forState:UIControlStateNormal];
}
- (void)openOfficialChat {
    NSURL *url=RoomURL(self.room);
    if(url)[UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {if(error.code!=NSURLErrorCancelled)[self chatUnavailable];}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web {[self chatUnavailable];}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    NSURL *url=action.request.URL;
    if(action.targetFrame.mainFrame&&(![url.host.lowercaseString isEqualToString:LiveHost]||![url.scheme isEqualToString:@"https"])){
        decision(WKNavigationActionPolicyCancel);[self chatUnavailable];return;
    }
    decision(WKNavigationActionPolicyAllow);
}
- (void)stop {
    ++_revision;
    [_monitor invalidate];_monitor=nil;
    _video.player=nil;
    [_player close];_player=nil;
}
- (void)dealloc {
    [_monitor invalidate];[_player close];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)retry {
    [self stop];
    _refreshed=NO;
    [self beginRoom:self.room];
}
- (void)beginRoom:(NSDictionary *)room {
    NSMutableOrderedSet *streams=[NSMutableOrderedSet orderedSet];
    for(NSString *key in @[@"play",@"alternate"]){
        NSString *url=MediaURL(room[key]);
        if(url.length)[streams addObject:url];
    }
    _streams=streams.array;_streamIndex=0;
    _poster.hidden=NO;
    [_spinner startAnimating];_status.hidden=NO;_status.text=@"正在连接直播…";
    [self tryNextStream];
}
- (void)tryNextStream {
    [_monitor invalidate];_monitor=nil;
    _video.player=nil;[_player close];_player=nil;
    if(_streamIndex>=_streams.count){
        if(_refreshed||!RoomURL(self.room)){[self failed:nil];return;}
        _refreshed=YES;
        const NSUInteger revision=_revision;
        __weak DGLiveRoomPage *weak=self;
        DGResolveLiveRoom(self.room,^(NSDictionary *room,NSString *error){
            DGLiveRoomPage *page=weak;
            if(!page||page->_revision!=revision||!page->_visible)return;
            if(!room){[page failed:error];return;}
            page.room=room;[page updateViewerCount:room];[page beginRoom:room];
        });
        return;
    }
    NSString *source=_streams[_streamIndex++];
    DGConfigureVideoAudioSession();
    _player=[[DGVideoPlayer alloc]initWithAsset:Asset(source)];
    _video.player=_player;
    __weak DGLiveRoomPage *layoutOwner=self;
    _video.presentationSizeChanged=^{[layoutOwner.view setNeedsLayout];};
    _attemptAt=CACurrentMediaTime();
    [_player playImmediatelyAtRate:1];
    __weak DGLiveRoomPage *weak=self;
    _monitor=[NSTimer scheduledTimerWithTimeInterval:.3 repeats:YES block:^(NSTimer *timer){[weak checkPlayback];}];
}
- (void)checkPlayback {
    if(_video.readyForDisplay){
        [_spinner stopAnimating];_status.hidden=YES;_poster.hidden=YES;
    }
    if(_player.status==AVPlayerItemStatusFailed||(!_video.readyForDisplay&&CACurrentMediaTime()-_attemptAt>=7)){
        _poster.hidden=NO;_status.hidden=NO;_status.text=@"正在重新连接直播…";[_spinner startAnimating];
        [self tryNextStream];
    }
}
- (void)failed:(NSString *)message {
    [_spinner stopAnimating];_status.hidden=NO;
    _status.text=[NSString stringWithFormat:@"%@\n轻点重试",message?:@"暂时无法播放直播"];
}
@end

UIViewController *DGMakeLiveRoom(NSDictionary *room) {
    if(!RoomURL(room)&&!MediaURL(room[@"play"]).length)return nil;
    DGLiveRoomPage *page=[DGLiveRoomPage new];page.room=room;return page;
}
BOOL DGIsLiveRoomPage(UIViewController *page) {return [page isKindOfClass:DGLiveRoomPage.class];}

@interface DGLiveCard : UICollectionViewCell
- (void)showRoom:(NSDictionary *)room;
@end
@implementation DGLiveCard {
    DGImage *_cover,*_avatar;
    UILabel *_title,*_name,*_online,*_badge;
    CAGradientLayer *_shade;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])){
        self.contentView.backgroundColor=DGSurfaceColor(YES,1);
        self.contentView.layer.cornerRadius=12;self.contentView.clipsToBounds=YES;
        _cover=[DGImage new];_cover.maximumPixelSize=520;_cover.clipsToBounds=YES;_cover.contentMode=UIViewContentModeScaleAspectFill;
        _cover.backgroundColor=UIColor.secondarySystemFillColor;
        _avatar=[DGImage new];_avatar.maximumPixelSize=96;_avatar.layer.cornerRadius=15;_avatar.clipsToBounds=YES;
        _avatar.contentMode=UIViewContentModeScaleAspectFill;
        _title=Label(14,UIFontWeightSemibold);_name=Label(12,UIFontWeightMedium);_name.textColor=UIColor.secondaryLabelColor;
        _online=Label(12,UIFontWeightSemibold);_online.textColor=UIColor.whiteColor;_online.textAlignment=NSTextAlignmentRight;
        _shade=[CAGradientLayer layer];_shade.colors=@[(id)UIColor.clearColor.CGColor,(id)[UIColor.blackColor colorWithAlphaComponent:.65].CGColor];
        [_cover.layer addSublayer:_shade];
        _badge=Label(10,UIFontWeightSemibold);_badge.text=@"直播中";_badge.textColor=UIColor.whiteColor;_badge.textAlignment=NSTextAlignmentCenter;
        _badge.backgroundColor=UIColor.systemPinkColor;_badge.layer.cornerRadius=5;_badge.clipsToBounds=YES;
        for(UIView *view in @[_cover,_avatar,_title,_name,_online,_badge])[self.contentView addSubview:view];
        self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitButton;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width=CGRectGetWidth(self.contentView.bounds),coverHeight=CGRectGetHeight(self.contentView.bounds)-49;
    _cover.frame=CGRectMake(0,0,width,coverHeight);
    _shade.frame=CGRectMake(0,MAX(0,coverHeight-36),width,MIN(36,coverHeight));
    _avatar.frame=CGRectMake(8,coverHeight+9,30,30);
    _title.frame=CGRectMake(45,coverHeight+6,MAX(0,width-51),19);
    _name.frame=CGRectMake(45,coverHeight+25,MAX(0,width-51),16);
    _online.frame=CGRectMake(8,coverHeight-25,MAX(0,width-16),19);
    _badge.frame=CGRectMake(8,8,44,19);
}
- (void)showRoom:(NSDictionary *)room {
    [_cover remote:Text(String(room[@"cover"]))];
    [_avatar remote:Text(String(room[@"avatar"]))];
    _title.text=Text(String(room[@"caption"]));_name.text=Text(String(room[@"author"]));
    long long online=Number(room[@"online"]);
    _online.text=online>0?[@"♨ " stringByAppendingString:Text(douglass::compact(online))]:@"";
    self.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，直播中",_title.text,_name.text];
}
@end

@interface DGLiveDirectory : UIViewController <UICollectionViewDataSource,UICollectionViewDelegateFlowLayout,UISearchBarDelegate>
@property(nonatomic,strong) DGBridge *bridge;
@property(nonatomic,copy) void (^openRoom)(NSDictionary *,UIView *);
@end
@implementation DGLiveDirectory {
    UICollectionView *_grid;
    UISearchBar *_search;
    UILabel *_status;
    UIButton *_categoryButton;
    UIScrollView *_followingStrip;
    NSArray *_followedRooms;
    NSMutableOrderedSet *_followedPeople;
    NSMutableArray *_featured,*_results;
    NSArray *_categoryPages;
    NSString *_keyword,*_cursor,*_categoryKey;
    NSUInteger _queryRevision,_categoryRevision,_categoryPage;
    BOOL _searchLoading,_featuredLoading,_more;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=DGPageBackground();
    UICollectionViewFlowLayout *layout=[UICollectionViewFlowLayout new];
    layout.minimumLineSpacing=12;layout.minimumInteritemSpacing=12;layout.sectionInset=UIEdgeInsetsMake(6,12,16,12);
    _grid=[[UICollectionView alloc]initWithFrame:CGRectZero collectionViewLayout:layout];_grid.backgroundColor=UIColor.clearColor;
    _grid.dataSource=self;_grid.delegate=self;_grid.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
    _grid.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    [_grid registerClass:DGLiveCard.class forCellWithReuseIdentifier:@"room"];
    UIRefreshControl *refresh=[UIRefreshControl new];[refresh addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];_grid.refreshControl=refresh;
    [self.view addSubview:_grid];
    _search=[UISearchBar new];_search.placeholder=@"搜索直播间或主播";_search.delegate=self;_search.searchBarStyle=UISearchBarStyleMinimal;
    [self.view addSubview:_search];
    _categoryButton=[UIButton buttonWithType:UIButtonTypeSystem];
    [_categoryButton setTitle:@"推荐 ▾" forState:UIControlStateNormal];
    _categoryButton.showsMenuAsPrimaryAction=YES;_categoryButton.accessibilityLabel=@"直播分类";
    [self.view addSubview:_categoryButton];
    _followingStrip=[UIScrollView new];_followingStrip.showsHorizontalScrollIndicator=NO;_followingStrip.hidden=YES;
    [self.view addSubview:_followingStrip];
    _status=Label(14,UIFontWeightMedium);_status.numberOfLines=2;_status.textAlignment=NSTextAlignmentCenter;_status.textColor=UIColor.secondaryLabelColor;
    _grid.backgroundView=_status;
    _featured=[DGCachedLiveRooms() mutableCopy];_results=[NSMutableArray array];_keyword=@"";_categoryKey=@"";
    _followedPeople=[NSMutableOrderedSet orderedSet];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(loadFollowedRooms) name:@"DGAccountChanged" object:nil];
    [self loadFollowedRooms];
    [self copyFeatured:NO];
    [self loadCategories];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    const CGRect b=self.view.bounds;
    const CGFloat top=CGRectGetMinY(self.view.safeAreaLayoutGuide.layoutFrame);
    _search.frame=CGRectMake(6,top,MAX(0,b.size.width-101),50);
    _categoryButton.frame=CGRectMake(MAX(6,b.size.width-95),top+4,86,42);
    _followingStrip.frame=CGRectMake(0,top+50,b.size.width,_followingStrip.hidden?0:91);
    CGFloat gridTop=CGRectGetMaxY(_followingStrip.frame);
    _grid.frame=CGRectMake(0,gridTop,b.size.width,MAX(0,b.size.height-gridTop));
    _grid.contentInset=UIEdgeInsetsMake(0,0,self.view.safeAreaInsets.bottom,0);
}
- (NSArray *)rooms {return _keyword.length?_results:_featured;}
- (void)update:(NSString *)message {
    _status.text=[self rooms].count?@"":message;
    [_grid reloadData];
}
- (void)refresh {
    if(_keyword.length)[self startSearch];
    else {
        [self loadFollowedRooms];
        if(_categoryKey.length)[self selectCategory:_categoryKey title:_categoryButton.currentTitle];else [self copyFeatured:YES];
    }
}
- (void)loadCategories {
    if(LiveCategories.count){[self updateCategories];return;}
    __weak DGLiveDirectory *weak=self;
    ReadLiveListing(@"categorynew/4_103",^(NSDictionary *result,NSString *error){[weak updateCategories];});
}
- (__kindof UIMenuElement *)categoryMenu:(NSDictionary *)category {
    NSString *key=category[@"key"],*title=category[@"title"];
    __weak DGLiveDirectory *weak=self;
    UIAction *all=[UIAction actionWithTitle:title image:nil identifier:nil handler:^(__kindof UIAction *action){[weak selectCategory:key title:title];}];
    NSArray *children=Array(category[@"children"]);
    if(!children.count)return all;
    NSMutableArray *menu=[NSMutableArray arrayWithObject:[UIAction actionWithTitle:@"全部" image:nil identifier:nil handler:^(__kindof UIAction *action){[weak selectCategory:key title:title];}]];
    for(NSDictionary *child in children)[menu addObject:[self categoryMenu:child]];
    return [UIMenu menuWithTitle:title children:menu];
}
- (void)updateCategories {
    __weak DGLiveDirectory *weak=self;
    NSMutableArray *menu=[NSMutableArray arrayWithObject:[UIAction actionWithTitle:@"推荐" image:nil identifier:nil handler:^(__kindof UIAction *action){[weak selectCategory:@"" title:@"推荐"];}]];
    for(NSDictionary *category in LiveCategories)[menu addObject:[self categoryMenu:category]];
    _categoryButton.menu=[UIMenu menuWithTitle:@"直播分类" children:menu];
    if(!_categoryKey.length&&!_categoryPages.count){
        NSMutableArray *keys=[NSMutableArray array];
        for(NSDictionary *category in LiveCategories)[keys addObject:category[@"key"]];
        _categoryPages=keys.copy;_categoryPage=0;
    }
}
- (NSArray *)nodesBelow:(NSString *)key in:(NSArray *)nodes {
    for(NSDictionary *node in nodes){
        if([node[@"key"] isEqualToString:key])return Array(node[@"children"]);
        NSArray *children=[self nodesBelow:key in:Array(node[@"children"])];
        if(children)return children;
    }
    return nil;
}
- (void)selectCategory:(NSString *)key title:(NSString *)title {
    _categoryKey=key;_search.text=@"";_keyword=@"";++_queryRevision;_searchLoading=NO;
    ++_categoryRevision;_featuredLoading=NO;
    _categoryPage=0;_categoryPages=nil;
    [_featured removeAllObjects];
    NSString *label=[title componentsSeparatedByString:@" ▾"].firstObject;
    [_categoryButton setTitle:[label stringByAppendingString:@" ▾"] forState:UIControlStateNormal];
    [_grid setContentOffset:CGPointZero animated:NO];
    [self update:@"正在读取直播…"];
    if(!key.length){[self updateCategories];[self copyFeatured:YES];return;}
    NSMutableArray *pages=[NSMutableArray arrayWithObject:key];
    for(NSDictionary *child in [self nodesBelow:key in:LiveCategories])[pages addObject:child[@"key"]];
    _categoryPages=pages;
    [self loadNextDirectoryPage];
}
- (void)addDirectoryRooms:(NSArray *)rooms {
    NSMutableSet *present=[NSMutableSet set];
    for(NSDictionary *room in _featured)[present addObject:room[@"id"]];
    for(NSDictionary *room in rooms){
        if(!room[@"id"]||[present containsObject:room[@"id"]])continue;
        [present addObject:room[@"id"]];[_featured addObject:room];
    }
}
- (void)loadNextDirectoryPage {
    if(_featuredLoading||_keyword.length||_categoryPage>=_categoryPages.count)return;
    _featuredLoading=YES;
    const NSUInteger revision=_categoryRevision;
    NSString *key=_categoryPages[_categoryPage++];
    __weak DGLiveDirectory *weak=self;
    ReadLiveListing([@"categorynew/" stringByAppendingString:key],^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;
        if(!page||revision!=page->_categoryRevision)return;
        page->_featuredLoading=NO;
        const NSUInteger previous=page->_featured.count;
        if(!error)[page addDirectoryRooms:Array(result[@"items"])];
        [page refreshFollowedStrip];
        [page->_grid.refreshControl endRefreshing];
        if(!page->_keyword.length){
            [page update:error?:@"这一分类暂时没有可观看的直播"];
            if(!error&&page->_featured.count==previous)[page loadNextDirectoryPage];
        }
    });
}
- (void)copyFeatured:(BOOL)force {
    if(_featuredLoading)return;
    _featuredLoading=YES;
    const NSUInteger revision=_categoryRevision;
    if(!_keyword.length&&!_featured.count)[self update:@"正在读取直播…"];
    __weak DGLiveDirectory *weak=self;
    DGReadLiveRooms(force,^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;if(!page||revision!=page->_categoryRevision)return;
        page->_featuredLoading=NO;
        if(!error){[page->_featured setArray:Array(result[@"items"])];page->_categoryPage=0;}
        [page refreshFollowedStrip];
        if(!page->_keyword.length){[page->_grid.refreshControl endRefreshing];[page update:error?:@"暂时没有直播"];}
    });
}
- (void)loadFollowedRooms {
    [_followedPeople removeAllObjects];[self refreshFollowedStrip];
    if(!DGSessionMayBeSignedIn())return;
    __weak DGLiveDirectory *weak=self;
    [self.bridge request:@"profile" parameters:@{} completion:^(NSDictionary *profile,NSString *error){
        if(!error&&[profile[@"loggedIn"] boolValue])[weak readFollowing:profile cursor:@"0" remaining:4];
    }];
}
- (void)readFollowing:(NSDictionary *)profile cursor:(NSString *)cursor remaining:(NSUInteger)remaining {
    __weak DGLiveDirectory *weak=self;
    NSString *scope=DGCurrentFeedScope();
    [self.bridge request:@"following" parameters:@{@"sec":profile[@"sec"]?:@"",@"uid":profile[@"uid"]?:@"",@"cursor":cursor,@"_backgroundSearch":@YES}
              completion:^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;if(!page||error||![scope isEqualToString:DGCurrentFeedScope()])return;
        for(NSDictionary *room in Array(result[@"liveRooms"]))DGRememberLiveRoom(room);
        for(NSDictionary *person in Array(result[@"items"]))
            [page->_followedPeople addObject:@[Text(String(person[@"sec"])),Text(String(person[@"uid"]))]];
        [page refreshFollowedStrip];
        NSString *next=Text(String(result[@"cursor"]));
        if(remaining>1&&next.length&&![next isEqualToString:cursor]&&[result[@"more"] boolValue])
            [page readFollowing:profile cursor:next remaining:remaining-1];
    }];
}
- (void)refreshFollowedStrip {
    NSMutableArray *rooms=[NSMutableArray array];
    for(NSArray *ids in _followedPeople){
        NSDictionary *room=DGLiveRoomForAuthor(ids[0],ids[1]);
        if(room)[rooms addObject:room];
        if(rooms.count>=25)break;
    }
    if([_followedRooms isEqual:rooms])return;
    _followedRooms=rooms.copy;
    for(UIView *view in _followingStrip.subviews.copy)[view removeFromSuperview];
    for(NSUInteger index=0;index<rooms.count;++index){
        NSDictionary *room=rooms[index];
        UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];button.tag=index;
        button.frame=CGRectMake(10+index*75,1,68,86);
        button.accessibilityLabel=[NSString stringWithFormat:@"%@，直播中",room[@"author"]];
        DGImage *avatar=[DGImage new];avatar.frame=CGRectMake(8,4,52,52);avatar.layer.cornerRadius=26;
        avatar.layer.borderWidth=2;avatar.layer.borderColor=UIColor.systemPinkColor.CGColor;avatar.clipsToBounds=YES;
        avatar.contentMode=UIViewContentModeScaleAspectFill;avatar.userInteractionEnabled=NO;
        [avatar remote:Text(String(room[@"avatar"]))];[button addSubview:avatar];
        UILabel *badge=Label(9,UIFontWeightBold);badge.text=@"直播中";badge.textColor=UIColor.whiteColor;badge.textAlignment=NSTextAlignmentCenter;
        badge.backgroundColor=UIColor.systemPinkColor;badge.layer.cornerRadius=4;badge.clipsToBounds=YES;badge.frame=CGRectMake(14,45,40,16);[button addSubview:badge];
        UILabel *name=Label(12,UIFontWeightMedium);name.text=Text(String(room[@"author"]));name.textAlignment=NSTextAlignmentCenter;
        name.frame=CGRectMake(0,65,68,18);[button addSubview:name];
        [button addTarget:self action:@selector(openFollowed:) forControlEvents:UIControlEventTouchUpInside];[_followingStrip addSubview:button];
    }
    _followingStrip.hidden=!rooms.count;
    _followingStrip.contentSize=CGSizeMake(20+rooms.count*75,90);
    [self.view setNeedsLayout];
}
- (void)openFollowed:(UIButton *)button {
    if(self.openRoom&&button.tag<(NSInteger)_followedRooms.count)self.openRoom(_followedRooms[button.tag],button);
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text {
    if([text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)return;
    ++_queryRevision;_keyword=@"";_searchLoading=NO;
    [_grid.refreshControl endRefreshing];[self update:@"暂时没有直播"];
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {[searchBar resignFirstResponder];[self startSearch];}
- (void)startSearch {
    NSString *word=[_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!word.length)return;
    ++_queryRevision;
    _keyword=word;_cursor=@"0";_more=YES;_searchLoading=NO;[_results removeAllObjects];
    [_grid setContentOffset:CGPointZero animated:NO];
    [self update:@"正在搜索直播…"];[self loadSearchPage];
}
- (void)loadSearchPage {
    if(_searchLoading||!_more||!_keyword.length)return;
    _searchLoading=YES;
    const NSUInteger revision=_queryRevision;
    __weak DGLiveDirectory *weak=self;
    [self.bridge request:@"searchLive" parameters:@{@"kw":_keyword,@"cursor":_cursor,@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;if(!page||revision!=page->_queryRevision)return;
        page->_searchLoading=NO;[page->_grid.refreshControl endRefreshing];
        if(error){page->_more=NO;[page update:error];return;}
        NSMutableSet *seen=[NSMutableSet set];
        for(NSDictionary *room in page->_results)[seen addObject:room[@"id"]];
        NSUInteger previous=page->_results.count;
        for(NSDictionary *room in Array(result[@"items"])){
            if(!room[@"id"]||[seen containsObject:room[@"id"]])continue;
            [seen addObject:room[@"id"]];[page->_results addObject:room];DGRememberLiveRoom(room);
        }
        NSString *next=Text(String(result[@"cursor"]));
        page->_more=page->_results.count>previous&&next.length&&![next isEqualToString:page->_cursor]&&[result[@"more"] boolValue];
        page->_cursor=next;
        [page update:@"没有找到相关直播间或正在直播的主播"];
    }];
}
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {return [self rooms].count;}
- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    DGLiveCard *cell=[view dequeueReusableCellWithReuseIdentifier:@"room" forIndexPath:path];
    [cell showRoom:[self rooms][path.item]];return cell;
}
- (CGSize)collectionView:(UICollectionView *)view layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    CGFloat width=MAX(1,floor((CGRectGetWidth(view.bounds)-36)/2));
    return CGSizeMake(width,ceil(width*.56)+49);
}
- (void)collectionView:(UICollectionView *)view willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)path {
    if(_keyword.length&&path.item+4>=(NSInteger)_results.count)[self loadSearchPage];
    if(!_keyword.length&&path.item+4>=(NSInteger)_featured.count){
        __weak DGLiveDirectory *weak=self;
        dispatch_async(dispatch_get_main_queue(),^{[weak loadNextDirectoryPage];});
    }
}
- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    NSArray *rooms=[self rooms];
    if(self.openRoom&&path.item<(NSInteger)rooms.count){
        [_search resignFirstResponder];
        self.openRoom(rooms[path.item],[view cellForItemAtIndexPath:path]);
    }
}
@end

UIViewController *DGMakeLiveDirectory(DGBridge *bridge,void (^openRoom)(NSDictionary *,UIView *)) {
    DGLiveDirectory *page=[DGLiveDirectory new];page.bridge=bridge;page.openRoom=openRoom;return page;
}
