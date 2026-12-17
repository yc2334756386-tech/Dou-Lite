#import "DGAppNews.h"
#import "DGCommon.h"
#import <WebKit/WebKit.h>
#import <CommonCrypto/CommonDigest.h>
#include <array>
#include <charconv>
#include <optional>
#include <string_view>

NSNotificationName const DGAppNewsChanged=@"DGAppNewsChanged";
NSString *const DGNewsMirrorKey=@"douglass.news.mirror";

namespace {
NSString *const AnnouncementURL=@"https://raw.githubusercontent.com/yc2334756386-tech/DouGlass/main/docs/announcement.md";
NSString *const AnnouncementAPI=@"https://api.github.com/repos/yc2334756386-tech/DouGlass/contents/docs/announcement.md";
NSString *const ReleasesAPI=@"https://api.github.com/repos/yc2334756386-tech/DouGlass/releases/latest";
NSString *const ReleasesPage=@"https://github.com/yc2334756386-tech/DouGlass/releases";
NSString *const CacheKey=@"douglass.news.content";
NSString *const SeenAnnouncement=@"douglass.news.seenAnnouncement";

NSString *StringValue(id value) {
    return [value isKindOfClass:NSString.class]?value:@"";
}
BOOL WebURL(NSURL *url) {
    NSString *scheme=url.scheme.lowercaseString;
    return url.host.length&&!url.user.length&&!url.password.length&&
        ([scheme isEqualToString:@"https"]||[scheme isEqualToString:@"http"]);
}
using Version=std::array<unsigned,3>;
std::optional<Version> ParseVersion(NSString *value) {
    if(!value.length||value.length>32)return std::nullopt;
    const char *bytes=value.UTF8String;
    if(!bytes)return std::nullopt;
    std::string_view text(bytes);
    if(text.starts_with('v'))text.remove_prefix(1);
    Version version{};
    for(std::size_t i=0;i<version.size();++i){
        const auto end=text.find('.');
        const auto component=text.substr(0,end);
        if(component.empty()||(i+1<version.size())!=(end!=std::string_view::npos))return std::nullopt;
        const auto result=std::from_chars(component.data(),component.data()+component.size(),version[i]);
        if(result.ec!=std::errc{}||result.ptr!=component.data()+component.size())return std::nullopt;
        if(end!=std::string_view::npos)text.remove_prefix(end+1);
    }
    return version;
}
NSString *InstalledVersion() {
    return StringValue([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]);
}
BOOL IsUpdate(NSString *tag) {
    const auto remote=ParseVersion(tag),installed=ParseVersion(InstalledVersion());
    return remote&&installed&&*remote>*installed;
}
NSString *ReplacePattern(NSString *text, NSString *pattern, NSString *value, NSRegularExpressionOptions options=0) {
    NSRegularExpression *regex=[NSRegularExpression regularExpressionWithPattern:pattern options:options error:nil];
    return [regex stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0,text.length) withTemplate:value];
}
NSString *StripComments(NSString *markdown) {
    return [ReplacePattern(markdown,@"<!--.*?(?:-->|$)",@"",NSRegularExpressionDotMatchesLineSeparators)
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
NSString *Fingerprint(NSString *text) {
    if(!text.length)return nil;
    NSData *bytes=[text dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,digest);
    NSMutableString *hex=[NSMutableString stringWithCapacity:sizeof(digest)*2];
    for(unsigned char byte:digest)[hex appendFormat:@"%02x",byte];
    return hex;
}
NSString *EscapeHTML(NSString *text) {
    text=[text stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
    text=[text stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
    text=[text stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
    text=[text stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
    return [text stringByReplacingOccurrencesOfString:@"'" withString:@"&#39;"];
}
NSString *InlineMarkdown(NSString *line) {
    static NSRegularExpression *tokens;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        tokens=[NSRegularExpression regularExpressionWithPattern:
            @"(\\bhttps?://[^\\s<>]+)|\\[([^\\]\\n]+)\\]\\(([^)\\s]+)\\)|(<[^>\\n]+>)|(\\x60[^\\x60]+\\x60)|(\\*\\*[^*]+\\*\\*)"
            options:0 error:nil];
    });
    NSMutableString *html=[NSMutableString string];
    NSUInteger cursor=0;
    for(NSTextCheckingResult *match in [tokens matchesInString:line options:0 range:NSMakeRange(0,line.length)]){
        [html appendString:EscapeHTML([line substringWithRange:NSMakeRange(cursor,match.range.location-cursor)])];
        if([match rangeAtIndex:4].location!=NSNotFound){
            [html appendString:[line substringWithRange:match.range]];
        }else if([match rangeAtIndex:5].location!=NSNotFound||[match rangeAtIndex:6].location!=NSNotFound){
            BOOL codeSpan=[match rangeAtIndex:5].location!=NSNotFound;
            NSUInteger edge=codeSpan?1:2;
            NSString *tag=codeSpan?@"code":@"strong";
            NSString *text=[line substringWithRange:NSMakeRange(match.range.location+edge,match.range.length-2*edge)];
            [html appendFormat:@"<%@>%@</%@>",tag,EscapeHTML(text),tag];
        }else{
            BOOL bare=[match rangeAtIndex:1].location!=NSNotFound;
            NSString *label=[line substringWithRange:[match rangeAtIndex:bare?1:2]];
            NSString *url=[line substringWithRange:[match rangeAtIndex:bare?1:3]];
            [html appendFormat:@"<a href=\"%@\">%@</a>",EscapeHTML(url),EscapeHTML(label)];
        }
        cursor=NSMaxRange(match.range);
    }
    [html appendString:EscapeHTML([line substringFromIndex:cursor])];
    return html;
}
NSString *Markup(NSString *text) {
    NSString *trimmed=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if([trimmed hasPrefix:@"<"]&&![trimmed hasPrefix:@"<http"]&&![trimmed containsString:@"<style"])return text;
    NSMutableString *html=[NSMutableString string];
    BOOL list=NO,css=NO;
    for(NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
        NSString *row=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if(css||[row.lowercaseString hasPrefix:@"<style"]){
            if(list){[html appendString:@"</ul>"];list=NO;}
            [html appendString:line];
            [html appendString:@"\n"];
            css=![row.lowercaseString containsString:@"</style>"];
            continue;
        }
        BOOL bullet=[row hasPrefix:@"- "]||[row hasPrefix:@"* "];
        if(bullet!=list){[html appendString:bullet?@"<ul>":@"</ul>"];list=bullet;}
        if(!row.length)continue;
        if(bullet){
            [html appendFormat:@"<li>%@</li>",InlineMarkdown([row substringFromIndex:2])];
        }else if([row hasPrefix:@"#"]){
            NSString *heading=[row stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]];
            [html appendFormat:@"<h2>%@</h2>",InlineMarkdown(heading)];
        }else if([row hasPrefix:@"<"]&&![row hasPrefix:@"<http"]){
            [html appendString:row];
        }else{
            [html appendFormat:@"<p>%@</p>",InlineMarkdown(row)];
        }
    }
    if(list)[html appendString:@"</ul>"];
    return html;
}
NSDictionary *JSONObject(NSData *data) {
    id value=data.length&&data.length<=1024*1024?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    return [value isKindOfClass:NSDictionary.class]?value:nil;
}
NSString *Bounded(NSString *text, NSUInteger limit) {
    if(text.length<=limit)return text;
    NSRange boundary=[text rangeOfComposedCharacterSequenceAtIndex:limit];
    return [text substringToIndex:boundary.location];
}
NSDictionary *ReleaseContent(NSString *tag, NSString *notes, NSString *download) {
    if(!ParseVersion(tag))return nil;
    NSURL *url=[NSURL URLWithString:download];
    if(!WebURL(url)||![url.scheme.lowercaseString isEqualToString:@"https"])
        download=[ReleasesPage stringByAppendingFormat:@"/tag/%@",tag];
    return @{@"tag":tag,@"notes":Bounded(StripComments(notes),32000),@"download":download};
}
}

@interface DGNewsPage : UIViewController <WKNavigationDelegate,UIAdaptivePresentationControllerDelegate>
@property(nonatomic) BOOL announcement;
@property(nonatomic,copy) NSString *body,*message,*download,*acknowledgement,*releaseTag;
@property(nonatomic,copy) dispatch_block_t didDismiss;
@property(nonatomic,strong) NSURL *baseURL;
@end

@implementation DGNewsPage {
    WKWebView *_webView;
    BOOL _initialLoad;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=DGPageBackground();
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    WKWebViewConfiguration *configuration=[WKWebViewConfiguration new];
    configuration.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    configuration.defaultWebpagePreferences.allowsContentJavaScript=NO;
    _webView=[[WKWebView alloc]initWithFrame:CGRectZero configuration:configuration];
    _webView.navigationDelegate=self;
    _webView.opaque=NO;
    _webView.backgroundColor=UIColor.clearColor;
    _webView.scrollView.backgroundColor=UIColor.clearColor;
    _webView.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:_webView];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_webView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_webView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [_webView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_webView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
    ]];
    NSMutableString *html=[NSMutableString stringWithString:
        @"<!doctype html><html lang='zh-CN'><head><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width, initial-scale=1'>"
        "<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; style-src 'unsafe-inline' https:; img-src data: https:; base-uri 'none'; form-action 'none'\">"
        "<style>:root{color-scheme:light dark}body{font: -apple-system-body; font-family:-apple-system,sans-serif;"
        "font-size:clamp(16px,1.05rem,22px);line-height:1.55;padding:12px 22px 28px;margin:0;overflow-wrap:anywhere;color:CanvasText}"
        "p,ul,ol{margin:.65em 0}li+li{margin-top:.35em}h2{font-size:1.15em}img{max-width:100%;height:auto}"
        "a{color:#236bce}a.download{display:inline-block;margin-top:12px;padding:10px 14px;border-radius:10px;"
        "background:#236bce;color:white;text-decoration:none}@media(prefers-color-scheme:dark){a{color:#82b5ff}}</style></head><body>"];
    if(self.message.length)[html appendFormat:@"<p>%@</p>",EscapeHTML(self.message)];
    if(self.body.length)[html appendString:Markup(self.body)];
    if(self.download.length)[html appendFormat:@"<a class='download' href=\"%@\">打开下载页</a>",EscapeHTML(self.download)];
    [html appendString:@"</body></html>"];
    _initialLoad=YES;
    [_webView loadHTMLString:html baseURL:self.baseURL];
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url=action.request.URL;
    if(action.navigationType==WKNavigationTypeLinkActivated&&WebURL(url)){
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }else if(_initialLoad&&action.navigationType==WKNavigationTypeOther&&action.targetFrame.isMainFrame){
        _initialLoad=NO;
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }
    decisionHandler(WKNavigationActionPolicyCancel);
}
- (void)acknowledge {
    if(self.announcement&&self.acknowledgement.length)
        [NSUserDefaults.standardUserDefaults setObject:self.acknowledgement forKey:SeenAnnouncement];
}
- (void)notifyDismissal {
    if(self.didDismiss)self.didDismiss();
    [NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    [self acknowledge];
    [self notifyDismissal];
}
- (void)close {
    [self acknowledge];
    [self dismissViewControllerAnimated:YES completion:^{[self notifyDismissal];}];
}
@end

typedef void (^DGNewsReply)(NSData *,NSInteger);
typedef void (^DGReleaseCheck)(BOOL);

@interface DGNewsStore : NSObject
@property(nonatomic,copy) NSDictionary *content;
@property(nonatomic,weak) DGNewsPage *page;
@property(nonatomic) BOOL refreshing;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSMutableSet<NSString *> *shownUpdates;
@property(nonatomic,strong) NSMutableArray *checkCompletions;
- (void)refresh;
@end

@implementation DGNewsStore
- (instancetype)init {
    if((self=[super init])){
        _content=[NSUserDefaults.standardUserDefaults dictionaryForKey:CacheKey]?:@{};
        _shownUpdates=[NSMutableSet set];
        _checkCompletions=[NSMutableArray array];
        NSURLSessionConfiguration *options=NSURLSessionConfiguration.ephemeralSessionConfiguration;
        options.timeoutIntervalForRequest=6;
        options.timeoutIntervalForResource=10;
        options.HTTPShouldSetCookies=NO;
        _session=[NSURLSession sessionWithConfiguration:options];
    }
    return self;
}
- (void)fetch:(NSURL *)url accept:(NSString *)type reply:(DGNewsReply)reply {
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:6];
    if(type)[request setValue:type forHTTPHeaderField:@"Accept"];
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSInteger status=[response isKindOfClass:NSHTTPURLResponse.class]?((NSHTTPURLResponse *)response).statusCode:0;
        if(error)status=0;
        dispatch_async(dispatch_get_main_queue(),^{reply(data,status);});
    }]resume];
}
- (void)finish:(NSDictionary *)content releaseLoaded:(BOOL)loaded {
    self.refreshing=NO;
    self.content=content.copy;
    [NSUserDefaults.standardUserDefaults setObject:self.content forKey:CacheKey];
    NSArray *checks=self.checkCompletions.copy;
    [self.checkCompletions removeAllObjects];
    for(DGReleaseCheck check in checks)check(loaded);
    [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
}
- (void)refreshGitHub {
    NSMutableDictionary *result=self.content.mutableCopy;
    dispatch_group_t pending=dispatch_group_create();
    __block BOOL releaseLoaded=NO;
    void (^saveAnnouncement)(NSData *,NSInteger)=^(NSData *data,NSInteger status){
        if(status==404){
            result[@"announcement"]=@"";
            [result removeObjectForKey:@"announcementBase"];
        }else if(status==200&&data.length<=65536){
            NSString *body=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
            if(body){
                result[@"announcement"]=StripComments(body);
                result[@"announcementBase"]=AnnouncementURL;
            }
        }
    };
    dispatch_group_enter(pending);
    [self fetch:[NSURL URLWithString:AnnouncementURL] accept:nil reply:^(NSData *data,NSInteger status){
        if(status==200){saveAnnouncement(data,status);dispatch_group_leave(pending);return;}
        [self fetch:[NSURL URLWithString:AnnouncementAPI] accept:@"application/vnd.github.raw+json"
            reply:^(NSData *fallback,NSInteger code){saveAnnouncement(fallback,code);dispatch_group_leave(pending);}];
    }];
    dispatch_group_enter(pending);
    [self fetch:[NSURL URLWithString:ReleasesAPI] accept:@"application/vnd.github+json" reply:^(NSData *data,NSInteger status){
        NSDictionary *release=status==200?JSONObject(data):nil;
        if(release&&![release[@"draft"]boolValue]&&![release[@"prerelease"]boolValue]){
            NSDictionary *parsed=ReleaseContent(StringValue(release[@"tag_name"]),StringValue(release[@"body"]),@"");
            if(parsed){
                [result addEntriesFromDictionary:parsed];
                [result removeObjectForKey:@"releaseBase"];
                releaseLoaded=YES;
            }
        }
        dispatch_group_leave(pending);
    }];
    dispatch_group_notify(pending,dispatch_get_main_queue(),^{[self finish:result releaseLoaded:releaseLoaded];});
}
- (void)refresh {
    if(self.refreshing)return;
    self.refreshing=YES;
    NSURL *mirror=[NSURL URLWithString:[NSUserDefaults.standardUserDefaults stringForKey:DGNewsMirrorKey]?:@""];
    if(!WebURL(mirror)||![mirror.scheme.lowercaseString isEqualToString:@"https"]){[self refreshGitHub];return;}
    [self fetch:mirror accept:@"application/json" reply:^(NSData *data,NSInteger status){
        NSDictionary *document=status==200?JSONObject(data):nil;
        id announcement=document[@"announcement"];
        id release=document[@"release"];
        NSDictionary *notes=[release isKindOfClass:NSDictionary.class]
            ?ReleaseContent(StringValue(release[@"version"]),StringValue(release[@"notes"]),StringValue(release[@"download"])):nil;
        if(![announcement isKindOfClass:NSString.class]||(!notes&&release!=NSNull.null)){
            [self refreshGitHub];
            return;
        }
        NSMutableDictionary *content=notes.mutableCopy?:[NSMutableDictionary dictionary];
        content[@"announcement"]=Bounded(StripComments(announcement),65536);
        content[@"announcementBase"]=mirror.absoluteString;
        content[@"releaseBase"]=mirror.absoluteString;
        [self finish:content releaseLoaded:YES];
    }];
}
@end

static DGNewsStore *News() {
    static DGNewsStore *store;
    static dispatch_once_t once;
    dispatch_once(&once,^{store=[DGNewsStore new];});
    return store;
}
static BOOL CanPresent(UIViewController *host) {
    return host.viewIfLoaded.window&&!host.presentedViewController&&!host.isBeingDismissed&&
           !host.transitionCoordinator&&UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
static BOOL Present(UIViewController *host, BOOL announcement) {
    DGNewsStore *store=News();
    if(store.page||!CanPresent(host))return NO;

    NSDictionary *content=store.content;
    DGNewsPage *page=[DGNewsPage new];
    page.announcement=announcement;
    if(announcement){
        page.title=@"公告";
        page.body=StringValue(content[@"announcement"]);
        page.acknowledgement=Fingerprint(page.body);
        NSString *base=StringValue(content[@"announcementBase"]);
        page.baseURL=[NSURL URLWithString:base.length?base:AnnouncementURL];
        if(!page.body.length)page.message=@"暂无公告";
    }else{
        NSString *tag=StringValue(content[@"tag"]);
        if(!IsUpdate(tag))return NO;
        NSString *version=[tag hasPrefix:@"v"]?[tag substringFromIndex:1]:tag;
        page.title=[@"新版本 " stringByAppendingString:version];
        page.message=[@"当前版本 " stringByAppendingString:InstalledVersion()];
        page.body=StringValue(content[@"notes"]);
        page.download=StringValue(content[@"download"]);
        if(!WebURL([NSURL URLWithString:page.download]))page.download=[ReleasesPage stringByAppendingFormat:@"/tag/%@",tag];
        NSString *base=StringValue(content[@"releaseBase"]);
        page.baseURL=[NSURL URLWithString:base.length?base:page.download];
        page.releaseTag=tag;
        [store.shownUpdates addObject:tag];
    }
    store.page=page;
    __weak DGNewsStore *weakStore=store;
    page.didDismiss=^{weakStore.page=nil;};
    UINavigationController *navigation=[[UINavigationController alloc]initWithRootViewController:page];
    navigation.modalPresentationStyle=UIModalPresentationPageSheet;
    navigation.sheetPresentationController.detents=@[UISheetPresentationControllerDetent.largeDetent];
    navigation.sheetPresentationController.prefersGrabberVisible=YES;
    navigation.presentationController.delegate=page;
    [host presentViewController:navigation animated:YES completion:nil];
    return YES;
}
void DGStartAppNews(void) {
    DGNewsStore *store=News();
    if(store.timer)return;
    [store.shownUpdates removeAllObjects];
    if(store.page.releaseTag.length)[store.shownUpdates addObject:store.page.releaseTag];
    store.timer=[NSTimer timerWithTimeInterval:300 repeats:YES block:^(NSTimer *timer){[store refresh];}];
    [NSRunLoop.mainRunLoop addTimer:store.timer forMode:NSRunLoopCommonModes];
    [store refresh];
    [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
}
void DGStopAppNews(void) {
    DGNewsStore *store=News();
    [store.timer invalidate];
    store.timer=nil;
}
BOOL DGPresentAppNewsIfNeeded(UIViewController *host) {
    DGNewsStore *store=News();
    NSString *announcement=Fingerprint(StringValue(store.content[@"announcement"]));
    NSString *seen=[NSUserDefaults.standardUserDefaults stringForKey:SeenAnnouncement];
    if(announcement.length&&![announcement isEqualToString:seen])return Present(host,YES);
    NSString *tag=StringValue(store.content[@"tag"]);
    if(![store.shownUpdates containsObject:tag]&&IsUpdate(tag))return Present(host,NO);
    return NO;
}
void DGShowAnnouncement(UIViewController *host) {
    Present(host,YES);
}
void DGCheckAppUpdate(UIViewController *host) {
    DGNewsStore *store=News();
    __weak UIViewController *weak=host;
    DGReleaseCheck complete=^(BOOL loaded){
        UIViewController *page=weak;
        if(!CanPresent(page))return;
        if(IsUpdate(StringValue(store.content[@"tag"]))){Present(page,NO);return;}
        DGToast(page,loaded?@"当前已是最新版本":@"暂时无法检查更新，请稍后再试");
    };
    [store.checkCompletions addObject:[complete copy]];
    [store refresh];
}
