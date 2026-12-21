#import "DGCommon.h"
#import "DGMusicIndex.h"
#import "DGDiagnostics.h"

namespace {
constexpr char OfficialCommentControls[] = R"JS(
const onWork = () => location.origin === 'https://www.douyin.com' &&
    location.pathname.replace(/\/$/, '') === workPath;
const visible = element => {
    if (typeof element.checkVisibility === 'function' &&
        !element.checkVisibility({visibilityProperty: true, opacityProperty: true})) return false;
    const rect = element.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
};
const label = element => [
    element.getAttribute('aria-label'), element.getAttribute('placeholder'),
    element.getAttribute('data-placeholder'), element.getAttribute('title'),
    ...((element.getAttribute('aria-labelledby') || '').split(/\s+/).filter(Boolean)
        .map(id => document.getElementById(id)?.textContent))
].filter(Boolean).join(' ');
const editorSelector = 'textarea, [contenteditable="true"], [contenteditable="plaintext-only"]';
const buttonSelector = 'button, [role="button"], input[type="submit"]';
const composerSelector = '#comment-input-container, .comment-input-container, [data-e2e="comment-input-container"]';
const openerSelector = '[data-e2e="feed-comment-icon"], [data-e2e="video-comment-icon"]';
const commentHeading = element => /^全部评论\s*(?:[（(]\s*\d[\d,.万]*\s*[）)])?$/.test(element.textContent.trim());
const reveal = (element, block, inline) => element.scrollIntoView({behavior: 'instant', block, inline});
const enabled = element => visible(element) && !element.disabled && !element.closest('[inert], [aria-hidden="true"]') &&
    element.getAttribute('aria-disabled') !== 'true';
const commentBox = () => {
    const editors = [...document.querySelectorAll(editorSelector)];
    const matches = editors.filter(editor => {
        if (!enabled(editor) || editor.readOnly) return false;
        const composer = editor.closest(composerSelector);
        const placeholder = editor.querySelector('[data-placeholder]') ||
            composer?.querySelector('[id^="placeholder-"], [data-placeholder]');
        const description = label(editor) + ' ' + (placeholder ? label(placeholder) + ' ' + placeholder.textContent : '');
        const markedEditor = editor.matches('[data-e2e="comment-input"]');
        return (composer || markedEditor || /评论/.test(description)) && !/回复|搜索|查找/.test(description);
    });
    return matches.length === 1 ? matches[0] : null;
};
const unobscured = element => {
    const rect = element.getBoundingClientRect();
    const top = document.elementFromPoint(rect.left + Math.min(rect.width / 2, 24), rect.top + rect.height / 2);
    return top && element.contains(top);
};
const textIn = editor => (editor.value ?? editor.innerText ?? '').trim();
const revealCommentBox = async () => {
    for (let attempt = 0; attempt < 3 && onWork(); ++attempt) {
        const editor = commentBox();
        if (editor) reveal(editor, 'center', 'center');
        await new Promise(resolve => setTimeout(resolve, 120));
        if (!onWork()) return null;
        const current = commentBox();
        if (current && unobscured(current)) return current;
    }
    return null;
};
const commentSendButton = editor => {
    for (let group = editor.parentElement, depth = 0; group && depth < 5; group = group.parentElement, ++depth) {
        if ([...group.querySelectorAll(editorSelector)].filter(visible).length !== 1) return null;
        const composer = group.matches(composerSelector);
        const controls = composer ? buttonSelector + ', [data-e2e="comment-send"]'
            : buttonSelector;
        const candidates = [...group.querySelectorAll(controls)].filter(button => {
            if (!enabled(button)) return false;
            const title = (label(button) || button.value || button.textContent).trim();
            if (/^(?:发送|发表|发布)(?:评论)?$/.test(title)) return true;
            if (title) return false;
            if (editor.form && button.form === editor.form && button.type === 'submit') return true;
            return composer && button.matches('[data-e2e="comment-send"]');
        });
        if (candidates.length) return candidates.length === 1 ? candidates[0] : null;
        if (composer) {
            const tools = group.querySelectorAll('.commentInput-right-ct');
            const button = tools.length === 1 ? tools[0].lastElementChild : null;
            return button?.tagName === 'SPAN' && enabled(button) && !label(button) && !button.textContent.trim()
                ? button : null;
        }
    }
    return null;
};
)JS";

constexpr char FindOfficialCommentEditor[] = R"JS(
let opened = false;
for (let attempt = 0; attempt < 40 && onWork(); ++attempt) {
    const editor = commentBox();
    if (editor) {
        reveal(editor, 'center', 'center');
        if (!unobscured(editor)) {
            return await revealCommentBox() ? 'located' : 'missing';
        }
        if (!draft || textIn(editor)) return 'located';
        editor.focus({preventScroll: true});
        if (document.activeElement !== editor) return 'located';
        document.execCommand('insertText', false, draft);
        // The page can collapse the composer on blur or move it when the keyboard opens.
        await new Promise(resolve => setTimeout(resolve, 180));
        const current = await revealCommentBox();
        if (!current) return 'missing';
        return textIn(current) === draft.trim() ? 'filled' : 'located';
    }
    if (!opened) {
        const composerPrompts = [...document.querySelectorAll(
            '#comment-input-container span, #comment-input-container div, .comment-input-container span, .comment-input-container div'
        )].filter(element => !element.children.length && /^留下你的精彩评论吧[！!…]*$/.test(element.textContent.trim()) &&
            enabled(element) && !element.closest(editorSelector));
        const buttons = [...document.querySelectorAll('button, [role="button"], ' + openerSelector)].filter(button =>
            enabled(button) &&
            !(button.form && button.type === 'submit') &&
            (button.matches(openerSelector) ||
                /^(?:打开|展开|查看)?评论(?:区)?(?:\s*[\d,.万]+)?$/.test((label(button) || button.textContent).trim())));
        const controls = composerPrompts.length === 1 ? composerPrompts : buttons;
        if (controls.length === 1 && !unobscured(controls[0])) {
            reveal(controls[0], 'nearest', 'nearest');
        }
        const usable = controls.filter(unobscured);
        if (usable.length === 1) {
            usable[0].click();
            opened = true;
        }
    }
    await new Promise(resolve => setTimeout(resolve, 150));
}
if (onWork()) {
    const headings = [...document.querySelectorAll('h1, h2, h3, h4, [role="heading"], [data-e2e="comment-list-title"]')]
        .filter(element => visible(element) && commentHeading(element));
    if (headings.length === 1) {
        reveal(headings[0], 'center', 'start');
        return 'comments';
    }
}
return 'missing';
)JS";

constexpr char SendOfficialComment[] = R"JS(
for (let attempt = 0; attempt < 6 && onWork() && document.visibilityState === 'visible'; ++attempt) {
    const editor = commentBox();
    if (!editor || !unobscured(editor) || textIn(editor) !== draft.trim()) return false;
    const button = commentSendButton(editor);
    if (button) {
        reveal(button, 'nearest', 'nearest');
        if (!unobscured(button)) return false;
        button.click();
        return true;
    }
    await new Promise(resolve => setTimeout(resolve, 100));
}
return false;
)JS";

NSString *OfficialCommentScript(const char *operation) {
    return [[NSString stringWithUTF8String:OfficialCommentControls]
        stringByAppendingString:[NSString stringWithUTF8String:operation]];
}
}

@interface DGSearchPage:UIViewController<WKNavigationDelegate,DGInPageBack>
@property(nonatomic,copy) NSString *keyword;
@property(nonatomic,copy) NSString *musicID;
@property(nonatomic,copy) NSString *musicURL;
@property(nonatomic,copy) NSString *commentWorkID;
@property(nonatomic) BOOL commentPhoto;
@property(nonatomic) BOOL officialCommentVerification;
@property(nonatomic,copy) NSString *commentDraft;
@property(nonatomic) BOOL fillCommentDraft;
@property(nonatomic) BOOL sendCommentDraft;
@property(nonatomic) BOOL users;
@property(nonatomic,copy) void (^imported)(NSArray<NSDictionary *> *items);
@property(nonatomic,copy) void (^commentsImported)(NSDictionary *page);
@end
@implementation DGSearchPage{
 WKWebView *_web;UIView *_tools;UILabel *_hint;UIButton *_import,*_reload;UIActivityIndicatorView *_spinner;BOOL _reading,_musicFallback;CFTimeInterval _webOpened,_navigationStarted;
 UIButton *_locateCommentButton;
 BOOL _officialPageLoaded,_officialPageVisible,_findingCommentEditor,_didLocateCommentEditor;
 NSUInteger _officialNavigationRevision;
}
- (void)viewDidLoad{
 [super viewDidLoad];_webOpened=CACurrentMediaTime();self.title=self.musicID.length?@"原声作品网页":@"网页翻页";DGStyleSurface(self.view,NO,1);
 if(self.officialCommentVerification){
  [self loadOfficialCommentBrowser];
  return;
 }
 WKWebViewConfiguration *config=[WKWebViewConfiguration new];DGSessionConfigure(config);config.allowsInlineMediaPlayback=YES;config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeAll;config.defaultWebpagePreferences.preferredContentMode=self.musicID.length?WKContentModeMobile:WKContentModeDesktop;
 NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"keyword":self.keyword?:@"",@"users":@(self.users),@"musicID":self.musicID?:@"",@"commentWorkID":self.commentWorkID?:@""} options:0 error:nil];NSString *json=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
 NSString *capture=DGWebScript(@"search-page");
 NSString *script=[[NSString stringWithFormat:@"window.DGSearchExpected=%@;\n",json?:@"{}"]stringByAppendingString:capture];
 [config.userContentController addUserScript:[[WKUserScript alloc]initWithSource:script injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
 NSString *adapter=DGWebScript(@"bridge");
 [config.userContentController addUserScript:[[WKUserScript alloc]initWithSource:adapter injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES]];
 _web=[[WKWebView alloc]initWithFrame:CGRectZero configuration:config];_web.customUserAgent=self.musicID.length?@"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1":DGUserAgent();_web.navigationDelegate=self;_web.allowsBackForwardNavigationGestures=YES;[self.view addSubview:_web];
 self.navigationItem.rightBarButtonItems=@[[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"magnifyingglass"] style:UIBarButtonItemStylePlain target:self action:@selector(loadSearch)],[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"] style:UIBarButtonItemStylePlain target:self action:@selector(webBack)]];
 if(self.musicID.length){UIBarButtonItem *original=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"music.note"] style:UIBarButtonItemStylePlain target:self action:@selector(loadMusicOriginal)];original.accessibilityLabel=@"打开官方原声页";self.navigationItem.rightBarButtonItems=@[original,[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"] style:UIBarButtonItemStylePlain target:self action:@selector(webBack)]];}
 _tools=[UIView new];DGStyleSurface(_tools,YES,1);[self.view addSubview:_tools];
 _hint=Label(12,UIFontWeightRegular);_hint.numberOfLines=2;_hint.textColor=UIColor.secondaryLabelColor;_hint.text=self.musicID.length?@"当前打开这首原声的官网页面。作品出现后可导回；官网未返回作品时无法导入。":@"默认打开综合搜索，手动翻页或下滑加载，再导回视频与图文。";[_tools addSubview:_hint];
 _import=[UIButton buttonWithType:UIButtonTypeSystem];[_import setTitle:@"导入已加载结果并返回" forState:UIControlStateNormal];_import.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];[_import addTarget:self action:@selector(importResults) forControlEvents:UIControlEventTouchUpInside];[_tools addSubview:_import];
 _reload=Symbol(@"arrow.clockwise",self,@selector(reload));_reload.accessibilityLabel=@"重新加载官方搜索页";[_tools addSubview:_reload];
 _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];_spinner.hidesWhenStopped=YES;[_tools addSubview:_spinner];
 if(self.commentWorkID.length){
  self.title=@"官网评论";
  self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(closeCommentsWeb)];
  self.navigationItem.rightBarButtonItems=nil;
  _hint.text=@"在官网展开评论，等列表出现后再读取。";
  [_import setTitle:@"读取评论并返回" forState:UIControlStateNormal];
 }
 __weak DGSearchPage *weak=self;DGSessionPrepare(_web,NO,^{[weak loadSearch];});
}
- (void)loadOfficialCommentBrowser {
 self.title=@"抖音官方网页";
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"返回草稿" style:UIBarButtonItemStylePlain target:self action:@selector(closeCommentsWeb)];
 UIBarButtonItem *reload=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reload)];
 reload.accessibilityLabel=@"重新加载抖音网页";
 if(self.commentDraft.length){
  UIBarButtonItem *copy=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.on.doc"]
      style:UIBarButtonItemStylePlain target:self action:@selector(copyCommentDraft)];
  copy.accessibilityLabel=@"复制评论草稿";
  self.navigationItem.rightBarButtonItems=@[reload,copy];
 }else self.navigationItem.rightBarButtonItem=reload;
 WKWebViewConfiguration *config=[WKWebViewConfiguration new];
 config.websiteDataStore=WKWebsiteDataStore.defaultDataStore;
 config.defaultWebpagePreferences.preferredContentMode=WKContentModeDesktop;
 config.allowsInlineMediaPlayback=YES;
 config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeAll;
 _web=[[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
 _web.navigationDelegate=self;
 _web.allowsBackForwardNavigationGestures=YES;
 [self.view addSubview:_web];
 _hint=Label(12,UIFontWeightRegular);
 _hint.numberOfLines=2;
 _hint.textAlignment=NSTextAlignmentCenter;
 _hint.textColor=UIColor.secondaryLabelColor;
 _hint.text=@"正在打开作品网页，草稿已保留。";
 [self.view addSubview:_hint];
 _locateCommentButton=[UIButton buttonWithType:UIButtonTypeSystem];
 [_locateCommentButton setTitle:@"定位评论框" forState:UIControlStateNormal];
 _locateCommentButton.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
 [_locateCommentButton addTarget:self action:@selector(relocateOfficialCommentEditor) forControlEvents:UIControlEventTouchUpInside];
 _locateCommentButton.enabled=NO;
 [self.view addSubview:_locateCommentButton];
 __weak DGSearchPage *weak=self;
 DGSessionRestore(^{[weak loadSearch];});
}
- (void)copyCommentDraft {
 if(!self.commentDraft.length)return;
 UIPasteboard.generalPasteboard.string=self.commentDraft;
 DGToast(self,@"已复制草稿，可粘贴到网页评论框");
}
- (NSString *)commentWorkPath {
 return [NSString stringWithFormat:@"/%@/%@",self.commentPhoto?@"note":@"video",self.commentWorkID];
}
- (void)locateOfficialCommentEditor {
 if(_didLocateCommentEditor)return;
 [self locateOfficialCommentEditorForUser:NO];
}
- (void)relocateOfficialCommentEditor {
 [self locateOfficialCommentEditorForUser:YES];
}
- (void)locateOfficialCommentEditorForUser:(BOOL)requested {
 if(!_officialPageVisible||!_officialPageLoaded||_findingCommentEditor)return;
 _findingCommentEditor=YES;
 _didLocateCommentEditor=YES;
 _locateCommentButton.enabled=NO;
 const NSUInteger revision=_officialNavigationRevision;
 NSString *draft=!requested&&self.fillCommentDraft?(self.commentDraft?:@""):@"";
 const BOOL sendDraft=!requested&&self.sendCommentDraft;
 self.fillCommentDraft=NO;
 self.sendCommentDraft=NO;
 NSDictionary *arguments=@{@"workPath":[self commentWorkPath],@"draft":draft};
 __weak DGSearchPage *weak=self;
 [_web callAsyncJavaScript:OfficialCommentScript(FindOfficialCommentEditor) arguments:arguments
     inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id value,NSError *error){
  DGSearchPage *page=weak;
  if(!page||page->_officialNavigationRevision!=revision)return;
  if(!page->_officialPageVisible){
   page->_findingCommentEditor=NO;
   page->_locateCommentButton.enabled=YES;
   return;
  }
  NSString *outcome=error?@"script_error":[value isKindOfClass:NSString.class]?value:@"unknown";
  DGDiagnostic(@"comments.web_composer",outcome);
  if(!error&&[value isEqual:@"filled"]&&sendDraft){
   [page sendOfficialCommentWithArguments:arguments revision:revision];
   return;
  }
  page->_findingCommentEditor=NO;
  page->_locateCommentButton.enabled=YES;
  if(!error&&[value isEqual:@"filled"]){
   page->_hint.text=@"草稿已填好。请先核对评论是否已发布，再决定是否发送。";
  }else if(!error&&[value isEqual:@"located"]){
   page->_hint.text=@"已定位评论框。请核对评论内容，点网页里的发送后按提示验证。";
  }else if(!error&&[value isEqual:@"comments"]){
   page->_hint.text=@"已定位评论区。请在网页评论框发送，再按抖音提示验证。";
  }else{
   page->_hint.text=@"暂未找到可见的评论框，草稿已保留。";
  }
 }];
}
- (void)sendOfficialCommentWithArguments:(NSDictionary *)arguments revision:(NSUInteger)revision {
 __weak DGSearchPage *weak=self;
 [_web callAsyncJavaScript:OfficialCommentScript(SendOfficialComment) arguments:arguments
     inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id value,NSError *error){
  DGSearchPage *page=weak;
  if(!page||page->_officialNavigationRevision!=revision)return;
  page->_findingCommentEditor=NO;
  page->_locateCommentButton.enabled=YES;
  if(!page->_officialPageVisible)return;
  const BOOL clicked=!error&&[value isKindOfClass:NSNumber.class]&&[value boolValue];
  DGDiagnostic(@"comments.web_send",clicked?@"clicked":error?@"script_error":@"button_unavailable");
  page->_hint.text=clicked?@"已点击网页发送。请按抖音提示验证，或查看评论是否已发布。":
      @"请定位评论框，核对评论后按网页提示操作。";
 }];
}
- (void)viewDidLayoutSubviews{
 [super viewDidLayoutSubviews];CGRect b=self.view.bounds;CGFloat top=self.view.safeAreaInsets.top,bottom=self.view.safeAreaInsets.bottom,tools=94;
 if(self.officialCommentVerification){
  const CGFloat hintHeight=44;
  const CGFloat buttonWidth=94;
  _hint.frame=CGRectMake(12,top,MAX(0,b.size.width-buttonWidth-24),hintHeight);
  _locateCommentButton.frame=CGRectMake(MAX(12,b.size.width-buttonWidth-8),top,buttonWidth,hintHeight);
  _web.frame=CGRectMake(0,top+hintHeight,b.size.width,MAX(0,b.size.height-top-hintHeight-bottom));
  return;
 }
 _web.frame=CGRectMake(0,top,b.size.width,MAX(0,b.size.height-top-bottom-tools));_tools.frame=CGRectMake(0,b.size.height-bottom-tools,b.size.width,tools+bottom);_hint.frame=CGRectMake(16,8,b.size.width-32,36);_import.frame=CGRectMake(44,46,b.size.width-100,42);_reload.frame=CGRectMake(b.size.width-48,46,40,42);_spinner.frame=CGRectMake(10,54,28,28);
}
- (void)loadSearch{
 if(self.commentWorkID.length){
  NSString *path=[@"https://www.douyin.com" stringByAppendingString:[self commentWorkPath]];
  [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:path]]];
  return;
 }
 NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_~"];
 if(self.musicID.length){[self loadMusicOriginal];return;}
 NSString *keyword=[self.keyword stringByAddingPercentEncodingWithAllowedCharacters:allowed];NSURLComponents *url=[NSURLComponents componentsWithString:[@"https://www.douyin.com/search/" stringByAppendingString:keyword?:@""]];url.queryItems=@[[NSURLQueryItem queryItemWithName:@"type" value:self.users?@"user":@"general"]];if(url.URL)[_web loadRequest:[NSURLRequest requestWithURL:url.URL]];
}
- (void)loadMusicOriginal{
 NSURL *url=[NSURL URLWithString:self.musicURL?:@""];NSString *path=url.path;BOOL matching=[path isEqualToString:[@"/music/" stringByAppendingString:self.musicID]]||[path isEqualToString:[@"/share/music/" stringByAppendingString:self.musicID]]||[path isEqualToString:[NSString stringWithFormat:@"/share/music/%@/",self.musicID]];
 if(![url.scheme.lowercaseString isEqual:@"https"]||![url.host.lowercaseString isEqual:@"www.iesdouyin.com"]||!matching)url=[NSURL URLWithString:[NSString stringWithFormat:@"https://www.iesdouyin.com/share/music/%@/",self.musicID]];
 _musicFallback=[url.host.lowercaseString isEqual:@"www.iesdouyin.com"];[_web loadRequest:[NSURLRequest requestWithURL:url]];
}
- (void)reload{if(self.musicID.length){_musicFallback=!_musicFallback;NSString *url=_musicFallback?[NSString stringWithFormat:@"https://www.iesdouyin.com/share/music/%@/",self.musicID]:[@"https://www.douyin.com/music/" stringByAppendingString:self.musicID];[_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:url]]];_hint.text=@"已重新打开这首原声的官网页面。作品出现后可导回。";}else if(self.officialCommentVerification&&!_web.URL)[self loadSearch];else[_web reload];}
- (void)webBack{if(_web.canGoBack)[_web goBack];else [self loadSearch];}
- (void)closeCommentsWeb{[self dismissViewControllerAnimated:YES completion:nil];}
- (BOOL)dgHasPreviousPage{return _web.canGoBack;}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];
 [self.navigationController setNavigationBarHidden:NO animated:animated];
 if(self.officialCommentVerification)[_web setAllMediaPlaybackSuspended:NO completionHandler:nil];
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 if(self.officialCommentVerification){
  _officialPageVisible=YES;
  [self locateOfficialCommentEditor];
 }
}
- (void)viewWillDisappear:(BOOL)animated{
 [super viewWillDisappear:animated];
 if(self.officialCommentVerification){
  _officialPageVisible=NO;
  [_web setAllMediaPlaybackSuspended:YES completionHandler:nil];
 }
 else [_web evaluateJavaScript:@"document.querySelectorAll('video,audio').forEach(media=>media.pause())" completionHandler:nil];
}
- (void)importResults{
 if(_reading)return;_reading=YES;_import.enabled=NO;[_spinner startAnimating];__weak DGSearchPage *weak=self;
 if(self.commentWorkID.length){
  [_web evaluateJavaScript:@"window.DGSearchPage?.read()" completionHandler:^(id value,NSError *error){
   NSDictionary *result=[value isKindOfClass:NSDictionary.class]?value:nil;
   DGNormalizeWebPage(result,^(NSDictionary *native){
    DGSearchPage *page=weak;if(!page)return;page->_reading=NO;page->_import.enabled=YES;[page->_spinner stopAnimating];
    if(error||native[@"error"]||!DGCommentRowCount(native)){NSString *message=Text(String(native[@"error"]));DGToast(page,message.length?message:@"请先在官网展开评论，等列表出现后再读取");return;}
    void (^imported)(NSDictionary *)=page.commentsImported;
    [page dismissViewControllerAnimated:YES completion:^{if(imported)imported(native);}];
   });
  }];
  return;
 }
 [_web evaluateJavaScript:@"window.DGSearchPage?window.DGSearchPage.read():({error:'网页尚未加载，请等搜索结果出现后再导入'})" completionHandler:^(id value,NSError *error){
  NSDictionary *result=[value isKindOfClass:NSDictionary.class]?value:nil;
  DGNormalizeWebPage(result,^(NSDictionary *native){
   DGSearchPage *self=weak;if(!self)return;self->_reading=NO;self->_import.enabled=YES;[self->_spinner stopAnimating];
   NSString *message=Text(String(native[@"error"]));NSArray *items=Array(native[@"items"]);
   if(error||message.length||!items.count){DGToast(self,message.length?message:@"还没有读取到结果，请先手动翻页并等待内容出现");return;}
   DGIndexMusicWorks(items);DGSessionCapture(nil);if(self.imported)self.imported(items);if(self.navigationController.topViewController==self)[self.navigationController popViewControllerAnimated:YES];
  });
 }];
}
- (void)webView:(WKWebView *)web didStartProvisionalNavigation:(WKNavigation *)navigation{
 if(self.officialCommentVerification){
  ++_officialNavigationRevision;
  _officialPageLoaded=NO;
  _findingCommentEditor=NO;
  _didLocateCommentEditor=NO;
  _locateCommentButton.enabled=NO;
 }
 _navigationStarted=CACurrentMediaTime();
 DGDiagnostic(@"search.web_start",[NSString stringWithFormat:@"prepare_ms=%.1f",(_navigationStarted-_webOpened)*1000]);
 [_spinner startAnimating];
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation{
 DGDiagnostic(@"search.web_ready",[NSString stringWithFormat:@"load_ms=%.1f",(CACurrentMediaTime()-_navigationStarted)*1000]);
 if(!_reading)[_spinner stopAnimating];
 if(self.officialCommentVerification){
  _officialPageLoaded=YES;
  _hint.text=@"正在定位网页评论框。";
  [self locateOfficialCommentEditor];
  return;
 }
 if(self.musicID.length){
  __weak DGSearchPage *weak=self;
  [web evaluateJavaScript:@"(document.body?.innerText||'').includes('服务出现异常')" completionHandler:^(id result,NSError *error){
   DGSearchPage *page=weak;
   if(!page||![result boolValue])return;
   page->_hint.text=@"官网原声服务未返回作品，可重新加载；已有作品会保留。";
  }];
 }
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error{
 [_spinner stopAnimating];
 if(error.code==NSURLErrorCancelled)return;
 NSString *message=self.officialCommentVerification?@"网页加载失败，请点击右上角重新加载":@"网页加载失败，可点击右下角重新加载";
 if(self.officialCommentVerification)_hint.text=message;
 else DGToast(self,message);
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision{
 if(self.officialCommentVerification){
  NSURL *url=action.request.URL;
  NSString *host=url.host.lowercaseString;
  BOOL officialHost=[host isEqualToString:@"douyin.com"]||[host hasSuffix:@".douyin.com"]||[host isEqualToString:@"www.iesdouyin.com"];
  BOOL https=[url.scheme.lowercaseString isEqualToString:@"https"];
  if(action.targetFrame&&!action.targetFrame.isMainFrame){
   decision(https||[url.absoluteString isEqualToString:@"about:blank"]?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
   return;
  }
  if(https&&officialHost&&!action.targetFrame){
   decision(WKNavigationActionPolicyCancel);
   [web loadRequest:action.request];
   return;
  }
  decision(https&&officialHost?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
  return;
 }
 NSString *scheme=action.request.URL.scheme.lowercaseString,*host=action.request.URL.host.lowercaseString;BOOL allowed=[scheme isEqualToString:@"about"]||([@[@"http",@"https"]containsObject:scheme]&&([host isEqualToString:@"douyin.com"]||[host hasSuffix:@".douyin.com"]||[host isEqualToString:@"www.iesdouyin.com"]||[host hasSuffix:@".bytedance.com"]));if(allowed&&!action.targetFrame){decision(WKNavigationActionPolicyCancel);[web loadRequest:action.request];return;}decision(allowed?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
@end
UIViewController *DGMakeSearchPage(NSString *keyword,BOOL users,void (^imported)(NSArray<NSDictionary *> *items)){DGSearchPage *page=[DGSearchPage new];page.keyword=keyword;page.users=users;page.imported=imported;return page;}
UIViewController *DGMakeMusicWebPage(NSString *identifier,NSString *shareURL,void (^imported)(NSArray<NSDictionary *> *items)){DGSearchPage *page=[DGSearchPage new];page.musicID=identifier;page.musicURL=shareURL;page.imported=imported;return page;}
UIViewController *DGMakeCommentWebPage(NSString *identifier,BOOL photo,void (^imported)(NSDictionary *result)){
 DGSearchPage *page=[DGSearchPage new];
 page.commentWorkID=identifier;page.commentPhoto=photo;page.commentsImported=imported;
 return page;
}
UIViewController *DGMakeCommentVerificationPage(NSString *identifier,BOOL photo,NSString *draft,BOOL fillDraft,BOOL sendDraft){
 DGSearchPage *page=[DGSearchPage new];
 page.commentWorkID=identifier;
 page.commentPhoto=photo;
 page.officialCommentVerification=YES;
 page.commentDraft=draft;
 page.fillCommentDraft=fillDraft;
 page.sendCommentDraft=sendDraft;
 return page;
}
