#import "DGAppNews.h"
#import "DGAppearance.h"
#import <CommonCrypto/CommonDigest.h>
#include <array>
#include <charconv>
#include <optional>
#include <string_view>

NSNotificationName const DGAppNewsChanged=@"DGAppNewsChanged";

namespace {
NSString *const AnnouncementURL=@"https://raw.githubusercontent.com/yc2334756386-tech/DouGlass/main/docs/announcement.md";
NSString *const ReleasesAPI=@"https://api.github.com/repos/yc2334756386-tech/DouGlass/releases/latest";
NSString *const ReleasesPage=@"https://github.com/yc2334756386-tech/DouGlass/releases";
NSString *const CacheKey=@"douglass.news.content";
NSString *const SeenAnnouncement=@"douglass.news.seenAnnouncement";
NSString *const SeenRelease=@"douglass.news.seenRelease";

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
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@"";
}
NSString *StripComments(NSString *markdown) {
    static NSRegularExpression *comment;
    static dispatch_once_t once;
    dispatch_once(&once,^{comment=[NSRegularExpression regularExpressionWithPattern:@"<!--.*?(?:-->|$)"
        options:NSRegularExpressionDotMatchesLineSeparators error:nil];});
    NSString *text=[comment stringByReplacingMatchesInString:markdown options:0
        range:NSMakeRange(0,markdown.length) withTemplate:@""];
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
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
UILabel *TextLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *label=[UILabel new];
    label.text=text;
    label.textColor=color;
    label.numberOfLines=0;
    label.font=[UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory=YES;
    if([style isEqualToString:UIFontTextStyleHeadline])label.accessibilityTraits|=UIAccessibilityTraitHeader;
    return label;
}
NSString *ReadableLine(NSString *line) {
    static NSRegularExpression *links;
    static dispatch_once_t once;
    dispatch_once(&once,^{links=[NSRegularExpression regularExpressionWithPattern:@"!?\\[([^\\]]+)\\]\\([^)]+\\)"
        options:0 error:nil];});
    line=[links stringByReplacingMatchesInString:line options:0 range:NSMakeRange(0,line.length) withTemplate:@"$1"];
    return [[line stringByReplacingOccurrencesOfString:@"**" withString:@""] stringByReplacingOccurrencesOfString:@"`" withString:@""];
}
void AddMarkdown(UIStackView *stack, NSString *markdown) {
    for(NSString *line in [markdown componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
        NSString *text=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if(!text.length||[text isEqualToString:@"---"])continue;
        UIFontTextStyle style=UIFontTextStyleBody;
        if([text hasPrefix:@"#"]){
            text=[text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]];
            style=UIFontTextStyleHeadline;
        }else if([text hasPrefix:@"- "]||[text hasPrefix:@"* "]){
            text=[@"•  " stringByAppendingString:[text substringFromIndex:2]];
        }
        if(text.length)[stack addArrangedSubview:TextLabel(ReadableLine(text),style,UIColor.labelColor)];
    }
}
}

@interface DGNewsPage : UIViewController <UIAdaptivePresentationControllerDelegate>
@property(nonatomic,copy) NSDictionary *content;
- (void)markRead;
- (void)reloadContent;
@end

@interface DGNewsStore : NSObject
@property(nonatomic,copy) NSDictionary *content;
@property(nonatomic,weak) DGNewsPage *page;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) CFTimeInterval nextCheck;
@property(nonatomic,strong) NSURLSession *session;
- (void)refresh:(BOOL)manual;
@end

@implementation DGNewsPage {
    UIStackView *_stack;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"公告与更新";
    self.view.backgroundColor=DGPageBackground();
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    UIScrollView *scroll=[UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:scroll];
    _stack=[[UIStackView alloc]init];
    _stack.axis=UILayoutConstraintAxisVertical;
    _stack.spacing=9;
    _stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:_stack];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    UILayoutGuide *content=scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [_stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [_stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],
        [_stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
        [_stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-44]
    ]];
    [self reloadContent];
}
- (void)reloadContent {
    if(!self.isViewLoaded)return;
    for(UIView *view in _stack.arrangedSubviews)[view removeFromSuperview];
    NSDictionary *content=self.content;
    NSString *announcement=content[@"announcement"];
    NSString *tag=content[@"tag"];
    [_stack addArrangedSubview:TextLabel([@"当前版本 " stringByAppendingString:InstalledVersion()],
                                        UIFontTextStyleSubheadline,UIColor.secondaryLabelColor)];
    if(announcement.length){
        UILabel *title=TextLabel(@"公告",UIFontTextStyleHeadline,UIColor.labelColor);
        [_stack setCustomSpacing:20 afterView:_stack.arrangedSubviews.lastObject];
        [_stack addArrangedSubview:title];
        AddMarkdown(_stack,announcement);
    }
    if(tag.length){
        const auto remote=ParseVersion(tag);
        const auto installed=ParseVersion(InstalledVersion());
        const BOOL newer=remote&&installed&&*remote>*installed;
        NSString *version=[tag hasPrefix:@"v"]?[tag substringFromIndex:1]:tag;
        UILabel *heading=TextLabel([NSString stringWithFormat:@"%@ %@",newer?@"新版本":@"发行记录",version],
                                    UIFontTextStyleHeadline,UIColor.labelColor);
        [_stack setCustomSpacing:20 afterView:_stack.arrangedSubviews.lastObject];
        [_stack addArrangedSubview:heading];
        AddMarkdown(_stack,content[@"notes"]?:@"");
    }else if(!announcement.length){
        [_stack addArrangedSubview:TextLabel(content?@"暂无公告或发行记录":@"正在检查公告与更新…",
                                            UIFontTextStyleBody,UIColor.secondaryLabelColor)];
    }
    UIButtonConfiguration *configuration=[UIButtonConfiguration tintedButtonConfiguration];
    configuration.title=@"查看 GitHub 下载页";
    UIButton *download=[UIButton buttonWithConfiguration:configuration primaryAction:
        [UIAction actionWithHandler:^(__kindof UIAction *action){
            NSString *url=tag.length?[ReleasesPage stringByAppendingFormat:@"/tag/%@",tag]:ReleasesPage;
            [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil];
        }]];
    [download.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
    [_stack setCustomSpacing:14 afterView:_stack.arrangedSubviews.lastObject];
    [_stack addArrangedSubview:download];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self markRead];
}
- (void)markRead {
    NSUserDefaults *preferences=NSUserDefaults.standardUserDefaults;
    NSString *announcement=Fingerprint(self.content[@"announcement"]);
    if(announcement.length&&![announcement isEqualToString:[preferences stringForKey:SeenAnnouncement]])
        [preferences setObject:announcement forKey:SeenAnnouncement];
    NSString *tag=self.content[@"tag"];
    const auto remote=ParseVersion(tag),installed=ParseVersion(InstalledVersion());
    if(remote&&installed&&*remote>=*installed){
        NSString *key=[NSString stringWithFormat:@"%@|%@",InstalledVersion(),tag];
        if(![key isEqualToString:[preferences stringForKey:SeenRelease]])[preferences setObject:key forKey:SeenRelease];
    }
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    [NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
}
- (void)close {
    [self dismissViewControllerAnimated:YES completion:^{
        [NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
    }];
}
@end

@implementation DGNewsStore
- (instancetype)init {
    if((self=[super init])){
        _content=[NSUserDefaults.standardUserDefaults dictionaryForKey:CacheKey];
        NSURLSessionConfiguration *options=NSURLSessionConfiguration.ephemeralSessionConfiguration;
        options.timeoutIntervalForRequest=7;
        options.timeoutIntervalForResource=12;
        options.HTTPShouldSetCookies=NO;
        _session=[NSURLSession sessionWithConfiguration:options];
    }
    return self;
}
- (void)refresh:(BOOL)manual {
    if(self.refreshing||(!manual&&CACurrentMediaTime()<self.nextCheck))return;
    self.refreshing=YES;
    NSMutableDictionary *result=[self.content mutableCopy]?:[NSMutableDictionary dictionary];
    dispatch_group_t group=dispatch_group_create();
    __block BOOL refreshed=NO;
    dispatch_group_enter(group);
    [[self.session dataTaskWithURL:[NSURL URLWithString:AnnouncementURL]
        completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if(!error&&[(NSHTTPURLResponse *)response statusCode]==200&&data.length<=32768){
                NSString *markdown=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
                if(markdown){
                    result[@"announcement"]=StripComments(markdown);
                    refreshed=YES;
                }
            }else if(!error&&[(NSHTTPURLResponse *)response statusCode]==404){
                result[@"announcement"]=@"";
            }
            dispatch_group_leave(group);
        });
    }]resume];

    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:ReleasesAPI]];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    dispatch_group_enter(group);
    [[self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        NSDictionary *release=nil;
        if(!error&&[(NSHTTPURLResponse *)response statusCode]==200&&data.length&&data.length<=1024*1024){
            id parsed=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if([parsed isKindOfClass:NSDictionary.class])release=parsed;
        }
        NSString *tag=[release[@"tag_name"] isKindOfClass:NSString.class]?release[@"tag_name"]:nil;
        NSString *notes=[release[@"body"] isKindOfClass:NSString.class]?release[@"body"]:@"";
        dispatch_async(dispatch_get_main_queue(),^{
            if(ParseVersion(tag)&&![release[@"draft"]boolValue]&&![release[@"prerelease"]boolValue]){
                result[@"tag"]=tag;
                result[@"notes"]=notes.length>16000?[notes substringToIndex:16000]:notes;
                refreshed=YES;
            }
            dispatch_group_leave(group);
        });
    }]resume];
    dispatch_group_notify(group,dispatch_get_main_queue(),^{
        self.refreshing=NO;
        self.nextCheck=CACurrentMediaTime()+(refreshed?900:60);
        self.content=result.copy;
        if(refreshed)[NSUserDefaults.standardUserDefaults setObject:self.content forKey:CacheKey];
        self.page.content=self.content;
        [self.page reloadContent];
        if(self.page.viewIfLoaded.window&&!self.page.navigationController.isBeingDismissed)[self.page markRead];
        [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
    });
}
@end

static DGNewsStore *News() {
    static DGNewsStore *store;
    static dispatch_once_t once;
    dispatch_once(&once,^{store=[DGNewsStore new];});
    return store;
}
static BOOL Present(UIViewController *host, BOOL manual) {
    DGNewsStore *store=News();
    if(store.page||host.presentedViewController||host.isBeingDismissed||!host.viewIfLoaded.window||
       UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return NO;
    NSDictionary *content=store.content;
    NSString *announcement=Fingerprint(content[@"announcement"]);
    NSString *tag=content[@"tag"];
    NSUserDefaults *preferences=NSUserDefaults.standardUserDefaults;
    const auto installed=ParseVersion(InstalledVersion()), remote=ParseVersion(tag);
    NSString *releaseKey=remote&&installed&&*remote>=*installed
        ?[NSString stringWithFormat:@"%@|%@",InstalledVersion(),tag]:nil;
    const BOOL newAnnouncement=announcement.length&&![announcement isEqualToString:[preferences stringForKey:SeenAnnouncement]];
    const BOOL newRelease=releaseKey.length&&![releaseKey isEqualToString:[preferences stringForKey:SeenRelease]];
    if(!manual&&!newAnnouncement&&!newRelease)return NO;
    DGNewsPage *page=[DGNewsPage new];
    page.content=content;
    store.page=page;
    UINavigationController *navigation=[[UINavigationController alloc]initWithRootViewController:page];
    navigation.modalPresentationStyle=UIModalPresentationPageSheet;
    navigation.sheetPresentationController.detents=@[UISheetPresentationControllerDetent.largeDetent];
    navigation.sheetPresentationController.prefersGrabberVisible=YES;
    navigation.presentationController.delegate=page;
    [host presentViewController:navigation animated:YES completion:nil];
    if(manual)[store refresh:YES];
    return YES;
}
void DGRefreshAppNews(void) {[News() refresh:NO];}
BOOL DGPresentAppNewsIfNeeded(UIViewController *host) {
    DGNewsStore *store=News();
    if(store.refreshing||!store.nextCheck)return NO;
    return Present(host,NO);
}
void DGShowAppNews(UIViewController *host) {Present(host,YES);}
