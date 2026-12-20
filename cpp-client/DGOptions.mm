#import "DGCommon.h"
#import "DGLive.h"
#import "DGImageMotion.h"
#import "DGMedia.h"
#import <CoreText/CoreText.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "DGAnimation.h"
#import "DGDiagnostics.h"
#import "DGAppearance.h"
#import "DGPreferences.h"
#import "DGAppNews.h"
@interface DGOptions:UIViewController<UITableViewDataSource,UITableViewDelegate,UIViewControllerTransitioningDelegate,UIFontPickerViewControllerDelegate,UIDocumentPickerDelegate>
@property(nonatomic,strong) DGBridge *bridge;
@property(nonatomic,strong) NSDictionary *work;
@property(nonatomic) BOOL actions;
@property(nonatomic,copy) void (^saveFrameAction)(void);
@property(nonatomic,copy) dispatch_block_t loginAction;
@property(nonatomic,copy) NSDictionary *account;
- (UIView *)transitionPanel;
- (CGPoint)transitionOrigin;
- (BOOL)hasAccount;
- (NSArray<NSDictionary *> *)sections;
@end
@interface DGOptionsPresentation:UIPresentationController
@end
@implementation DGOptionsPresentation
- (BOOL)shouldRemovePresentersView{return NO;}
- (CGRect)frameOfPresentedViewInContainerView{return self.containerView.bounds;}
@end
@interface DGOptionsAnimator:NSObject<UIViewControllerAnimatedTransitioning>
@property(nonatomic) BOOL presenting;
@end
@implementation DGOptionsAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context{return DGDuration(self.presenting?.38:.24);}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context{
 DGOptions *controller=(DGOptions *)[context viewControllerForKey:self.presenting?UITransitionContextToViewControllerKey:UITransitionContextFromViewControllerKey];UIView *view=controller.view;if(self.presenting){view.frame=context.containerView.bounds;[context.containerView addSubview:view];[view setNeedsLayout];[view layoutIfNeeded];}UIView *panel=[controller transitionPanel];
 if(controller.actions){
  UIVisualEffectView *glass=(UIVisualEffectView *)panel;
  UIVisualEffect *effect=glass.effect;
  CGAffineTransform offset=CGAffineTransformMakeTranslation(0,36);
  if(self.presenting){glass.effect=nil;glass.contentView.alpha=0;glass.transform=offset;}
  DGAnimatePresentation(self.presenting?controller:nil,self.presenting?.38:.24,^{
   glass.effect=self.presenting?effect:nil;
   glass.contentView.alpha=self.presenting?1:0;
   glass.transform=self.presenting?CGAffineTransformIdentity:offset;
  },^(BOOL finished){
   BOOL complete=(finished||!self.presenting)&&!context.transitionWasCancelled;
   if(self.presenting!=complete)[view removeFromSuperview];
   glass.effect=effect;glass.contentView.alpha=1;glass.transform=CGAffineTransformIdentity;
   [context completeTransition:complete];
  });
  return;
 }
 // Preserve the panel silhouette in both directions instead of scaling a page into a tiny screenshot.
 CGAffineTransform collapsed=CGAffineTransformMakeTranslation(0,36);if(self.presenting){panel.transform=collapsed;panel.alpha=0;}
 DGAnimatePresentation(self.presenting?controller:nil,self.presenting?.38:.24,^{
  panel.transform=self.presenting?CGAffineTransformIdentity:collapsed;
  panel.alpha=self.presenting?1:0;
 },^(BOOL finished){
  BOOL complete=(finished||!self.presenting)&&!context.transitionWasCancelled;
  if(self.presenting!=complete)[view removeFromSuperview];
  panel.transform=CGAffineTransformIdentity;
  panel.alpha=1;
  [context completeTransition:complete];
 });
}
@end
static NSDictionary *Switch(NSString *title,NSString *key,NSString *detail,BOOL initial){return @{ @"type":@"switch",@"title":title,@"key":key,@"detail":detail,@"default":@(initial)};}
static NSDictionary *Range(NSString *title,NSString *key,double minimum,double maximum,double initial,double step,NSString *detail){return @{ @"type":@"range",@"title":title,@"key":key,@"detail":detail,@"min":@(minimum),@"max":@(maximum),@"default":@(initial),@"step":@(step)};}
static NSDictionary *Segments(NSString *title,NSString *key,NSArray *items,NSInteger initial,NSString *detail){return @{ @"type":@"segments",@"title":title,@"key":key,@"items":items,@"default":@(initial),@"detail":detail};}
static NSDictionary *Action(NSString *title,NSString *action,NSString *detail){return @{ @"type":@"action",@"title":title,@"action":action,@"detail":detail};}
@interface DGSettingControlCell:UITableViewCell
@property(nonatomic,strong) UILabel *heading;
- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail control:(UIView *)control;
@end
@implementation DGSettingControlCell
- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail control:(UIView *)control{
 if((self=[super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])){self.selectionStyle=UITableViewCellSelectionStyleNone;DGStyleSurface(self,YES,.88);self.heading=Label(15,UIFontWeightMedium);UILabel *subtitle=Label(11,UIFontWeightRegular);subtitle.textColor=UIColor.secondaryLabelColor;subtitle.numberOfLines=2;subtitle.text=detail;subtitle.hidden=!detail.length;self.heading.text=title;UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[self.heading,subtitle,control]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=8;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.contentView addSubview:stack];[NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],[stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],[stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-10],[control.heightAnchor constraintEqualToConstant:32]]];}return self;
}
@end
enum class DGWorkAction : NSInteger {
    saveCurrent, saveCover, saveAudio, copyCaption, copyLink, saveFrame, saveAllImages
};

static std::vector<DGWorkAction> DGWorkActions(NSUInteger imageCount, bool selectedLive) {
    using Action=DGWorkAction;
    std::vector<Action> actions{Action::saveCurrent};
    if(imageCount>1)actions.push_back(Action::saveAllImages);
    if(!imageCount)actions.push_back(Action::saveCover);
    actions.insert(actions.end(),{Action::saveAudio,Action::copyCaption,Action::copyLink});
    if(!imageCount||selectedLive)actions.push_back(Action::saveFrame);
    return actions;
}

@implementation DGOptions{UITableView *_table;UIVisualEffectView *_glass;UILabel *_title;UIButton *_close;NSArray<NSDictionary *> *_sections;NSTimer *_refreshStatusTimer;std::vector<DGWorkAction> _workActions;BOOL _pickingCommentFont;}
- (void)dealloc{[_refreshStatusTimer invalidate];[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];if(self.actions)return;
 if(!self.account||DGSessionMayBeSignedIn()!=[self.account[@"loggedIn"] boolValue]){
  const BOOL wasLoggedIn=[self hasAccount];
  __weak DGOptions *weak=self;
  [self.bridge request:@"profile" parameters:@{} completion:^(NSDictionary *profile,NSString *error){
   DGOptions *options=weak;
   if(!options||error||!profile)return;
   options.account=profile;
   if(wasLoggedIn!=[options hasAccount])
    [options->_table reloadSections:[NSIndexSet indexSetWithIndex:[options sections].count-2] withRowAnimation:UITableViewRowAnimationNone];
  }];
 }
 [_refreshStatusTimer invalidate];__weak DGOptions *weak=self;_refreshStatusTimer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){[weak refreshRateDetail];}];[NSRunLoop.mainRunLoop addTimer:_refreshStatusTimer forMode:NSRunLoopCommonModes];[self refreshRateDetail];
}
- (void)viewWillDisappear:(BOOL)animated{
 [super viewWillDisappear:animated];[_refreshStatusTimer invalidate];_refreshStatusTimer=nil;
}
- (void)refreshRateDetail{
 if(!self.isViewLoaded||!self.view.window||self.actions)return;
 for(UITableViewCell *cell in _table.visibleCells)if([cell.accessoryView isKindOfClass:UISwitch.class]&&[cell.accessoryView.accessibilityIdentifier isEqualToString:@"douglass.force120"]){NSString *text=DGRefreshRateStatus();if(![cell.detailTextLabel.text isEqualToString:text])cell.detailTextLabel.text=text;}
}
- (UIView *)transitionPanel{return _glass;}
- (BOOL)hasAccount {
 return self.account?[self.account[@"loggedIn"] boolValue]:DGSessionMayBeSignedIn();
}
- (CGPoint)transitionOrigin{NSValue *origin=self.work[@"menuOrigin"];return [origin isKindOfClass:NSValue.class]?origin.CGPointValue:CGPointMake(self.view.bounds.size.width-42,self.view.bounds.size.height-100);}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source{DGOptionsAnimator *animation=[DGOptionsAnimator new];animation.presenting=YES;return animation;}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed{return [DGOptionsAnimator new];}
- (UIPresentationController *)presentationControllerForPresentedViewController:(UIViewController *)presented presentingViewController:(UIViewController *)presenting sourceViewController:(UIViewController *)source{return [[DGOptionsPresentation alloc]initWithPresentedViewController:presented presentingViewController:presenting];}
- (void)viewDidLoad {
 [super viewDidLoad];
 if(self.actions)_workActions=DGWorkActions(Array(self.work[@"images"]).count,!String(self.work[@"selectedMotion"]).empty());
 self.view.backgroundColor=UIColor.clearColor;
 UIButton *dismiss=[UIButton buttonWithType:UIButtonTypeCustom];
 dismiss.frame=self.view.bounds;
 dismiss.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 [dismiss addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
 [self.view addSubview:dismiss];
 _glass=self.actions?Glass(28):DGGlassCard(28);
 [self.view addSubview:_glass];
 _title=Label(21,UIFontWeightSemibold);
 _title.text=self.actions?@"作品操作":@"更多设置";
 [_glass.contentView addSubview:_title];
 _close=Symbol(@"xmark.circle.fill",self,@selector(close));
 [_glass.contentView addSubview:_close];
 _table=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
 _table.backgroundColor=UIColor.clearColor;
 _table.scrollEnabled=!self.actions;
 _table.dataSource=self;
 _table.delegate=self;
 [_glass.contentView addSubview:_table];
 __weak DGOptions *weak=self;
 DGInstallRightEdgeBack(self,_glass.contentView,^BOOL{
  DGOptions *panel=weak;
  return panel&&panel.viewIfLoaded.window&&!panel.presentedViewController&&!panel.isBeingDismissed;
 },^{[weak close];});
}
- (NSArray<NSDictionary *> *)sections {
 if(!_sections)_sections=@[
  @{@"title":@"推荐过滤",@"rows":@[Switch(@"过滤广告",@"douglass.filter.ads",@"",NO),Switch(@"过滤直播间",@"douglass.filter.live",@"",YES),Action(@"测试下一条直播",@"testLive",@"为推荐页的下一条插入一个正在直播的房间"),Action(@"测试关注的人直播",@"testFollowedLive",@"打开直播页并刷新正在直播的关注账号")]},
  @{@"title":@"弹幕",@"rows":@[Switch(@"显示弹幕",@"douglass.danmaku",@"",YES),Segments(@"弹幕范围",@"douglass.danmaku.range",@[@"小范围",@"中范围",@"大范围"],0,@"最大延伸至横屏视频上方"),Range(@"弹幕大小",@"douglass.danmaku.size",12,28,14,1,@""),Segments(@"弹幕颜色",@"douglass.danmaku.color",@[@"白",@"黄",@"粉",@"蓝",@"绿"],0,@""),Action(@"自定义 RGB 颜色",@"rgb",@"填写 R、G、B，范围 0～255"),Switch(@"弹幕实时变色",@"douglass.danmaku.adaptive",@"较大局部平滑变色，黑字无背景模糊",NO),Switch(@"弹幕阴影",@"douglass.danmaku.shadow",@"",YES),Action(@"字体替换",@"font",@"选择系统字体或导入字体文件")]},
  @{@"title":@"画面",@"rows":@[Switch(@"撑满画面",@"douglass.fillPortrait",@"仅对竖屏视频生效",NO),Range(@"撑满触发门槛",@"douglass.fillThreshold",0,100,72,1,@"原比例画面占播放区域达到此百分比才撑满"),Switch(@"一键清屏",@"douglass.clean.knob",@"显示可拖动的玻璃旋钮，点按清屏或恢复",NO),Segments(@"实时环境光",@"douglass.ambient",@[@"亮",@"中",@"暗",@"很暗",@"关"],1,@""),Segments(@"画质",DGPlaybackQualityKey,@[@"智能",@"高清",@"原画"],0,@"原画优先使用平台提供的作者原画，缺少原画时使用高清"),Switch(@"提高帧率",@"douglass.highFPS",@"优先平台实际提供的高帧率片源",NO)]},
  @{@"title":@"播放",@"rows":@[Switch(@"后台音频播放",@"douglass.backgroundAudio",@"退到后台只播放声音，返回后接续画面",NO),Switch(@"自动上滑",@"douglass.autoScroll",@"视频播完后播放下一条，评论打开时循环当前视频",NO),Range(@"加速到的最高倍速",@"douglass.holdMaximum",2,4,3,.1,@"按住从 1.5× 加速，上滑连续调节，松手恢复")]},
  @{@"title":@"交互",@"rows":@[Switch(@"用清屏替换更多按钮",DGCleanShortcutKey,@"点按清屏或恢复，长按打开更多设置",NO),Action(@"全局动画曲线与速率",@"animation",@"拖动控制点或填写贝塞尔曲线数值"),Switch(@"强制 120Hz",@"douglass.force120",@"关闭时界面最高请求 80Hz",NO)]},
  @{@"title":@"外观",@"rows":@[Action(@"外观调节",@"appearance",@"预览个人主页，调节深浅亮度与玻璃色调"),
   Segments(@"评论区背景",DGCommentMaterialKey,@[@"纯色",@"毛玻璃"],DGCommentMaterialPlain,@"纯色跟随深浅模式"),
   Switch(@"播放器右侧玻璃",DGPlaybackControlsGlassKey,@"控制右侧操作栏和下方圆钮的玻璃背景",YES)]},
  @{@"title":@"信息",@"rows":@[Range(@"消息同步间隔",@"douglass.inbox.minutes",1,60,10,1,@"使用应用时自动同步，旧消息保留在本机"),Switch(@"显示新消息红点",@"douglass.inbox.badges",@"在信息入口和未读消息旁提醒",YES)]},
  @{@"title":@"评论文字",@"rows":@[Action(@"字体替换",@"commentFont",@"选择系统字体或导入字体文件"),Action(@"自定义 RGB 颜色",@"commentColor",@"填写 R、G、B，范围 0～255"),Range(@"评论字号",@"douglass.comments.fontSize",11,24,15,1,@"调整评论和回复的正文"),Action(@"恢复默认评论文字",@"resetCommentText",@"")]},
  @{@"title":@"返回手势",@"rows":@[Switch(@"从右侧滑动返回",@"douglass.navigation.rightBack",@"从右边缘向左滑动，松手后返回",NO)]},
  @{@"title":@"诊断日志",@"rows":@[Switch(@"启用日志",@"douglass.diagnostics",@"记录应用运行、内存和长按变速诊断",NO),Action(@"查看日志",@"logsView",@"在应用内查看最近记录"),Action(@"导出日志",@"logsExport",@"通过系统分享面板保存到文件"),Action(@"清空日志目录",@"logsClear",@"")]}
 ];
 NSDictionary *account=[self hasAccount]?Action(@"退出当前账号",@"logout",@""):Action(@"登录账号",@"login",@"");
 return [_sections arrayByAddingObjectsFromArray:@[
  @{@"title":@"账号",@"rows":@[account]},
  @{@"title":@"关于",@"rows":@[Action(@"当前版本的更新日志",@"currentChangelog",@""),Action(@"打开 GitHub 项目主页",@"projectPage",@"")]}
 ]];
}
- (NSArray<NSDictionary *> *)rowsInSection:(NSInteger)section {
 NSArray<NSDictionary *> *sections=[self sections];
 return section>=0&&section<(NSInteger)sections.count?sections[section][@"rows"]:@[];
}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];CGFloat h=self.view.bounds.size.height,panel=self.actions?MIN(h,98+_workActions.size()*56+self.view.safeAreaInsets.bottom):h*.82;_glass.bounds=CGRectMake(0,0,self.view.bounds.size.width,panel);_glass.center=CGPointMake(self.view.bounds.size.width/2,h-panel/2);_title.frame=CGRectMake(24,18,self.view.bounds.size.width-92,34);_close.frame=CGRectMake(self.view.bounds.size.width-62,12,44,44);_table.frame=CGRectMake(0,60,self.view.bounds.size.width,panel-60);_table.contentInset=UIEdgeInsetsMake(0,0,self.view.safeAreaInsets.bottom,0);}
- (void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];[NSNotificationCenter.defaultCenter postNotificationName:@"DGResumePlayback" object:nil];}
- (void)close{[self dismissViewControllerAnimated:YES completion:nil];}
- (void)finish:(void (^)(UIViewController *host))action{UIViewController *host=self.presentingViewController;[self dismissViewControllerAnimated:YES completion:^{if(action)action(host);}];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return self.actions?1:[self sections].count;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return self.actions?_workActions.size():[self rowsInSection:section].count;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
 if(self.actions)return nil;
 NSArray<NSDictionary *> *sections=[self sections];
 return section>=0&&section<(NSInteger)sections.count?sections[section][@"title"]:nil;
}
- (NSString *)rangeTitle:(NSDictionary *)row value:(double)value{
 if([row[@"key"]isEqualToString:@"douglass.fillThreshold"])return [NSString stringWithFormat:@"%@ · %.0f%%",row[@"title"],value];
 if([row[@"key"]isEqualToString:@"douglass.inbox.minutes"])return [NSString stringWithFormat:@"%@ · %.0f 分钟",row[@"title"],value];
 NSString *unit=[row[@"key"]isEqualToString:@"douglass.holdMaximum"]?@"×":@"";
 return [NSString stringWithFormat:@"%@ · %.1f%@",row[@"title"],value,unit];
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path{if(self.actions)return MIN(56,MAX(24,(_table.bounds.size.height-self.view.safeAreaInsets.bottom-32)/MAX(1,_workActions.size())));NSDictionary *row=[self rowsInSection:path.section][path.row];BOOL control=[@[@"range",@"segments"]containsObject:row[@"type"]];return control?([row[@"detail"]length]?125:96):[row[@"detail"]length]?78:56;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path{
 if(self.actions){
  UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
  cell.backgroundConfiguration=[UIBackgroundConfiguration clearConfiguration];
  NSUInteger imageCount=Array(self.work[@"images"]).count;
  const NSUInteger action=static_cast<NSUInteger>(_workActions[path.row]);
  NSString *currentTitle=imageCount?(String(self.work[@"selectedMotion"]).empty()?@"保存当前图片":@"保存实况"):@"保存视频";
  cell.textLabel.text=@[currentTitle,@"保存封面",@"保存音频",@"复制文案",@"复制分享链接",@"保存此帧画面",@"保存全部图片"][action];
  cell.imageView.image=[UIImage systemImageNamed:@[imageCount?@"photo":@"video",@"photo.on.rectangle",@"music.note",@"doc.on.doc",@"square.and.arrow.up",@"camera.viewfinder",@"photo.stack"][action]];
  cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
  return cell;
 }
 NSDictionary *row=[self rowsInSection:path.section][path.row];NSString *type=row[@"type"],*key=row[@"key"];id saved=key?[NSUserDefaults.standardUserDefaults objectForKey:key]:nil;double value=[saved?:row[@"default"] doubleValue];if([key isEqualToString:DGPlaybackQualityKey])value=static_cast<NSInteger>(DGPlaybackQualityPreference());
 if([type isEqualToString:@"range"]){UISlider *slider=[UISlider new];slider.accessibilityIdentifier=key;slider.minimumValue=[row[@"min"]floatValue];slider.maximumValue=[row[@"max"]floatValue];slider.value=value;[slider addTarget:self action:@selector(rangeChanged:) forControlEvents:UIControlEventValueChanged];return [[DGSettingControlCell alloc]initWithTitle:[self rangeTitle:row value:value] detail:row[@"detail"] control:slider];}
 if([type isEqualToString:@"segments"]){UISegmentedControl *segments=[[UISegmentedControl alloc]initWithItems:row[@"items"]];segments.accessibilityIdentifier=key;segments.selectedSegmentIndex=MIN((NSInteger)Array(row[@"items"]).count-1,MAX(0,(NSInteger)value));[segments addTarget:self action:@selector(segmentsChanged:) forControlEvents:UIControlEventValueChanged];return [[DGSettingControlCell alloc]initWithTitle:row[@"title"] detail:row[@"detail"] control:segments];}
 UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];DGStyleSurface(cell,YES,.88);cell.textLabel.text=row[@"title"];cell.textLabel.font=[UIFont systemFontOfSize:15];cell.detailTextLabel.text=row[@"detail"];cell.detailTextLabel.numberOfLines=2;cell.detailTextLabel.font=[UIFont systemFontOfSize:11];cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
 if([type isEqualToString:@"switch"]){UISwitch *toggle=[UISwitch new];toggle.accessibilityIdentifier=key;toggle.on=value!=0;if([key isEqualToString:@"douglass.force120"]){toggle.enabled=(self.view.window.windowScene.screen?:UIScreen.mainScreen).maximumFramesPerSecond>=120;cell.detailTextLabel.text=DGRefreshRateStatus();}[toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];cell.accessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;}else{cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;if([row[@"action"]isEqualToString:@"logout"])cell.textLabel.textColor=UIColor.systemRedColor;if([@[@"font",@"commentFont"] containsObject:row[@"action"]?:@""]){NSString *font=[NSUserDefaults.standardUserDefaults stringForKey:[self fontKeyForComments:[row[@"action"]isEqualToString:@"commentFont"]]];if(font.length)cell.detailTextLabel.text=font;}}return cell;
}
- (void)notifyKey:(NSString *)key{if([key hasPrefix:@"douglass.comments."]){[NSNotificationCenter.defaultCenter postNotificationName:@"DGCommentTextChanged" object:nil];return;}if([key hasPrefix:@"douglass.inbox."]){[NSNotificationCenter.defaultCenter postNotificationName:@"DGInboxPreferencesChanged" object:nil];return;}if([key isEqualToString:@"douglass.appearance"]){DGApplyAppearance();return;}if([key isEqualToString:@"douglass.diagnostics"]){DGDiagnosticEnable([NSUserDefaults.standardUserDefaults boolForKey:key]);return;}if([key isEqualToString:@"douglass.force120"]){DGRefreshRateApply();return;}NSString *notification=[key hasPrefix:@"douglass.filter."]?@"DGFiltersChanged":([key isEqualToString:DGPlaybackQualityKey]||[key isEqualToString:@"douglass.highFPS"])?@"DGPlaybackQualityChanged":@"DouGlassSettingsChanged";[NSNotificationCenter.defaultCenter postNotificationName:notification object:nil];}
- (void)toggleChanged:(UISwitch *)control{NSString *key=control.accessibilityIdentifier;if([key isEqualToString:@"douglass.backgroundAudio"])DGHaptic();[NSUserDefaults.standardUserDefaults setBool:control.on forKey:key];[self notifyKey:key];if([key isEqualToString:@"douglass.force120"])[self refreshRateDetail];}
- (NSDictionary *)rowForControl:(UIView *)control{for(NSDictionary *section in [self sections])for(NSDictionary *row in section[@"rows"])if([row[@"key"]isEqualToString:control.accessibilityIdentifier])return row;return @{};}
- (void)rangeChanged:(UISlider *)control{NSDictionary *row=[self rowForControl:control];double step=[row[@"step"]doubleValue],value=round(control.value/step)*step;[NSUserDefaults.standardUserDefaults setDouble:value forKey:control.accessibilityIdentifier];for(UIView *view=control.superview;view;view=view.superview)if([view isKindOfClass:DGSettingControlCell.class]){((DGSettingControlCell *)view).heading.text=[self rangeTitle:row value:value];break;}[self notifyKey:control.accessibilityIdentifier];}
- (void)segmentsChanged:(UISegmentedControl *)control{NSString *key=control.accessibilityIdentifier;NSInteger selected=control.selectedSegmentIndex;[NSUserDefaults.standardUserDefaults setInteger:selected forKey:key];if([key isEqualToString:@"douglass.danmaku.color"])[NSUserDefaults.standardUserDefaults removeObjectForKey:DGDanmakuRGBKey];if([key isEqualToString:@"douglass.danmaku.font"])[NSUserDefaults.standardUserDefaults removeObjectForKey:@"douglass.danmaku.fontName"];[self notifyKey:key];}
- (NSString *)fontKeyForComments:(BOOL)comments {
 return comments?@"douglass.comments.fontName":@"douglass.danmaku.fontName";
}
- (void)applyFontName:(NSString *)name {
 if(!name.length)return;
 NSString *key=[self fontKeyForComments:_pickingCommentFont];
 [NSUserDefaults.standardUserDefaults setObject:name forKey:key];
 [self notifyKey:key];
 [_table reloadData];
}
- (void)fontPickerViewControllerDidPickFont:(UIFontPickerViewController *)picker {
 UIFontDescriptor *descriptor=picker.selectedFontDescriptor;
 UIFont *font=descriptor?[UIFont fontWithDescriptor:descriptor size:14]:nil;
 [self applyFontName:font.fontName];
 [picker dismissViewControllerAnimated:YES completion:nil];
}
- (void)fontPickerViewControllerDidCancel:(UIFontPickerViewController *)picker {
 [picker dismissViewControllerAnimated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
 NSURL *source=urls.firstObject;
 if(!source)return;
 BOOL scoped=[source startAccessingSecurityScopedResource];
 NSData *data=[NSData dataWithContentsOfURL:source];
 if(scoped)[source stopAccessingSecurityScopedResource];
 if(!data.length||data.length>30*1024*1024){DGToast(self,@"字体文件为空或超过 30MB");return;}
 NSFileManager *files=NSFileManager.defaultManager;
 NSURL *folder=[[files URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"Fonts" isDirectory:YES];
 [files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
 NSURL *file=[folder URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:source.pathExtension.lowercaseString]];
 if(![data writeToURL:file atomically:YES]){DGToast(self,@"无法保存字体");return;}
 NSArray *descriptors=CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)file));
 if(!descriptors.count){[files removeItemAtURL:file error:nil];DGToast(self,@"文件不是可用字体");return;}
 NSString *name=CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)descriptors.firstObject,kCTFontNameAttribute));
 if(!name.length){[files removeItemAtURL:file error:nil];DGToast(self,@"字体无法加载");return;}
 BOOL loaded=CTFontManagerRegisterFontsForURL((__bridge CFURLRef)file,kCTFontManagerScopeProcess,NULL);
 if(!loaded){
  [files removeItemAtURL:file error:nil];
  if(![UIFont fontWithName:name size:14]){DGToast(self,@"字体无法加载");return;}
 }
 [self applyFontName:name];
 DGToast(self,@"字体已导入");
}
- (void)chooseFontForComments:(BOOL)comments source:(CGRect)source {
 _pickingCommentFont=comments;
 UIAlertController *chooser=[UIAlertController alertControllerWithTitle:@"字体替换" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
 [chooser addAction:[UIAlertAction actionWithTitle:@"选择系统字体" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  UIFontPickerViewControllerConfiguration *configuration=[UIFontPickerViewControllerConfiguration new];
  configuration.includeFaces=YES;
  UIFontPickerViewController *picker=[[UIFontPickerViewController alloc]initWithConfiguration:configuration];
  picker.delegate=self;
  [self presentViewController:picker animated:YES completion:nil];
 }]];
 [chooser addAction:[UIAlertAction actionWithTitle:@"从文件导入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeFont] asCopy:YES];
  picker.delegate=self;
  [self presentViewController:picker animated:YES completion:nil];
 }]];
 [chooser addAction:[UIAlertAction actionWithTitle:@"恢复默认字体" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
  NSString *key=[self fontKeyForComments:comments];
  [prefs removeObjectForKey:key];
  if(!comments)[prefs removeObjectForKey:@"douglass.danmaku.font"];
  [self notifyKey:key];
  [self->_table reloadData];
 }]];
 [chooser addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 chooser.popoverPresentationController.sourceView=_table;
 chooser.popoverPresentationController.sourceRect=source;
 [self presentViewController:chooser animated:YES completion:nil];
}
- (void)editRGBForComments:(BOOL)comments {
 NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
 NSString *key=comments?DGCommentRGBKey:DGDanmakuRGBKey;
 NSArray *saved=comments?DGCommentRGB():[prefs arrayForKey:key];
 if(!DGColorFromRGB(saved)){
  UIColor *base=[(comments?UIColor.labelColor:UIColor.whiteColor) resolvedColorWithTraitCollection:self.traitCollection];
  CGFloat red=1,green=1,blue=1;
  [base getRed:&red green:&green blue:&blue alpha:nullptr];
  saved=@[@(std::lround(red*255)),@(std::lround(green*255)),@(std::lround(blue*255))];
 }
 UIAlertController *alert=[UIAlertController alertControllerWithTitle:(comments?@"自定义评论颜色":@"自定义弹幕颜色") message:@"RGB 每项为 0～255" preferredStyle:UIAlertControllerStyleAlert];
 for(NSUInteger index=0;index<3;++index){
  [alert addTextFieldWithConfigurationHandler:^(UITextField *field){
   field.placeholder=@[@"R",@"G",@"B"][index];
   field.text=[saved[index] description];
   field.keyboardType=UIKeyboardTypeNumberPad;
  }];
 }
 [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weakAlert=alert;
 [alert addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  NSMutableArray *values=[NSMutableArray arrayWithCapacity:3];
  NSArray<UITextField *> *fields=weakAlert.textFields;
  if(fields.count!=3)return;
  for(UITextField *field in fields){
   NSScanner *scanner=[NSScanner scannerWithString:field.text?:@""];
   NSInteger value;
   if(![scanner scanInteger:&value]||!scanner.isAtEnd||value<0||value>255){DGToast(self,@"请输入 0～255 的整数");return;}
   [values addObject:@(value)];
  }
  [prefs setObject:values forKey:key];
  if(comments)[prefs removeObjectForKey:@"douglass.comments.color"];
  [self notifyKey:key];
 }]];
 [self presentViewController:alert animated:YES completion:nil];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path{
 [tableView deselectRowAtIndexPath:path animated:YES];NSDictionary *work=self.work;
 if(self.actions){
  const auto action=_workActions[path.row];
  if(action==DGWorkAction::saveFrame){
   if(self.saveFrameAction)self.saveFrameAction();else DGSaveCurrentFrame(self.presentingViewController);
   [self finish:nil];
   return;
  }
  [self finish:^(UIViewController *host){
   NSString *image=Text(String(work[@"selectedImage"]));
   if(!image.length)image=Text(String(Array(work[@"images"]).firstObject));
   switch(action){
    case DGWorkAction::saveCurrent: {
     NSString *url=image.length?image:Text(String(work[@"play"]));
     if(!url.length)DGToast(host,@"平台未提供可保存的媒体地址");
     else if(image.length)DGSavePhotoBatch(host,@[image],@[Text(String(work[@"selectedMotion"]))]);
     else DGSaveURL(host,url,YES);
     break;
    }
    case DGWorkAction::saveAllImages:
     DGSavePhotoBatch(host,Array(work[@"images"]),Array(work[@"imageMotions"]));
     break;
    case DGWorkAction::saveCover: {
     NSString *url=Text(String(work[@"cover"]));
     if(url.length)DGSaveURL(host,url,NO);else DGToast(host,@"该作品没有封面地址");
     break;
    }
    case DGWorkAction::saveAudio:
     DGSaveAudioDirect(host,Text(String(work[@"music"])),Text(String(work[@"musicTitle"])));
     break;
    case DGWorkAction::copyCaption: {
     NSString *caption=Text(String(work[@"caption"]));
     if(!caption.length){DGToast(host,@"该作品没有文案");break;}
     UIPasteboard.generalPasteboard.string=caption;
     DGHaptic();
     DGToast(host,@"文案已复制");
     break;
    }
    case DGWorkAction::copyLink: {
     NSString *identifier=Text(String(work[@"id"]));
     if(!identifier.length){DGToast(host,@"没有可分享的作品标识");break;}
     UIPasteboard.generalPasteboard.string=[NSString stringWithFormat:@"https://www.douyin.com/%@/%@",image.length?@"note":@"video",identifier];
     DGHaptic();
     DGToast(host,@"分享链接已复制");
     break;
    }
    case DGWorkAction::saveFrame:
     break;
   }
  }];
  return;
 }
 NSDictionary *row=[self rowsInSection:path.section][path.row];
 NSString *action=row[@"action"];
 if([action isEqualToString:@"font"]||[action isEqualToString:@"commentFont"]){
  [self chooseFontForComments:[action isEqualToString:@"commentFont"] source:[tableView rectForRowAtIndexPath:path]];
  return;
 }
 if([action isEqualToString:@"rgb"]||[action isEqualToString:@"commentColor"]){
  [self editRGBForComments:[action isEqualToString:@"commentColor"]];
  return;
 }
 if([action isEqualToString:@"projectPage"]){DGOpenProjectPage();return;}
 if([action isEqualToString:@"testLive"]||[action isEqualToString:@"testFollowedLive"]){
  NSNotificationName name=[action isEqualToString:@"testLive"]?DGLiveTestRequested:DGFollowedLiveTestRequested;
  [self finish:^(UIViewController *host){[NSNotificationCenter.defaultCenter postNotificationName:name object:nil];}];
  return;
 }
 if([action isEqualToString:@"resetCommentText"]){
  NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
  for(NSString *key in @[@"douglass.comments.fontName",@"douglass.comments.fontSize",@"douglass.comments.color",DGCommentRGBKey])[prefs removeObjectForKey:key];
  [self notifyKey:@"douglass.comments.fontSize"];
  [_table reloadData];
  return;
 }
 if([action isEqualToString:@"currentChangelog"]){DGShowCurrentChangelog(self);return;}
 if([action isEqualToString:@"logsView"]){[self finish:^(UIViewController *host){DGDiagnosticShow(host);}];return;}
 if([action isEqualToString:@"logsExport"]){[self finish:^(UIViewController *host){DGDiagnosticExport(host);}];return;}
 if([action isEqualToString:@"logsClear"]){DGDiagnosticClear(self);return;}
 if([action isEqualToString:@"appearance"]){
  NSDictionary *profile=self.account;DGBridge *bridge=self.bridge;
  [self finish:^(UIViewController *host){
   DGNavigationController *nav=[[DGNavigationController alloc]initWithRootViewController:DGMakeAppearanceSettings(profile,bridge)];
   DGConfigurePageTransition(nav);
   [host presentViewController:nav animated:YES completion:nil];
  }];
  return;
 }
 if([action isEqualToString:@"login"]){
  if([self hasAccount])return;
  dispatch_block_t login=self.loginAction;
  [self finish:^(UIViewController *host){if(login)login();}];
  return;
 }
 if([action isEqualToString:@"animation"]){[self finish:^(UIViewController *host){DGNavigationController *nav=[[DGNavigationController alloc]initWithRootViewController:DGMakeAnimationSettings()];DGConfigurePageTransition(nav);[host presentViewController:nav animated:YES completion:nil];}];}
 if([action isEqualToString:@"logout"]){DGBridge *bridge=self.bridge;[self finish:^(UIViewController *host){UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"退出当前账号？" message:@"这会清除本机保存的当前登录信息" preferredStyle:UIAlertControllerStyleAlert];[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[alert addAction:[UIAlertAction actionWithTitle:@"退出" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){[bridge signOut:^{DGMusicStop();[NSNotificationCenter.defaultCenter postNotificationName:@"DGAccountChanged" object:nil];}];}]];[host presentViewController:alert animated:YES completion:nil];}];}
}
@end
static UIViewController *DGOptionsController(DGBridge *bridge,NSDictionary *work,BOOL actions){DGOptions *options=[DGOptions new];options.bridge=bridge;options.work=work?:@{};options.actions=actions;options.modalPresentationStyle=UIModalPresentationCustom;options.transitioningDelegate=options;return options;}
UIViewController *DGMakeOptions(DGBridge *bridge,NSDictionary *work,NSDictionary *account,dispatch_block_t login){
 DGOptions *options=(DGOptions *)DGOptionsController(bridge,work,NO);
 options.account=account;
 options.loginAction=login;
 return options;
}
UIViewController *DGMakeActions(DGBridge *bridge,NSDictionary *work,void (^saveFrame)(void)){DGOptions *options=(DGOptions *)DGOptionsController(bridge,work,YES);options.saveFrameAction=saveFrame;return options;}
BOOL DGOptionsKeepsPlayback(UIViewController *controller){return [controller isKindOfClass:DGOptions.class]||DGImagePreviewKeepsPlayback(controller)||DGDanmakuInputKeepsPlayback(controller);}
