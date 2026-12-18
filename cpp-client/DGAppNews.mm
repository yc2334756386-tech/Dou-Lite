#import "DGAppNews.h"
#import "DGCommon.h"
#import <WebKit/WebKit.h>
#import <CommonCrypto/CommonDigest.h>
#include <array>
#include <charconv>
#include <optional>
#include <string_view>

NSNotificationName const DGAppNewsChanged=@"DGAppNewsChanged";
NSNotificationName const DGAppNewsWillPresent=@"DGAppNewsWillPresent";

namespace {
NSString *const HostedAnnouncementURL=@"https://yuyunapi.online/announcement.json";
NSString *const HostedReleasesURL=@"https://yuyunapi.online/releases/";
NSString *const AnnouncementURL=@"https://raw.githubusercontent.com/yc2334756386-tech/DouGlass/main/docs/announcement.md";
NSString *const AnnouncementAPI=@"https://api.github.com/repos/yc2334756386-tech/DouGlass/contents/docs/announcement.md";
NSString *const ReleasesAPI=@"https://api.github.com/repos/yc2334756386-tech/DouGlass/releases/latest";
NSString *const ReleasesPage=@"https://github.com/yc2334756386-tech/DouGlass/releases";
NSString *const CacheKey=@"douglass.news.content";
NSString *const SeenAnnouncement=@"douglass.news.seenAnnouncement";
NSString *const ProjectURL=@"https://github.com/yc2334756386-tech/DouGlass";
NSString *const ProjectPromptURL=@"https://raw.githubusercontent.com/yc2334756386-tech/DouGlass/dou-lite-star/star-prompt.json";
NSString *const ProjectPromptAPI=@"https://api.github.com/repos/yc2334756386-tech/DouGlass/contents/star-prompt.json?ref=dou-lite-star";
NSString *const ProjectPromptDisabled=@"douglass.news.projectPromptDisabled";
NSString *const SeenProjectPrompt=@"douglass.news.seenProjectPrompt";
BOOL ProjectPromptPending=NO;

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
    NSMutableString *html=[NSMutableString string];
    NSString *rawElement=nil;
    BOOL list=NO,fenced=NO;
    for(NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
        NSString *row=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *lower=row.lowercaseString;
        if(!fenced&&!rawElement){
            if([lower hasPrefix:@"<style>"]||[lower hasPrefix:@"<style "])rawElement=@"style";
            if([lower hasPrefix:@"<script>"]||[lower hasPrefix:@"<script "])rawElement=@"script";
        }
        if(rawElement){
            if(list){[html appendString:@"</ul>"];list=NO;}
            [html appendFormat:@"%@\n",line];
            if([lower containsString:[NSString stringWithFormat:@"</%@>",rawElement]])rawElement=nil;
            continue;
        }
        if([row hasPrefix:@"\x60\x60\x60"]||[row hasPrefix:@"~~~"]){
            if(list){[html appendString:@"</ul>"];list=NO;}
            [html appendString:fenced?@"</code></pre>":@"<pre><code>"];
            fenced=!fenced;
            continue;
        }
        if(fenced){[html appendFormat:@"%@\n",EscapeHTML(line)];continue;}
        BOOL bullet=[row hasPrefix:@"- "]||[row hasPrefix:@"* "];
        if(bullet!=list){[html appendString:bullet?@"<ul>":@"</ul>"];list=bullet;}
        if(!row.length)continue;
        if(bullet){
            [html appendFormat:@"<li>%@</li>",InlineMarkdown([row substringFromIndex:2])];
        }else if([row hasPrefix:@"#"]){
            NSString *heading=[row stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# "]];
            [html appendFormat:@"<h2>%@</h2>",InlineMarkdown(heading)];
        }else if([row hasPrefix:@"<"]&&![row hasPrefix:@"<http"]){
            [html appendFormat:@"%@\n",line];
        }else{
            [html appendFormat:@"<p>%@</p>",InlineMarkdown(row)];
        }
    }
    if(list)[html appendString:@"</ul>"];
    if(fenced)[html appendString:@"</code></pre>"];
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
NSString *ReleasePage(NSString *tag) {
    return [ReleasesPage stringByAppendingFormat:@"/tag/%@",tag];
}
NSURL *ReleasePackageURL(NSString *tag, NSURL *url) {
    if(!ParseVersion(tag)||!WebURL(url)||![url.scheme.lowercaseString isEqualToString:@"https"]||
       url.query||url.fragment||(url.port&&url.port.integerValue!=443))return nil;
    NSString *version=[tag hasPrefix:@"v"]?[tag substringFromIndex:1]:tag;
    NSString *filename=[NSString stringWithFormat:@"DouGlass-%@-unsigned.ipa",version];
    NSString *path=[NSString stringWithFormat:@"/downloads/%@/%@",tag,filename];
    if([url.host.lowercaseString isEqualToString:@"yuyunapi.online"]&&[url.path isEqualToString:path])return url;
    path=[NSString stringWithFormat:@"/yc2334756386-tech/DouGlass/releases/download/%@/%@",tag,filename];
    return [url.host.lowercaseString isEqualToString:@"github.com"]&&[url.path isEqualToString:path]?url:nil;
}
NSURL *HostedRelease(NSString *name) {
    return [NSURL URLWithString:[HostedReleasesURL stringByAppendingFormat:@"%@.json",name]];
}
NSDictionary *ReadHostedRelease(NSData *data, NSInteger status) {
    NSDictionary *release=status==200?JSONObject(data):nil;
    if(!release)return nil;
    return ReleaseContent(StringValue(release[@"tag"]),StringValue(release[@"notes"]),StringValue(release[@"download"]));
}
}

static NSString *const NewsPolicy=@"<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline' https:; style-src 'unsafe-inline' https:; img-src data: https: blob:; font-src data: https:; media-src https: data: blob:; connect-src https:; object-src 'none'; base-uri 'none'; form-action 'none'\">";
static NSString *const FixedViewport=@"<meta name='viewport' content='width=device-width, initial-scale=1, minimum-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover'>"
    "<style>html{touch-action:manipulation}</style>";
static BOOL StandaloneNewsHTML(NSString *html) {
    NSString *start=[html stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    return [start hasPrefix:@"<!doctype html"]||[start hasPrefix:@"<html"];
}
static NSString *NewsHTML(NSString *body, NSString *message, BOOL compact, BOOL fixedViewport) {
    NSString *trimmed=[body stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(StandaloneNewsHTML(trimmed)){
        NSString *headContent=NewsPolicy;
        if(fixedViewport){
            trimmed=ReplacePattern(trimmed,@"<meta\\b(?=[^>]*\\sname\\s*=\\s*(?:\"viewport\"|'viewport'|viewport(?=[\\s/>])))[^>]*>",
                                   @"",NSRegularExpressionCaseInsensitive);
            headContent=[headContent stringByAppendingString:FixedViewport];
        }
        NSRange head=[trimmed rangeOfString:@"<head(?:\\s[^>]*)?>"
            options:NSRegularExpressionSearch|NSCaseInsensitiveSearch];
        NSMutableString *document=trimmed.mutableCopy;
        if(head.location!=NSNotFound)[document insertString:headContent atIndex:NSMaxRange(head)];
        else{
            NSRange root=[trimmed rangeOfString:@"<html(?:\\s[^>]*)?>"
                options:NSRegularExpressionSearch|NSCaseInsensitiveSearch];
            NSString *policyHead=[NSString stringWithFormat:@"<head>%@</head>",headContent];
            [document insertString:policyHead atIndex:root.location==NSNotFound?0:NSMaxRange(root)];
        }
        return document;
    }
    NSMutableString *html=[NSMutableString stringWithString:
        @"<!doctype html><html lang='zh-CN'><head><meta charset='utf-8'>"];
    [html appendString:NewsPolicy];
    [html appendString:fixedViewport?FixedViewport:@"<meta name='viewport' content='width=device-width, initial-scale=1'>"];
    [html appendString:@"<style>:root{color-scheme:light dark}body{font: -apple-system-body;font-family:-apple-system,sans-serif;"
        "font-size:clamp(16px,1.05rem,22px);line-height:1.55;padding:16px 22px 28px;margin:0;overflow-wrap:anywhere;color:CanvasText}"
        "p,ul,ol{margin:.65em 0}li+li{margin-top:.35em}h2{font-size:1.15em}img{max-width:100%;height:auto}"
        "a{color:#236bce}@media(prefers-color-scheme:dark){a{color:#82b5ff}}"];
    if(compact)[html appendString:@"body{font-size:clamp(14px,.9rem,19px);padding:0}"
        "ul,ol{padding-inline-start:1.2em}body>:first-child{margin-top:0}body>:last-child{margin-bottom:0}"];
    [html appendString:@"</style></head><body>"];
    if(message.length)[html appendFormat:@"<p>%@</p>",EscapeHTML(message)];
    if(body.length)[html appendString:Markup(body)];
    [html appendString:@"</body></html>"];
    return html;
}

@interface DGNewsPage : UIViewController <WKNavigationDelegate,WKUIDelegate>
@property(nonatomic,copy) NSString *body,*message,*download,*acknowledgement;
@property(nonatomic,copy) dispatch_block_t didDismiss;
@property(nonatomic,strong) NSURL *baseURL;
@property(nonatomic) BOOL updatePrompt,announcement,projectPrompt;
@property(nonatomic) BOOL previewProjectPrompt,firstInstallProjectPrompt;
@end

@implementation DGNewsPage {
    WKWebView *_webView;
    BOOL _initialLoad,_closing;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if(!self.announcement||!animated||UIAccessibilityIsReduceMotionEnabled())return;
    self.view.alpha=0;
    self.view.transform=CGAffineTransformMakeTranslation(0,16);
    [UIView animateWithDuration:.34 delay:0 options:UIViewAnimationOptionCurveEaseOut|UIViewAnimationOptionBeginFromCurrentState
        animations:^{self.view.alpha=1;self.view.transform=CGAffineTransformIdentity;} completion:nil];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=self.updatePrompt?[UIColor colorWithWhite:0 alpha:.22]:DGPageBackground();
    self.view.accessibilityViewIsModal=YES;
    if(self.projectPrompt){[self layoutUpdatePrompt];return;}
    WKWebViewConfiguration *configuration=[WKWebViewConfiguration new];
    configuration.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    configuration.defaultWebpagePreferences.allowsContentJavaScript=YES;
    configuration.ignoresViewportScaleLimits=NO;
    configuration.allowsInlineMediaPlayback=YES;
    configuration.allowsPictureInPictureMediaPlayback=NO;
    configuration.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeAudio;
    _webView=[[WKWebView alloc]initWithFrame:CGRectZero configuration:configuration];
    _webView.navigationDelegate=self;
    _webView.UIDelegate=self;
    _webView.opaque=NO;
    _webView.backgroundColor=UIColor.clearColor;
    _webView.scrollView.backgroundColor=UIColor.clearColor;
    if(self.announcement)_webView.scrollView.pinchGestureRecognizer.enabled=NO;
    if(self.updatePrompt&&StandaloneNewsHTML(self.body))_webView.pageZoom=.9;
    _webView.translatesAutoresizingMaskIntoConstraints=NO;
    if(self.updatePrompt)[self layoutUpdatePrompt];
    else [self layoutFullPage];
    _initialLoad=YES;
    [_webView loadHTMLString:NewsHTML(self.body?:@"",self.updatePrompt?nil:self.message,self.updatePrompt,self.announcement)
                    baseURL:self.baseURL];
}
- (void)layoutUpdatePrompt {
    UIVisualEffectView *panel=Glass(28);
    panel.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:panel];

    UILabel *title=Label(18,UIFontWeightSemibold);
    title.text=self.title;
    title.textAlignment=NSTextAlignmentCenter;
    title.adjustsFontForContentSizeCategory=YES;
    title.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:title.font];
    title.adjustsFontSizeToFitWidth=YES;
    title.minimumScaleFactor=.7;
    title.accessibilityTraits|=UIAccessibilityTraitHeader;
    UILabel *message=Label(14,UIFontWeightRegular);
    message.text=self.projectPrompt?self.body:self.message;
    message.numberOfLines=self.projectPrompt?0:1;
    message.textAlignment=NSTextAlignmentCenter;
    message.textColor=UIColor.secondaryLabelColor;
    message.adjustsFontForContentSizeCategory=YES;
    message.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];

    UIConfigurationTextAttributesTransformer actionText=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *incoming){
        NSMutableDictionary *attributes=incoming.mutableCopy;
        attributes[NSFontAttributeName]=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
            scaledFontForFont:[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]];
        return attributes;
    };
    UIButtonConfiguration *closeStyle=[UIButtonConfiguration grayButtonConfiguration];
    closeStyle.title=@"关闭";
    closeStyle.titleTextAttributesTransformer=actionText;
    closeStyle.cornerStyle=UIButtonConfigurationCornerStyleCapsule;
    closeStyle.baseForegroundColor=UIColor.labelColor;
    UIButton *close=[UIButton buttonWithConfiguration:closeStyle primaryAction:nil];
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    UIButtonConfiguration *downloadStyle=[UIButtonConfiguration filledButtonConfiguration];
    downloadStyle.title=self.projectPrompt?@"前往项目主页":@"前往下载";
    downloadStyle.titleTextAttributesTransformer=actionText;
    downloadStyle.cornerStyle=UIButtonConfigurationCornerStyleCapsule;
    UIButton *download=[UIButton buttonWithConfiguration:downloadStyle primaryAction:nil];
    [download addTarget:self action:@selector(openDownload) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *actions=[[UIStackView alloc]initWithArrangedSubviews:@[close,download]];
    actions.distribution=UIStackViewDistributionFillEqually;
    actions.spacing=10;

    UIStackView *content=[[UIStackView alloc]initWithArrangedSubviews:self.projectPrompt?@[title,message,actions]:@[title,message,_webView,actions]];
    if(self.projectPrompt){
        UIImageView *star=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"star.fill"]];
        star.tintColor=UIColor.systemYellowColor;
        star.contentMode=UIViewContentModeScaleAspectFit;
        [star.heightAnchor constraintEqualToConstant:42].active=YES;
        [content insertArrangedSubview:star atIndex:0];
        UIButton *never=[UIButton buttonWithType:UIButtonTypeSystem];
        [never setTitle:@"不再提醒" forState:UIControlStateNormal];
        never.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        never.titleLabel.adjustsFontForContentSizeCategory=YES;
        never.tintColor=UIColor.secondaryLabelColor;
        [never addTarget:self action:@selector(stopProjectPrompts) forControlEvents:UIControlEventTouchUpInside];
        [never.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
        [content addArrangedSubview:never];
        if(!UIAccessibilityIsReduceMotionEnabled()){
            CAKeyframeAnimation *jump=[CAKeyframeAnimation animationWithKeyPath:@"transform.translation.y"];
            jump.values=@[@0,@-10,@0,@-4,@0,@0];
            jump.keyTimes=@[@0,@.16,@.34,@.46,@.58,@1];
            jump.duration=1.9;
            jump.repeatCount=HUGE_VALF;
            [star.layer addAnimation:jump forKey:@"project.star"];
        }
    }
    content.axis=UILayoutConstraintAxisVertical;
    content.spacing=8;
    [content setCustomSpacing:14 afterView:message];
    if(_webView)[content setCustomSpacing:14 afterView:_webView];
    [title setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [message setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    content.translatesAutoresizingMaskIntoConstraints=NO;
    [panel.contentView addSubview:content];
    _webView.scrollView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;

    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *preferredWidth=[panel.widthAnchor constraintEqualToConstant:360];
    NSLayoutConstraint *preferredHeight=[panel.heightAnchor constraintEqualToConstant:304];
    preferredWidth.priority=UILayoutPriorityDefaultHigh;
    preferredHeight.priority=UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [panel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [panel.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [panel.leadingAnchor constraintGreaterThanOrEqualToAnchor:safe.leadingAnchor constant:22],
        [panel.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-22],
        [panel.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:12],
        [panel.bottomAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-12],
        preferredWidth,
        [content.topAnchor constraintEqualToAnchor:panel.contentView.topAnchor constant:18],
        [content.bottomAnchor constraintEqualToAnchor:panel.contentView.bottomAnchor constant:-16],
        [content.leadingAnchor constraintEqualToAnchor:panel.contentView.leadingAnchor constant:18],
        [content.trailingAnchor constraintEqualToAnchor:panel.contentView.trailingAnchor constant:-18],
        [actions.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    preferredHeight.active=!self.projectPrompt;
}
- (void)layoutFullPage {
    [self.view addSubview:_webView];

    UIVisualEffectView *closeGlass=Glass(22);
    closeGlass.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:closeGlass];
    UIButton *close=Symbol(@"xmark",self,@selector(close));
    close.accessibilityLabel=@"关闭";
    close.translatesAutoresizingMaskIntoConstraints=NO;
    [closeGlass.contentView addSubview:close];

    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    // Standalone HTML owns the whole canvas. Standard notes use the safe area
    // so text wraps and scrolls independently of the floating close button.
    BOOL standalone=StandaloneNewsHTML(self.body);
    [NSLayoutConstraint activateConstraints:@[
        [_webView.topAnchor constraintEqualToAnchor:standalone?self.view.topAnchor:closeGlass.bottomAnchor
                                            constant:standalone?0:4],
        [_webView.bottomAnchor constraintEqualToAnchor:standalone?self.view.bottomAnchor:safe.bottomAnchor],
        [_webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [closeGlass.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [closeGlass.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [closeGlass.widthAnchor constraintEqualToConstant:44],
        [closeGlass.heightAnchor constraintEqualToConstant:44],
        [close.leadingAnchor constraintEqualToAnchor:closeGlass.contentView.leadingAnchor],
        [close.trailingAnchor constraintEqualToAnchor:closeGlass.contentView.trailingAnchor],
        [close.topAnchor constraintEqualToAnchor:closeGlass.contentView.topAnchor],
        [close.bottomAnchor constraintEqualToAnchor:closeGlass.contentView.bottomAnchor]
    ]];
    if(!standalone&&!self.announcement){
        UILabel *title=Label(19,UIFontWeightSemibold);
        title.text=self.title;
        title.accessibilityTraits|=UIAccessibilityTraitHeader;
        title.translatesAutoresizingMaskIntoConstraints=NO;
        [self.view addSubview:title];
        [NSLayoutConstraint activateConstraints:@[
            [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22],
            [title.trailingAnchor constraintLessThanOrEqualToAnchor:closeGlass.leadingAnchor constant:-12],
            [title.centerYAnchor constraintEqualToAnchor:closeGlass.centerYAnchor]
        ]];
    }
    if(standalone)_webView.scrollView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
}
- (void)openDownload {
    NSURL *url=[NSURL URLWithString:self.download];
    if(WebURL(url))[UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}
- (void)stopProjectPrompts {
    if(!self.previewProjectPrompt)[NSUserDefaults.standardUserDefaults setBool:YES forKey:ProjectPromptDisabled];
    [self close];
}
- (BOOL)allowLink:(WKNavigationAction *)action {
    NSURL *url=action.request.URL;
    if(!WebURL(url))return NO;
    NSURL *document=_webView.URL;
    if(url.fragment.length&&document){
        NSURLComponents *link=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
        NSURLComponents *current=[NSURLComponents componentsWithURL:document resolvingAgainstBaseURL:YES];
        link.fragment=nil;
        current.fragment=nil;
        if([link.URL isEqual:current.URL])return YES;
    }
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    return NO;
}
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    BOOL allow=NO;
    if(action.navigationType==WKNavigationTypeLinkActivated)allow=[self allowLink:action];
    else if(_initialLoad&&action.navigationType==WKNavigationTypeOther&&action.targetFrame.isMainFrame){
        _initialLoad=NO;
        allow=YES;
    }
    decisionHandler(allow?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
    forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    if(action.navigationType==WKNavigationTypeLinkActivated)[self allowLink:action];
    return nil;
}
- (void)close {
    if(_closing)return;
    _closing=YES;
    if(self.acknowledgement.length)
        [NSUserDefaults.standardUserDefaults setObject:self.acknowledgement forKey:SeenAnnouncement];
    [_webView stopLoading];
    [_webView pauseAllMediaPlaybackWithCompletionHandler:nil];
    [self dismissViewControllerAnimated:YES completion:^{
        [self->_webView removeFromSuperview];
        self->_webView=nil;
        if(self.didDismiss)self.didDismiss();
        [NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];
    }];
}
@end

typedef void (^DGNewsReply)(NSData *,NSInteger);
typedef void (^DGReleaseCheck)(BOOL);

@interface DGNewsStore : NSObject
@property(nonatomic,copy) NSDictionary *content;
@property(nonatomic,weak) DGNewsPage *page;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic) BOOL refreshingRelease,refreshingAnnouncement,started;
@property(nonatomic) NSTimeInterval releaseCheckedAt,announcementCheckedAt;
@property(nonatomic) NSTimeInterval projectPromptCheckedAt;
@property(nonatomic) NSInteger projectPromptID;
@property(nonatomic) BOOL refreshingProjectPrompt;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSMutableArray *releaseChecks;
- (void)fetch:(NSURL *)url accept:(NSString *)type reply:(DGNewsReply)reply;
- (void)refreshRelease:(DGReleaseCheck)completion;
- (void)refreshAnnouncement;
- (void)refreshProjectPrompt;
@end

@implementation DGNewsStore
- (instancetype)init {
    if((self=[super init])){
        NSDictionary *saved=[NSUserDefaults.standardUserDefaults dictionaryForKey:CacheKey];
        NSMutableDictionary *content=saved.mutableCopy?:[NSMutableDictionary dictionary];
        NSString *announcementBase=StringValue(content[@"announcementBase"]);
        if(![@[AnnouncementURL,HostedAnnouncementURL] containsObject:announcementBase]){
            [content removeObjectForKey:@"announcement"];
            [content removeObjectForKey:@"announcementBase"];
        }
        NSString *releaseBase=StringValue(content[@"releaseBase"]);
        if(releaseBase.length&&![releaseBase hasPrefix:HostedReleasesURL]&&![releaseBase hasPrefix:[ReleasesPage stringByAppendingString:@"/tag/"]]){
            for(NSString *key in @[@"tag",@"notes",@"download",@"releaseBase"])[content removeObjectForKey:key];
        }
        _content=content.copy;
        _releaseChecks=[NSMutableArray array];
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
- (void)merge:(NSDictionary *)values {
    NSMutableDictionary *updated=self.content.mutableCopy;
    [updated addEntriesFromDictionary:values];
    self.content=updated;
    [NSUserDefaults.standardUserDefaults setObject:self.content forKey:CacheKey];
}
- (void)refreshProjectPrompt {
    if(self.refreshingProjectPrompt||[NSUserDefaults.standardUserDefaults boolForKey:ProjectPromptDisabled])return;
    self.refreshingProjectPrompt=YES;
    self.projectPromptCheckedAt=NSProcessInfo.processInfo.systemUptime;
    DGNewsReply finish=^(NSData *data,NSInteger status){
        self.refreshingProjectPrompt=NO;
        id value=status==200&&data.length<=1024?JSONObject(data)[@"id"]:nil;
        NSInteger identifier=[value isKindOfClass:NSNumber.class]?[value integerValue]:0;
        if(identifier<=self.projectPromptID)return;
        self.projectPromptID=identifier;
        if(self.page.firstInstallProjectPrompt){
            self.page.firstInstallProjectPrompt=NO;
            [NSUserDefaults.standardUserDefaults setInteger:identifier forKey:SeenProjectPrompt];
        }
        [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
    };
    [self fetch:[NSURL URLWithString:ProjectPromptURL] accept:@"application/json" reply:^(NSData *data,NSInteger status){
        if(status==200||status==404){finish(data,status);return;}
        [self fetch:[NSURL URLWithString:ProjectPromptAPI] accept:@"application/vnd.github.raw+json" reply:finish];
    }];
}
- (void)refreshAnnouncement {
    if(self.refreshingAnnouncement)return;
    self.refreshingAnnouncement=YES;
    self.announcementCheckedAt=NSProcessInfo.processInfo.systemUptime;
    void (^finish)(NSString *,NSString *)=^(NSString *raw,NSString *base){
        if(raw)[self merge:@{@"announcement":StripComments(raw),@"announcementBase":base}];
        self.refreshingAnnouncement=NO;
        [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
    };
    [self fetch:[NSURL URLWithString:HostedAnnouncementURL] accept:@"application/json" reply:^(NSData *data,NSInteger status){
        NSDictionary *payload=status==200?JSONObject(data):nil;
        if([payload[@"body"] isKindOfClass:NSString.class]){
            finish(Bounded(payload[@"body"],262144),HostedAnnouncementURL);
            return;
        }
        DGNewsReply receive=^(NSData *source,NSInteger code){
            NSString *raw=code==200&&source.length<=262144?[[NSString alloc]initWithData:source encoding:NSUTF8StringEncoding]:nil;
            finish(code==404?@"":raw,AnnouncementURL);
        };
        [self fetch:[NSURL URLWithString:AnnouncementURL] accept:nil reply:^(NSData *source,NSInteger code){
            if(code==200){receive(source,code);return;}
            [self fetch:[NSURL URLWithString:AnnouncementAPI] accept:@"application/vnd.github.raw+json" reply:receive];
        }];
    }];
}
- (void)refreshRelease:(DGReleaseCheck)completion {
    if(completion)[self.releaseChecks addObject:[completion copy]];
    if(self.refreshingRelease)return;
    self.refreshingRelease=YES;
    self.releaseCheckedAt=NSProcessInfo.processInfo.systemUptime;
    void (^finish)(NSDictionary *,NSString *)=^(NSDictionary *parsed,NSString *base){
        if(parsed){
            NSMutableDictionary *values=parsed.mutableCopy;
            values[@"releaseBase"]=base;
            [self merge:values];
        }
        self.refreshingRelease=NO;
        NSArray *checks=self.releaseChecks.copy;
        [self.releaseChecks removeAllObjects];
        for(DGReleaseCheck check in checks)check(parsed!=nil);
        [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
    };
    [self fetch:HostedRelease(@"latest") accept:@"application/json" reply:^(NSData *data,NSInteger status){
        NSDictionary *parsed=ReadHostedRelease(data,status);
        if(parsed){finish(parsed,HostedRelease(parsed[@"tag"]).absoluteString);return;}
        [self fetch:[NSURL URLWithString:ReleasesAPI] accept:@"application/vnd.github+json" reply:^(NSData *source,NSInteger code){
            NSDictionary *release=code==200?JSONObject(source):nil;
            NSString *tag=StringValue(release[@"tag_name"]);
            NSURL *package=nil;
            for(NSDictionary *asset in Array(release[@"assets"])){
                if(![asset isKindOfClass:NSDictionary.class])continue;
                package=ReleasePackageURL(tag,[NSURL URLWithString:StringValue(asset[@"browser_download_url"])]);
                if(package)break;
            }
            NSDictionary *fallback=release&&![release[@"draft"]boolValue]&&![release[@"prerelease"]boolValue]
                ?ReleaseContent(tag,StringValue(release[@"body"]),package.absoluteString?:@""):nil;
            const auto cached=ParseVersion(StringValue(self.content[@"tag"]));
            const auto fetched=ParseVersion(tag);
            if(cached&&fetched&&*fetched<=*cached&&[StringValue(self.content[@"releaseBase"]) hasPrefix:HostedReleasesURL]){
                finish(nil,nil);
                return;
            }
            finish(fallback,ReleasePage(tag));
        }];
    }];
}
@end

static DGNewsStore *News() {
    static DGNewsStore *store;
    static dispatch_once_t once;
    dispatch_once(&once,^{store=[DGNewsStore new];});
    return store;
}
UIViewController *DGAppNewsPresentationHost(void) {
    UIViewController *host=News().window.rootViewController;
    while(host){
        if(host.isBeingPresented||host.isBeingDismissed||host.transitionCoordinator)return nil;
        if(host.presentedViewController){host=host.presentedViewController;continue;}
        if([host isKindOfClass:UINavigationController.class]){
            host=((UINavigationController *)host).visibleViewController;
            continue;
        }
        return host;
    }
    return nil;
}
static BOOL CanPresent(UIViewController *host) {
    return host.viewIfLoaded.window&&host==DGAppNewsPresentationHost()&&
           ![host isKindOfClass:UIAlertController.class]&&UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
BOOL DGAppNewsIsPresented(void) {
    return News().page!=nil;
}
static BOOL HasPendingProjectPrompt(DGNewsStore *store) {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    return ![prefs boolForKey:ProjectPromptDisabled]&&
        (ProjectPromptPending||store.projectPromptID>[prefs integerForKey:SeenProjectPrompt]);
}
BOOL DGHasPendingAppNews(void) {
    DGNewsStore *store=News();
    if(HasPendingProjectPrompt(store))return YES;
    NSString *fingerprint=Fingerprint(StringValue(store.content[@"announcement"]));
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    return fingerprint.length&&![fingerprint isEqualToString:[prefs stringForKey:SeenAnnouncement]];
}
BOOL DGHasAppUpdate(void) {
    return IsUpdate(StringValue(News().content[@"tag"]));
}
static BOOL PresentPage(UIViewController *host,DGNewsPage *page) {
    DGNewsStore *store=News();
    if(store.page||!CanPresent(host))return NO;
    store.page=page;
    __weak DGNewsStore *weakStore=store;
    page.didDismiss=^{weakStore.page=nil;};
    page.modalPresentationStyle=(page.updatePrompt||page.announcement)?UIModalPresentationOverFullScreen:UIModalPresentationFullScreen;
    page.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsWillPresent object:nil];
    [host presentViewController:page animated:YES completion:nil];
    return YES;
}
void DGPrepareProjectPrompt(BOOL firstInstall) {
    ProjectPromptPending=firstInstall;
}
void DGOpenProjectPage(void) {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:ProjectURL] options:@{} completionHandler:nil];
}
static BOOL PresentProjectPrompt(UIViewController *host,BOOL preview) {
    DGNewsPage *page=[DGNewsPage new];
    page.updatePrompt=YES;
    page.projectPrompt=YES;
    page.previewProjectPrompt=preview;
    page.firstInstallProjectPrompt=!preview&&ProjectPromptPending&&News().projectPromptID==0;
    page.title=@"给 Dou Lite 点个 Star 吧";
    page.body=@"如果你喜欢 Dou Lite，可以在 GitHub 项目主页点亮一颗星。";
    page.download=ProjectURL;
    return PresentPage(host,page);
}
void DGPreviewProjectPrompt(UIViewController *host) {
    PresentProjectPrompt(host,YES);
}
void DGPreviewAnnouncement(UIViewController *host) {
    DGNewsPage *page=[DGNewsPage new];
    page.announcement=YES;
    page.body=StringValue(News().content[@"announcement"]);
    if(!page.body.length)page.body=@"这是一条测试公告。";
    page.baseURL=[NSURL URLWithString:StringValue(News().content[@"announcementBase"])];
    PresentPage(host,page);
}
static BOOL PresentAnnouncement(UIViewController *host) {
    NSString *body=StringValue(News().content[@"announcement"]);
    NSString *fingerprint=Fingerprint(body);
    NSString *seen=[NSUserDefaults.standardUserDefaults stringForKey:SeenAnnouncement];
    if(!body.length||[fingerprint isEqualToString:seen])return NO;
    DGNewsPage *page=[DGNewsPage new];
    page.announcement=YES;
    page.title=@"公告";
    page.body=body;
    page.acknowledgement=fingerprint;
    page.baseURL=[NSURL URLWithString:StringValue(News().content[@"announcementBase"])];
    return PresentPage(host,page);
}
static BOOL PresentUpdate(UIViewController *host) {
    DGNewsStore *store=News();
    NSString *tag=StringValue(store.content[@"tag"]);
    if(!IsUpdate(tag))return NO;
    DGNewsPage *page=[DGNewsPage new];
    page.updatePrompt=YES;
    page.title=[@"新版本 " stringByAppendingString:[tag hasPrefix:@"v"]?[tag substringFromIndex:1]:tag];
    page.message=[@"当前版本 " stringByAppendingString:InstalledVersion()];
    page.body=StringValue(store.content[@"notes"]);
    if(!page.body.length)page.body=@"暂无更新说明。";
    page.download=StringValue(store.content[@"download"]);
    page.baseURL=[NSURL URLWithString:StringValue(store.content[@"releaseBase"])];
    return PresentPage(host,page);
}
void DGStartAppNews(UIWindow *window) {
    DGNewsStore *store=News();
    store.window=window;
    if(store.timer)return;
    store.timer=[NSTimer timerWithTimeInterval:30 repeats:YES block:^(NSTimer *timer){
        if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
        [store refreshAnnouncement];
        const NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        if(now-store.projectPromptCheckedAt>=60)[store refreshProjectPrompt];
        if(now-store.releaseCheckedAt>=300)[store refreshRelease:nil];
    }];
    [NSRunLoop.mainRunLoop addTimer:store.timer forMode:NSRunLoopCommonModes];
    const BOOL first=!store.started;
    store.started=YES;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(first||now-store.announcementCheckedAt>=30)[store refreshAnnouncement];
    if(first||now-store.projectPromptCheckedAt>=60)[store refreshProjectPrompt];
    if(first||now-store.releaseCheckedAt>=300)[store refreshRelease:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:DGAppNewsChanged object:nil];
}
void DGStopAppNews(void) {
    DGNewsStore *store=News();
    [store.timer invalidate];
    store.timer=nil;
}
BOOL DGPresentAppNewsIfNeeded(UIViewController *host) {
    DGNewsStore *store=News();
    if(store.page||!CanPresent(host))return NO;
    if(HasPendingProjectPrompt(store)&&PresentProjectPrompt(host,NO)){
        ProjectPromptPending=NO;
        if(store.projectPromptID>0)
            [NSUserDefaults.standardUserDefaults setInteger:store.projectPromptID forKey:SeenProjectPrompt];
        return YES;
    }
    return PresentAnnouncement(host);
}
static NSString *CurrentVersionNotes(NSString *notes) {
    NSRange footer=[notes rangeOfString:@"(?m)^#{1,6}[ \\t]+安装[^\\r\\n]*$" options:NSRegularExpressionSearch];
    return footer.location==NSNotFound?notes:
        [[notes substringToIndex:footer.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
void DGShowCurrentChangelog(UIViewController *host) {
    if(!CanPresent(host))return;
    NSString *version=InstalledVersion();
    if(!ParseVersion(version))return;
    NSString *tag=[@"v" stringByAppendingString:version];
    NSString *api=[@"https://api.github.com/repos/yc2334756386-tech/DouGlass/releases/tags/" stringByAppendingString:tag];
    __weak UIViewController *weak=host;
    void (^present)(NSString *,NSURL *)=^(NSString *notes,NSURL *baseURL){
        UIViewController *visible=weak;
        if(!CanPresent(visible))return;
        if(!notes.length){
            NSURL *bundled=[NSBundle.mainBundle URLForResource:@"current-changelog" withExtension:@"md"];
            if(bundled)notes=[NSString stringWithContentsOfURL:bundled encoding:NSUTF8StringEncoding error:nil]?:@"";
        }
        DGNewsPage *page=[DGNewsPage new];
        page.title=[@"更新日志 " stringByAppendingString:version];
        page.message=notes.length?nil:@"暂时没有当前版本的更新日志";
        page.body=CurrentVersionNotes(notes);
        page.baseURL=baseURL;
        PresentPage(visible,page);
    };
    NSURL *hostedURL=HostedRelease(tag);
    [News() fetch:hostedURL accept:@"application/json" reply:^(NSData *data,NSInteger status){
        if(!CanPresent(weak))return;
        NSDictionary *release=ReadHostedRelease(data,status);
        if([release[@"tag"] isEqualToString:tag]){present(release[@"notes"],hostedURL);return;}
        [News() fetch:[NSURL URLWithString:api] accept:@"application/vnd.github+json" reply:^(NSData *source,NSInteger code){
            NSDictionary *fallback=code==200?JSONObject(source):nil;
            NSString *notes=[StringValue(fallback[@"tag_name"]) isEqualToString:tag]
                ?Bounded(StripComments(StringValue(fallback[@"body"])),32000):@"";
            present(notes,[NSURL URLWithString:ReleasePage(tag)]);
        }];
    }];
}
void DGPresentSettingsUpdate(UIViewController *host) {
    if(!CanPresent(host)||PresentUpdate(host))return;
    DGNewsStore *store=News();
    if(!store.refreshingRelease&&NSProcessInfo.processInfo.systemUptime-store.releaseCheckedAt<30)return;
    __weak UIViewController *weak=host;
    [store refreshRelease:^(BOOL loaded){
        UIViewController *page=weak;
        if(loaded&&CanPresent(page))PresentUpdate(page);
    }];
}
