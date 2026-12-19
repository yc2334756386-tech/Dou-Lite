#import "DGLive.h"
#import "DGDiagnostics.h"
#import "DGVideoPlayer.h"
#include <string_view>

NSNotificationName const DGLiveRoomsChanged=@"DGLiveRoomsChanged";
NSNotificationName const DGLiveTestRequested=@"DGLiveTestRequested";

namespace {
NSString *const LiveHost=@"live.douyin.com";
NSString *const LiveIndex=@"https://live.douyin.com/hot_live";
NSArray<NSDictionary *> *FeaturedRooms;
CFTimeInterval FeaturedAt;
NSMutableArray<DGResult> *RoomWaiters;
NSMutableDictionary<NSString *,NSDictionary *> *AuthorRooms;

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
    if(!identifier.length||!webID.length)return nil;
    NSDictionary *stream=Dictionary(room[@"stream_url"]),*hls=Dictionary(stream[@"hls_pull_url_map"]);
    NSString *play=MediaURL(entry[@"streamSrc"]);
    if(!play.length)play=MediaURL(stream[@"flv_pull_url"]);
    NSString *backup=MediaURL(hls[@"HD1"]);
    if(!backup.length)backup=MediaURL(hls[@"SD1"]);
    if(!backup.length)backup=MediaURL(hls[@"FULL_HD1"]);
    if(!play.length)play=backup;
    if(!play.length)return nil;
    NSString *cover=MediaURL(entry[@"cover"]);
    if(!cover.length)cover=MediaURL(room[@"cover"]);
    NSString *avatar=MediaURL(entry[@"avatar"]);
    if(!avatar.length)avatar=MediaURL(owner[@"avatar_thumb"]);
    return @{@"id":[@"live_" stringByAppendingString:identifier],@"roomURL":[@"https://live.douyin.com/" stringByAppendingString:webID],
        @"isLive":@YES,@"play":play,@"alternate":[backup isEqualToString:play]?@"":backup,
        @"caption":Text(String(room[@"title"])),@"author":Text(String(owner[@"nickname"])),
        @"authorID":Text(String(owner[@"sec_uid"])),@"authorUID":LiveID(owner[@"id_str"]),@"avatar":avatar,@"cover":cover};
}
NSArray<NSDictionary *> *ReadLiveIndex(NSData *data) {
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
        if(encoded.find("roomsData")==std::string_view::npos)continue;
        const auto begin=encoded.find('['),end=encoded.rfind(']');
        if(end==std::string_view::npos||end<=begin)continue;
        NSData *wrapper=[NSData dataWithBytes:encoded.data()+begin length:end-begin+1];
        NSArray *parts=Array([NSJSONSerialization JSONObjectWithData:wrapper options:0 error:nil]);
        if(parts.count!=2||![parts[1] isKindOfClass:NSString.class])continue;
        for(NSString *line in [parts[1] componentsSeparatedByString:@"\n"]){
            if(![line containsString:@"\"roomsData\""])continue;
            NSRange delimiter=[line rangeOfString:@":"];
            if(delimiter.location==NSNotFound)continue;
            NSData *payload=[[line substringFromIndex:NSMaxRange(delimiter)] dataUsingEncoding:NSUTF8StringEncoding];
            NSArray *component=Array([NSJSONSerialization JSONObjectWithData:payload options:0 error:nil]);
            if(component.count<4)continue;
            NSArray *entries=Array(Dictionary(Dictionary(component[3])[@"roomsData"])[@"data"]);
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
NSString *AuthorKey(NSString *sec,NSString *uid) {
    return sec.length?sec:uid.length?[@"uid:" stringByAppendingString:uid]:nil;
}
void RememberRoom(NSDictionary *room) {
    if(![room[@"isLive"] boolValue]||!MediaURL(room[@"play"]).length)return;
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
        NSArray *rooms=valid?ReadLiveIndex(data):@[];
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
    NSDictionary *previous=DGLiveRoomForAuthor(Text(String(room[@"authorID"])),Text(String(room[@"authorUID"])));
    RememberRoom(room);
    if(![previous isEqual:room]&&[room[@"isLive"] boolValue]&&MediaURL(room[@"play"]).length)
        [NSNotificationCenter.defaultCenter postNotificationName:DGLiveRoomsChanged object:nil];
}
NSDictionary *DGLiveRoomForAuthor(NSString *sec,NSString *uid) {
    NSString *key=AuthorKey(sec,uid);
    NSDictionary *entry=key?AuthorRooms[key]:nil;
    if(!entry&&sec.length&&uid.length)entry=AuthorRooms[AuthorKey(nil,uid)];
    return [entry[@"expires"] doubleValue]>CACurrentMediaTime()?entry[@"room"]:nil;
}

@interface DGLiveRoomPage : UIViewController <WKNavigationDelegate>
@property(nonatomic,copy) NSDictionary *room;
@end
@implementation DGLiveRoomPage {
    WKWebView *_web;
    DGVideoPlayer *_player;
    DGVideoLayer *_video;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.blackColor;
    self.title=Text(String(self.room[@"author"]));
    if(!self.title.length)self.title=@"直播间";
    if(self.navigationController.viewControllers.firstObject==self)
        self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    if(!RoomURL(self.room)){
        UILabel *caption=Label(15,UIFontWeightSemibold);
        caption.text=Text(String(self.room[@"caption"]));caption.textColor=UIColor.whiteColor;
        caption.numberOfLines=2;caption.translatesAutoresizingMaskIntoConstraints=NO;
        _video=[DGVideoLayer layer];
        [self.view.layer addSublayer:_video];
        [self.view addSubview:caption];
        [NSLayoutConstraint activateConstraints:@[
            [caption.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
            [caption.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
            [caption.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-20]
        ]];
        _player=[[DGVideoPlayer alloc] initWithAsset:Asset(Text(String(self.room[@"play"])))];
        _video.player=_player;
        return;
    }
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadRoom)];
    WKWebViewConfiguration *config=[WKWebViewConfiguration new];
    DGSessionConfigure(config);
    config.allowsInlineMediaPlayback=YES;
    config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeNone;
    _web=[[WKWebView alloc] initWithFrame:self.view.bounds configuration:config];
    _web.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _web.navigationDelegate=self;
    [self.view addSubview:_web];
    __weak DGLiveRoomPage *weak=self;
    DGSessionPrepare(_web,NO,^{[weak reloadRoom];});
}
- (void)reloadRoom {
    NSURL *url=RoomURL(self.room);
    if(url)[_web loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadRevalidatingCacheData timeoutInterval:20]];
}
- (void)viewDidLayoutSubviews {[super viewDidLayoutSubviews];_video.frame=self.view.bounds;}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];[_player playImmediatelyAtRate:1];}
- (void)viewWillDisappear:(BOOL)animated {[super viewWillDisappear:animated];[_player pause];}
- (void)dealloc {[_player close];}
- (void)close {[self dismissViewControllerAnimated:YES completion:nil];}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    NSURL *url=action.request.URL;
    NSString *host=url.host.lowercaseString;
    const BOOL allowed=[url.scheme isEqualToString:@"https"]&&
        ([host isEqualToString:@"douyin.com"]||[host hasSuffix:@".douyin.com"]);
    decision(allowed||(!action.targetFrame.mainFrame&&[@[@"http",@"https",@"about",@"blob",@"data"] containsObject:url.scheme])
        ?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
@end
UIViewController *DGMakeLiveRoom(NSDictionary *room) {
    if(!RoomURL(room)&&!MediaURL(room[@"play"]).length)return nil;
    DGLiveRoomPage *page=[DGLiveRoomPage new];
    page.room=room;
    return page;
}
