#import "DGLive.h"
#import "DGDiagnostics.h"
#import "DGVideoPlayer.h"
#import "DGAnimation.h"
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
NSMutableDictionary<NSString *,NSMutableArray<DGResult> *> *PreviewWaiters;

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
        @"isLive":@YES,@"online":@(MAX(Number(Dictionary(room[@"room_view_stats"])[@"display_value"]),Number(Dictionary(room[@"stats"])[@"total_user"]))),@"play":play,@"alternate":[backup isEqualToString:play]?@"":backup,
        @"caption":Text(String(room[@"title"])),@"author":Text(String(owner[@"nickname"])),
        @"authorID":Text(String(owner[@"sec_uid"])),@"authorUID":LiveID(owner[@"id_str"]),@"avatar":avatar,@"cover":cover};
}
NSArray<NSDictionary *> *ReadLiveHTML(NSData *data,NSString *webID) {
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
        if(encoded.find(webID.length?"roomStore":"roomsData")==std::string_view::npos)continue;
        const auto begin=encoded.find('['),end=encoded.rfind(']');
        if(end==std::string_view::npos||end<=begin)continue;
        NSData *wrapper=[NSData dataWithBytes:encoded.data()+begin length:end-begin+1];
        NSArray *parts=Array([NSJSONSerialization JSONObjectWithData:wrapper options:0 error:nil]);
        if(parts.count!=2||![parts[1] isKindOfClass:NSString.class])continue;
        for(NSString *line in [parts[1] componentsSeparatedByString:@"\n"]){
            if(![line containsString:webID.length?@"\"roomStore\"":@"\"roomsData\""])continue;
            NSRange delimiter=[line rangeOfString:@":"];
            if(delimiter.location==NSNotFound)continue;
            NSData *payload=[[line substringFromIndex:NSMaxRange(delimiter)] dataUsingEncoding:NSUTF8StringEncoding];
            NSArray *component=Array([NSJSONSerialization JSONObjectWithData:payload options:0 error:nil]);
            if(component.count<4)continue;
            NSDictionary *props=Dictionary(component[3]);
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

@interface DGLiveRoomPage : UIViewController
@property(nonatomic,copy) NSDictionary *room;
@end
@implementation DGLiveRoomPage {
    DGVideoPlayer *_player;
    DGVideoLayer *_video;
    DGImage *_poster;
    UILabel *_caption,*_status;
    UIActivityIndicatorView *_spinner;
    NSTimer *_monitor;
    NSArray<NSString *> *_streams;
    NSUInteger _streamIndex,_revision;
    CFTimeInterval _attemptAt;
    BOOL _visible,_refreshed;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.blackColor;
    self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    self.title=Text(String(self.room[@"author"]));
    if(!self.title.length)self.title=@"直播间";
    if(self.navigationController.viewControllers.firstObject==self)
        self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(retry)];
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
    for(UIView *view in @[_caption,_status,_spinner])[self.view addSubview:view];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameInactive) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playbackEnded:) name:DGVideoDidPlayToEnd object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds;
    _poster.frame=bounds;_video.frame=bounds;
    CGFloat width=CGRectGetWidth(bounds),middle=CGRectGetMidY(bounds);
    _spinner.center=CGPointMake(width/2,middle-24);
    _status.frame=CGRectMake(24,middle,MAX(0,width-48),52);
    _caption.frame=CGRectMake(16,CGRectGetMaxY(self.view.safeAreaLayoutGuide.layoutFrame)-54,MAX(0,width-32),48);
}
- (UIStatusBarStyle)preferredStatusBarStyle{return UIStatusBarStyleLightContent;}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];_visible=YES;[self retry];}
- (void)viewWillDisappear:(BOOL)animated {[super viewWillDisappear:animated];_visible=NO;[self stop];}
- (void)becameInactive {[self stop];}
- (void)becameActive {if(_visible)[self retry];}
- (void)playbackEnded:(NSNotification *)note {
    if(note.object!=_player||!_visible)return;
    _poster.hidden=NO;_status.hidden=NO;_status.text=@"正在重新连接直播…";[_spinner startAnimating];
    [self tryNextStream];
}
- (void)close {[self dismissViewControllerAnimated:YES completion:nil];}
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
            page.room=room;[page beginRoom:room];
        });
        return;
    }
    NSString *source=_streams[_streamIndex++];
    DGConfigureVideoAudioSession();
    _player=[[DGVideoPlayer alloc]initWithAsset:Asset(source)];
    _video.player=_player;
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
    _status.text=[NSString stringWithFormat:@"%@\n轻点右上角重试",message?:@"暂时无法播放直播"];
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
    NSArray *_featured;
    NSMutableArray *_results;
    NSString *_keyword,*_cursor;
    NSUInteger _queryRevision;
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
    _status=Label(14,UIFontWeightMedium);_status.numberOfLines=2;_status.textAlignment=NSTextAlignmentCenter;_status.textColor=UIColor.secondaryLabelColor;
    _grid.backgroundView=_status;
    _featured=DGCachedLiveRooms();_results=[NSMutableArray array];_keyword=@"";
    [self copyFeatured:NO];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    const CGRect b=self.view.bounds;
    const CGFloat top=CGRectGetMinY(self.view.safeAreaLayoutGuide.layoutFrame);
    _search.frame=CGRectMake(6,top,MAX(0,b.size.width-12),50);
    _grid.frame=CGRectMake(0,top+50,b.size.width,MAX(0,b.size.height-top-50));
    _grid.contentInset=UIEdgeInsetsMake(0,0,self.view.safeAreaInsets.bottom,0);
}
- (NSArray *)rooms {return _keyword.length?_results:_featured;}
- (void)update:(NSString *)message {
    _status.text=[self rooms].count?@"":message;
    [_grid reloadData];
}
- (void)refresh {
    if(_keyword.length)[self startSearch];
    else [self copyFeatured:YES];
}
- (void)copyFeatured:(BOOL)force {
    if(_featuredLoading)return;
    _featuredLoading=YES;
    if(!_keyword.length&&!_featured.count)[self update:@"正在读取直播…"];
    __weak DGLiveDirectory *weak=self;
    DGReadLiveRooms(force,^(NSDictionary *result,NSString *error){
        DGLiveDirectory *page=weak;if(!page)return;
        page->_featuredLoading=NO;
        if(!error)page->_featured=Array(result[@"items"]);
        if(!page->_keyword.length){[page->_grid.refreshControl endRefreshing];[page update:error?:@"暂时没有直播"];}
    });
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
