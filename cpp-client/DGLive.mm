#import "DGLive.h"
#import "DGDiagnostics.h"
#import "DGVideoPlayer.h"
#import "DGAnimation.h"
#import "DGFeedCache.h"
#include <string_view>

NSNotificationName const DGLiveRoomsChanged=@"DGLiveRoomsChanged";
NSNotificationName const DGLiveTestRequested=@"DGLiveTestRequested";
NSNotificationName const DGFollowedLiveTestRequested=@"DGFollowedLiveTestRequested";

namespace {
NSString *const LiveHost=@"live.douyin.com";
NSString *const LiveIndex=@"https://live.douyin.com/hot_live";
NSArray<NSDictionary *> *FeaturedRooms;
NSArray<NSDictionary *> *LiveCategories;
NSArray<NSArray<NSString *> *> *FollowedAuthors;
NSString *FollowedScope;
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
UIColor *LiveActionColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){
        return traits.userInterfaceStyle==UIUserInterfaceStyleDark?[UIColor colorWithRed:.55 green:.79 blue:.96 alpha:1]:
            [UIColor colorWithRed:.15 green:.38 blue:.53 alpha:1];
    }];
}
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
    NSDictionary *viewers=Dictionary(room[@"room_view_stats"]),*stats=Dictionary(room[@"stats"]);
    const BOOL showCount=![viewers[@"is_hidden"] boolValue];
    NSString *online=showCount?Text(String(viewers[@"display_short"])):@"";
    if(showCount&&!online.length)online=Text(String(room[@"user_count_str"]?:stats[@"user_count_str"]));
    return @{@"id":[@"live_" stringByAppendingString:identifier],@"roomURL":[@"https://live.douyin.com/" stringByAppendingString:webID],
        @"isLive":@YES,@"online":@(showCount?Number(viewers[@"display_value"]):0),@"onlineText":online,
        @"play":play,@"alternate":[backup isEqualToString:play]?@"":backup,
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
@property(nonatomic,copy) void (^message)(NSDictionary *);
@end
@implementation DGLiveChatHandler
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if(message.frameInfo.mainFrame&&[message.frameInfo.securityOrigin.protocol isEqualToString:@"https"]&&
       [message.frameInfo.securityOrigin.host isEqualToString:LiveHost]&&self.message)
        self.message(Dictionary(message.body));
}
@end

@interface DGLiveRoomPage : UIViewController <WKNavigationDelegate,DGInPageBack,UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,copy) NSDictionary *room;
@property(nonatomic,strong) DGBridge *bridge;
@end
@implementation DGLiveRoomPage {
    DGVideoPlayer *_player;
    DGVideoLayer *_video;
    DGImage *_poster;
    DGImage *_hostAvatar;
    UILabel *_caption,*_status,*_viewerCount,*_hostName,*_platform;
    UIView *_videoSurface,*_headerLine,*_tabsLine,*_tabUnderline,*_videoChrome,*_danmakuOverlay;
    CAGradientLayer *_controlsGradient;
    UIButton *_closeButton,*_chatFallback,*_followButton,*_actionsButton;
    UIButton *_pauseButton,*_fullscreenButton,*_danmakuButton,*_danmakuOptions;
    NSArray<UIButton *> *_tabs;
    UIStackView *_tools,*_following;
    UIScrollView *_followingScroll;
    NSArray<NSDictionary *> *_followingPanelRooms;
    UITableView *_chatList;
    UILabel *_chatState;
    NSMutableArray<NSDictionary *> *_chatRows;
    CFTimeInterval _lastDanmakuAt;
    NSUInteger _danmakuLane;
    UIView *_chatHost;
    WKWebView *_chatWeb;
    NSUInteger _chatRevision;
    BOOL _chatNeedsLogin,_chatTimedOut,_chatReceivedRows;
    UIActivityIndicatorView *_spinner;
    NSTimer *_monitor,*_viewerTimer;
    NSArray<NSString *> *_streams;
    NSUInteger _streamIndex,_revision,_followRevision;
    CFTimeInterval _attemptAt;
    NSInteger _selectedPanel;
    BOOL _visible,_refreshed,_chatReady,_chatComposer,_navWasHidden,_followingHost,_followBusy,_muted,_fitFill,_keyboardVisible;
    BOOL _paused,_fullscreen,_showDanmaku,_returnedFromLandscape;
    UIInterfaceOrientation _roomOrientation;
    CGFloat _danmakuSize;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DGStyleSurface(self.view,NO,1);
    self.title=Text(String(self.room[@"caption"]));
    if(!self.title.length)self.title=@"直播间";
    _videoSurface=[UIView new];_videoSurface.backgroundColor=UIColor.blackColor;_videoSurface.clipsToBounds=YES;
    [self.view addSubview:_videoSurface];
    _poster=[DGImage new];_poster.clipsToBounds=YES;_poster.contentMode=UIViewContentModeScaleAspectFit;
    [_poster remote:Text(String(self.room[@"cover"]))];[_videoSurface addSubview:_poster];
    _video=[DGVideoLayer layer];_video.videoGravity=AVLayerVideoGravityResizeAspect;
    [_videoSurface.layer insertSublayer:_video above:_poster.layer];
    _danmakuOverlay=[UIView new];_danmakuOverlay.userInteractionEnabled=NO;_danmakuOverlay.clipsToBounds=YES;
    [_videoSurface addSubview:_danmakuOverlay];
    _showDanmaku=YES;_danmakuSize=17;
    _videoChrome=[UIView new];
    _controlsGradient=[CAGradientLayer layer];
    _controlsGradient.colors=@[(id)UIColor.clearColor.CGColor,(id)[UIColor colorWithWhite:0 alpha:.62].CGColor];
    [_videoChrome.layer addSublayer:_controlsGradient];
    _danmakuButton=Symbol(@"text.bubble",self,@selector(toggleDanmaku));
    _danmakuOptions=[UIButton buttonWithType:UIButtonTypeSystem];
    [_danmakuOptions setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
    _danmakuOptions.showsMenuAsPrimaryAction=YES;_danmakuOptions.accessibilityLabel=@"弹幕设置";
    _pauseButton=Symbol(@"pause.fill",self,@selector(togglePause));
    _fullscreenButton=Symbol(@"arrow.up.left.and.arrow.down.right",self,@selector(toggleFullscreen));
    for(UIButton *button in @[_danmakuButton,_danmakuOptions,_pauseButton,_fullscreenButton]){
        button.tintColor=UIColor.whiteColor;[_videoChrome addSubview:button];
    }
    [_videoSurface addSubview:_videoChrome];
    [self configurePlaybackControls];
    _caption=Label(17,UIFontWeightSemibold);_caption.text=self.title;_caption.textAlignment=NSTextAlignmentCenter;
    _caption.lineBreakMode=NSLineBreakByTruncatingTail;
    _status=Label(14,UIFontWeightMedium);_status.textColor=UIColor.whiteColor;_status.textAlignment=NSTextAlignmentCenter;_status.numberOfLines=2;
    _status.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.58];_status.layer.cornerRadius=10;_status.clipsToBounds=YES;
    _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.hidesWhenStopped=YES;_spinner.color=UIColor.whiteColor;
    [_videoSurface addSubview:_status];[_videoSurface addSubview:_spinner];
    _hostAvatar=[DGImage new];_hostAvatar.contentMode=UIViewContentModeScaleAspectFill;_hostAvatar.layer.cornerRadius=23;_hostAvatar.clipsToBounds=YES;
    [_hostAvatar remote:Text(String(self.room[@"avatar"]))];
    _hostName=Label(16,UIFontWeightSemibold);_hostName.text=Text(String(self.room[@"author"]));
    _platform=Label(12,UIFontWeightMedium);_platform.text=@"抖音直播";_platform.textColor=UIColor.secondaryLabelColor;
    _viewerCount=Label(13,UIFontWeightSemibold);_viewerCount.textAlignment=NSTextAlignmentRight;
    _viewerCount.adjustsFontSizeToFitWidth=YES;_viewerCount.minimumScaleFactor=.78;
    _closeButton=Symbol(@"chevron.left",self,@selector(close));_closeButton.tintColor=UIColor.labelColor;_closeButton.accessibilityLabel=@"返回";
    _actionsButton=[UIButton buttonWithType:UIButtonTypeSystem];[_actionsButton setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
    _actionsButton.tintColor=UIColor.labelColor;_actionsButton.accessibilityLabel=@"更多直播操作";_actionsButton.showsMenuAsPrimaryAction=YES;
    _followButton=[UIButton buttonWithType:UIButtonTypeSystem];
    [_followButton addTarget:self action:@selector(toggleFollow) forControlEvents:UIControlEventTouchUpInside];
    _followButton.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];_followButton.layer.cornerRadius=12;
    _headerLine=[UIView new];_headerLine.backgroundColor=UIColor.separatorColor;
    _tabsLine=[UIView new];_tabsLine.backgroundColor=UIColor.separatorColor;
    _tabUnderline=[UIView new];_tabUnderline.backgroundColor=LiveActionColor();
    NSMutableArray *tabs=[NSMutableArray array];
    for(NSString *title in @[@"聊天",@"关注",@"设置"]){
        UIButton *tab=[UIButton buttonWithType:UIButtonTypeSystem];tab.tag=tabs.count;
        [tab setTitle:title forState:UIControlStateNormal];tab.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        [tab addTarget:self action:@selector(showPanel:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:tab];[tabs addObject:tab];
    }
    _tabs=tabs.copy;
    _chatRows=[NSMutableArray array];
    _chatList=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStylePlain];_chatList.backgroundColor=UIColor.clearColor;
    _chatList.separatorStyle=UITableViewCellSeparatorStyleNone;_chatList.rowHeight=UITableViewAutomaticDimension;
    _chatList.estimatedRowHeight=29;_chatList.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _chatList.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;_chatList.dataSource=self;_chatList.delegate=self;
    _chatList.allowsSelection=NO;_chatList.showsVerticalScrollIndicator=NO;
    [_chatList registerClass:UITableViewCell.class forCellReuseIdentifier:@"live-message"];
    _chatState=Label(13,UIFontWeightRegular);_chatState.textAlignment=NSTextAlignmentCenter;_chatState.textColor=UIColor.secondaryLabelColor;
    _chatState.text=@"正在连接公屏…";_chatList.backgroundView=_chatState;
    _chatFallback=[UIButton buttonWithType:UIButtonTypeSystem];
    [_chatFallback setTitle:@"正在连接公屏…" forState:UIControlStateNormal];
    _chatFallback.tintColor=LiveActionColor();_chatFallback.layer.cornerRadius=19;
    _chatFallback.backgroundColor=UIColor.secondarySystemFillColor;_chatFallback.enabled=NO;
    [_chatFallback addTarget:self action:@selector(chatFallbackTapped) forControlEvents:UIControlEventTouchUpInside];
    _chatHost=[UIView new];_chatHost.clipsToBounds=YES;
    _followingScroll=[UIScrollView new];_followingScroll.alwaysBounceVertical=YES;
    _following=[[UIStackView alloc] initWithFrame:CGRectZero];_following.axis=UILayoutConstraintAxisVertical;_following.spacing=8;_following.translatesAutoresizingMaskIntoConstraints=NO;
    [_followingScroll addSubview:_following];
    [NSLayoutConstraint activateConstraints:@[
        [_following.leadingAnchor constraintEqualToAnchor:_followingScroll.contentLayoutGuide.leadingAnchor constant:14],
        [_following.trailingAnchor constraintEqualToAnchor:_followingScroll.contentLayoutGuide.trailingAnchor constant:-14],
        [_following.topAnchor constraintEqualToAnchor:_followingScroll.contentLayoutGuide.topAnchor constant:12],
        [_following.bottomAnchor constraintEqualToAnchor:_followingScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [_following.widthAnchor constraintEqualToAnchor:_followingScroll.frameLayoutGuide.widthAnchor constant:-28]
    ]];
    UIButton *refresh=[self utilityButton:@"刷新直播" icon:@"arrow.clockwise" action:@selector(retry)];
    UIButton *share=[self utilityButton:@"分享直播间" icon:@"square.and.arrow.up" action:@selector(shareRoom)];
    UIButton *mute=[self utilityButton:@"静音" icon:@"speaker.slash" action:@selector(toggleMute:)];
    UIButton *fit=[self utilityButton:@"撑满画面" icon:@"arrow.up.left.and.arrow.down.right" action:@selector(toggleFit:)];
    _tools=[[UIStackView alloc]initWithArrangedSubviews:@[refresh,share,mute,fit]];_tools.axis=UILayoutConstraintAxisVertical;
    _tools.distribution=UIStackViewDistributionFillEqually;
    UIControl *retry=[UIControl new];retry.translatesAutoresizingMaskIntoConstraints=NO;
    [retry addTarget:self action:@selector(retry) forControlEvents:UIControlEventTouchUpInside];
    _status.userInteractionEnabled=YES;[_status addSubview:retry];
    [NSLayoutConstraint activateConstraints:@[
        [retry.leadingAnchor constraintEqualToAnchor:_status.leadingAnchor],[retry.trailingAnchor constraintEqualToAnchor:_status.trailingAnchor],
        [retry.topAnchor constraintEqualToAnchor:_status.topAnchor],[retry.bottomAnchor constraintEqualToAnchor:_status.bottomAnchor]
    ]];
    for(UIView *view in @[_caption,_closeButton,_actionsButton,_hostAvatar,_hostName,_platform,_followButton,_viewerCount,_headerLine,_tabsLine,_tabUnderline,_tools,_followingScroll,_chatList,_chatHost,_chatFallback])
        [self.view addSubview:view];
    [self updateViewerCount:self.room];[self updateFollowButton];[self configureActions];[self updatePanel];
    [self connectChat];[self readFollowState];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameInactive) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playbackEnded:) name:DGVideoDidPlayToEnd object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
}
- (UIButton *)utilityButton:(NSString *)title icon:(NSString *)icon action:(SEL)action {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *style=[UIButtonConfiguration plainButtonConfiguration];
    style.title=title;style.image=[UIImage systemImageNamed:icon];style.imagePadding=11;
    style.baseForegroundColor=LiveActionColor();style.contentInsets=NSDirectionalEdgeInsetsMake(0,16,0,8);
    button.configuration=style;button.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return button;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds;
    const CGFloat width=CGRectGetWidth(bounds),height=CGRectGetHeight(bounds);
    const CGFloat top=self.view.safeAreaInsets.top,left=self.view.safeAreaInsets.left,right=self.view.safeAreaInsets.right;
    const CGFloat content=MAX(0,width-left-right);
    if(_fullscreen){
        _videoSurface.frame=bounds;
        [self layoutPlaybackSurface];
        return;
    }
    _closeButton.frame=CGRectMake(left+8,top+5,40,44);
    _actionsButton.frame=CGRectMake(width-right-48,top+5,40,44);
    _caption.frame=CGRectMake(left+55,top+5,MAX(0,content-110),44);
    const CGFloat keyboardTop=CGRectGetMinY(self.view.keyboardLayoutGuide.layoutFrame);
    const CGFloat bottom=MIN(height-self.view.safeAreaInsets.bottom,keyboardTop);
    const BOOL keyboard=keyboardTop<height-self.view.safeAreaInsets.bottom-4;
    const CGFloat stageHeight=keyboard?MAX(80,MIN(width*9./16.,bottom-top-220)):MIN(width*9./16.,height*.42);
    _videoSurface.frame=CGRectMake(0,top+52,width,stageHeight);
    [self layoutPlaybackSurface];
    const CGFloat profile=CGRectGetMaxY(_videoSurface.frame);
    _hostAvatar.frame=CGRectMake(left+12,profile+10,46,46);
    const CGFloat nameX=left+70;
    CGFloat nameWidth=MIN(MAX(0,content-238),ceil([_hostName sizeThatFits:CGSizeMake(CGFLOAT_MAX,23)].width));
    _hostName.frame=CGRectMake(nameX,profile+10,nameWidth,23);
    _followButton.frame=CGRectMake(nameX+nameWidth+8,profile+9,58,24);
    _platform.frame=CGRectMake(nameX,profile+35,MAX(0,content-160),17);
    _viewerCount.frame=CGRectMake(width-right-105,profile+19,92,27);
    _headerLine.frame=CGRectMake(0,profile+65,width,.5);
    const CGFloat tabsTop=profile+66,tabWidth=content/3;
    for(NSUInteger i=0;i<_tabs.count;++i)_tabs[i].frame=CGRectMake(left+i*tabWidth,tabsTop,tabWidth,42);
    _tabsLine.frame=CGRectMake(0,tabsTop+42,width,.5);
    _tabUnderline.frame=CGRectMake(left+_selectedPanel*tabWidth,tabsTop+41,tabWidth,2);
    const CGFloat chatTop=tabsTop+44;
    CGRect panel=CGRectMake(left,chatTop,content,MAX(0,bottom-chatTop));
    _followingScroll.frame=panel;
    const CGFloat composerY=MAX(chatTop,bottom-45);
    _chatList.frame=CGRectMake(left,chatTop,content,MAX(0,composerY-chatTop));
    _chatHost.frame=CGRectMake(left+12,composerY,MAX(0,content-24),43);
    // Keep the official chat list laid out in a full viewport behind the clipped composer.
    const CGFloat webHeight=MAX(720,height);
    _chatWeb.frame=CGRectMake(0,43-webHeight,CGRectGetWidth(_chatHost.bounds),webHeight);
    _tools.frame=CGRectMake(left,chatTop+5,content,MAX(0,MIN(184,bottom-chatTop-5)));
    _chatFallback.frame=CGRectMake(left+12,MAX(chatTop,bottom-46),MAX(0,content-24),40);
}
- (void)layoutPlaybackSurface {
    const CGRect stage=_videoSurface.bounds;
    const CGFloat width=CGRectGetWidth(stage),height=CGRectGetHeight(stage);
    _poster.frame=stage;_video.frame=stage;_danmakuOverlay.frame=stage;
    _spinner.center=CGPointMake(width/2,height/2-20);
    _status.frame=CGRectMake(24,MAX(4,height/2),MAX(0,width-48),50);
    const UIEdgeInsets safe=_fullscreen?self.view.safeAreaInsets:UIEdgeInsetsZero;
    _videoChrome.frame=CGRectMake(0,MAX(0,height-52-safe.bottom),width,52+safe.bottom);
    _controlsGradient.frame=_videoChrome.bounds;
    _danmakuButton.frame=CGRectMake(safe.left+5,7,40,40);
    _danmakuOptions.frame=CGRectMake(safe.left+48,7,40,40);
    _pauseButton.frame=CGRectMake(width/2-20,7,40,40);
    _fullscreenButton.frame=CGRectMake(width-safe.right-46,7,40,40);
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];_navWasHidden=self.navigationController.navigationBarHidden;
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];_visible=YES;[self retry];[self startViewerUpdates];[self.view setNeedsLayout];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];_visible=NO;[self stop];
    _keyboardVisible=NO;
    [_viewerTimer invalidate];_viewerTimer=nil;
    if(_fullscreen&&(self.isMovingFromParentViewController||self.navigationController.isBeingDismissed))[self leaveFullscreen];
    [self.navigationController setNavigationBarHidden:_navWasHidden animated:animated];
}
- (void)becameInactive {[_viewerTimer invalidate];_viewerTimer=nil;[self stop];}
- (void)becameActive {if(_visible){[self retry];[self startViewerUpdates];}}
- (void)keyboardChanged:(NSNotification *)notification {
    if(!_visible)return;
    CGRect screenFrame=[notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    UIWindow *window=self.view.window;
    CGRect frame=[self.view convertRect:[window convertRect:screenFrame fromCoordinateSpace:window.screen.coordinateSpace] fromView:window];
    _keyboardVisible=CGRectGetMinY(frame)<CGRectGetHeight(self.view.bounds)-self.view.safeAreaInsets.bottom-8&&CGRectIntersectsRect(self.view.bounds,frame);
    [self.view setNeedsLayout];
    [self.navigationController.view setNeedsLayout];
    const double duration=[notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                     animations:^{[self.view layoutIfNeeded];} completion:nil];
}
- (BOOL)dgHasPreviousPage {
    if(_fullscreen)return YES;
    if(!_visible||_selectedPanel!=0)return NO;
    return _keyboardVisible||CGRectGetMinY(self.view.keyboardLayoutGuide.layoutFrame)<CGRectGetHeight(self.view.bounds)-self.view.safeAreaInsets.bottom-8;
}
- (BOOL)dgHandleBackGesture {
    if(_fullscreen){[self leaveFullscreen];return YES;}
    if(![self dgHasPreviousPage])return NO;
    [self.view endEditing:YES];
    return YES;
}
- (void)playbackEnded:(NSNotification *)note {
    if(note.object!=_player||!_visible)return;
    _poster.hidden=NO;_status.hidden=NO;_status.text=@"正在重新连接直播…";[_spinner startAnimating];
    [self tryNextStream];
}
- (void)close {
    if([self dgHandleBackGesture])return;
    if(self.navigationController.viewControllers.firstObject!=self)[self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)updateViewerCount:(NSDictionary *)room {
    NSString *value=Text(String(room[@"onlineText"]));
    if(!value.length&&Number(room[@"online"])>0)value=Text(douglass::compact(Number(room[@"online"])));
    _viewerCount.text=value.length?[value stringByAppendingString:@" 人"]:@"—";
    _viewerCount.accessibilityLabel=value.length?[@"观看人数 " stringByAppendingString:value]:@"暂无观看人数";
}
- (void)startViewerUpdates {
    [_viewerTimer invalidate];_viewerTimer=nil;
    if(!RoomURL(self.room))return;
    [self refreshViewerCount];
    __weak DGLiveRoomPage *weak=self;
    _viewerTimer=[NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *timer){[weak refreshViewerCount];}];
}
- (void)refreshViewerCount {
    if(!_visible)return;
    NSURL *url=RoomURL(self.room);
    __weak DGLiveRoomPage *weak=self;
    DGReadLiveRoomForPreview(self.room,^(NSDictionary *room,NSString *error){
        DGLiveRoomPage *page=weak;
        if(page&&page->_visible&&room&&[RoomURL(page.room) isEqual:url])[page updateViewerCount:room];
    });
}
- (void)showPanel:(UIButton *)tab {
    if(_selectedPanel==tab.tag)return;
    [self.view endEditing:YES];_selectedPanel=tab.tag;[self updatePanel];
    if(_selectedPanel==1)[self showFollowingRooms];
}
- (void)updatePanel {
    const BOOL chat=_selectedPanel==0;
    _chatList.hidden=!chat;_chatHost.hidden=!chat;_chatFallback.hidden=!chat||_chatComposer;
    _followingScroll.hidden=_selectedPanel!=1;_tools.hidden=_selectedPanel!=2;
    for(UIButton *tab in _tabs){
        const BOOL selected=tab.tag==_selectedPanel;
        [tab setTitleColor:selected?LiveActionColor():UIColor.secondaryLabelColor forState:UIControlStateNormal];
        tab.accessibilityTraits=UIAccessibilityTraitButton|(selected?UIAccessibilityTraitSelected:0);
    }
    [self.view setNeedsLayout];
}
- (void)showFollowingRooms {
    NSMutableArray *rooms=[NSMutableArray array];
    if([FollowedScope isEqualToString:DGCurrentFeedScope()]){
        for(NSArray *author in FollowedAuthors){
            NSDictionary *room=DGLiveRoomForAuthor(author[0],author[1]);
            if(room)[rooms addObject:room];
        }
    }
    _followingPanelRooms=rooms.copy;
    for(UIView *row in _following.arrangedSubviews.copy){[_following removeArrangedSubview:row];[row removeFromSuperview];}
    if(!_followingPanelRooms.count){
        UILabel *empty=Label(13,UIFontWeightRegular);empty.textColor=UIColor.secondaryLabelColor;
        empty.text=@"当前没有可显示的关注直播";[_following addArrangedSubview:empty];return;
    }
    for(NSUInteger index=0;index<_followingPanelRooms.count;++index){
        NSDictionary *room=_followingPanelRooms[index];
        UIButton *entry=[self utilityButton:Text(String(room[@"author"])) icon:@"dot.radiowaves.left.and.right" action:@selector(openFollowedRoom:)];
        entry.tag=index;[entry.heightAnchor constraintEqualToConstant:38].active=YES;[_following addArrangedSubview:entry];
    }
}
- (void)openFollowedRoom:(UIButton *)button {
    if(button.tag>=(NSInteger)_followingPanelRooms.count||self.navigationController.topViewController!=self)return;
    UIViewController *page=DGMakeLiveRoom(_followingPanelRooms[button.tag],self.bridge);
    if(!page)return;
    __weak UIView *anchor=button;
    DGApplyWorkZoom(page,^UIView *(UIViewController *controller){return anchor.window?anchor:nil;});
    [self.navigationController pushViewController:page animated:YES];
}
- (void)updateFollowButton {
    [_followButton setTitle:_followingHost?@"已关注":@"关注" forState:UIControlStateNormal];
    [_followButton setTitleColor:LiveActionColor() forState:UIControlStateNormal];
    _followButton.backgroundColor=[LiveActionColor() colorWithAlphaComponent:.12];
    NSString *sec=Text(String(self.room[@"authorID"])),*uid=Text(String(self.room[@"authorUID"]));
    _followButton.enabled=self.bridge&&!_followBusy&&(sec.length||uid.length);
}
- (void)readFollowState {
    NSString *sec=Text(String(self.room[@"authorID"]));
    if(!sec.length||!DGSessionMayBeSignedIn())return;
    const NSUInteger revision=_followRevision;
    __weak DGLiveRoomPage *weak=self;
    [self.bridge request:@"userLocation" parameters:@{@"sec":sec,@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
        DGLiveRoomPage *page=weak;
        if(!page||error||revision!=page->_followRevision||![result[@"followStatusKnown"] boolValue])return;
        page->_followingHost=douglass::isFollowing(Number(result[@"followStatus"]));
        [page updateFollowButton];
    }];
}
- (void)toggleFollow {
    NSString *sec=Text(String(self.room[@"authorID"])),*uid=Text(String(self.room[@"authorUID"]));
    if(!DGSessionMayBeSignedIn()){DGToast(self,@"请先登录抖音账号");return;}
    if(_followBusy||!uid.length){DGToast(self,@"该直播暂未提供关注所需的账号标识");return;}
    _followBusy=YES;const NSUInteger revision=++_followRevision;[self updateFollowButton];
    const BOOL add=!_followingHost;
    __weak DGLiveRoomPage *weak=self;
    [self.bridge request:@"follow" parameters:@{@"uid":uid,@"sec":sec,@"add":@(add),@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
        DGLiveRoomPage *page=weak;if(!page||revision!=page->_followRevision)return;
        page->_followBusy=NO;
        if(!error&&[result[@"ok"] boolValue]){
            page->_followingHost=add;
            [NSNotificationCenter.defaultCenter postNotificationName:@"DGRelationshipChanged" object:nil
                userInfo:@{@"sec":sec,@"uid":uid,@"followStatus":result[@"followStatus"]?:@(add)}];
        }else DGToast(page,error?:@"平台未确认关注操作");
        [page updateFollowButton];
    }];
}
- (void)configureActions {
    __weak DGLiveRoomPage *weak=self;
    _actionsButton.menu=[UIMenu menuWithTitle:@"" children:@[
        [UIAction actionWithTitle:@"刷新直播" image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(__kindof UIAction *action){[weak retry];[weak refreshViewerCount];}],
        [UIAction actionWithTitle:@"分享直播间" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(__kindof UIAction *action){[weak shareRoom];}],
        [UIAction actionWithTitle:@"打开官方直播间" image:[UIImage systemImageNamed:@"safari"] identifier:nil handler:^(__kindof UIAction *action){[weak openOfficialChat];}]
    ]];
}
- (void)shareRoom {
    NSURL *url=RoomURL(self.room);if(!url){DGToast(self,@"暂时没有可分享的直播地址");return;}
    UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView=_actionsButton;share.popoverPresentationController.sourceRect=_actionsButton.bounds;
    [self presentViewController:share animated:YES completion:nil];
}
- (void)toggleMute:(UIButton *)button {
    _muted=!_muted;_player.muted=_muted;
    UIButtonConfiguration *style=button.configuration;style.title=_muted?@"恢复声音":@"静音";button.configuration=style;
}
- (void)toggleFit:(UIButton *)button {
    _fitFill=!_fitFill;_video.videoGravity=_fitFill?AVLayerVideoGravityResizeAspectFill:AVLayerVideoGravityResizeAspect;
    UIButtonConfiguration *style=button.configuration;style.title=_fitFill?@"恢复画面比例":@"撑满画面";button.configuration=style;
}
- (void)configurePlaybackControls {
    [_pauseButton setImage:[UIImage systemImageNamed:_paused?@"play.fill":@"pause.fill"] forState:UIControlStateNormal];
    _pauseButton.accessibilityLabel=_paused?@"继续播放":@"暂停直播";
    [_fullscreenButton setImage:[UIImage systemImageNamed:_fullscreen?@"arrow.down.right.and.arrow.up.left":@"arrow.up.left.and.arrow.down.right"] forState:UIControlStateNormal];
    _fullscreenButton.accessibilityLabel=_fullscreen?@"退出横屏":@"横屏全屏";
    [_danmakuButton setImage:[UIImage systemImageNamed:_showDanmaku?@"text.bubble.fill":@"text.bubble"] forState:UIControlStateNormal];
    _danmakuButton.accessibilityLabel=_showDanmaku?@"关闭画面弹幕":@"开启画面弹幕";
    __weak DGLiveRoomPage *weak=self;
    NSMutableArray *sizes=[NSMutableArray array];
    for(NSNumber *size in @[@14,@17,@21]){
        NSString *title=size.integerValue==14?@"小字号":size.integerValue==17?@"标准字号":@"大字号";
        UIAction *option=[UIAction actionWithTitle:title image:nil identifier:nil handler:^(__kindof UIAction *action){
            DGLiveRoomPage *page=weak;if(!page)return;
            page->_danmakuSize=size.doubleValue;[page configurePlaybackControls];
        }];
        option.state=_danmakuSize==size.doubleValue?UIMenuElementStateOn:UIMenuElementStateOff;
        [sizes addObject:option];
    }
    _danmakuOptions.menu=[UIMenu menuWithTitle:@"弹幕字号" children:sizes];
}
- (void)togglePause {
    _paused=!_paused;
    if(_paused){[_player pause];[_danmakuOverlay.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];}
    else {
        if(_player.status==AVPlayerItemStatusFailed||!_player)[self retry];
        else [_player playImmediatelyAtRate:1];
        _attemptAt=CACurrentMediaTime();
    }
    [self configurePlaybackControls];
}
- (void)toggleDanmaku {
    _showDanmaku=!_showDanmaku;
    if(!_showDanmaku)[_danmakuOverlay.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [self configurePlaybackControls];
}
- (void)requestRoomOrientation:(UIInterfaceOrientationMask)orientation {
    UIWindowScene *scene=self.view.window.windowScene;
    if(!scene)return;
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
    [self.navigationController setNeedsUpdateOfSupportedInterfaceOrientations];
    UIWindowSceneGeometryPreferencesIOS *target=[[UIWindowSceneGeometryPreferencesIOS alloc]initWithInterfaceOrientations:orientation];
    [scene requestGeometryUpdateWithPreferences:target errorHandler:^(NSError *error){
        DGDiagnostic(@"live.orientation",error.localizedDescription);
    }];
}
- (void)toggleFullscreen {
    if(_fullscreen){[self leaveFullscreen];return;}
    [self.view endEditing:YES];
    _roomOrientation=self.view.window.windowScene.interfaceOrientation;
    _returnedFromLandscape=!UIInterfaceOrientationIsLandscape(_roomOrientation);
    _fullscreen=YES;[self configurePlaybackControls];
    [self.view bringSubviewToFront:_videoSurface];[self.view setNeedsLayout];
    [self setNeedsStatusBarAppearanceUpdate];
    if(_returnedFromLandscape)[self requestRoomOrientation:UIInterfaceOrientationMaskLandscapeRight];
}
- (void)leaveFullscreen {
    _fullscreen=NO;[self configurePlaybackControls];
    [self.view sendSubviewToBack:_videoSurface];[self.view setNeedsLayout];
    [self setNeedsStatusBarAppearanceUpdate];
    if(_returnedFromLandscape)
        [self requestRoomOrientation:(_roomOrientation==UIInterfaceOrientationPortraitUpsideDown?UIInterfaceOrientationMaskPortraitUpsideDown:UIInterfaceOrientationMaskPortrait)];
    _returnedFromLandscape=NO;
}
- (BOOL)prefersStatusBarHidden {return _fullscreen;}
- (void)appendLiveChat:(NSArray *)rows {
    if(!rows.count)return;
    const CGFloat distance=_chatList.contentSize.height-CGRectGetHeight(_chatList.bounds)-_chatList.contentOffset.y;
    const BOOL followTail=distance<64&&!_chatList.dragging&&!_chatList.decelerating;
    NSMutableArray *incoming=[NSMutableArray arrayWithCapacity:MIN(rows.count,48)];
    for(id raw in rows){
        NSDictionary *row=Dictionary(raw);
        NSString *name=[row[@"author"] isKindOfClass:NSString.class]?row[@"author"]:@"";
        NSString *text=[row[@"text"] isKindOfClass:NSString.class]?row[@"text"]:@"";
        if(!name.length||name.length>50||!text.length||text.length>400)continue;
        [incoming addObject:@{@"author":name,@"text":text}];
        if(incoming.count>=48)break;
    }
    if(!incoming.count)return;
    if(!followTail&&_chatRows.count>=450)return;
    [_chatRows addObjectsFromArray:incoming];
    if(followTail&&_chatRows.count>240)[_chatRows removeObjectsInRange:NSMakeRange(0,_chatRows.count-240)];
    if(!_chatReceivedRows||_chatTimedOut){
        _chatReceivedRows=YES;_chatReady=YES;_chatTimedOut=NO;[self updateChatState];
    }
    [_chatList reloadData];
    if(followTail&&!_chatList.hidden&&_chatRows.count){
        [_chatList layoutIfNeeded];
        [_chatList scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:_chatRows.count-1 inSection:0] atScrollPosition:UITableViewScrollPositionBottom animated:NO];
    }
    [self showDanmaku:incoming.lastObject[@"text"]];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {return _chatRows.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"live-message" forIndexPath:path];
    cell.backgroundColor=UIColor.clearColor;cell.selectionStyle=UITableViewCellSelectionStyleNone;
    NSDictionary *row=_chatRows[path.row];
    NSMutableAttributedString *text=[[NSMutableAttributedString alloc]initWithString:[row[@"author"] stringByAppendingString:@"："]
        attributes:@{NSForegroundColorAttributeName:UIColor.secondaryLabelColor,NSFontAttributeName:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
    [text appendAttributedString:[[NSAttributedString alloc]initWithString:row[@"text"]
        attributes:@{NSForegroundColorAttributeName:UIColor.labelColor,NSFontAttributeName:[UIFont systemFontOfSize:15 weight:UIFontWeightMedium]}]];
    UIListContentConfiguration *content=[UIListContentConfiguration cellConfiguration];content.attributedText=text;
    content.textProperties.numberOfLines=0;content.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(4,12,4,12);
    cell.contentConfiguration=content;return cell;
}
- (void)showDanmaku:(NSString *)text {
    const CFTimeInterval now=CACurrentMediaTime();
    if(!_visible||_paused||!_showDanmaku||!_video.readyForDisplay||now-_lastDanmakuAt<.18||
       _danmakuOverlay.subviews.count>=18||!text.length)return;
    _lastDanmakuAt=now;
    const CGRect area=_danmakuOverlay.bounds;
    if(CGRectGetWidth(area)<1||CGRectGetHeight(area)<1)return;
    UIFont *font=[UIFont systemFontOfSize:_danmakuSize weight:UIFontWeightSemibold];
    UILabel *view=[UILabel new];
    view.attributedText=[[NSAttributedString alloc]initWithString:text attributes:@{
        NSFontAttributeName:font,NSForegroundColorAttributeName:UIColor.whiteColor,
        NSStrokeColorAttributeName:UIColor.blackColor,NSStrokeWidthAttributeName:@(-3.5)
    }];
    CGSize size=[view sizeThatFits:CGSizeMake(CGRectGetWidth(area)*2,font.lineHeight+8)];
    const NSUInteger lanes=MAX(1,MIN(5,(NSUInteger)floor(CGRectGetHeight(area)*.32/(font.lineHeight+7))));
    view.frame=CGRectMake(CGRectGetWidth(area),8+(_danmakuLane++%lanes)*(font.lineHeight+7),size.width+10,font.lineHeight+7);
    [_danmakuOverlay addSubview:view];
    [UIView animateWithDuration:MIN(8,MAX(4,(CGRectGetWidth(area)+size.width)/97)) delay:0 options:UIViewAnimationOptionCurveLinear|UIViewAnimationOptionAllowUserInteraction
        animations:^{view.center=CGPointMake(-view.bounds.size.width/2,view.center.y);}
        completion:^(BOOL finished){[view removeFromSuperview];}];
}
- (void)connectChat {
    NSURL *url=RoomURL(self.room);
    if(!url){_chatState.text=@"直播间暂未提供公屏入口";[_chatFallback setTitle:@"公屏不可用" forState:UIControlStateNormal];_chatFallback.enabled=NO;return;}
    const NSUInteger revision=++_chatRevision;
    _chatReady=NO;_chatComposer=NO;_chatNeedsLogin=NO;_chatTimedOut=NO;_chatReceivedRows=NO;
    _chatWeb.navigationDelegate=nil;
    [_chatWeb stopLoading];[_chatWeb removeFromSuperview];_chatWeb=nil;
    WKWebViewConfiguration *config=[WKWebViewConfiguration new];DGSessionConfigure(config);
    config.allowsInlineMediaPlayback=YES;config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeAll;
    NSString *source=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"live-chat" withExtension:@"js"] encoding:NSUTF8StringEncoding error:nil];
    if(!source.length){[self chatUnavailable];return;}
    WKContentWorld *world=[WKContentWorld worldWithName:@"DouLiteLiveChat"];
    [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES inContentWorld:world]];
    DGLiveChatHandler *handler=[DGLiveChatHandler new];
    __weak DGLiveRoomPage *weak=self;
    handler.message=^(NSDictionary *message){
        DGLiveRoomPage *page=weak;if(!page||revision!=page->_chatRevision)return;
        if([message[@"kind"] isEqual:@"state"]){
            page->_chatReady=[message[@"ready"] boolValue];
            page->_chatComposer=[message[@"composer"] boolValue];
            page->_chatNeedsLogin=[message[@"login"] boolValue];
            if(page->_chatComposer||page->_chatNeedsLogin)page->_chatTimedOut=NO;
            [page updateChatState];
        }else if([message[@"kind"] isEqual:@"rows"])[page appendLiveChat:Array(message[@"rows"])];
    };
    [config.userContentController addScriptMessageHandler:handler contentWorld:world name:@"liveChatReady"];
    _chatWeb=[[WKWebView alloc]initWithFrame:CGRectZero configuration:config];
    _chatWeb.customUserAgent=DGUserAgent();_chatWeb.navigationDelegate=self;
    _chatWeb.opaque=NO;_chatWeb.backgroundColor=UIColor.clearColor;_chatWeb.underPageBackgroundColor=UIColor.clearColor;
    _chatWeb.scrollView.backgroundColor=UIColor.clearColor;_chatWeb.scrollView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _chatWeb.scrollView.scrollEnabled=NO;
    [_chatHost addSubview:_chatWeb];
    [self updateChatState];[self.view layoutIfNeeded];
    DGSessionPrepare(_chatWeb,NO,^{
        DGLiveRoomPage *page=weak;
        if(page&&revision==page->_chatRevision)[page loadOfficialChat:url];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,16*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DGLiveRoomPage *page=weak;
        if(page&&revision==page->_chatRevision&&!page->_chatReceivedRows&&!page->_chatComposer&&!page->_chatNeedsLogin){
            page->_chatTimedOut=YES;[page updateChatState];
        }
    });
}
- (void)loadOfficialChat:(NSURL *)url {
    [_chatWeb loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadRevalidatingCacheData timeoutInterval:12]];
}
- (void)updateChatState {
    NSString *state=@"正在连接公屏…",*action=@"正在连接公屏…";
    if(_chatNeedsLogin){
        state=@"公屏暂无消息";action=@"前往抖音登录后发言";
    }else if(_chatTimedOut){
        state=_chatReady?@"公屏暂未收到消息":@"暂时无法读取公屏";
        action=@"轻点重连公屏";
    }else if(_chatReady||_chatComposer){
        state=@"公屏暂无消息";action=@"在抖音直播间发言";
    }
    _chatState.text=_chatRows.count?@"":state;
    [_chatFallback setTitle:action forState:UIControlStateNormal];
    _chatFallback.enabled=_chatReady||_chatTimedOut||_chatNeedsLogin;
    _chatWeb.alpha=_chatComposer?1:.01;
    _chatWeb.userInteractionEnabled=_chatComposer;
    [self updatePanel];
}
- (void)chatUnavailable {
    _chatReady=NO;_chatComposer=NO;_chatNeedsLogin=NO;_chatTimedOut=YES;
    [self updateChatState];
}
- (void)chatFallbackTapped {
    if(_chatTimedOut){[self connectChat];return;}
    [self openOfficialChat];
}
- (void)openOfficialChat {
    NSURL *url=RoomURL(self.room);
    if(url)[UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if(web==_chatWeb&&error.code!=NSURLErrorCancelled)[self chatUnavailable];
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if(web==_chatWeb&&error.code!=NSURLErrorCancelled)[self chatUnavailable];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web {if(web==_chatWeb)[self chatUnavailable];}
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
    [_danmakuOverlay.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [_player close];_player=nil;
}
- (void)dealloc {
    [_monitor invalidate];[_viewerTimer invalidate];[_player close];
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
    _player.muted=_muted;
    _video.player=_player;
    __weak DGLiveRoomPage *layoutOwner=self;
    _video.presentationSizeChanged=^{[layoutOwner.view setNeedsLayout];};
    _attemptAt=CACurrentMediaTime();
    if(!_paused)[_player playImmediatelyAtRate:1];
    __weak DGLiveRoomPage *weak=self;
    _monitor=[NSTimer scheduledTimerWithTimeInterval:.3 repeats:YES block:^(NSTimer *timer){[weak checkPlayback];}];
}
- (void)checkPlayback {
    if(_paused)return;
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

UIViewController *DGMakeLiveRoom(NSDictionary *room,DGBridge *bridge) {
    if(!RoomURL(room)&&!MediaURL(room[@"play"]).length)return nil;
    DGLiveRoomPage *page=[DGLiveRoomPage new];page.room=room;page.bridge=bridge;return page;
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
- (void)testFollowedRooms;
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
    NSUInteger _queryRevision,_categoryRevision,_categoryPage,_followingRevision;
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
    [self loadFollowedRoomsWithResult:nil];
}
- (void)testFollowedRooms {
    [self.view endEditing:YES];
    [_followingStrip setContentOffset:CGPointZero animated:NO];
    DGToast(self,@"正在检查关注的人直播…");
    __weak DGLiveDirectory *weak=self;
    [self loadFollowedRoomsWithResult:^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;
        if(!page.parentViewController)return;
        NSUInteger count=Array(result[@"items"]).count;
        NSString *message=count?[NSString stringWithFormat:@"找到 %lu 位正在直播的关注账号",(unsigned long)count]:@"已检查，暂未发现关注的人开播";
        DGToast(page,error?:message);
    }];
}
- (void)loadFollowedRoomsWithResult:(DGResult)completion {
    const NSUInteger revision=++_followingRevision;
    [_followedPeople removeAllObjects];[self refreshFollowedStrip];
    if(!DGSessionMayBeSignedIn()){
        if(completion)completion(nil,@"请先登录抖音账号");
        return;
    }
    __weak DGLiveDirectory *weak=self;
    [self.bridge request:@"profile" parameters:@{} completion:^(NSDictionary *profile,NSString *error){
        DGLiveDirectory *page=weak;
        if(!page||revision!=page->_followingRevision)return;
        if(error||![profile[@"loggedIn"] boolValue]){
            if(completion)completion(nil,error?:@"请先登录抖音账号");
            return;
        }
        [page readFollowing:profile cursor:@"0" remaining:4 revision:revision completion:completion];
    }];
}
- (void)readFollowing:(NSDictionary *)profile cursor:(NSString *)cursor remaining:(NSUInteger)remaining
              revision:(NSUInteger)revision completion:(DGResult)completion {
    __weak DGLiveDirectory *weak=self;
    NSString *scope=DGCurrentFeedScope();
    [self.bridge request:@"following" parameters:@{@"sec":profile[@"sec"]?:@"",@"uid":profile[@"uid"]?:@"",@"cursor":cursor,@"_backgroundSearch":@YES}
              completion:^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;
        if(!page||revision!=page->_followingRevision||![scope isEqualToString:DGCurrentFeedScope()])return;
        if(error){
            if(completion)completion(nil,@"关注直播读取失败，请稍后重试");
            return;
        }
        for(NSDictionary *room in Array(result[@"liveRooms"]))DGRememberLiveRoom(room);
        for(NSDictionary *person in Array(result[@"items"]))
            [page->_followedPeople addObject:@[Text(String(person[@"sec"])),Text(String(person[@"uid"]))]];
        FollowedAuthors=page->_followedPeople.array;FollowedScope=scope;
        [page refreshFollowedStrip];
        NSString *next=Text(String(result[@"cursor"]));
        if(remaining>1&&next.length&&![next isEqualToString:cursor]&&[result[@"more"] boolValue]){
            [page readFollowing:profile cursor:next remaining:remaining-1 revision:revision completion:completion];
        }else if(completion)completion(@{@"items":page->_followedRooms?:@[]},nil);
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
void DGTestFollowedLiveRooms(UIViewController *directory) {
    if([directory isKindOfClass:DGLiveDirectory.class])[(DGLiveDirectory *)directory testFollowedRooms];
}
