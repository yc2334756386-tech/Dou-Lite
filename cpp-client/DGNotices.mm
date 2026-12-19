#import "DGCommon.h"
#import "DGInboxCache.h"
#import "DGFeedCache.h"
#include "ListPolicy.hpp"
@interface DGNoticeCell : UITableViewCell
@property(nonatomic,readonly) DGImage *workCover;
@property(nonatomic,readonly) UILabel *heading,*details;
@property(nonatomic,copy) NSString *workID;
- (void)setHasWork:(BOOL)hasWork;
@end
@implementation DGNoticeCell {
 UIStackView *_row;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
 if((self=[super initWithStyle:style reuseIdentifier:identifier])){
  DGStyleSurface(self,YES,1);
  _workCover=[DGImage new];_workCover.maximumPixelSize=180;_workCover.contentMode=UIViewContentModeScaleAspectFill;
  _workCover.backgroundColor=UIColor.tertiarySystemFillColor;_workCover.layer.cornerRadius=7;_workCover.clipsToBounds=YES;
  _workCover.placeholderImage=[UIImage systemImageNamed:@"photo"];
  NSLayoutConstraint *width=[_workCover.widthAnchor constraintEqualToConstant:42];width.priority=999;width.active=YES;
  [_workCover.heightAnchor constraintEqualToConstant:56].active=YES;
  _heading=Label(15,UIFontWeightSemibold);_heading.numberOfLines=2;
  _details=Label(13,UIFontWeightRegular);_details.numberOfLines=0;_details.textColor=UIColor.secondaryLabelColor;
  UIStackView *text=[[UIStackView alloc] initWithArrangedSubviews:@[_heading,_details]];
  text.axis=UILayoutConstraintAxisVertical;text.spacing=3;
  _row=[[UIStackView alloc] initWithArrangedSubviews:@[_workCover,text]];
  _row.spacing=12;_row.alignment=UIStackViewAlignmentCenter;_row.translatesAutoresizingMaskIntoConstraints=NO;
  [self.contentView addSubview:_row];
  UILayoutGuide *margin=self.contentView.layoutMarginsGuide;
  [NSLayoutConstraint activateConstraints:@[
   [_row.leadingAnchor constraintEqualToAnchor:margin.leadingAnchor],
   [_row.trailingAnchor constraintEqualToAnchor:margin.trailingAnchor],
   [_row.topAnchor constraintEqualToAnchor:margin.topAnchor],
   [_row.bottomAnchor constraintEqualToAnchor:margin.bottomAnchor]
  ]];
 }
 return self;
}
- (void)setHasWork:(BOOL)hasWork {_workCover.hidden=!hasWork;}
@end
@interface DGNotices:UIViewController<UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,strong) DGBridge *bridge;
@property(nonatomic) NSInteger initialGroup;
- (void)replyToNotice:(NSDictionary *)notice;
@end
@implementation DGNotices{UITableView *_table;UISegmentedControl *_filter;NSMutableArray *_items;douglass::CursorPage _page;UILabel *_empty;UIButton *_footer;BOOL _loading,_opening;NSUInteger _generation;NSInteger _loadedGroup;NSMutableDictionary *_covers;NSMutableSet *_pendingCovers;NSMutableOrderedSet *_coverQueue;}
- (void)viewDidLoad{[super viewDidLoad];self.title=@"互动消息";DGStyleSurface(self.view,NO,1);_items=[NSMutableArray array];_filter=[[UISegmentedControl alloc]initWithItems:@[@"全部",@"评论",@"赞",@"@我",@"粉丝"]];_filter.selectedSegmentIndex=self.initialGroup;[_filter addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];[self.view addSubview:_filter];_table=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];_table.backgroundColor=UIColor.clearColor;_table.dataSource=self;_table.delegate=self;_table.rowHeight=UITableViewAutomaticDimension;_table.estimatedRowHeight=104;[self.view addSubview:_table];_empty=Label(14,UIFontWeightRegular);_empty.textAlignment=NSTextAlignmentCenter;_empty.textColor=UIColor.secondaryLabelColor;_empty.numberOfLines=0;_table.backgroundView=_empty;_footer=[UIButton buttonWithType:UIButtonTypeSystem];_footer.frame=CGRectMake(0,0,320,60);[_footer addTarget:self action:@selector(load) forControlEvents:UIControlEventTouchUpInside];_table.tableFooterView=_footer;self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refresh)];[self restoreCache];[self load];}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];CGFloat top=self.view.safeAreaInsets.top;_filter.frame=CGRectMake(16,top+10,self.view.bounds.size.width-32,34);_table.frame=CGRectMake(0,top+52,self.view.bounds.size.width,self.view.bounds.size.height-top-52);}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];[self loadNoticeCovers];}
- (NSString *)cacheKey{return [NSString stringWithFormat:@"notices:%ld",(long)_filter.selectedSegmentIndex];}
- (void)restoreCache{
 _loadedGroup=_filter.selectedSegmentIndex;NSString *key=[self cacheKey];NSArray *previous=Array(DGReadInboxCache(key)[@"items"]);_items=[DGMergeNoticeRows(@[],previous,300) mutableCopy];if(![previous isEqual:_items])DGWriteInboxCache(key,@{@"items":_items.copy});_page.reset();_empty.text=_items.count?@"":@"正在同步互动消息…";[_table reloadData];
}
- (void)refresh{++_generation;_loading=NO;_page.reset();if(_loadedGroup!=_filter.selectedSegmentIndex)[self restoreCache];[self load];}
- (void)load{
 if(_loading||!_page.hasMore())return;_loading=YES;_footer.enabled=NO;[_footer setTitle:_items.count?@"正在检查新消息…":@"正在读取…" forState:UIControlStateNormal];
 NSUInteger generation=_generation;NSString *cursor=Text(_page.cursor()),*scope=DGCurrentFeedScope();NSNumber *group=@[@700,@2,@3,@6,@401][_filter.selectedSegmentIndex];__weak DGNotices *weak=self;
 [_bridge request:@"notices" parameters:@{@"group":group,@"cursor":cursor,@"markRead":@YES} completion:^(NSDictionary *result,NSString *error){
  DGNotices *self=weak;if(!self||generation!=self->_generation)return;self->_loading=NO;self->_footer.enabled=YES;if(![scope isEqual:DGCurrentFeedScope()])return;
  if(error){if(!self->_items.count)self->_empty.text=error;[self->_footer setTitle:@"更新失败，点此重试" forState:UIControlStateNormal];return;}
  DGInboxMarkNoticesRead(group.integerValue);
  NSArray *previous=self->_items.copy,*incoming=Array(result[@"items"]);
  NSArray *merged=DGMergeNoticeRows(previous,incoming,NSUIntegerMax);self->_items=merged.mutableCopy;
  self->_page.accept(String(result[@"cursor"]),[result[@"more"] boolValue]);self->_empty.text=merged.count?@"":@"暂时没有互动消息";
  [self->_footer setTitle:self->_page.hasMore()?@"继续加载":@"已显示当前可读取的互动消息" forState:UIControlStateNormal];
  if(![previous isEqual:merged]){NSArray *cached=[merged subarrayWithRange:NSMakeRange(0,MIN((NSUInteger)300,merged.count))];DGWriteInboxCache([self cacheKey],@{@"items":cached});DGReloadInboxRows(self->_table,previous,merged);}
 }];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section{return _items.count;}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
 NSDictionary *item=_items[path.row];
 DGNoticeCell *cell=[table dequeueReusableCellWithIdentifier:@"notice"]?:[[DGNoticeCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"notice"];
 cell.accessoryView=nil;cell.accessoryType=UITableViewCellAccessoryNone;
 cell.workID=Text(String(item[@"workID"]));[cell setHasWork:cell.workID.length>0];
 NSString *cover=Text(String(item[@"cover"]));
 if(!cover.length&&cell.workID.length)cover=Text(String(_covers[cell.workID]));
 [cell.workCover remote:cover];
 static NSDateFormatter *format;
 static dispatch_once_t once;
 dispatch_once(&once,^{format=[NSDateFormatter new];format.dateFormat=@"yyyy-MM-dd HH:mm";});
 NSMutableArray *lines=[NSMutableArray array];
 NSString *detail=Text(String(item[@"detail"])),*quote=Text(String(item[@"quote"]));
 NSString *action=Text(String(item[@"action"]));
 if([action isEqualToString:@"赞了你的作品"]&&[detail containsString:@"赞了你的弹幕"])action=@"赞了你的弹幕";
 cell.heading.text=[NSString stringWithFormat:@"%@ · %@",Text(String(item[@"name"])),action];
 if(detail.length&&![detail isEqualToString:action])[lines addObject:detail];
 if(quote.length)[lines addObject:[NSString stringWithFormat:@"原评论  %@",quote]];
 if(Number(item[@"time"])>0)[lines addObject:[format stringFromDate:[NSDate dateWithTimeIntervalSince1970:Number(item[@"time"])]]];
 cell.details.text=[lines componentsJoinedByString:@"\n"];
 if(Number(item[@"type"])==31&&String(item[@"workID"]).size()&&String(item[@"commentID"]).size()){
  UIButton *reply=[UIButton buttonWithType:UIButtonTypeSystem];
  [reply setTitle:@"回复" forState:UIControlStateNormal];[reply sizeToFit];
  __weak DGNotices *weak=self;
  [reply addAction:[UIAction actionWithHandler:^(__kindof UIAction *action){[weak replyToNotice:item];}] forControlEvents:UIControlEventTouchUpInside];
  cell.accessoryView=reply;
 }else cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
 return cell;
}
- (void)loadNoticeCovers {
 if(_pendingCovers.count>=2||!_coverQueue.count||!self.viewIfLoaded.window)return;
 NSString *work=_coverQueue.firstObject;[_coverQueue removeObjectAtIndex:0];
 [_pendingCovers addObject:work];
 NSString *scope=DGCurrentFeedScope();
 __weak DGNotices *weak=self;
 [_bridge request:@"detail" parameters:@{@"id":work,@"_backgroundSearch":@YES} completion:^(NSDictionary *result,NSString *error){
  DGNotices *page=weak;if(!page)return;
  [page->_pendingCovers removeObject:work];
  if([scope isEqualToString:DGCurrentFeedScope()]){
   NSDictionary *record=Array(result[@"items"]).firstObject;
   NSString *cover=Text(String(record[@"cover"]));
   if(!cover.length)cover=Text(String(Array(record[@"images"]).firstObject));
   page->_covers[work]=cover;
   if(cover.length){
    for(DGNoticeCell *cell in page->_table.visibleCells)if([cell.workID isEqualToString:work])[cell.workCover remote:cover];
   }
  }
  [page loadNoticeCovers];
 }];
}
- (void)replyToNotice:(NSDictionary *)notice { [self replyToNotice:notice draft:@""]; }
- (void)replyToNotice:(NSDictionary *)notice draft:(NSString *)draft {
 if(self.presentedViewController||![self.viewIfLoaded window])return;
 NSString *work=Text(String(notice[@"workID"])),*comment=Text(String(notice[@"commentID"]));
 NSString *thread=Text(String(notice[@"parentID"]));
 if(!work.length||!comment.length)return;
 if([thread isEqualToString:work]||[thread isEqualToString:comment])thread=@"";
 NSString *scope=DGCurrentFeedScope();
 NSString *title=[@"回复 " stringByAppendingString:Text(String(notice[@"name"]))];
 UIAlertController *editor=[UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
 [editor addTextFieldWithConfigurationHandler:^(UITextField *input){input.placeholder=@"输入回复内容";input.text=draft;}];
 [editor addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 __weak DGNotices *weak=self;__weak UIAlertController *weakEditor=editor;
 [editor addAction:[UIAlertAction actionWithTitle:@"发送" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  DGNotices *self=weak;
  if(!self||![scope isEqualToString:DGCurrentFeedScope()])return;
  NSString *text=[weakEditor.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(!text.length||text.length>500){DGToast(self,@"请输入 1～500 字");return;}
  [self.bridge request:@"noticeReply" parameters:@{@"id":work,@"parent":thread.length?thread:comment,@"target":thread.length?comment:@"",@"text":text} completion:^(NSDictionary *result,NSString *error){
   DGNotices *view=weak;
   if(!view||![scope isEqualToString:DGCurrentFeedScope()])return;
   if([result[@"ok"] boolValue]&&!error){DGToast(view,@"回复已发送");return;}
   UIAlertController *status=[UIAlertController alertControllerWithTitle:@"回复未确认" message:error?:@"请查看评论区，避免重复发送。" preferredStyle:UIAlertControllerStyleAlert];
   [status addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
   [status addAction:[UIAlertAction actionWithTitle:@"查看草稿" style:UIAlertActionStyleDefault handler:^(UIAlertAction *choice){
    dispatch_async(dispatch_get_main_queue(),^{[weak replyToNotice:notice draft:text];});
   }]];
   if(view.viewIfLoaded.window&&!view.presentedViewController)[view presentViewController:status animated:YES completion:nil];
  }];
 }]];
 [self presentViewController:editor animated:YES completion:nil];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
 [table deselectRowAtIndexPath:path animated:YES];if(_opening||path.row>=(NSInteger)_items.count)return;
 NSDictionary *item=_items[path.row];NSString *identifier=Text(String(item[@"workID"]));
 if(!identifier.length){
  NSInteger type=Number(item[@"type"]);NSString *sec=Text(String(item[@"authorID"]));
  if((type==33||type==98)&&sec.length)[self.navigationController pushViewController:DGMakeProfile(_bridge,sec,Text(String(item[@"name"])),@"") animated:YES];
  else DGToast(self,@"这条消息未提供可定位的作品");return;
 }
 _opening=YES;__weak DGNotices *weak=self;
 [_bridge request:@"detail" parameters:@{@"id":identifier} completion:^(NSDictionary *result,NSString *error){
  DGNotices *self=weak;if(!self)return;self->_opening=NO;if(self.navigationController.topViewController!=self)return;
  NSArray *works=Array(result[@"items"]);if(error||!works.count){DGToast(self,error?:@"该作品暂不可查看");return;}
  DGMusicStop();UIViewController *player=DGMakeNoticePlayer(works,self.bridge,Text(String(item[@"commentID"])),Text(String(item[@"parentID"])));
  [self.navigationController pushViewController:player animated:YES];
 }];
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
 if(path.row>=(NSInteger)_items.count)return;
 NSDictionary *item=_items[path.row];
 NSString *work=Text(String(item[@"workID"]));
 if(work.length&&!String(item[@"cover"]).size()&&!_covers[work]&&![_pendingCovers containsObject:work]){
  if(!_covers){_covers=[NSMutableDictionary dictionary];_pendingCovers=[NSMutableSet set];_coverQueue=[NSMutableOrderedSet orderedSet];}
  [_coverQueue addObject:work];[self loadNoticeCovers];
 }
 if(path.row+3>=(NSInteger)_items.count&&_page.hasMore()&&!_loading)[self load];
}
@end
UIViewController *DGMakeNotices(DGBridge *bridge){DGNotices *view=[DGNotices new];view.bridge=bridge;return view;}


UIViewController *DGMakeNoticesGroup(DGBridge *bridge,NSInteger group){DGNotices *page=[DGNotices new];page.bridge=bridge;page.initialGroup=group;return page;}
