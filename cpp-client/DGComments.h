#pragma once
#import "DGCommon.h"
typedef NS_ENUM(NSInteger,DGCommentDragPhase) {
    DGCommentDragBegan, DGCommentDragChanged, DGCommentDragDismissed, DGCommentDragCancelled
};
// The feed owns the panel frame and can make more room for the reply target.
@interface DGComments : UIViewController
@property(nonatomic,copy) NSString *coverURL;
@property(nonatomic) NSInteger expectedCount;
@property(nonatomic) BOOL photoWork;
@property(nonatomic) double videoDuration;
@property(nonatomic,copy) void (^seekAction)(double seconds);
@property(nonatomic,copy) void (^closeAction)(void);
@property(nonatomic,copy) void (^profileAction)(NSString *sec,NSString *name,UIView *source);
@property(nonatomic,copy) void (^dragAction)(CGFloat offset,DGCommentDragPhase phase);
@property(nonatomic,copy) void (^replyHeightChanged)(CGFloat height);
- (instancetype)initWithBridge:(DGBridge *)bridge work:(NSString *)work parent:(NSString *)parent;
- (void)setWorkAuthorID:(NSString *)sec uid:(NSString *)uid;
- (void)focusComment:(NSString *)identifier parent:(NSString *)parent;
- (void)rememberPosition;
- (void)restorePosition;
- (BOOL)isComposerExpanded;
- (BOOL)dismissComposerInput;
- (void)handleEdgeBack;
@end
