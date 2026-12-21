#import "DGComments.h"
#include "ListPolicy.hpp"
#import "DGDiagnostics.h"
#import "DGImageMotion.h"
#import "DGAnimation.h"
#import "DGPreferences.h"
#import "DGCommentUpload.h"
#import "DGImagePipeline.h"
#import "DGFeedCache.h"
#import "DGPhotoPicker.h"
#import "DGSpiderEffect.h"
#import <objc/runtime.h>
#include <unordered_map>
#include "InteractionState.hpp"
static char DGCommentStillRequest;
static NSString *const DGReplyDropKey=@"comment.reply.dropdown";
static void DGClearReplyDrop(UITableViewCell *cell) {
    [cell.layer removeAnimationForKey:DGReplyDropKey];
}
static std::size_t DGAppendCommentPage(douglass::CommentList &list, NSDictionary *result,
                                      std::optional<bool> latest=std::nullopt) {
    if(auto native=DGNativeComments(result))return list.appendCommentPage(std::span<const Comment>(*native),latest);
    std::vector<Comment> rows;
    for(id value in Array(result[@"items"])){
        if([value isKindOfClass:NSDictionary.class])rows.push_back(ReadComment(value));
    }
    return list.appendCommentPage(std::move(rows),latest);
}
static void DGCommentImagesVisible(UIView *view,BOOL visible){if([view isKindOfClass:DGImage.class])[(DGImage *)view setListVisible:visible];for(UIView *child in view.subviews)DGCommentImagesVisible(child,visible);}
void DGLoadCommentStill(DGImage *view,NSString *motion){
    if(!view||!motion.length||view.image||objc_getAssociatedObject(view,&DGCommentStillRequest))return;
    static NSCache<NSString *,UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{cache=[NSCache new];cache.countLimit=24;cache.totalCostLimit=12*1024*1024;});
    UIImage *cached=[cache objectForKey:motion];
    if(cached){view.image=cached;return;}
    AVAssetImageGenerator *generator=[[AVAssetImageGenerator alloc]initWithAsset:Asset(motion)];
    generator.appliesPreferredTrackTransform=YES;
    generator.maximumSize=CGSizeMake(960,960);
    view.previewLoading=YES;
    objc_setAssociatedObject(view,&DGCommentStillRequest,generator,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak DGImage *weakView=view;
    __weak AVAssetImageGenerator *weakGenerator=generator;
    void (^publish)(UIImage *)=^(UIImage *still){
        DGImage *target=weakView;
        AVAssetImageGenerator *request=weakGenerator;
        if(!target||!request||objc_getAssociatedObject(target,&DGCommentStillRequest)!=request)return;
        objc_setAssociatedObject(target,&DGCommentStillRequest,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        target.previewLoading=NO;
        if(still){
            target.image=still;
            const auto bitmap=still.CGImage;
            [cache setObject:still forKey:motion cost:CGImageGetBytesPerRow(bitmap)*CGImageGetHeight(bitmap)];
        }else{
            target.accessibilityValue=@"封面暂不可用";
        }
        DGDiagnostic(@"comments.motion.still",still?@"source=frame result=ready":@"source=frame result=unavailable");
    };
    [generator generateCGImagesAsynchronouslyForTimes:@[[NSValue valueWithCMTime:kCMTimeZero]]
        completionHandler:^(CMTime requested,CGImageRef result,CMTime actual,AVAssetImageGeneratorResult status,NSError *error){
        UIImage *still=result?[UIImage imageWithCGImage:result]:nil;
        dispatch_async(dispatch_get_main_queue(),^{publish(still);});
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        [weakGenerator cancelAllCGImageGeneration];
        publish(nil);
    });
}
void DGConfirmCommentStillSave(UIViewController *host,UIImage *image){
    if(!host||host.presentedViewController)return;
    if(!image){DGToast(host,@"封面还未加载");return;}
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"保存静态图片？" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确认保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        DGSaveImage(host,image);
    }]];
    [host presentViewController:alert animated:YES completion:nil];
}
static UIImage *DGCommentEmojiPlaceholder(){static UIImage *image;static dispatch_once_t once;dispatch_once(&once,^{image=[[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(21,21)]imageWithActions:^(UIGraphicsImageRendererContext *context){}];});return image;}
static void DGLogCommentMotion(NSDictionary *result, BOOL replies) {
    if(!DGDiagnosticEnabled())return;
    if(result[@"commentStage"]||![result[@"media"] isKindOfClass:NSDictionary.class]){
        NSString *stage=Text(String(result[@"commentStage"]));
        DGDiagnostic(@"comments.motion.request_failed",[NSString stringWithFormat:@"replies=%d stage=%@ attempt=%lld network_ms=%lld status=%lld schema=%@ first_schema=%@ first_stage=%@ retry_stage=%@ rows_type=%@ total=%lld expected=%lld",
            replies,stage.length?stage:@"native",Number(result[@"attempt"]),Number(result[@"networkMs"]),
            Number(result[@"statusCode"]),Text(String(result[@"schema"])),Text(String(result[@"firstSchema"])),
            Text(String(result[@"firstStage"])),Text(String(result[@"retryStage"])),Text(String(result[@"rowsType"])),
            Number(result[@"total"]),Number(result[@"expectedCount"])]);
        return;
    }
    NSDictionary *media=result[@"media"];
    DGDiagnostic(@"comments.motion.sources",[NSString stringWithFormat:@"replies=%d rows=%lld visible=%lu images=%lld video=%lld live=%lld declared=%lld playable=%lld unmatched=%lld parse_errors=%lld network_ms=%lld fields=%@",
        replies,Number(media[@"rows"]),(unsigned long)DGCommentRowCount(result),Number(media[@"images"]),Number(media[@"clipRows"]),
        Number(media[@"liveRows"]),Number(media[@"declared"]),Number(media[@"matched"]),Number(media[@"unmatched"]),
        Number(media[@"parseErrors"]),Number(result[@"networkMs"]),Text(String(media[@"fields"]))]);
}

@interface DGCommentImage : DGImage
@property(nonatomic, copy) NSString *sourceURL;
@property(nonatomic, copy) NSString *stillMotionURL;
@property(nonatomic, copy) dispatch_block_t layoutChanged;
- (void)configureSize:(CGSize)size maximum:(CGSize)maximum;
- (void)availableWidth:(CGFloat)width;
@end
@implementation DGCommentImage {
    NSLayoutConstraint *_mediaWidth,*_mediaHeight;
    CGSize _mediaSize,_mediaMaximum;
    CGFloat _availableWidth;
}
- (void)configureSize:(CGSize)size maximum:(CGSize)maximum {
    _mediaSize=size;_mediaMaximum=maximum;
    _mediaWidth=[self.widthAnchor constraintEqualToConstant:maximum.width];
    _mediaWidth.priority=999;
    _mediaHeight=[self.heightAnchor constraintEqualToConstant:maximum.height];
    _mediaHeight.priority=999;
    [NSLayoutConstraint activateConstraints:@[_mediaWidth,_mediaHeight]];
    [self updateMediaSize:NO];
}
- (void)setImage:(UIImage *)image {
    [super setImage:image];
    if(image)_mediaSize=image.size;
    [self updateMediaSize:YES];
}
- (void)availableWidth:(CGFloat)width {
    if(width<=0||fabs(width-_availableWidth)<.5)return;
    _availableWidth=width;
    [self updateMediaSize:YES];
}
- (void)updateMediaSize:(BOOL)notify {
    if(!_mediaWidth)return;
    const auto fitted=douglass::commentMediaSize(_mediaSize.width,_mediaSize.height,
        _availableWidth>0?MIN(_availableWidth,_mediaMaximum.width):_mediaMaximum.width,_mediaMaximum.height);
    if(fabs(_mediaWidth.constant-fitted.width)<.5&&fabs(_mediaHeight.constant-fitted.height)<.5)return;
    _mediaWidth.constant=fitted.width;_mediaHeight.constant=fitted.height;
    [self invalidateIntrinsicContentSize];
    if(notify&&self.layoutChanged)self.layoutChanged();
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if(self.window&&self.stillMotionURL.length)DGLoadCommentStill(self,self.stillMotionURL);
    if(!self.window){
        AVAssetImageGenerator *generator=objc_getAssociatedObject(self,&DGCommentStillRequest);
        if(generator){
            objc_setAssociatedObject(self,&DGCommentStillRequest,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [generator cancelAllCGImageGeneration];
            self.previewLoading=NO;
        }
    }
}
@end

// Keep the text's attachment geometry fixed while each emoji loads independently.
// Updating a bitmap never replaces the label text or changes the comment height.
@interface DGCommentText:UILabel
@property(nonatomic,copy) void (^saveImageAction)(DGCommentImage *);
@property(nonatomic,copy) void (^openMentionAction)(NSDictionary *);
@property(nonatomic,copy) void (^seekAction)(double);
@property(nonatomic) double videoDuration;
@property(nonatomic,copy) dispatch_block_t replyAction;
- (void)displayText:(NSString *)plain emojis:(NSArray<NSDictionary *> *)emojis;
- (void)displayText:(NSString *)plain emojis:(NSArray<NSDictionary *> *)emojis mentions:(NSArray<NSDictionary *> *)mentions;
@end
@implementation DGCommentText{
    NSMutableArray<DGCommentImage *> *_emojiImages;NSMutableArray<NSNumber *> *_emojiPositions;
    NSTextStorage *_storage;NSLayoutManager *_layout;NSTextContainer *_container;
    UITapGestureRecognizer *_textTap;
}
- (void)displayText:(NSString *)plain emojis:(NSArray<NSDictionary *> *)emojis{
    [self displayText:plain emojis:emojis mentions:@[]];
}
- (void)displayText:(NSString *)plain emojis:(NSArray<NSDictionary *> *)emojis mentions:(NSArray<NSDictionary *> *)mentions{
    for(DGCommentImage *image in _emojiImages){[image remote:@""];[image removeFromSuperview];}
    _emojiImages=[NSMutableArray array];_emojiPositions=[NSMutableArray array];
    if(!plain.length&&emojis.count){NSMutableString *names=[NSMutableString string];for(NSDictionary *emoji in emojis)[names appendString:emoji[@"name"]?:@""];plain=names;}
    NSMutableAttributedString *text=[[NSMutableAttributedString alloc]initWithString:plain?:@"" attributes:@{NSFontAttributeName:self.font,NSForegroundColorAttributeName:self.textColor}];
    for(NSDictionary *mention in mentions){
        NSRange range=[mention[@"range"] rangeValue];
        if(range.length&&range.location<text.length&&range.length<=text.length-range.location)
            [text addAttributes:@{@"DGCommentMention":mention,NSForegroundColorAttributeName:UIColor.systemBlueColor} range:range];
    }
    BOOL hasTimeLinks=NO;
    if(self.videoDuration>0&&std::isfinite(self.videoDuration)&&text.length){
        static NSRegularExpression *timePattern;
        static dispatch_once_t once;
        dispatch_once(&once,^{
            timePattern=[NSRegularExpression regularExpressionWithPattern:@"(?<![0-9.:：])([0-9]{1,4})[.:：]([0-5][0-9])(?![0-9]|[.:：][0-9])" options:0 error:nil];
        });
        for(NSTextCheckingResult *match in [timePattern matchesInString:text.string options:0 range:NSMakeRange(0,text.length)]){
            const double seconds=60*[text.string substringWithRange:[match rangeAtIndex:1]].doubleValue+
                [text.string substringWithRange:[match rangeAtIndex:2]].doubleValue;
            if(seconds>self.videoDuration||[text attribute:@"DGCommentMention" atIndex:match.range.location effectiveRange:NULL])continue;
            [text addAttributes:@{@"DGCommentTime":@(seconds),NSForegroundColorAttributeName:UIColor.systemBlueColor} range:match.range];
            hasTimeLinks=YES;
        }
    }
    if(!_textTap){
        _textTap=[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(tapText:)];
        [self addGestureRecognizer:_textTap];
    }
    for(NSDictionary *emoji in emojis){NSString *name=emoji[@"name"],*url=emoji[@"url"];if(!name.length||!url.length)continue;NSUInteger start=0;
        while(start<text.length){NSRange range=[text.string rangeOfString:name options:0 range:NSMakeRange(start,text.length-start)];if(range.location==NSNotFound)break;
            NSTextAttachment *attachment=[NSTextAttachment new];
            attachment.image=DGCommentEmojiPlaceholder();
            attachment.bounds=CGRectMake(0,-4,21,21);
            NSMutableAttributedString *slot=[[NSAttributedString attributedStringWithAttachment:attachment]mutableCopy];
            [slot addAttributes:@{NSFontAttributeName:self.font,@"DGCommentEmojiURL":url} range:NSMakeRange(0,slot.length)];
            [text replaceCharactersInRange:range withAttributedString:slot];
            start=range.location+1;
        }
    }
    self.attributedText=text;self.accessibilityLabel=plain;
    [text enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0,text.length) options:0 usingBlock:^(id value,NSRange range,BOOL *stop){
        NSString *url=[text attribute:@"DGCommentEmojiURL" atIndex:range.location effectiveRange:NULL];if(!value||!url.length)return;
        DGCommentImage *image=[DGCommentImage new];image.sourceURL=url;image.animatedPlayback=YES;image.maximumPixelSize=64;image.contentMode=UIViewContentModeScaleAspectFit;image.showsLoadingIndicator=YES;image.userInteractionEnabled=YES;
        [image addGestureRecognizer:[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(saveEmoji:)]];
        [self addSubview:image];[self->_emojiImages addObject:image];[self->_emojiPositions addObject:@(range.location)];[image remote:url];
    }];
    if(_emojiImages.count||mentions.count||hasTimeLinks){
        _storage=[[NSTextStorage alloc]initWithAttributedString:text];
        _layout=[NSLayoutManager new];
        [_storage addLayoutManager:_layout];
        _container=[[NSTextContainer alloc]initWithSize:CGSizeZero];
        _container.lineFragmentPadding=0;
        _container.lineBreakMode=NSLineBreakByWordWrapping;
        [_layout addTextContainer:_container];
    }else{_storage=nil;_layout=nil;_container=nil;}
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
    [self setNeedsDisplay];
}
- (void)tapText:(UITapGestureRecognizer *)gesture {
    if(_layout&&_storage.length){
        [self layoutHeightAtWidth:self.bounds.size.width];
        const CGPoint point=[gesture locationInView:self];
        const NSUInteger glyph=[_layout glyphIndexForPoint:point inTextContainer:_container fractionOfDistanceThroughGlyph:nil];
        if(glyph<_layout.numberOfGlyphs){
            const CGRect bounds=[_layout boundingRectForGlyphRange:NSMakeRange(glyph,1) inTextContainer:_container];
            if(CGRectContainsPoint(bounds,point)){
                const NSUInteger character=[_layout characterIndexForGlyphAtIndex:glyph];
                NSDictionary *mention=[_storage attribute:@"DGCommentMention" atIndex:character effectiveRange:NULL];
                if(mention&&self.openMentionAction){self.openMentionAction(mention);return;}
                NSNumber *seconds=[_storage attribute:@"DGCommentTime" atIndex:character effectiveRange:NULL];
                if(seconds&&self.seekAction){self.seekAction(seconds.doubleValue);return;}
            }
        }
    }
    if(self.replyAction)self.replyAction();
}
- (CGFloat)layoutHeightAtWidth:(CGFloat)width {
    const CGSize size=CGSizeMake(MAX(1,width),CGFLOAT_MAX);
    if(!CGSizeEqualToSize(_container.size,size))_container.size=size;
    [_layout ensureLayoutForTextContainer:_container];
    return ceil(MAX(self.font.lineHeight,CGRectGetMaxY([_layout usedRectForTextContainer:_container])));
}
- (CGSize)intrinsicContentSize {
    if(!_layout)return [super intrinsicContentSize];
    CGFloat width=self.preferredMaxLayoutWidth;
    if(width<1)width=MAX(1,self.bounds.size.width);
    return CGSizeMake(UIViewNoIntrinsicMetric,[self layoutHeightAtWidth:width]);
}
- (void)drawTextInRect:(CGRect)rect {
    if(!_layout){[super drawTextInRect:rect];return;}
    [self layoutHeightAtWidth:self.bounds.size.width];
    NSRange glyphs=[_layout glyphRangeForTextContainer:_container];
    [_layout drawGlyphsForGlyphRange:glyphs atPoint:CGPointZero];
}
- (void)layoutSubviews{
    [super layoutSubviews];if(!_emojiImages.count)return;
    [self layoutHeightAtWidth:self.bounds.size.width];
    for(NSUInteger index=0;index<_emojiImages.count;++index){
        NSUInteger character=_emojiPositions[index].unsignedIntegerValue;
        NSRange glyph=[_layout glyphRangeForCharacterRange:NSMakeRange(character,1) actualCharacterRange:NULL];
        CGRect line=[_layout lineFragmentRectForGlyphAtIndex:glyph.location effectiveRange:NULL];
        CGPoint baseline=[_layout locationForGlyphAtIndex:glyph.location];
        NSTextAttachment *attachment=[_storage attribute:NSAttachmentAttributeName atIndex:character effectiveRange:NULL];
        CGRect bounds=attachment.bounds;
        _emojiImages[index].frame=CGRectMake(line.origin.x+baseline.x+bounds.origin.x,
            line.origin.y+baseline.y-CGRectGetMaxY(bounds),bounds.size.width,bounds.size.height);
    }
}
- (void)saveEmoji:(UILongPressGestureRecognizer *)gesture{if(gesture.state!=UIGestureRecognizerStateBegan)return;DGHaptic();if(self.saveImageAction)self.saveImageAction((DGCommentImage *)gesture.view);}
@end

static UIColor *DGReplyLinkColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){
        if(traits.userInterfaceStyle==UIUserInterfaceStyleDark)return [UIColor colorWithRed:.70 green:.91 blue:.94 alpha:1];
        return [UIColor colorWithRed:.15 green:.33 blue:.42 alpha:1];
    }];
}
@interface DGCommentActionButton : UIButton
- (CGRect)touchBounds;
@end
@implementation DGCommentActionButton
- (CGRect)touchBounds {
    return CGRectInset(self.bounds,-MAX(7,(44-CGRectGetWidth(self.bounds))/2),
        -MAX(5,(36-CGRectGetHeight(self.bounds))/2));
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint([self touchBounds],point);
}
@end

@interface DGCommentCell : UITableViewCell<UIGestureRecognizerDelegate>
@property(nonatomic,copy) NSString *commentID;
@property(nonatomic,copy) void (^replyAction)(void);
@property(nonatomic,copy) dispatch_block_t composeReply;
@property(nonatomic,copy) dispatch_block_t likeAction;
@property(nonatomic,copy) dispatch_block_t deleteAction;
@property(nonatomic,copy) void (^profileAction)(UIView *source);
@property(nonatomic,readonly) UIImageView *profileAvatar;
@property(nonatomic,copy) NSString *profileSec;
@property(nonatomic,copy) dispatch_block_t replyTargetAction;
@property(nonatomic,copy) void (^mentionAction)(NSDictionary *);
@property(nonatomic,copy) void (^openImageAction)(NSString *,UIImageView *);
@property(nonatomic,copy) void (^saveImageAction)(DGCommentImage *);
@property(nonatomic,copy) void (^copyAction)(NSString *);
@property(nonatomic,copy) dispatch_block_t mediaLayoutAction;
- (void)display:(const Comment &)comment nested:(BOOL)nested expanded:(BOOL)expanded loading:(BOOL)loading workAuthor:(BOOL)workAuthor;
- (void)setThreadConnectionAbove:(BOOL)above below:(BOOL)below depth:(NSUInteger)depth;
- (void)setReplyTarget:(NSString *)name;
- (void)displayMentions:(NSArray<NSDictionary *> *)mentions;
- (void)configureTimeLinks:(double)duration action:(void (^)(double))action;
- (void)setWorkAuthor:(BOOL)workAuthor;
- (void)setOwnComment:(BOOL)own;
- (void)threadExpanded:(BOOL)expanded loading:(BOOL)loading replies:(std::int64_t)replies nested:(BOOL)nested;
- (void)sizeContentForWidth:(CGFloat)width;
- (void)showLikes:(long long)likes liked:(BOOL)liked enabled:(BOOL)enabled;
- (void)showDelete:(BOOL)own enabled:(BOOL)enabled;
@end
@implementation DGCommentCell {
    UIButton *_commentLike,*_deleteButton;
    DGImage *_avatar;
    CAShapeLayer *_threadPath;
    BOOL _lineAbove,_lineBelow;
    NSUInteger _replyDepth;
    NSLayoutConstraint *_avatarTop,*_stackTop,*_stackBottom;
    UILabel *_name,*_authorBadge,*_ownBadge,*_meta;DGCommentText *_body;
    NSArray<NSDictionary *> *_bodyEmojis;
    UIButton *_reply;
    UIButton *_replyTarget;
    UIActivityIndicatorView *_replySpinner;
    UIStackView *_stack,*_media,*_replyRow;
    NSLayoutConstraint *_leading,*_avatarWidth,*_avatarHeight,*_bodyLeading;
    NSString *_plainText;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if((self=[super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor=UIColor.clearColor; self.selectionStyle=UITableViewCellSelectionStyleNone;
        _avatar=[DGImage new]; _avatar.contentMode=UIViewContentModeScaleAspectFill; _avatar.clipsToBounds=YES;
        _avatar.backgroundColor=[UIColor colorWithWhite:1 alpha:.08]; _avatar.userInteractionEnabled=YES;
        [_avatar addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(profile)]];
        _avatar.isAccessibilityElement=YES; _avatar.accessibilityTraits=UIAccessibilityTraitButton;
        _name=Label(12,UIFontWeightSemibold); _name.textColor=UIColor.secondaryLabelColor;
        _name.userInteractionEnabled=YES; [_name addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(profile)]];
        _name.lineBreakMode=NSLineBreakByTruncatingTail;
        _authorBadge=Label(10,UIFontWeightSemibold);
        _authorBadge.text=@"作者";
        _authorBadge.textAlignment=NSTextAlignmentCenter;
        _authorBadge.textColor=UIColor.systemRedColor;
        _authorBadge.backgroundColor=[UIColor.systemRedColor colorWithAlphaComponent:.14];
        _authorBadge.layer.cornerRadius=4;
        _authorBadge.clipsToBounds=YES;
        _authorBadge.isAccessibilityElement=YES;
        _authorBadge.hidden=YES;
        NSLayoutConstraint *badgeWidth=[_authorBadge.widthAnchor constraintEqualToConstant:30];
        badgeWidth.priority=UILayoutPriorityRequired-1;
        badgeWidth.active=YES;
        _ownBadge=Label(10,UIFontWeightSemibold);
        _ownBadge.text=@"你";
        _ownBadge.textAlignment=NSTextAlignmentCenter;
        _ownBadge.textColor=UIColor.systemBlueColor;
        _ownBadge.backgroundColor=[UIColor.systemBlueColor colorWithAlphaComponent:.14];
        _ownBadge.layer.cornerRadius=4;
        _ownBadge.clipsToBounds=YES;
        _ownBadge.hidden=YES;
        NSLayoutConstraint *ownWidth=[_ownBadge.widthAnchor constraintEqualToConstant:20];
        ownWidth.priority=UILayoutPriorityRequired-1;
        ownWidth.active=YES;
        UIStackView *nameRow=[[UIStackView alloc]initWithArrangedSubviews:@[_name,_ownBadge,_authorBadge,[UIView new]]];
        nameRow.alignment=UIStackViewAlignmentCenter;
        nameRow.spacing=5;
        _body=[DGCommentText new];_body.font=[UIFont systemFontOfSize:15];_body.textColor=UIColor.labelColor; _body.numberOfLines=0; _body.userInteractionEnabled=YES;
        [_body setContentCompressionResistancePriority:999 forAxis:UILayoutConstraintAxisVertical];
        __weak DGCommentCell *weakSelf=self;
        _body.saveImageAction=^(DGCommentImage *image){DGCommentCell *cell=weakSelf;if(cell.saveImageAction)cell.saveImageAction(image);};
        _body.openMentionAction=^(NSDictionary *mention){DGCommentCell *cell=weakSelf;if(cell.mentionAction)cell.mentionAction(mention);};
        _body.replyAction=^{[weakSelf tapComposeReply];};
        UILongPressGestureRecognizer *copy=[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(copyText:)];copy.delegate=self;[_body addGestureRecognizer:copy];
        _meta=Label(11,UIFontWeightRegular); _meta.textColor=UIColor.secondaryLabelColor;
        [_meta setContentCompressionResistancePriority:999 forAxis:UILayoutConstraintAxisVertical];
        _meta.lineBreakMode=NSLineBreakByTruncatingTail;
        _commentLike=[DGCommentActionButton buttonWithType:UIButtonTypeSystem];
        [_commentLike addTarget:self action:@selector(tapLike) forControlEvents:UIControlEventTouchUpInside];
        [_commentLike setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        _deleteButton=[DGCommentActionButton buttonWithType:UIButtonTypeSystem];
        [_deleteButton addTarget:self action:@selector(tapDelete) forControlEvents:UIControlEventTouchUpInside];
        [_deleteButton setImage:[UIImage systemImageNamed:@"trash" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10]] forState:UIControlStateNormal];
        _deleteButton.tintColor=UIColor.secondaryLabelColor;
        _deleteButton.accessibilityLabel=@"删除评论";
        _deleteButton.hidden=YES;
        UIStackView *metadata=[[UIStackView alloc]initWithArrangedSubviews:@[_meta,_commentLike,_deleteButton,[UIView new]]];
        metadata.spacing=8;
        metadata.alignment=UIStackViewAlignmentCenter;
        [_meta setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        _media=[UIStackView new]; _media.axis=UILayoutConstraintAxisVertical; _media.alignment=UIStackViewAlignmentLeading; _media.spacing=8;
        _reply=[DGCommentActionButton buttonWithType:UIButtonTypeSystem]; _reply.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;
        _reply.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _reply.tintColor=DGReplyLinkColor();
        [_reply addTarget:self action:@selector(replies) forControlEvents:UIControlEventTouchUpInside];
        _replySpinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _replySpinner.color=_reply.tintColor;
        _replySpinner.hidesWhenStopped=YES;
        _replyRow=[[UIStackView alloc]initWithArrangedSubviews:@[_replySpinner,_reply,[UIView new]]];
        _replyRow.alignment=UIStackViewAlignmentCenter;
        _replyRow.spacing=6;
        _replyTarget=[UIButton buttonWithType:UIButtonTypeSystem];
        _replyTarget.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;
        _replyTarget.titleLabel.font=[UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
        _replyTarget.titleLabel.lineBreakMode=NSLineBreakByTruncatingTail;
        _replyTarget.tintColor=UIColor.secondaryLabelColor;
        [_replyTarget addTarget:self action:@selector(jumpToReplyTarget) forControlEvents:UIControlEventTouchUpInside];
        _replyTarget.hidden=YES;
        _stack=[[UIStackView alloc] initWithArrangedSubviews:@[nameRow,_replyTarget,_body,_media,metadata,_replyRow]];
        _stack.axis=UILayoutConstraintAxisVertical; _stack.spacing=7;
        _avatar.translatesAutoresizingMaskIntoConstraints=NO; _stack.translatesAutoresizingMaskIntoConstraints=NO;

        [self.contentView addSubview:_avatar]; [self.contentView addSubview:_stack];
        _leading=[_avatar.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:18];
        _avatarWidth=[_avatar.widthAnchor constraintEqualToConstant:36]; _avatarHeight=[_avatar.heightAnchor constraintEqualToConstant:36];
        _bodyLeading=[_stack.leadingAnchor constraintEqualToAnchor:_avatar.trailingAnchor constant:11];
        _avatarTop=[_avatar.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14];
        _stackTop=[_stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14];
        _stackBottom=[_stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-13];
        [NSLayoutConstraint activateConstraints:@[_leading,_avatarWidth,_avatarHeight,
            _avatarTop,
            _bodyLeading,
            [_stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-20],
            _stackTop,_stackBottom]];
    } return self;
}
- (void)clearMedia {
    for(DGCommentImage *view in _media.arrangedSubviews.copy) {
        view.layoutChanged=nil;
        [_media removeArrangedSubview:view];[view removeFromSuperview];
    }
}
- (void)addImage:(NSString *)url motion:(NSString *)motion size:(CGSize)size sticker:(BOOL)sticker {
    if(!url.length)return;
    DGCommentImage *image=[DGCommentImage new];
    image.sourceURL=url;
    image.motionURL=motion;
    image.stillMotionURL=[url isEqualToString:motion]?motion:nil;
    image.animatedPlayback=!motion.length;
    image.showsLoadingIndicator=YES;
    image.maximumPixelSize=640;
    image.translatesAutoresizingMaskIntoConstraints=NO;
    image.contentMode=UIViewContentModeScaleAspectFit; image.clipsToBounds=YES; image.layer.cornerRadius=sticker?0:12;
    image.userInteractionEnabled=YES; image.isAccessibilityElement=YES;
    image.accessibilityTraits=UIAccessibilityTraitButton|UIAccessibilityTraitImage;
    image.accessibilityLabel=sticker?@"表情包，轻点查看，长按保存":@"评论图片，轻点查看，长按保存";
    [image addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openImage:)]];
    [image addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(saveImage:)]];
    [_media addArrangedSubview:image];
    [image configureSize:size maximum:sticker?CGSizeMake(132,132):CGSizeMake(202,176)];
    [image.widthAnchor constraintLessThanOrEqualToAnchor:_media.widthAnchor].active=YES;
    __weak DGCommentCell *weak=self;
    image.layoutChanged=^{
        DGCommentCell *cell=weak;
        if(cell.mediaLayoutAction)cell.mediaLayoutAction();
    };
    if(!image.stillMotionURL.length)[image remote:url];
}
- (void)display:(const Comment &)comment nested:(BOOL)nested expanded:(BOOL)expanded loading:(BOOL)loading workAuthor:(BOOL)workAuthor {
    self.commentID=Text(comment.id);
    self.profileSec=Text(comment.authorID);
    [self.contentView.layer removeAnimationForKey:@"comment-focus"];
    [_avatar remote:Text(comment.avatar)]; _leading.constant=nested?66:18;
    _avatarWidth.constant=nested?28:36; _avatarHeight.constant=nested?28:36; _avatar.layer.cornerRadius=nested?14:18;
    _avatar.accessibilityLabel=[Text(comment.author) stringByAppendingString:@"的主页"];
    _name.text=Text(comment.author); _plainText=Text(comment.text); _body.hidden=comment.text.empty()&&comment.emoticons.empty();
    [self setWorkAuthor:workAuthor];
    self.clipsToBounds=nested;
    NSMutableArray *emojis=[NSMutableArray array];for(const auto &emoji:comment.emoticons)[emojis addObject:@{@"name":Text(emoji.first),@"url":Text(emoji.second)}];_bodyEmojis=emojis.copy;
    [self clearMedia];
    for(std::size_t index=0;index<comment.images.size();++index){
        NSString *motion=index<comment.imageMotions.size()?Text(comment.imageMotions[index]):nil;
        const auto size=index<comment.imageSizes.size()?comment.imageSizes[index]:std::pair<double,double>{};
        [self addImage:Text(comment.images[index]) motion:motion size:CGSizeMake(size.first,size.second) sticker:NO];
    }
    if(!comment.sticker.empty() && std::find(comment.images.begin(),comment.images.end(),comment.sticker)==comment.images.end())
        [self addImage:Text(comment.sticker) motion:nil size:CGSizeMake(comment.stickerSize.first,comment.stickerSize.second) sticker:YES];
    _media.hidden=_media.arrangedSubviews.count==0;
    static NSDateFormatter *format;
    static dispatch_once_t once;
    dispatch_once(&once,^{format=[NSDateFormatter new];format.dateFormat=@"yyyy-MM-dd HH:mm";});
    NSString *date=comment.timestamp>0?[format stringFromDate:[NSDate dateWithTimeIntervalSince1970:comment.timestamp]]:@"";
    NSMutableArray *parts=[NSMutableArray array]; if(date.length)[parts addObject:date];
    NSString *location=Text(comment.location); if(location.length)[parts addObject:location];
     _meta.text=[parts componentsJoinedByString:@"   "];
    [self threadExpanded:expanded loading:loading replies:comment.replies nested:nested];
}
- (void)displayMentions:(NSArray<NSDictionary *> *)mentions {
    [_body displayText:_plainText emojis:_bodyEmojis mentions:mentions];
}
- (void)configureTimeLinks:(double)duration action:(void (^)(double))action {
    _body.videoDuration=duration;_body.seekAction=action;
}
- (void)tapComposeReply { if(self.composeReply)self.composeReply(); }
- (void)tapLike { if(self.likeAction)self.likeAction(); }
- (void)tapDelete { if(self.deleteAction)self.deleteAction(); }
- (void)showDelete:(BOOL)own enabled:(BOOL)enabled {
    _deleteButton.hidden=!own;
    _deleteButton.enabled=enabled;
}
- (void)showLikes:(long long)likes liked:(BOOL)liked enabled:(BOOL)enabled {
    UIButtonConfiguration *style=[UIButtonConfiguration plainButtonConfiguration];
    style.image=[UIImage systemImageNamed:liked?@"heart.fill":@"heart" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10]];
    style.imagePadding=3;
    style.contentInsets=NSDirectionalEdgeInsetsMake(1,0,1,0);
    style.attributedTitle=[[NSAttributedString alloc]initWithString:Text(douglass::compact(likes)) attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:11]}];
    style.baseForegroundColor=liked?UIColor.systemPinkColor:UIColor.secondaryLabelColor;
    _commentLike.configuration=style;
    _commentLike.enabled=enabled;
    _commentLike.accessibilityLabel=liked?@"取消评论点赞":@"评论点赞";
    _commentLike.accessibilityValue=[NSString stringWithFormat:@"%lld",likes];
}
- (void)setThreadConnectionAbove:(BOOL)above below:(BOOL)below depth:(NSUInteger)depth {
    _lineAbove=above;_lineBelow=below;
    _replyDepth=depth;
    _threadPath.hidden=!above&&!below;
    const BOOL childReply=depth>0;
    if(childReply){
        _avatarWidth.constant=_avatarHeight.constant=22;
        _avatar.layer.cornerRadius=11;
    }
    _bodyLeading.constant=childReply?8:11;
    _avatarTop.constant=_stackTop.constant=childReply?5:14;
    _stackBottom.constant=childReply?-5:-13;
    _stack.spacing=childReply?5:7;
    _name.font=[UIFont systemFontOfSize:childReply?11:12 weight:UIFontWeightSemibold];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSNumber *preferredSize=[prefs objectForKey:@"douglass.comments.fontSize"];
    const CGFloat size=std::clamp(preferredSize?preferredSize.doubleValue:15.,11.,24.)-(childReply?2:0);
    NSString *fontName=[prefs stringForKey:@"douglass.comments.fontName"];
    _body.font=(fontName.length?[UIFont fontWithName:fontName size:size]:nil)?:[UIFont systemFontOfSize:size];
    _body.textColor=DGColorFromRGB(DGCommentRGB())?:UIColor.labelColor;
    _meta.font=[UIFont systemFontOfSize:childReply?10:11];
    [self setNeedsLayout];
}
- (void)setReplyTarget:(NSString *)name {
    _replyTarget.hidden=!name.length;
    [_replyTarget setTitle:name.length?[@"↳ 回复 " stringByAppendingString:name]:nil forState:UIControlStateNormal];
    [_stack setCustomSpacing:name.length?1:UIStackViewSpacingUseDefault afterView:_stack.arrangedSubviews.firstObject];
    [_stack setCustomSpacing:2 afterView:_replyTarget];
}
- (void)jumpToReplyTarget {if(self.replyTargetAction)self.replyTargetAction();}
- (void)setWorkAuthor:(BOOL)workAuthor {
    _authorBadge.hidden=!workAuthor;
}
- (void)setOwnComment:(BOOL)own {
    _ownBadge.hidden=!own;
}
- (void)threadExpanded:(BOOL)expanded loading:(BOOL)loading replies:(std::int64_t)replies nested:(BOOL)nested {
    _replyRow.hidden=nested||replies<=0;
    NSString *replyText=expanded?@"收起回复 ︿":[NSString stringWithFormat:@"展开 %@ 条回复 ﹀",Text(douglass::compact(replies))];
    if(!_replyRow.hidden&&loading&&expanded){
        replyText=@"正在加载回复…";
        [_replySpinner startAnimating];
    }else [_replySpinner stopAnimating];
    [_reply setTitle:replyText forState:UIControlStateNormal];
}
- (void)layoutSubviews {
    [self sizeContentForWidth:self.bounds.size.width];
    [super layoutSubviews];
    const CGRect avatar=_avatar.frame;
    const CGFloat start=_lineAbove?0:CGRectGetMaxY(avatar);
    const CGFloat end=_lineBelow?CGRectGetHeight(self.contentView.bounds):CGRectGetMidY(avatar);
    if(_lineAbove||_lineBelow){
        const CGFloat center=80;
        if(!_threadPath){
            _threadPath=[CAShapeLayer layer];_threadPath.lineWidth=2.25;
            _threadPath.fillColor=nil;_threadPath.lineCap=kCALineCapRound;
            [self.contentView.layer insertSublayer:_threadPath atIndex:0];
        }
        UIBezierPath *path=[UIBezierPath bezierPath];
        [path moveToPoint:CGPointMake(center,start)];[path addLineToPoint:CGPointMake(center,end)];
        if(CGRectGetMinX(avatar)>center){
            [path moveToPoint:CGPointMake(center,CGRectGetMidY(avatar))];
            [path addLineToPoint:CGPointMake(CGRectGetMinX(avatar),CGRectGetMidY(avatar))];
        }
        [CATransaction begin];[CATransaction setDisableActions:YES];
        _threadPath.frame=self.contentView.bounds;
        _threadPath.strokeColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
        _threadPath.path=path.CGPath;[CATransaction commit];
    }
    _threadPath.hidden=!_lineAbove&&!_lineBelow;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit=[super hitTest:point withEvent:event];
    if(!hit)return nil;
    for(UIView *view=hit;view&&view!=self;view=view.superview){
        if([view isKindOfClass:DGCommentImage.class])return hit;
        if([view isKindOfClass:DGCommentActionButton.class]&&CGRectContainsPoint(view.bounds,[self convertPoint:point toView:view]))return hit;
        if([view isKindOfClass:UIControl.class]&&![view isKindOfClass:DGCommentActionButton.class])return hit;
    }

    UIButton *nearest=nil;
    CGFloat nearestDistance=CGFLOAT_MAX;
    for(DGCommentActionButton *button in @[_reply,_commentLike,_deleteButton]){
        if(button.hidden||button.superview.hidden||!button.enabled)continue;
        const CGRect frame=[button convertRect:button.bounds toView:self];
        if(CGRectIsEmpty(frame))continue;
        if(!CGRectContainsPoint([button touchBounds],[self convertPoint:point toView:button]))continue;
        const CGFloat dx=MAX(0,MAX(CGRectGetMinX(frame)-point.x,point.x-CGRectGetMaxX(frame)));
        const CGFloat dy=MAX(0,MAX(CGRectGetMinY(frame)-point.y,point.y-CGRectGetMaxY(frame)));
        const CGFloat distance=hypot(dx,dy);
        if(distance<nearestDistance){nearest=button;nearestDistance=distance;}
    }
    return nearest?:hit;
}
- (void)sizeContentForWidth:(CGFloat)width {
    if(_replyDepth&&width>0){
        // Keep room for the reply text as longer branches approach the right edge.
        const CGFloat first=MIN(120,MAX(86,width*.30));
        const CGFloat room=MAX(12,MIN(width*.24,width-first-174));
        _leading.constant=first+room*(-std::expm1(-12.0*(_replyDepth-1)/room));
    }
    CGFloat bodyWidth=width-_leading.constant-_avatarWidth.constant-_bodyLeading.constant-20;
    if(bodyWidth<1)return;
    if(fabs(_body.preferredMaxLayoutWidth-bodyWidth)>.5){
        _body.preferredMaxLayoutWidth=bodyWidth;
        [_body invalidateIntrinsicContentSize];
        [_body setNeedsDisplay];
    }
    for(DGCommentImage *image in _media.arrangedSubviews)[image availableWidth:bodyWidth];
}
- (UIImageView *)profileAvatar {return _avatar;}
- (void)profile {if(self.profileAction)self.profileAction(_avatar);}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch{for(UIView *view=touch.view;view&&view!=_body;view=view.superview)if([view isKindOfClass:DGCommentImage.class])return NO;return YES;}
- (void)replies { if(self.replyAction)self.replyAction(); }
- (void)openImage:(UITapGestureRecognizer *)gesture {
    DGCommentImage *image=(DGCommentImage *)gesture.view; if(self.openImageAction)self.openImageAction(image.sourceURL,image);
}
- (void)saveImage:(UILongPressGestureRecognizer *)gesture {
    if(gesture.state!=UIGestureRecognizerStateBegan)return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    if(self.saveImageAction)self.saveImageAction((DGCommentImage *)gesture.view);
}
- (void)copyText:(UILongPressGestureRecognizer *)gesture {
    if(gesture.state!=UIGestureRecognizerStateBegan||!_body.text.length)return;
    if(self.copyAction)self.copyAction(_plainText);
}
- (void)prepareForReuse {
    [super prepareForReuse];
    self.commentID=nil;
    self.profileSec=nil;
    [self.contentView.layer removeAnimationForKey:@"comment-focus"];
    DGClearReplyDrop(self);
    [_replySpinner stopAnimating];
    self.replyTargetAction=nil;
    self.mediaLayoutAction=nil;self.copyAction=nil;self.replyAction=nil; self.profileAction=nil;self.mentionAction=nil; self.openImageAction=nil; self.saveImageAction=nil;[_body displayText:@"" emojis:@[]]; [self clearMedia];
}
@end

@interface DGReplyFooterCell : UITableViewCell
@property(nonatomic,copy) void (^loadAction)(void);
@property(nonatomic,copy) void (^collapseAction)(void);
- (void)loading:(BOOL)loading more:(BOOL)more error:(BOOL)error count:(NSUInteger)count;
@end
@implementation DGReplyFooterCell {
    UIButton *_load,*_collapse;
    UIActivityIndicatorView *_spinner;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if((self=[super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor=UIColor.clearColor; self.selectionStyle=UITableViewCellSelectionStyleNone;
        _load=[UIButton buttonWithType:UIButtonTypeSystem]; _load.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeft;
        _load.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium]; _load.tintColor=DGReplyLinkColor();
        _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.hidesWhenStopped=YES;_spinner.userInteractionEnabled=NO;
        _spinner.frame=CGRectMake(0,2,26,26);[_load addSubview:_spinner];
        [_load addTarget:self action:@selector(load) forControlEvents:UIControlEventTouchUpInside];
        _collapse=[UIButton buttonWithType:UIButtonTypeSystem]; [_collapse setTitle:@"收起 ︿" forState:UIControlStateNormal];
        _collapse.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium]; _collapse.tintColor=UIColor.secondaryLabelColor;
        [_collapse addTarget:self action:@selector(collapse) forControlEvents:UIControlEventTouchUpInside];
        _load.translatesAutoresizingMaskIntoConstraints=NO; _collapse.translatesAutoresizingMaskIntoConstraints=NO;
        [self.contentView addSubview:_load]; [self.contentView addSubview:_collapse];
        [NSLayoutConstraint activateConstraints:@[
            [_load.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:105],
            [_load.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:2],
            [_load.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-11],
            [_load.heightAnchor constraintGreaterThanOrEqualToConstant:30],
            [_load.trailingAnchor constraintLessThanOrEqualToAnchor:_collapse.leadingAnchor constant:-8],
            [_collapse.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-20],
            [_collapse.centerYAnchor constraintEqualToAnchor:_load.centerYAnchor],[_collapse.widthAnchor constraintEqualToConstant:56]]];
    } return self;
}
- (void)loading:(BOOL)loading more:(BOOL)more error:(BOOL)error count:(NSUInteger)count {
    NSString *title=loading?@"":error?@"加载失败，轻点重试":more?@"继续展开回复 ﹀":count?@"已显示全部回复":@"暂无可显示的回复";
    if(loading)[_spinner startAnimating];else [_spinner stopAnimating];
    [_load setTitle:title forState:UIControlStateNormal]; _load.enabled=!loading&&(more||error);
}
- (void)load { if(self.loadAction)self.loadAction(); }
- (void)collapse { if(self.collapseAction)self.collapseAction(); }
- (void)prepareForReuse {
    [super prepareForReuse];
    DGClearReplyDrop(self);
    self.loadAction=nil;
    self.collapseAction=nil;
}
@end

namespace {
using DGReplyRow=douglass::CommentReplyRow;
struct DGReplyState {
    douglass::CommentList items;
    std::vector<DGReplyRow> rows;
    bool regrouped=false;
    douglass::CursorPage page;
    bool expanded=false,loading=false,loaded=false,failed=false;

    const Comment &atRow(std::size_t row) const { return items[rows[row-1].item]; }
    std::optional<std::size_t> rowOf(const std::string &id) const {
        const auto item=items.indexOf(id);
        if(!item)return std::nullopt;
        for(std::size_t row=0;row<rows.size();++row)if(rows[row].item==*item)return row+1;
        return std::nullopt;
    }
    void arrange(const std::string &parent) {
        auto next=douglass::commentReplyRows(items,parent);
        regrouped=rows.size()>next.size()||!std::equal(rows.begin(),rows.end(),next.begin());
        rows=std::move(next);
    }
}; }

static NSDictionary *DGCommentMentionLink(NSRange range, NSString *name, NSString *sec, NSString *uid) {
    return @{@"range":[NSValue valueWithRange:range],@"name":name?:@"",@"sec":sec?:@"",@"uid":uid?:@""};
}
static NSArray<NSDictionary *> *DGCommentMentionLinks(const Comment &comment) {
    NSString *text=Text(comment.text);
    NSMutableArray *links=[NSMutableArray array];
    NSMutableIndexSet *covered=[NSMutableIndexSet indexSet];
    for(const auto &entry:comment.mentions){
        NSRange range=NSMakeRange(entry.start,entry.end-entry.start);
        if(NSMaxRange(range)>text.length||[text characterAtIndex:range.location]!='@'){
            NSRange points=NSMakeRange(entry.start,entry.end-entry.start);
            NSData *prefix=[text dataUsingEncoding:NSUTF32LittleEndianStringEncoding];
            if(NSMaxRange(points)>prefix.length/4)continue;
            NSData *before=[prefix subdataWithRange:NSMakeRange(0,4*points.location)];
            NSData *token=[prefix subdataWithRange:NSMakeRange(4*points.location,4*points.length)];
            NSString *head=[[NSString alloc]initWithData:before encoding:NSUTF32LittleEndianStringEncoding];
            NSString *word=[[NSString alloc]initWithData:token encoding:NSUTF32LittleEndianStringEncoding];
            range=NSMakeRange(head.length,word.length);
        }
        if(!range.length||NSMaxRange(range)>text.length||[text characterAtIndex:range.location]!='@'||
           [covered intersectsIndexesInRange:range])continue;
        NSString *name=[[text substringWithRange:NSMakeRange(range.location+1,range.length-1)]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!name.length)continue;
        [links addObject:DGCommentMentionLink(range,name,Text(entry.sec),Text(entry.uid))];
        [covered addIndexesInRange:range];
    }
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once,^{pattern=[NSRegularExpression regularExpressionWithPattern:@"(?<![\\p{L}\\p{N}._%+-])@[^\\S\\r\\n]*([\\p{L}\\p{M}\\p{N}_·.-]+)" options:0 error:nil];});
    [pattern enumerateMatchesInString:text options:0 range:NSMakeRange(0,text.length)
        usingBlock:^(NSTextCheckingResult *match, NSMatchingFlags flags, BOOL *stop){
        if(links.count>=32){*stop=YES;return;}
        if(!match||[covered intersectsIndexesInRange:match.range])return;
        NSString *name=[text substringWithRange:[match rangeAtIndex:1]];
        [links addObject:DGCommentMentionLink(match.range,name,nil,nil)];
    }];
    return links.copy;
}

@interface DGCommentEmojiCell : UICollectionViewCell
@property(nonatomic,readonly) UIImage *emojiImage;
- (void)displayEmoji:(NSDictionary *)item;
@end

@implementation DGCommentEmojiCell {
    DGImage *_icon;
    UILabel *_fallback;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if((self=[super initWithFrame:frame])){
        _fallback=Label(9,UIFontWeightMedium);
        _fallback.textColor=UIColor.secondaryLabelColor;
        _fallback.textAlignment=NSTextAlignmentCenter;
        _fallback.adjustsFontSizeToFitWidth=YES;
        _icon=[DGImage new];
        _icon.maximumPixelSize=96;
        _icon.contentMode=UIViewContentModeScaleAspectFit;
        _icon.userInteractionEnabled=NO;
        [self.contentView addSubview:_fallback];
        [self.contentView addSubview:_icon];
        __weak UILabel *fallback=_fallback;
        _icon.imageReady=^(UIImage *image){fallback.hidden=YES;};
        self.isAccessibilityElement=YES;
        self.accessibilityTraits=UIAccessibilityTraitButton;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _fallback.frame=CGRectInset(self.contentView.bounds,2,0);
    _icon.bounds=CGRectMake(0,0,27,27);
    _icon.center=CGPointMake(CGRectGetMidX(self.contentView.bounds),CGRectGetMidY(self.contentView.bounds));
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [_icon remote:@""];
}
- (void)displayEmoji:(NSDictionary *)item {
    _fallback.text=Text(String(item[@"name"]));
    self.accessibilityLabel=_fallback.text;
    [_icon remote:Text(String(item[@"url"]))];
    _fallback.hidden=_icon.image!=nil;
}
- (UIImage *)emojiImage {return _icon.image;}
@end

@interface DGCommentEmojiAttachment : NSTextAttachment
@property(nonatomic,copy) NSString *code;
@end
@implementation DGCommentEmojiAttachment
@end

@interface DGCommentDraft : NSObject
@property(nonatomic,copy) NSAttributedString *text;
@property(nonatomic,copy) NSArray<DGCommentPhoto *> *photos;
@end
@implementation DGCommentDraft
@end

@interface DGComments () <UITableViewDataSource,UITableViewDelegate,UIGestureRecognizerDelegate,UITextViewDelegate,
                           UICollectionViewDataSource,UICollectionViewDelegateFlowLayout>
@end
static void LoadCommentPhotos(NSArray<PHAsset *> *picks,NSUInteger index,NSMutableArray<DGCommentPhoto *> *photos,
                              void (^completion)(NSArray<DGCommentPhoto *> *)) {
    if(index>=picks.count){completion(photos.copy);return;}
    PHImageRequestOptions *options=[PHImageRequestOptions new];
    options.networkAccessAllowed=YES;
    options.deliveryMode=PHImageRequestOptionsDeliveryModeHighQualityFormat;
    NSString *suffix=[PHAssetResource assetResourcesForAsset:picks[index]].firstObject.originalFilename.pathExtension.lowercaseString;
    options.version=[suffix isEqualToString:@"gif"]?PHImageRequestOptionsVersionOriginal:PHImageRequestOptionsVersionCurrent;
    [[PHImageManager defaultManager] requestImageDataAndOrientationForAsset:picks[index] options:options
        resultHandler:^(NSData *data,NSString *type,CGImagePropertyOrientation orientation,NSDictionary *info){
            if([info[PHImageResultIsDegradedKey] boolValue])return;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
                DGCommentPhoto *photo=DGReadCommentPhoto(data);
                dispatch_async(dispatch_get_main_queue(),^{
                    if(photo)[photos addObject:photo];
                    LoadCommentPhotos(picks,index+1,photos,completion);
                });
            });
        }];
}
@implementation DGComments {
    DGBridge *_bridge;
    DGImage *_backdrop;
    UIVisualEffectView *_backdropEffect;
    UIView *_backdropShade;
    NSString *_workID,*_parent,*_focusID,*_focusParent,*_highlightID;
    std::string _workAuthorID,_workAuthorUID;
    NSUInteger _focusPages;
    UIView *_closeBackground;
    UIView *_handle,*_separator,*_handleHit;
    UILabel *_titleLabel,*_modeLabel,*_empty,*_sortHint;UISegmentedControl *_sort;
    UIButton *_close,*_footer,*_webRead;
    UITableView *_table;
    UIVisualEffectView *_composer;
    UIVisualEffectView *_composerBlur;
    UIView *_composerBlurMask,*_composerShade;
    UIButton *_dismissComposerArea;
    UITextView *_commentInput;
    UILabel *_commentPlaceholder;
    UIButton *_commentSend,*_commentPhoto,*_commentEmoji;
    UICollectionView *_emojiTray;
    NSArray<NSDictionary *> *_emojis;
    NSLayoutConstraint *_emojiHeight;
    BOOL _loadingEmojis,_wantsEmojis;
    NSUInteger _emojiAnimationRevision;
    CGFloat _composerCoveredHeight;
    NSString *_composeParent,*_composeTarget;
    NSMutableDictionary<NSString *,DGCommentDraft *> *_commentDrafts;
    douglass::ReadingPosition _composeOrigin;
    CGFloat _composeScrollPadding,_replyRequestedHeight;
    NSString *_viewerUID,*_viewerSec;
    NSMutableSet<NSString *> *_ownPublished,*_pendingDeletes;
    NSMutableArray<DGCommentPhoto *> *_photoDrafts;
    UIScrollView *_photoStrip;
    UIStackView *_photoPreviews;
    NSLayoutConstraint *_composerHeight,*_commentInputHeight;
    BOOL _sendingComment,_loadingPhoto;
    NSMutableSet<NSString *> *_pendingLikes;
    NSMutableDictionary<NSString *,NSArray<NSNumber *> *> *_localLikes;
    UIVisualEffectView *_replyReturnGlass;
    douglass::ReadingPosition _replyReturn;
    NSInteger _replyReturnDirection;
    NSUInteger _replyReturnRevision;
    NSMutableDictionary<NSString *,NSNumber *> *_rowHeights;CGFloat _heightWidth;
    douglass::CursorPage _page;
    NSUInteger _duplicateCommentPages;
    BOOL _canRescanAfterPosting,_commentPrefetchQueued;
    BOOL _loading,_failed,_remembered,_commentVerificationRequired;CGPoint _savedOffset;
    BOOL _previewOpen,_previewReturning,_previewUserMoved;NSMutableDictionary *_previewUpdates;douglass::ReadingPosition _previewPosition;
    BOOL _mediaLayoutDirty,_mediaLayoutScheduled,_updatingMediaLayout;
    CFTimeInterval _replyRevealUntil;
    NSHashTable<UITableViewCell *> *_replyDropCells;
    UIView *_replyTailOverlay;
    NSUInteger _replyDropRevision;
    NSSet<NSIndexPath *> *_revealingReplies;
    NSHashTable<UITableViewCell *> *_revealedCells;
    CGFloat _replyRevealTop;
    UIActivityIndicatorView *_loadSpinner;
    douglass::CommentList _comments;
    std::unordered_map<std::string,DGReplyState> _replyStates;
}
- (instancetype)initWithBridge:(DGBridge *)bridge work:(NSString *)work parent:(NSString *)parent {
    if((self=[super init])) { _bridge=bridge; _workID=work.copy; _parent=parent.copy; } return self;
}
- (void)setWorkAuthorID:(NSString *)sec uid:(NSString *)uid {
    auto authorID=String(sec),authorUID=String(uid);
    if(authorUID=="0")authorUID.clear();
    if(_workAuthorID==authorID&&_workAuthorUID==authorUID)return;
    _workAuthorID=std::move(authorID);
    _workAuthorUID=std::move(authorUID);
    if(!self.isViewLoaded)return;
    for(NSIndexPath *path in _table.indexPathsForVisibleRows){
        if(path.section<0||(std::size_t)path.section>=_comments.size())continue;
        const Comment *comment=&_comments[path.section];
        const auto replies=_replyStates.find(comment->id);
        if(path.row>0){
            if(replies==_replyStates.end()||(std::size_t)path.row>replies->second.rows.size())continue;
            comment=&replies->second.atRow(path.row);
        }
        UITableViewCell *cell=[_table cellForRowAtIndexPath:path];
        if([cell isKindOfClass:DGCommentCell.class]){
            [(DGCommentCell *)cell setWorkAuthor:douglass::matchesAuthor(comment->authorID,comment->authorUID,_workAuthorID,_workAuthorUID)];
        }
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _rowHeights=[NSMutableDictionary dictionary];
    _backdrop=[DGImage new];_backdrop.contentMode=UIViewContentModeScaleAspectFill;_backdrop.clipsToBounds=YES;
    _backdrop.userInteractionEnabled=NO;
    [self.view addSubview:_backdrop];
    _backdropEffect=[[UIVisualEffectView alloc]initWithEffect:nil];
    _backdropEffect.userInteractionEnabled=NO;
    [self.view addSubview:_backdropEffect];
    _backdropShade=[UIView new];
    _backdropShade.userInteractionEnabled=NO;
    [self.view addSubview:_backdropShade];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateAppearance) name:@"DGAppearanceChanged" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(commentTextChanged) name:@"DGCommentTextChanged" object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateAppearance) name:@"DouGlassSettingsChanged" object:nil];
    self.view.clipsToBounds=YES;
    [self updateAppearance];
    self.view.layer.cornerRadius=30; self.view.layer.cornerCurve=kCACornerCurveContinuous;
    self.view.layer.maskedCorners=kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner;
    _handle=[UIView new]; _handle.backgroundColor=UIColor.tertiaryLabelColor; _handle.layer.cornerRadius=2.5; [self.view addSubview:_handle];
    _handleHit=[UIView new];[self.view addSubview:_handleHit];UIPanGestureRecognizer *drag=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(dragHandle:)];drag.delegate=self;[_handleHit addGestureRecognizer:drag];_handleHit.isAccessibilityElement=YES;_handleHit.accessibilityLabel=@"向下拖动关闭评论";
    _titleLabel=Label(18,UIFontWeightSemibold); _titleLabel.text=_parent.length?@"回复":@"评论"; _titleLabel.textAlignment=NSTextAlignmentCenter; [self.view addSubview:_titleLabel];
    _modeLabel=Label(10,UIFontWeightRegular); _modeLabel.text=@"";_modeLabel.hidden=YES; _modeLabel.textColor=[UIColor colorWithWhite:1 alpha:.5]; [self.view addSubview:_modeLabel];
    _sort=[[UISegmentedControl alloc]initWithItems:@[@"最热",@"最新"]];_sort.selectedSegmentIndex=0;[_sort addTarget:self action:@selector(sortChanged) forControlEvents:UIControlEventValueChanged];[self.view addSubview:_sort];_sort.hidden=_parent.length>0;
    _sortHint=Label(10,UIFontWeightRegular);_sortHint.text=@"后续评论追加，切换排序重排";_sortHint.textColor=UIColor.secondaryLabelColor;[self.view addSubview:_sortHint];_sortHint.hidden=_sort.hidden;
    _webRead=[UIButton buttonWithType:UIButtonTypeSystem];
    [_webRead setTitle:@"从官网读取评论" forState:UIControlStateNormal];
    _webRead.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    [_webRead addTarget:self action:@selector(readOfficialComments) forControlEvents:UIControlEventTouchUpInside];
    _webRead.hidden=YES;[self.view addSubview:_webRead];
    _closeBackground=[UIView new];
    _closeBackground.backgroundColor=UIColor.tertiarySystemFillColor;
    _closeBackground.layer.cornerRadius=16;
    _close=Symbol(@"xmark",self,@selector(close));
    [_close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    _close.accessibilityLabel=@"关闭评论，继续浏览当前作品";
    [_closeBackground addSubview:_close];[self.view addSubview:_closeBackground];
    _separator=[UIView new]; _separator.backgroundColor=[UIColor colorWithWhite:1 alpha:.10]; [self.view addSubview:_separator];
    _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain]; _table.backgroundColor=UIColor.clearColor;
    _table.separatorStyle=UITableViewCellSeparatorStyleNone; _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=112;
    _table.estimatedSectionHeaderHeight=0; _table.estimatedSectionFooterHeight=0; _table.sectionHeaderHeight=0; _table.sectionFooterHeight=0;
    _table.sectionHeaderTopPadding=0;
    _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever; _table.alwaysBounceVertical=YES; _table.showsVerticalScrollIndicator=NO;
    _table.keyboardDismissMode=UIScrollViewKeyboardDismissModeInteractive;
    _table.contentInset=UIEdgeInsetsMake(0,0,8,0);
    _table.dataSource=self; _table.delegate=self;
    [_table registerClass:DGCommentCell.class forCellReuseIdentifier:@"comment"]; [_table registerClass:DGReplyFooterCell.class forCellReuseIdentifier:@"reply-footer"];
    [self.view addSubview:_table];
    _replyReturnGlass=Glass(22);
    _replyReturnGlass.hidden=YES;
    [self.view addSubview:_replyReturnGlass];
    UIButton *replyReturn=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *configuration=[UIButtonConfiguration plainButtonConfiguration];
    configuration.title=@"回到跳转前";
    configuration.image=[UIImage systemImageNamed:@"arrow.uturn.backward"];
    configuration.imagePadding=6;
    configuration.baseForegroundColor=UIColor.labelColor;
    replyReturn.configuration=configuration;
    replyReturn.frame=CGRectMake(0,0,138,44);
    [replyReturn addTarget:self action:@selector(returnToReply) forControlEvents:UIControlEventTouchUpInside];
    [_replyReturnGlass.contentView addSubview:replyReturn];
    _footer=[UIButton buttonWithType:UIButtonTypeSystem]; _footer.frame=CGRectMake(0,0,320,58);
    _footer.tintColor=UIColor.secondaryLabelColor; _footer.titleLabel.font=[UIFont systemFontOfSize:12];
    [_footer addTarget:self action:@selector(loadMoreFromFooter) forControlEvents:UIControlEventTouchUpInside]; _table.tableFooterView=_footer;
    _loadSpinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _loadSpinner.hidesWhenStopped=YES;_loadSpinner.userInteractionEnabled=NO;
    _loadSpinner.center=CGPointMake(_footer.bounds.size.width/2,_footer.bounds.size.height/2);
    _loadSpinner.autoresizingMask=UIViewAutoresizingFlexibleLeftMargin|UIViewAutoresizingFlexibleRightMargin|UIViewAutoresizingFlexibleTopMargin|UIViewAutoresizingFlexibleBottomMargin;
    [_footer addSubview:_loadSpinner];
    _empty=Label(14,UIFontWeightRegular); _empty.textColor=UIColor.secondaryLabelColor; _empty.textAlignment=NSTextAlignmentCenter; _empty.numberOfLines=0;
    __weak DGComments *weak=self;
    [self installComposer];
    _table.backgroundView=_empty; [self loadMore];
    if(DGSessionMayBeSignedIn()){
        [_bridge request:@"profile" parameters:@{@"_quietVerification":@YES} completion:^(NSDictionary *profile,NSString *error){
            DGComments *panel=weak;
            if(!panel||error||![profile[@"loggedIn"] boolValue])return;
            panel->_viewerUID=Text(String(profile[@"uid"]));
            panel->_viewerSec=Text(String(profile[@"sec"]));
            for(UITableViewCell *row in panel->_table.visibleCells)
                if([row isKindOfClass:DGCommentCell.class])[panel updateDeleteForCell:(DGCommentCell *)row at:[panel->_table indexPathForCell:row]];
        }];
    }
}
- (void)installComposer {
    _composer=Glass(22);
    DGUnstyleGlass(_composer);
    _composer.contentView.backgroundColor=UIColor.clearColor;
    if(@available(iOS 26.0,*)){
        UIGlassEffect *glass=[UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        glass.tintColor=DGSurfaceColor(NO,.12);
        glass.interactive=YES;
        _composer.effect=glass;
        UIScrollEdgeElementContainerInteraction *edge=[UIScrollEdgeElementContainerInteraction new];
        edge.edge=UIRectEdgeBottom;
        edge.scrollView=_table;
        [_composer addInteraction:edge];
        _table.bottomEdgeEffect.style=UIScrollEdgeEffectStyle.softStyle;
    }
    _composerShade=[UIView new];
    _composerShade.backgroundColor=[UIColor colorWithWhite:0 alpha:.13];
    _composerShade.alpha=0;
    _composerShade.userInteractionEnabled=NO;
    [self.view addSubview:_composerShade];
    _dismissComposerArea=[UIButton buttonWithType:UIButtonTypeCustom];
    _dismissComposerArea.frame=self.view.bounds;
    _dismissComposerArea.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _dismissComposerArea.accessibilityLabel=@"收起评论输入框";
    _dismissComposerArea.hidden=YES;
    [_dismissComposerArea addTarget:self action:@selector(tapOutsideComposer) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *dismissDrag=[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(dragHandle:)];
    dismissDrag.delegate=self;
    [_dismissComposerArea addGestureRecognizer:dismissDrag];
    [self.view addSubview:_dismissComposerArea];
    _composerBlur=[[UIVisualEffectView alloc]initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    _composerBlur.userInteractionEnabled=NO;
    _composerBlurMask=[UIView new];
    CAGradientLayer *gradient=[CAGradientLayer layer];
    gradient.colors=@[(id)UIColor.clearColor.CGColor,(id)[UIColor colorWithWhite:1 alpha:.45].CGColor,(id)UIColor.whiteColor.CGColor];
    gradient.locations=@[@0,@.43,@1];
    [_composerBlurMask.layer addSublayer:gradient];
    [self.view addSubview:_composerBlur];
    UICollectionViewFlowLayout *emojiLayout=[UICollectionViewFlowLayout new];
    emojiLayout.minimumLineSpacing=6;
    emojiLayout.minimumInteritemSpacing=0;
    emojiLayout.sectionInset=UIEdgeInsetsMake(8,14,8,14);
    _emojiTray=[[UICollectionView alloc]initWithFrame:CGRectZero collectionViewLayout:emojiLayout];
    _emojiTray.hidden=YES;
    _emojiTray.bounces=NO;
    _emojiTray.alwaysBounceVertical=NO;
    _emojiTray.alwaysBounceHorizontal=NO;
    _emojiTray.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _emojiTray.translatesAutoresizingMaskIntoConstraints=NO;
    _emojiTray.dataSource=self;
    _emojiTray.delegate=self;
    [_emojiTray registerClass:DGCommentEmojiCell.class forCellWithReuseIdentifier:@"emoji"];
    [self.view addSubview:_emojiTray];
    _composer.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:_composer];
    _commentInput=[UITextView textViewUsingTextLayoutManager:NO];
    _commentInput.backgroundColor=UIColor.clearColor;
    _commentInput.font=[UIFont systemFontOfSize:14];
    _commentInput.textColor=UIColor.labelColor;
    _commentInput.textContainer.lineBreakMode=NSLineBreakByCharWrapping;
    _commentInput.textContainer.lineFragmentPadding=0;
    _commentInput.textContainerInset=UIEdgeInsetsMake(8,0,8,0);
    _commentInput.showsVerticalScrollIndicator=NO;
    _commentInput.delegate=self;
    _commentInput.scrollEnabled=NO;
    _commentInput.returnKeyType=UIReturnKeySend;
    _commentInput.accessibilityLabel=@"写评论";
    _commentPlaceholder=Label(14,UIFontWeightRegular);
    _commentPlaceholder.text=@"写评论";
    _commentPlaceholder.textColor=UIColor.placeholderTextColor;
    _commentPlaceholder.userInteractionEnabled=NO;
    UIView *inputHost=[UIView new];
    _commentInput.translatesAutoresizingMaskIntoConstraints=NO;
    _commentPlaceholder.translatesAutoresizingMaskIntoConstraints=NO;
    [inputHost addSubview:_commentInput];
    [inputHost addSubview:_commentPlaceholder];
    _commentSend=Symbol(@"arrow.up.circle.fill",self,@selector(sendComment));
    _commentSend.accessibilityLabel=@"发送评论";
    _commentPhoto=Symbol(@"photo.on.rectangle",self,@selector(pickCommentPhoto));
    _commentPhoto.accessibilityLabel=@"添加评论图片";
    _commentEmoji=Symbol(@"face.smiling",self,@selector(toggleCommentEmojis));
    _commentEmoji.accessibilityLabel=@"抖音表情";
    UIImageSymbolConfiguration *toolSize=[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
    [_commentPhoto setImage:[UIImage systemImageNamed:@"photo.on.rectangle" withConfiguration:toolSize] forState:UIControlStateNormal];
    [_commentEmoji setImage:[UIImage systemImageNamed:@"face.smiling" withConfiguration:toolSize] forState:UIControlStateNormal];
    _photoDrafts=[NSMutableArray array];
    _photoStrip=[UIScrollView new];
    _photoStrip.hidden=YES;
    _photoStrip.showsHorizontalScrollIndicator=NO;
    _photoPreviews=[UIStackView new];
    _photoPreviews.spacing=8;
    _photoPreviews.translatesAutoresizingMaskIntoConstraints=NO;
    [_photoStrip addSubview:_photoPreviews];
    UIStackView *controls=[[UIStackView alloc]initWithArrangedSubviews:@[inputHost,_commentPhoto,_commentEmoji,_commentSend]];
    controls.alignment=UIStackViewAlignmentCenter;
    controls.spacing=4;
    UIStackView *content=[[UIStackView alloc]initWithArrangedSubviews:@[_photoStrip,controls]];
    content.axis=UILayoutConstraintAxisVertical;
    content.translatesAutoresizingMaskIntoConstraints=NO;
    [_composer.contentView addSubview:content];
    _table.translatesAutoresizingMaskIntoConstraints=NO;
    _composerHeight=[_composer.heightAnchor constraintEqualToConstant:44];
    _commentInputHeight=[_commentInput.heightAnchor constraintEqualToConstant:36];
    _emojiHeight=[_emojiTray.heightAnchor constraintEqualToConstant:0];
    NSLayoutConstraint *stripHeight=[_photoStrip.heightAnchor constraintEqualToConstant:56];
    stripHeight.priority=UILayoutPriorityRequired-1;
    [NSLayoutConstraint activateConstraints:@[
        [_composer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [_composer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [_composer.bottomAnchor constraintEqualToAnchor:_emojiTray.topAnchor constant:-4],
        _composerHeight,stripHeight,_emojiHeight,
        [_table.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:_parent.length?77:111],
        [_table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_emojiTray.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_emojiTray.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_emojiTray.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        _commentInputHeight,
        [_commentInput.leadingAnchor constraintEqualToAnchor:inputHost.leadingAnchor],
        [_commentInput.trailingAnchor constraintEqualToAnchor:inputHost.trailingAnchor],
        [_commentInput.topAnchor constraintEqualToAnchor:inputHost.topAnchor],
        [_commentInput.bottomAnchor constraintEqualToAnchor:inputHost.bottomAnchor],
        [_commentPlaceholder.leadingAnchor constraintEqualToAnchor:inputHost.leadingAnchor],
        [_commentPlaceholder.trailingAnchor constraintLessThanOrEqualToAnchor:inputHost.trailingAnchor],
        [_commentPlaceholder.topAnchor constraintEqualToAnchor:inputHost.topAnchor constant:8],
        [content.leadingAnchor constraintEqualToAnchor:_composer.contentView.leadingAnchor constant:14],
        [content.trailingAnchor constraintEqualToAnchor:_composer.contentView.trailingAnchor constant:-6],
        [content.topAnchor constraintEqualToAnchor:_composer.contentView.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:_composer.contentView.bottomAnchor],
        [_photoPreviews.leadingAnchor constraintEqualToAnchor:_photoStrip.contentLayoutGuide.leadingAnchor],
        [_photoPreviews.trailingAnchor constraintEqualToAnchor:_photoStrip.contentLayoutGuide.trailingAnchor],
        [_photoPreviews.topAnchor constraintEqualToAnchor:_photoStrip.contentLayoutGuide.topAnchor],
        [_photoPreviews.bottomAnchor constraintEqualToAnchor:_photoStrip.contentLayoutGuide.bottomAnchor],
        [_photoPreviews.heightAnchor constraintEqualToAnchor:_photoStrip.frameLayoutGuide.heightAnchor],
        [_commentSend.widthAnchor constraintEqualToConstant:40],
        [_commentPhoto.widthAnchor constraintEqualToConstant:36],
        [_commentEmoji.widthAnchor constraintEqualToConstant:36],
        [_commentPhoto.heightAnchor constraintEqualToConstant:34]
    ]];
}
- (void)hideCommentEmojis {
    _wantsEmojis=NO;
    [self setCommentEmojiTrayExpanded:NO];
    [self updateComposerShade];
}
- (void)beginComposerEditing {
    if(!_composeParent.length)[self restoreUnaddressedCommentDraft];
    [self hideCommentEmojis];
}
- (void)textViewDidBeginEditing:(UITextView *)textView { [self beginComposerEditing]; }
- (void)textViewDidEndEditing:(UITextView *)textView { [self updateComposerShade]; }
- (void)textViewDidChange:(UITextView *)textView { [self updateCommentInputSize]; }
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    if([text isEqualToString:@"\n"]&&!textView.markedTextRange){
        [self sendComment];
        return NO;
    }
    return YES;
}
- (void)updateCommentInputSize {
    _commentPlaceholder.hidden=_commentInput.textStorage.length>0;
    const CGFloat width=CGRectGetWidth(_commentInput.bounds);
    const CGFloat fitting=width>1?ceil([_commentInput sizeThatFits:CGSizeMake(width,CGFLOAT_MAX)].height):36;
    const CGFloat inputHeight=std::clamp(fitting,(CGFloat)36,(CGFloat)96);
    if(fabs(_commentInputHeight.constant-inputHeight)>.5)_commentInputHeight.constant=inputHeight;
    _commentInput.scrollEnabled=fitting>inputHeight;
    const CGFloat composerHeight=inputHeight+8+(_photoDrafts.count?56:0);
    if(fabs(_composerHeight.constant-composerHeight)>.5)_composerHeight.constant=composerHeight;
}
- (NSString *)commentDraftText {
    NSAttributedString *draft=_commentInput.textStorage;
    NSMutableString *text=[NSMutableString string];
    [draft enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0,draft.length) options:0
        usingBlock:^(id value,NSRange range,BOOL *stop){
            if([value isKindOfClass:DGCommentEmojiAttachment.class]){
                [text appendString:((DGCommentEmojiAttachment *)value).code];
            }else if(!value){
                [text appendString:[draft.string substringWithRange:range]];
            }
        }];
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return _emojis.count;
}
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout
    sizeForItemAtIndexPath:(NSIndexPath *)path {
    return CGSizeMake(MAX(1,floor((collectionView.bounds.size.width-28)/7)),38);
}
- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)path {
    DGCommentEmojiCell *cell=[collectionView dequeueReusableCellWithReuseIdentifier:@"emoji" forIndexPath:path];
    [cell displayEmoji:_emojis[path.item]];
    return cell;
}
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)path {
    [collectionView deselectItemAtIndexPath:path animated:NO];
    if(_sendingComment||_commentInput.markedTextRange||path.item>=(NSInteger)_emojis.count)return;
    NSDictionary *emoji=_emojis[path.item];
    NSString *name=Text(String(emoji[@"name"]));
    NSString *code=[name hasPrefix:@"["]?name:[NSString stringWithFormat:@"[%@]",name];
    DGCommentEmojiCell *cell=(DGCommentEmojiCell *)[collectionView cellForItemAtIndexPath:path];
    DGCommentEmojiAttachment *attachment=[DGCommentEmojiAttachment new];
    attachment.code=code;
    attachment.image=cell.emojiImage?:[UIImage systemImageNamed:@"face.smiling"];
    attachment.bounds=CGRectMake(0,-3,19,19);
    NSMutableAttributedString *insertion=[[NSAttributedString attributedStringWithAttachment:attachment] mutableCopy];
    UIFont *font=_commentInput.font?:[UIFont systemFontOfSize:14];
    NSDictionary *attributes=@{NSFontAttributeName:font,NSForegroundColorAttributeName:UIColor.labelColor};
    [insertion addAttributes:attributes range:NSMakeRange(0,insertion.length)];
    NSMutableAttributedString *draft=_commentInput.textStorage;
    NSRange selection=_commentInput.selectedRange;
    if(selection.location>draft.length||selection.length>draft.length-selection.location)
        selection=NSMakeRange(draft.length,0);
    [draft replaceCharactersInRange:selection withAttributedString:insertion];
    _commentInput.selectedRange=NSMakeRange(selection.location+insertion.length,0);
    _commentInput.typingAttributes=attributes;
    [self updateCommentInputSize];
    [_commentInput scrollRangeToVisible:_commentInput.selectedRange];
    if(cell.emojiImage)return;
    NSString *url=Text(String(emoji[@"url"]));
    __weak DGComments *weak=self;
    DGRequestImage(url,96,NO,NO,^(DGDecodedImage *decoded){
        DGComments *panel=weak;
        if(!panel||!decoded.poster)return;
        NSTextStorage *storage=panel->_commentInput.textStorage;
        __block NSRange range=NSMakeRange(NSNotFound,0);
        [storage enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0,storage.length) options:0
            usingBlock:^(id value,NSRange position,BOOL *stop){
                if(value==attachment){range=position;*stop=YES;}
            }];
        if(range.location==NSNotFound)return;
        attachment.image=decoded.poster;
        [panel->_commentInput.layoutManager invalidateDisplayForCharacterRange:range];
    });
}
- (BOOL)isComposerExpanded {
    return _commentInput.isFirstResponder||_wantsEmojis;
}
- (void)updateComposerShade {
    const BOOL expanded=[self isComposerExpanded];
    _dismissComposerArea.hidden=!expanded;
    [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
        animations:^{self->_composerShade.alpha=expanded?1:0;} completion:nil];
}
- (BOOL)dismissComposerInput {
    const BOOL focused=[self isComposerExpanded]||_composeParent.length>0;
    [self suspendComposerInput];
    [self clearComposeReplyRestoringPosition:YES];
    return focused;
}
- (void)suspendComposerInput {
    [_commentInput resignFirstResponder];
    [self hideCommentEmojis];
}
- (void)tapOutsideComposer { [self dismissComposerInput]; }
- (void)toggleCommentEmojis {
    if(_sendingComment)return;
    if(_wantsEmojis){
        if(_composeParent.length)[_commentInput becomeFirstResponder];
        if(_wantsEmojis)[self hideCommentEmojis];
        return;
    }
    if(!_composeParent.length)[self restoreUnaddressedCommentDraft];
    _wantsEmojis=YES;
    [_commentInput resignFirstResponder];
    [self updateComposerShade];
    if(_emojis.count){[self showCommentEmojis];return;}
    if(_loadingEmojis)return;
    _loadingEmojis=YES;
    __weak DGComments *weak=self;
    [_bridge request:@"emoji" parameters:@{@"_quietVerification":@YES} completion:^(NSDictionary *result,NSString *error){
        DGComments *panel=weak;
        if(!panel)return;
        panel->_loadingEmojis=NO;
        if(!panel.viewIfLoaded.window||!panel->_wantsEmojis||panel->_commentInput.isFirstResponder)return;
        NSArray *items=Array(result[@"items"]);
        if(error||!items.count){[panel hideCommentEmojis];DGToast(panel,error?:@"抖音暂未返回表情");return;}
        panel->_emojis=items;
        [panel->_emojiTray reloadData];
        [panel showCommentEmojis];
    }];
}
- (void)showCommentEmojis {
    _emojiTray.backgroundColor=DGPageBackground();
    [self setCommentEmojiTrayExpanded:YES];
}
- (void)setCommentEmojiTrayExpanded:(BOOL)expanded {
    const CGFloat height=expanded?MIN(176,MAX(80,self.view.bounds.size.height*.36)):0;
    if(fabs(_emojiHeight.constant-height)<.5)return;
    const NSUInteger revision=++_emojiAnimationRevision;
    [self.view layoutIfNeeded];
    if(expanded&&_emojiTray.hidden){
        _emojiTray.hidden=NO;
        _emojiTray.alpha=0;
    }
    _emojiHeight.constant=height;
    void (^changes)(void)=^{
        self->_emojiTray.alpha=expanded?1:0;
        [self.view layoutIfNeeded];
    };
    if(!self.viewIfLoaded.window||UIAccessibilityIsReduceMotionEnabled()){
        [UIView performWithoutAnimation:changes];
        _emojiTray.hidden=!expanded;
        return;
    }
    [UIView animateWithDuration:.26 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction|UIViewAnimationOptionCurveEaseInOut
        animations:changes completion:^(BOOL finished){
            if(revision==self->_emojiAnimationRevision)self->_emojiTray.hidden=!expanded;
        }];
}
- (void)refreshCommentPhotos {
    for(UIView *item in _photoPreviews.arrangedSubviews)[item removeFromSuperview];
    __weak DGComments *weak=self;
    for(DGCommentPhoto *photo in _photoDrafts){
        UIView *tile=[UIView new];
        UIImageView *preview=[[UIImageView alloc]initWithFrame:CGRectMake(0,6,46,46)];
        preview.image=photo.preview;
        preview.contentMode=UIViewContentModeScaleAspectFill;
        preview.clipsToBounds=YES;
        preview.layer.cornerRadius=7;
        preview.userInteractionEnabled=YES;
        preview.isAccessibilityElement=YES;
        preview.accessibilityLabel=@"预览评论图片";
        preview.tag=[_photoDrafts indexOfObjectIdenticalTo:photo];
        [preview addGestureRecognizer:[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(previewCommentPhoto:)]];
        [tile addSubview:preview];
        UIButton *remove=[UIButton buttonWithType:UIButtonTypeSystem];
        remove.frame=CGRectMake(24,0,24,24);
        remove.tintColor=UIColor.whiteColor;
        remove.backgroundColor=[UIColor colorWithWhite:0 alpha:.7];
        remove.layer.cornerRadius=12;
        [remove setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
        remove.accessibilityLabel=@"移除图片";
        [remove addAction:[UIAction actionWithHandler:^(UIAction *action){
            DGComments *panel=weak;
            if(!panel||panel->_sendingComment)return;
            [panel->_photoDrafts removeObjectIdenticalTo:photo];
            [panel refreshCommentPhotos];
        }] forControlEvents:UIControlEventTouchUpInside];
        [tile addSubview:remove];
        [tile.widthAnchor constraintEqualToConstant:48].active=YES;
        [_photoPreviews addArrangedSubview:tile];
    }
    _photoStrip.hidden=!_photoDrafts.count;
    [self updateCommentInputSize];
    _commentPhoto.enabled=!_sendingComment&&!_loadingPhoto&&_photoDrafts.count<9;
    _commentPhoto.accessibilityValue=[NSString stringWithFormat:@"%lu/9",(unsigned long)_photoDrafts.count];
}
- (void)previewCommentPhoto:(UITapGestureRecognizer *)gesture {
    UIImageView *source=(UIImageView *)gesture.view;
    const NSUInteger index=source.tag;
    if(index>=_photoDrafts.count)return;
    const BOOL keyboardUp=_commentInput.isFirstResponder;
    [self suspendComposerInput];
    __weak DGComments *weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,keyboardUp?360*NSEC_PER_MSEC:0),dispatch_get_main_queue(),^{
        DGComments *panel=weak;
        if(!panel||!source.window||panel->_commentInput.isFirstResponder)return;
        [panel showCommentPhotoGallery:source];
    });
}
- (void)showCommentPhotoGallery:(UIImageView *)source {
    NSMutableArray<NSData *> *images=[NSMutableArray arrayWithCapacity:_photoDrafts.count];
    NSMutableArray<UIImageView *> *thumbnails=[NSMutableArray arrayWithCapacity:_photoDrafts.count];
    for(UIView *tile in _photoPreviews.arrangedSubviews){
        UIImageView *preview=(UIImageView *)tile.subviews.firstObject;
        if(![preview isKindOfClass:UIImageView.class]||preview.tag>=(NSInteger)_photoDrafts.count)return;
        [images addObject:_photoDrafts[preview.tag].data];
        [thumbnails addObject:preview];
    }
    const NSUInteger selected=[thumbnails indexOfObjectIdenticalTo:source];
    if(selected==NSNotFound)return;
    __weak DGComments *weak=self;
    DGShowDraftImages(self,images,thumbnails,selected,^(NSUInteger index){
        DGComments *panel=weak;
        if(!panel)return;
        [panel.view layoutIfNeeded];
        UIView *tile=thumbnails[index].superview;
        [panel->_photoStrip scrollRectToVisible:[tile convertRect:tile.bounds toView:panel->_photoStrip] animated:NO];
    });
}
- (void)pickCommentPhoto {
    if(!_composeParent.length)[self restoreUnaddressedCommentDraft];
    if(_sendingComment||_loadingPhoto||_photoDrafts.count>=9||self.presentedViewController)return;
    const BOOL restoreKeyboard = _composeParent.length && _commentInput.isFirstResponder;
    NSString *replyParent = _composeParent;
    NSString *replyTarget = _composeTarget;
    [self suspendComposerInput];
    DGPhotoPicker *picker=[[DGPhotoPicker alloc]initWithMaxImagesCount:9-_photoDrafts.count delegate:nil];
    picker.allowPickingVideo=NO;
    picker.allowPickingGif=YES;
    // TZ uses this flag to enable mixing GIFs and still photos in one selection.
    picker.allowPickingMultipleVideo=YES;
    picker.allowTakePicture=NO;
    picker.allowTakeVideo=NO;
    picker.allowPickingOriginalPhoto=NO;
    picker.sortAscendingByModificationDate=YES;
    picker.onlyReturnAsset=YES;
    picker.showSelectBtn=YES;
    picker.showSelectedIndex=YES;
    picker.modalPresentationStyle=UIModalPresentationFullScreen;
    __weak DGComments *weak=self;
    dispatch_block_t restoreReplyKeyboard = ^{
        DGComments *panel = weak;
        if (restoreKeyboard && panel.viewIfLoaded.window && !panel.presentedViewController &&
            [replyParent isEqualToString:panel->_composeParent] &&
            (replyTarget == panel->_composeTarget || [replyTarget isEqualToString:panel->_composeTarget])) {
            [panel->_commentInput becomeFirstResponder];
        }
    };
    picker.imagePickerControllerDidCancelHandle = restoreReplyKeyboard;
    picker.didFinishPickingPhotosHandle=^(NSArray<UIImage *> *photos,NSArray *assets,BOOL original){
        [weak loadPickedCommentPhotos:assets];
        restoreReplyKeyboard();
    };
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)loadPickedCommentPhotos:(NSArray<PHAsset *> *)results {
    if(!results.count)return;
    _loadingPhoto=YES;
    _commentPhoto.enabled=NO;
    _commentSend.enabled=NO;
    __weak DGComments *weak=self;
    NSString *draftKey=[self activeCommentDraftKey];
    const NSUInteger count=MIN(results.count,9-_photoDrafts.count);
    LoadCommentPhotos([results subarrayWithRange:NSMakeRange(0,count)],0,[NSMutableArray array],^(NSArray<DGCommentPhoto *> *photos){
        DGComments *panel=weak;
        if(!panel)return;
        panel->_loadingPhoto=NO;
        panel->_commentSend.enabled=YES;
        if([draftKey isEqualToString:[panel activeCommentDraftKey]]){
            [panel->_photoDrafts addObjectsFromArray:photos];
        }else if(photos.count){
            if(!panel->_commentDrafts)panel->_commentDrafts=[NSMutableDictionary dictionary];
            DGCommentDraft *draft=panel->_commentDrafts[draftKey]?:[DGCommentDraft new];
            draft.photos=draft.photos?[draft.photos arrayByAddingObjectsFromArray:photos]:photos;
            panel->_commentDrafts[draftKey]=draft;
        }
        [panel refreshCommentPhotos];
        if(photos.count<count)DGToast(panel,@"部分图片无法读取或超出 10 MB");
    });
}
- (void)cancelComposeReply {
    if(_sendingComment)return;
    [self clearComposeReplyRestoringPosition:YES];
}
- (NSString *)activeCommentDraftKey {
    return _composeTarget?:_composeParent?:@"";
}
- (void)storeActiveCommentDraft {
    NSString *key=[self activeCommentDraftKey];
    if(!_commentInput.textStorage.length&&!_photoDrafts.count)return;
    DGCommentDraft *draft=[DGCommentDraft new];
    draft.text=_commentInput.attributedText;
    draft.photos=_photoDrafts;
    if(!_commentDrafts)_commentDrafts=[NSMutableDictionary dictionary];
    _commentDrafts[key]=draft;
}
- (void)displayCommentDraft:(DGCommentDraft *)draft {
    _commentInput.attributedText=draft.text?:[[NSAttributedString alloc]initWithString:@""];
    _commentInput.typingAttributes=@{NSFontAttributeName:[UIFont systemFontOfSize:14],
        NSForegroundColorAttributeName:UIColor.labelColor};
    _commentInput.selectedRange=NSMakeRange(_commentInput.textStorage.length,0);
    [_photoDrafts setArray:draft.photos?:@[]];
    [self refreshCommentPhotos];
}
- (void)restoreUnaddressedCommentDraft {
    DGCommentDraft *draft=_commentDrafts[@""];
    if(!draft)return;
    [_commentDrafts removeObjectForKey:@""];
    [self displayCommentDraft:draft];
}
- (NSIndexPath *)pathForComment:(NSString *)identifier inThread:(NSString *)parent {
    if(!identifier.length)return nil;
    if(!parent.length||[parent isEqualToString:identifier]||_parent.length){
        const NSInteger section=[self indexOfComment:identifier];
        return section==NSNotFound?nil:[NSIndexPath indexPathForRow:0 inSection:section];
    }
    const NSInteger section=[self indexOfComment:parent];
    const auto thread=_replyStates.find(String(parent));
    if(section==NSNotFound||thread==_replyStates.end()||!thread->second.expanded)return nil;
    const auto row=thread->second.rowOf(String(identifier));
    return row?[NSIndexPath indexPathForRow:*row inSection:section]:nil;
}
- (void)clearComposeReplyRestoringPosition:(BOOL)restore {
    if(_sendingComment)return;
    const auto origin=std::exchange(_composeOrigin,douglass::ReadingPosition{});
    if(restore&&_composeParent.length){
        [self storeActiveCommentDraft];
        [self displayCommentDraft:nil];
    }
    _composeParent=nil;_composeTarget=nil;
    _commentPlaceholder.text=@"写评论";
    _commentInput.accessibilityLabel=_commentPlaceholder.text;
    _composeScrollPadding=0;
    [self requestReplyPanelHeight:0];
    [self.view setNeedsLayout];
    if(!restore||!origin.valid())return;
    __weak DGComments *weak=self;
    dispatch_async(dispatch_get_main_queue(),^{
        DGComments *panel=weak;
        if(!panel||panel->_composeParent.length||[panel isComposerExpanded]||!panel.viewIfLoaded.window)return;
        [panel.view layoutIfNeeded];
        NSIndexPath *path=[panel pathForComment:Text(origin.row()) inThread:Text(origin.parent())];
        UIScrollView *table=panel->_table;
        const CGFloat minY=-table.adjustedContentInset.top;
        const CGFloat maxY=MAX(minY,table.contentSize.height-table.bounds.size.height+table.adjustedContentInset.bottom);
        const CGFloat rowTop=path?CGRectGetMinY([panel->_table rectForRowAtIndexPath:path]):0;
        const CGFloat offset=origin.offset(rowTop,path!=nil,minY,maxY);
        [table setContentOffset:CGPointMake(0,offset) animated:!UIAccessibilityIsReduceMotionEnabled()];
    });
}
- (void)composeReplyTo:(NSString *)name parent:(NSString *)parent target:(NSString *)target {
    if(_sendingComment)return;
    NSString *nextKey=target?:parent;
    if(![nextKey isEqualToString:[self activeCommentDraftKey]]){
        [self storeActiveCommentDraft];
        DGCommentDraft *draft=_commentDrafts[nextKey];
        [_commentDrafts removeObjectForKey:nextKey];
        [self displayCommentDraft:draft];
    }
    if(!_composeOrigin.valid()){
        NSIndexPath *anchor=[[_table.indexPathsForVisibleRows sortedArrayUsingSelector:@selector(compare:)] firstObject];
        NSString *parentID=anchor&&anchor.section<(NSInteger)_comments.size()?Text(_comments[anchor.section].id):nil;
        NSString *identifier=anchor?[self heightKey:anchor]:nil;
        CGFloat offset=anchor?_table.contentOffset.y-CGRectGetMinY([_table rectForRowAtIndexPath:anchor]):0;
        _composeOrigin.capture(String(parentID),String(identifier),offset,_table.contentOffset.y);
    }
    _composeParent=parent;_composeTarget=target;
    _commentPlaceholder.text=[@"回复 " stringByAppendingString:name];
    _commentInput.accessibilityLabel=_commentPlaceholder.text;
    [_commentInput becomeFirstResponder];
    [self.view setNeedsLayout];
}
- (void)sendComment {
    NSString *text=[self commentDraftText];
    if(_sendingComment||_loadingPhoto||(!text.length&&!_photoDrafts.count))return;
    if(text.length>500){DGToast(self,@"评论最多 500 字");return;}
    NSString *parent=_composeParent?:_parent?:@"";
    NSString *target=_composeTarget?:@"";
    _sendingComment=YES;
    _commentSend.enabled=NO;
    _commentPhoto.enabled=NO;
    _commentInput.editable=NO;
    __weak DGComments *weak=self;
    if(_photoDrafts.count){
        NSString *scope=DGCurrentFeedScope();
        DGUploadCommentPhotos(_photoDrafts.copy,_bridge,^(NSDictionary *result,NSString *error){
            DGComments *panel=weak;
            if(!panel)return;
            if(error||![scope isEqualToString:DGCurrentFeedScope()]){
                [panel finishCommentSend];
                if(![panel showCommentVerification:result message:@"本次评论未发送，草稿仍在输入框。请在抖音完成验证，再回来手动发送。"]){
                    DGToast(panel,error?:@"账号已切换，请重新发送");
                }
                return;
            }
            [panel publishComment:text parent:parent target:target images:Array(result[@"images"])];
        });
        return;
    }
    [self publishComment:text parent:parent target:target images:@[]];
}
- (void)finishCommentSend {
    _sendingComment=NO;
    _commentSend.enabled=YES;
    _commentPhoto.enabled=_photoDrafts.count<9;
    _commentInput.editable=YES;
}
- (void)openOfficialCommentWork {
    NSString *workType=self.photoWork?@"note":@"video";
    BOOL validID=_workID.length&&[_workID rangeOfString:@"^[0-9]{8,24}$" options:NSRegularExpressionSearch].location!=NSNotFound;
    NSString *url=validID?[NSString stringWithFormat:@"https://www.douyin.com/%@/%@",workType,_workID]:@"https://www.douyin.com/";
    __weak DGComments *weak=self;
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:^(BOOL opened){
        if(!opened)DGToast(weak,@"无法打开抖音，请打开官方抖音 App 完成验证");
    }];
}
- (BOOL)showCommentVerification:(NSDictionary *)result message:(NSString *)message {
    if(![result[@"verificationRequired"] boolValue])return NO;
    UIViewController *host=self.parentViewController;
    if(!self.viewIfLoaded.window||!host||host.presentedViewController)return YES;
    [self suspendComposerInput];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"抖音要求安全验证" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"返回评论" style:UIAlertActionStyleCancel handler:nil]];
    __weak DGComments *weak=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"去抖音验证" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        [weak openOfficialCommentWork];
    }]];
    [host presentViewController:alert animated:YES completion:nil];
    return YES;
}
- (void)publishComment:(NSString *)text parent:(NSString *)parent target:(NSString *)target images:(NSArray *)images {
    NSMutableDictionary *parameters=[@{@"id":_workID,@"parent":parent,@"target":target,@"text":text} mutableCopy];
    if(images.count)parameters[@"images"]=images;
    __weak DGComments *weak=self;
    [_bridge request:@"commentPublish" parameters:parameters completion:^(NSDictionary *result,NSString *error){
        DGComments *panel=weak;
        if(!panel)return;
        [panel finishCommentSend];
        if([panel showCommentVerification:result message:@"本次评论未发送，草稿仍在输入框。请在抖音完成验证，再回来手动发送。"])return;
        auto rows=DGNativeComments(result);
        if(error||!rows||rows->empty()){DGToast(panel,error?:@"平台未返回评论，请刷新核对");return;}
        NSString *identifier=Text(rows->front().id);
        if(!panel->_ownPublished)panel->_ownPublished=[NSMutableSet set];
        [panel->_ownPublished addObject:identifier];
        panel->_commentInput.text=@"";
        [panel suspendComposerInput];
        [panel clearComposeReplyRestoringPosition:NO];
        [panel->_photoDrafts removeAllObjects];
        [panel refreshCommentPhotos];
        DGPlaySpiderEffect(panel.viewIfLoaded, text);
        if(parent.length&&!panel->_parent.length){
            const auto parentID=String(parent);
            if(!panel->_comments.indexOf(parentID))return;
            auto &thread=panel->_replyStates[parentID];
            const auto previousCount=thread.items.appendCommentPage(std::span<const Comment>(*rows));
            panel->_comments.adjustReplies(parentID,static_cast<std::int64_t>(thread.items.size()-previousCount));
            thread.expanded=true;
            thread.arrange(parentID);
            [panel reloadThread:parent];
            if(!thread.loaded)[panel loadReplies:parent];
        }else{
            panel->_comments.prependComment(rows->front());
            panel->_canRescanAfterPosting=YES;
            panel->_duplicateCommentPages=0;
            panel->_empty.text=@"";
            [panel->_table reloadData];
            [panel->_table setContentOffset:CGPointMake(0,-panel->_table.adjustedContentInset.top) animated:NO];
            [panel updateCommentFooter];
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,330*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [weak showPublishedComment:identifier parent:parent];
        });
        DGToast(panel,@"已发送");
    }];
}
- (void)showPublishedComment:(NSString *)identifier parent:(NSString *)parent {
    if(!self.viewIfLoaded.window||[self isComposerExpanded]||_table.dragging||_table.decelerating)return;
    NSIndexPath *path=[self pathForComment:identifier inThread:parent];
    if(!path||path.section>=_table.numberOfSections||path.row>=[_table numberOfRowsInSection:path.section])return;
    [self.view layoutIfNeeded];
    const UIEdgeInsets insets=_table.adjustedContentInset;
    const CGFloat minimum=-insets.top;
    const CGFloat maximum=MAX(minimum,_table.contentSize.height-CGRectGetHeight(_table.bounds)+insets.bottom);
    const CGFloat visibleHeight=MAX(0,CGRectGetHeight(_table.bounds)-insets.top-insets.bottom);
    const CGFloat centered=CGRectGetMidY([_table rectForRowAtIndexPath:path])-insets.top-visibleHeight/2;
    const NSInteger rows=[_table numberOfRowsInSection:path.section];
    const BOOL first=path.section==0&&path.row==0;
    const BOOL last=path.section==_table.numberOfSections-1&&path.row==MAX(0,rows-2);
    CGFloat offset=std::clamp(centered,minimum,maximum);
    if(first)offset=minimum;
    else if(last)offset=maximum;
    const BOOL animated=!UIAccessibilityIsReduceMotionEnabled()&&fabs(offset-_table.contentOffset.y)>.5;
    [_table setContentOffset:CGPointMake(0,offset) animated:animated];
    [self highlightLocatedComment:identifier animated:animated];
    [self scheduleMoreCommentsIfNeeded];
}
- (void)updateDeleteForCell:(DGCommentCell *)cell at:(NSIndexPath *)path {
    if(!path||path.section>=(NSInteger)_comments.size())return;
    const Comment &parent=_comments[path.section];
    const auto thread=_replyStates.find(parent.id);
    if(path.row&&(thread==_replyStates.end()||path.row>(NSInteger)thread->second.rows.size()))return;
    const Comment &comment=path.row?thread->second.atRow(path.row):parent;
    NSString *identifier=Text(comment.id);
    const BOOL own=[_ownPublished containsObject:identifier]||
        douglass::matchesAuthor(comment.authorID,comment.authorUID,String(_viewerSec),String(_viewerUID));
    [cell setOwnComment:own];
    [cell showDelete:own enabled:![_pendingDeletes containsObject:identifier]];
    __weak DGComments *weak=self;
    NSString *parentID=path.row?Text(parent.id):nil;
    cell.deleteAction=nil;
    if(own)cell.deleteAction=^{[weak confirmDeleteComment:identifier parent:parentID];};
}
- (void)confirmDeleteComment:(NSString *)identifier parent:(NSString *)parent {
    if([_pendingDeletes containsObject:identifier]||self.presentedViewController)return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"删除这条评论？" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak DGComments *weak=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        [weak deleteComment:identifier parent:parent];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)deleteComment:(NSString *)identifier parent:(NSString *)parent {
    if([_pendingDeletes containsObject:identifier])return;
    if(!_pendingDeletes)_pendingDeletes=[NSMutableSet set];
    [_pendingDeletes addObject:identifier];
    __weak DGComments *weak=self;
    [_bridge request:@"commentDelete" parameters:@{@"cid":identifier} completion:^(NSDictionary *result,NSString *error){
        DGComments *panel=weak;
        if(!panel)return;
        [panel->_pendingDeletes removeObject:identifier];
        if([panel showCommentVerification:result message:@"请在抖音完成验证，再回来重试删除。"])return;
        if(error||![result[@"ok"] boolValue]){DGToast(panel,error?:@"平台未确认删除");return;}
        [panel->_rowHeights removeObjectForKey:identifier];
        [panel->_localLikes removeObjectForKey:identifier];
        [panel->_ownPublished removeObject:identifier];
        if([panel->_composeTarget isEqualToString:identifier]||[panel->_composeParent isEqualToString:identifier])[panel cancelComposeReply];
        [panel->_commentDrafts removeObjectForKey:identifier];
        if(parent.length){
            const auto parentID=String(parent);
            auto thread=panel->_replyStates.find(parentID);
            if(thread!=panel->_replyStates.end()&&thread->second.items.remove(String(identifier))){
                panel->_comments.adjustReplies(parentID,-1);
                thread->second.arrange(parentID);
                [panel reloadThread:parent];
            }
        }else if(panel->_comments.remove(String(identifier))){
            panel->_replyStates.erase(String(identifier));
            [panel finishReplyDrop];
            [panel clearReplyReturn];
            [panel->_table reloadData];
            panel->_empty.text=panel->_comments.empty()?@"还没有评论":@"";
        }
    }];
}
- (void)toggleLikeFor:(NSString *)identifier count:(long long)count liked:(BOOL)liked {
    if(!identifier.length||[_pendingLikes containsObject:identifier])return;
    if(!_pendingLikes)_pendingLikes=[NSMutableSet set];
    [_pendingLikes addObject:identifier];
    for(DGCommentCell *cell in _table.visibleCells)
        if([cell isKindOfClass:DGCommentCell.class]&&[cell.commentID isEqualToString:identifier])
            [cell showLikes:count liked:liked enabled:NO];
    __weak DGComments *weak=self;
    [_bridge request:@"commentDigg" parameters:@{@"id":_workID,@"cid":identifier,@"add":@(!liked)} completion:^(NSDictionary *result,NSString *error){
        DGComments *panel=weak;
        if(!panel)return;
        [panel->_pendingLikes removeObject:identifier];
        const BOOL success=!error&&[result[@"ok"] boolValue];
        const BOOL selected=success?!liked:liked;
        const long long likes=success?MAX(0LL,count+(liked?-1:1)):count;
        if(success){
            if(!panel->_localLikes)panel->_localLikes=[NSMutableDictionary dictionary];
            panel->_localLikes[identifier]=@[@(likes),@(selected)];
        }else if(![panel showCommentVerification:result message:@"请在抖音完成验证，再回来重试点赞。"]){
            DGToast(panel,error?:@"平台未确认评论点赞");
        }
        for(DGCommentCell *cell in panel->_table.visibleCells)
            if([cell isKindOfClass:DGCommentCell.class]&&[cell.commentID isEqualToString:identifier])
                [cell showLikes:likes liked:selected enabled:YES];
    }];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; CGRect b=self.view.bounds; CGFloat width=b.size.width; _backdrop.frame=b;_backdropEffect.frame=b;_backdropShade.frame=b;
    [self updateCommentInputSize];
    if(fabs(_heightWidth-width)>.5){_heightWidth=width;[_rowHeights removeAllObjects];}
    _handle.frame=CGRectMake((width-50)/2,8,50,5); _titleLabel.frame=CGRectMake(68,24,MAX(0,width-136),30);
    _handleHit.frame=CGRectMake((width-140)/2,0,140,26);
    _modeLabel.frame=CGRectMake(20,35,40,18); _closeBackground.frame=CGRectMake(MAX(0,width-54),26,32,32); _close.frame=_closeBackground.bounds;
    CGFloat header=_parent.length&&!_commentVerificationRequired?77:111;_sort.frame=CGRectMake(18,68,130,30);_sortHint.frame=CGRectMake(160,73,MAX(0,width-178),20);
    _webRead.frame=CGRectMake(152,68,MIN(132,MAX(0,width-168)),30);
    _separator.frame=CGRectMake(20,header-4,MAX(0,width-40),.5);
    const CGFloat composerY=CGRectGetMinY(_composer.frame);
    _composerShade.frame=CGRectMake(0,0,width,MAX(0,composerY));
    const CGFloat blurTop=MAX(header,composerY-30);
    const CGFloat blurHeight=MAX(0,CGRectGetMaxY(_table.frame)-blurTop);
    _composerBlur.frame=CGRectMake(0,blurTop,width,blurHeight);
    _composerBlurMask.frame=_composerBlur.bounds;
    _composerBlurMask.layer.sublayers.firstObject.frame=_composerBlur.bounds;
    if(_composerBlur.maskView!=_composerBlurMask)_composerBlur.maskView=_composerBlurMask;
    const CGFloat covered=MAX(8,CGRectGetMaxY(_table.frame)-composerY+8);
    _composerCoveredHeight=covered;
    if(fabs(covered+_composeScrollPadding-_table.contentInset.bottom)>.5){
        UIEdgeInsets inset=_table.contentInset;
        inset.bottom=covered+_composeScrollPadding;
        _table.contentInset=inset;
    }
    _table.verticalScrollIndicatorInsets=UIEdgeInsetsMake(0,0,covered,0);
    if(_composeParent.length&&[self isComposerExpanded]&&!_previewOpen)
        [self alignReplyAboveComposer:composerY];
    _replyReturnGlass.frame=CGRectMake(MAX(0,width-154),MAX(header,composerY-50),138,44);
    if(_previewOpen&&!_previewUserMoved&&!_table.dragging&&!_table.decelerating)[self restorePreviewPosition];
}
- (void)requestReplyPanelHeight:(CGFloat)height {
    if(fabs(height-_replyRequestedHeight)<1)return;
    _replyRequestedHeight=height;
    if(self.replyHeightChanged)self.replyHeightChanged(height);
}
- (void)alignReplyAboveComposer:(CGFloat)composerY {
    NSString *target=_composeTarget?:_composeParent;
    NSIndexPath *path=[self pathForComment:target inThread:_composeParent];
    if(!path||path.section>=_table.numberOfSections||path.row>=[_table numberOfRowsInSection:path.section])return;
    const CGRect item=[_table rectForRowAtIndexPath:path];
    const CGFloat listTop=CGRectGetMinY(_table.frame);
    const CGFloat composerCover=MAX(0,CGRectGetMaxY(self.view.bounds)-composerY);
    [self requestReplyPanelHeight:listTop+composerCover+CGRectGetHeight(item)+24];
    const CGFloat available=composerY-listTop-12;
    const CGFloat offset=CGRectGetMinY(item)-MAX(0,available-CGRectGetHeight(item));
    const CGFloat minimum=-_table.adjustedContentInset.top;
    const CGFloat maximum=MAX(minimum,_table.contentSize.height-_table.bounds.size.height+_composerCoveredHeight);
    _composeScrollPadding=MAX(0,offset-maximum);
    UIEdgeInsets inset=_table.contentInset;
    const CGFloat bottom=_composerCoveredHeight+_composeScrollPadding;
    if(fabs(inset.bottom-bottom)>.5){
        inset.bottom=bottom;
        _table.contentInset=inset;
    }
    const CGFloat next=MAX(minimum,offset);
    if(available>0&&fabs(_table.contentOffset.y-next)>.5)
        [_table setContentOffset:CGPointMake(0,next) animated:NO];
}
- (void)setCoverURL:(NSString *)coverURL {
    if(_coverURL==coverURL||[_coverURL isEqualToString:coverURL])return;
    _coverURL=coverURL.copy;
    if(self.isViewLoaded)[self updateAppearance];
}
- (void)commentTextChanged {[_rowHeights removeAllObjects];[_table reloadData];}
- (void)updateAppearance {
    const NSInteger setting=[NSUserDefaults.standardUserDefaults integerForKey:DGCommentMaterialKey];
    // Treat the former glass selection as the remaining translucent material.
    const BOOL blur=setting==DGCommentMaterialBlur||setting==2;
    self.view.backgroundColor=DGPageBackground();
    _backdrop.hidden=!blur;
    [_backdrop remote:blur?(self.coverURL?:@""):@""];
    _backdropEffect.effect=blur?[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]:nil;
    _backdropEffect.hidden=!blur;
    _backdropShade.backgroundColor=blur?DGCommentBackground():UIColor.clearColor;
}
- (void)close {
    if(![self dismissComposerInput]&&self.closeAction)self.closeAction();
}
- (void)handleEdgeBack {
    if(self.presentedViewController||_previewOpen||_previewReturning||DGHasInlineImagePreview(self))return;
    if(![self dismissComposerInput]&&self.closeAction)self.closeAction();
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if(gesture.view!=_dismissComposerArea)return YES;
    return CGRectContainsPoint(_handleHit.frame,[touch locationInView:self.view]);
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture{if(![gesture isKindOfClass:UIPanGestureRecognizer.class])return YES;CGPoint velocity=[(UIPanGestureRecognizer *)gesture velocityInView:self.view];return velocity.y>0&&velocity.y>fabs(velocity.x);}
- (void)dragHandle:(UIPanGestureRecognizer *)gesture {
    if(gesture.view==_dismissComposerArea){
        if(gesture.state==UIGestureRecognizerStateEnded)[self dismissComposerInput];
        return;
    }
    if(!self.dragAction)return;
    UIView *scene=self.view.superview.superview;
    CGFloat distance=MAX(0,[gesture translationInView:scene].y);
    switch(gesture.state){
        case UIGestureRecognizerStateBegan: self.dragAction(distance,DGCommentDragBegan);break;
        case UIGestureRecognizerStateChanged: self.dragAction(distance,DGCommentDragChanged);break;
        case UIGestureRecognizerStateEnded:
            self.dragAction(distance,(distance>70||[gesture velocityInView:scene].y>650)?DGCommentDragDismissed:DGCommentDragCancelled);break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: self.dragAction(distance,DGCommentDragCancelled);break;
        default: break;
    }
}
- (void)rememberPosition{_savedOffset=_table.contentOffset;_remembered=YES;[_table setContentOffset:_savedOffset animated:NO];}
- (void)restorePosition{if(!_remembered)return;[_table layoutIfNeeded];CGFloat maxY=MAX(-_table.adjustedContentInset.top,_table.contentSize.height-_table.bounds.size.height+_table.adjustedContentInset.bottom);[_table setContentOffset:CGPointMake(0,MAX(-_table.adjustedContentInset.top,MIN(maxY,_savedOffset.y))) animated:NO];}
- (void)capturePreviewPosition{
 NSIndexPath *path=[[_table.indexPathsForVisibleRows sortedArrayUsingSelector:@selector(compare:)]firstObject];std::string parent,row;CGFloat inset=0;
 if(path&&path.section<(NSInteger)_comments.size()){parent=_comments[path.section].id;row=parent;if(path.row>0){auto found=_replyStates.find(parent);if(found!=_replyStates.end())row=(std::size_t)path.row<=found->second.rows.size()?found->second.atRow(path.row).id:"#footer";}inset=_table.contentOffset.y-CGRectGetMinY([_table rectForRowAtIndexPath:path]);}
 _previewPosition.capture(std::move(parent),std::move(row),inset,_table.contentOffset.y);[_table setContentOffset:_table.contentOffset animated:NO];
}
- (void)restorePreviewPosition{
 if(!_previewPosition.valid())return;NSInteger section=[self indexOfComment:Text(_previewPosition.parent())],row=0;BOOL found=section!=NSNotFound;
 if(found&&_previewPosition.row()!=_previewPosition.parent()){
  found=NO;
  auto state=_replyStates.find(_previewPosition.parent());
  if(state!=_replyStates.end()&&state->second.expanded){
   if(_previewPosition.row()=="#footer"){row=state->second.rows.size()+1;found=YES;}
   else if(auto position=state->second.rowOf(_previewPosition.row())){row=*position;found=YES;}
  }
 }
 found=found&&row<[_table numberOfRowsInSection:section];CGFloat y=found?CGRectGetMinY([_table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]]):0,minimum=-_table.adjustedContentInset.top,maximum=MAX(minimum,_table.contentSize.height-_table.bounds.size.height+_table.adjustedContentInset.bottom);double target=_previewPosition.offset(y,found,minimum,maximum);if(fabs(target-_table.contentOffset.y)>.5)[_table setContentOffset:CGPointMake(0,target) animated:NO];_savedOffset=_table.contentOffset;_remembered=YES;
}
- (BOOL)deferPreviewUpdate:(NSString *)key action:(dispatch_block_t)action{if(!_previewOpen)return NO;if(!_previewUpdates)_previewUpdates=[NSMutableDictionary dictionary];_previewUpdates[key]=[action copy];return YES;}
- (void)previewClosed{
 if(!_previewUserMoved)[self restorePreviewPosition];
 _previewOpen=NO;_previewReturning=NO;_table.scrollEnabled=YES;
 [self schedulePreviewUpdates];
}
- (void)schedulePreviewUpdates {
 __weak DGComments *weak=self;
 dispatch_async(dispatch_get_main_queue(),^{[weak flushMediaLayout];[weak flushPreviewUpdates];});
}
- (void)mediaLayoutChangedForCell:(DGCommentCell *)cell {
 NSIndexPath *path=[_table indexPathForCell:cell];
 if(!path)return;
 NSString *key=[self heightKey:path];if(key)[_rowHeights removeObjectForKey:key];
 _mediaLayoutDirty=YES;
 if(_mediaLayoutScheduled)return;
 _mediaLayoutScheduled=YES;
 __weak DGComments *weak=self;
 dispatch_async(dispatch_get_main_queue(),^{
  DGComments *panel=weak;if(!panel)return;
  panel->_mediaLayoutScheduled=NO;
  [panel flushMediaLayout];
 });
}
- (void)flushMediaLayout {
 if(!_mediaLayoutDirty||_updatingMediaLayout||_previewOpen||_previewReturning||_table.dragging||_table.decelerating||CACurrentMediaTime()<_replyRevealUntil)return;
 _mediaLayoutDirty=NO;_updatingMediaLayout=YES;
 NSIndexPath *anchor=_table.indexPathsForVisibleRows.firstObject;
 NSString *identifier=anchor&&anchor.section<(NSInteger)_comments.size()?Text(_comments[anchor.section].id):nil;
 const CGFloat inset=anchor?_table.contentOffset.y-CGRectGetMinY([_table rectForRowAtIndexPath:anchor]):0;
 [UIView performWithoutAnimation:^{
  [self->_table beginUpdates];[self->_table endUpdates];[self->_table layoutIfNeeded];
 }];
 const NSInteger section=identifier?[self indexOfComment:identifier]:NSNotFound;
 if(section!=NSNotFound&&anchor.row<[_table numberOfRowsInSection:section]){
  const CGFloat y=CGRectGetMinY([_table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:anchor.row inSection:section]])+inset;
  if(fabs(y-_table.contentOffset.y)>.5)[_table setContentOffset:CGPointMake(0,y) animated:NO];
 }
 if(_remembered)_savedOffset=_table.contentOffset;
 _updatingMediaLayout=NO;
 if(_composeParent.length)[self.view setNeedsLayout];
}
- (void)flushPreviewUpdates {
 if(_previewOpen||_previewReturning||_table.dragging||_table.decelerating||!_previewUpdates.count)return;
 NSDictionary *updates=_previewUpdates.copy;
 [_previewUpdates removeAllObjects];
 DGDiagnostic(@"comments.preview.publish",[NSString stringWithFormat:@"responses=%lu",(unsigned long)updates.count]);
 for(NSString *key in [updates.allKeys sortedArrayUsingSelector:@selector(compare:)]){
  dispatch_block_t action=updates[key];action();
 }
}
- (void)dgPreviewWillClose{
 if(!_previewOpen||_previewReturning)return;
 _previewReturning=YES;
 [self restorePreviewPosition];
 _table.scrollEnabled=YES;
}
- (double)replyReturnOffset {
 NSInteger section=[self indexOfComment:Text(_replyReturn.parent())];
 NSInteger row=0;
 if(section!=NSNotFound&&_replyReturn.row()!=_replyReturn.parent()){
  auto thread=_replyStates.find(_replyReturn.parent());
  auto resolved=thread==_replyStates.end()?std::nullopt:thread->second.rowOf(_replyReturn.row());
  if(resolved)row=*resolved;
  else section=NSNotFound;
 }
 const BOOL found=section!=NSNotFound&&section<_table.numberOfSections&&row<[_table numberOfRowsInSection:section];
 const CGFloat rowTop=found?CGRectGetMinY([_table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]]):0;
 const CGFloat minimum=-_table.adjustedContentInset.top;
 const CGFloat maximum=MAX(minimum,_table.contentSize.height-_table.bounds.size.height+_table.adjustedContentInset.bottom);
 return _replyReturn.offset(rowTop,found,minimum,maximum);
}
- (void)clearReplyReturn {
 ++_replyReturnRevision;
 _replyReturn={};
 _replyReturnDirection=0;
 _replyReturnGlass.hidden=YES;
}
- (void)returnToReply {
 if(!_replyReturn.valid())return;
 const CGFloat y=[self replyReturnOffset];
 [self clearReplyReturn];
 _highlightID=nil;
 [_table setContentOffset:CGPointMake(_table.contentOffset.x,y) animated:YES];
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
 if(scrollView!=_table||!_replyReturn.valid())return;
 const CGFloat distance=_table.contentOffset.y-[self replyReturnOffset];
 if(!_replyReturnDirection){
  if(fabs(distance)>5)_replyReturnDirection=distance>0?1:-1;
  return;
 }
 if(distance*_replyReturnDirection<=3)[self clearReplyReturn];
}
- (void)jumpFromReply:(NSString *)sourceID inThread:(NSString *)parentID toReply:(NSString *)targetID atPath:(NSIndexPath *)path {
 [self clearReplyReturn];
 const auto thread=_replyStates.find(String(parentID));
 const auto row=thread==_replyStates.end()?std::nullopt:thread->second.rowOf(String(sourceID));
 const CGFloat current=_table.contentOffset.y;
 const CGFloat top=row?CGRectGetMinY([_table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:*row inSection:path.section]]):current;
 _replyReturn.capture(String(parentID),String(sourceID),current-top,current);
 _replyReturnGlass.hidden=NO;
 [self locateComment:targetID atPath:path animated:YES];
 const NSUInteger revision=_replyReturnRevision;
 __weak DGComments *weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,500*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
  DGComments *panel=weak;
  if(panel&&panel->_replyReturnRevision==revision&&!panel->_replyReturnDirection)[panel clearReplyReturn];
 });
}
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView{_highlightID=nil;if(_previewReturning)_previewUserMoved=YES;}
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate{if(!decelerate)[self schedulePreviewUpdates];}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView{[self schedulePreviewUpdates];}
- (void)flashLocatedComment {
 if(!_highlightID.length)return;
 for(UITableViewCell *row in _table.visibleCells){
  if(![row isKindOfClass:DGCommentCell.class]||![((DGCommentCell *)row).commentID isEqualToString:_highlightID])continue;
  _highlightID=nil;
  UIColor *blue=[UIColor.systemBlueColor colorWithAlphaComponent:.30];
  id clear=(id)UIColor.clearColor.CGColor;
  CAKeyframeAnimation *pulse=[CAKeyframeAnimation animationWithKeyPath:@"backgroundColor"];
  pulse.values=@[clear,(id)blue.CGColor,clear,(id)blue.CGColor,clear];
  pulse.keyTimes=@[@0,@.15,@.46,@.61,@1];
  pulse.duration=1.08;
  [row.contentView.layer addAnimation:pulse forKey:@"comment-focus"];
  break;
 }
}
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView{
 [self flashLocatedComment];
 [self schedulePreviewUpdates];
}
- (void)locateComment:(NSString *)identifier atPath:(NSIndexPath *)path animated:(BOOL)animated {
 if(path.section>=_table.numberOfSections||path.row>=[_table numberOfRowsInSection:path.section])return;
 [_table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:animated];
 [self highlightLocatedComment:identifier animated:animated];
}
- (void)highlightLocatedComment:(NSString *)identifier animated:(BOOL)animated {
 for(UITableViewCell *row in _table.visibleCells)[row.contentView.layer removeAnimationForKey:@"comment-focus"];
 _highlightID=identifier;
 if(!animated){
  [_table layoutIfNeeded];
  [self flashLocatedComment];
  return;
 }
 // UIKit skips the scrolling completion when the target is already centered.
 __weak DGComments *weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,450*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
  DGComments *panel=weak;
  if(panel&&panel->_highlightID==identifier)[panel flashLocatedComment];
 });
}
- (void)openPreview:(NSString *)url source:(UIImageView *)source{
 if(!url.length)return;
 if(_previewOpen&&(!_previewReturning||!DGFinishClosingImagePreview(self)))return;
 [self finishReplyDrop];
 [self capturePreviewPosition];_previewUserMoved=NO;_previewOpen=YES;_table.scrollEnabled=NO;__weak DGComments *weak=self;if(!DGShowImageWithCompletion(self,url,source,^{[weak previewClosed];})){_previewOpen=NO;_table.scrollEnabled=YES;[self flushPreviewUpdates];}
}
- (void)sortLoaded{
    _comments.sort(_sort.selectedSegmentIndex==1);
}
- (void)sortChanged{[self clearReplyReturn];[self finishReplyDrop];[self sortLoaded];[_table reloadData];[_table setContentOffset:CGPointZero animated:NO];_savedOffset=CGPointZero;}
- (void)focusComment:(NSString *)identifier parent:(NSString *)parent {
 _focusID=identifier.copy;_focusParent=parent.copy;_focusPages=0;
 if(self.isViewLoaded)[self advanceFocus];
}
- (void)finishFocus:(NSIndexPath *)path {
 if(!path){_focusID=nil;_focusParent=nil;DGToast(self,@"作品已打开，暂未定位到这条评论");return;}
 NSString *identifier=_focusID;_focusID=nil;_focusParent=nil;
 [_table reloadData];[_table layoutIfNeeded];
 [self locateComment:identifier atPath:path animated:NO];
}
- (void)advanceFocus {
 if(!_focusID.length||_loading)return;
 NSInteger section=[self indexOfComment:_focusID];
 if(section!=NSNotFound){[self finishFocus:[NSIndexPath indexPathForRow:0 inSection:section]];return;}
 if(_focusParent.length){
  section=[self indexOfComment:_focusParent];
  if(section!=NSNotFound){
   DGReplyState &state=_replyStates[String(_focusParent)];state.expanded=true;
   if(auto row=state.rowOf(String(_focusID))){[self finishFocus:[NSIndexPath indexPathForRow:*row inSection:section]];return;}
   if(state.loading)return;
   if(state.page.hasMore()&&!state.failed&&_focusPages<16){++_focusPages;[self loadReplies:_focusParent];return;}
   [self finishFocus:nil];return;
  }
 }
 if(_page.hasMore()&&!_failed&&_focusPages<16){++_focusPages;[self loadMore];return;}
 [self finishFocus:nil];
}
- (BOOL)canLoadMoreComments {
    return _page.hasMore()||(_canRescanAfterPosting&&static_cast<NSInteger>(_comments.size())<self.expectedCount);
}
- (void)updateCommentFooter {
    const BOOL more=[self canLoadMoreComments];
    NSString *title=_loading?@"":_failed?@"加载失败，轻点重试":more?@"继续加载评论":@"已显示全部评论";
    [_footer setTitle:title forState:UIControlStateNormal];
    _footer.enabled=!_loading&&(_failed||more);
}
- (void)loadMoreFromFooter {
    _duplicateCommentPages=0;
    [self loadMore];
}
- (void)scheduleMoreCommentsIfNeeded {
    if(_commentPrefetchQueued||_loading||_failed||_duplicateCommentPages>=3||![self canLoadMoreComments])return;
    _commentPrefetchQueued=YES;
    __weak DGComments *weak=self;
    dispatch_async(dispatch_get_main_queue(),^{
        DGComments *panel=weak;
        if(!panel)return;
        panel->_commentPrefetchQueued=NO;
        if(!panel.viewIfLoaded.window||panel->_loading||panel->_composeParent.length||panel->_failed)return;
        for(NSIndexPath *path in panel->_table.indexPathsForVisibleRows){
            if(static_cast<std::size_t>(path.section+3)>=panel->_comments.size()){
                [panel loadMore];
                break;
            }
        }
    });
}
- (void)loadMore {
    if(_previewOpen||_previewReturning||_loading||![self canLoadMoreComments])return;
    if(!_page.hasMore()){
        _canRescanAfterPosting=NO;
        _page.reset();
    }
    _loading=YES;
    _failed=NO;
    [_footer setTitle:@"" forState:UIControlStateNormal]; _footer.enabled=NO;[_loadSpinner startAnimating];
    if(_comments.empty())_empty.text=@""; NSString *oldCursor=Text(_page.cursor());
    if(DGDiagnosticEnabled())DGDiagnostic(@"comments.motion.request",[NSString stringWithFormat:@"replies=%d first=%d expected=%ld",_parent.length>0,[oldCursor isEqualToString:@"0"],(long)self.expectedCount]);
    __weak DGComments *weakSelf=self;
    [_bridge request:_parent.length?@"replies":@"comments" parameters:@{@"id":_workID,@"parent":_parent?:@"",@"cursor":oldCursor,@"expectedCount":@(self.expectedCount)} completion:^(NSDictionary *result,NSString *error) {
        [weakSelf applyCommentPage:result error:error cursor:oldCursor];
    }];
}
- (void)readOfficialComments {
    if(_commentVerificationRequired){[self openOfficialCommentWork];return;}
    if(_loading||_previewOpen||self.parentViewController.presentedViewController||
       [_workID rangeOfString:@"^[0-9]{8,24}$" options:NSRegularExpressionSearch].location==NSNotFound)return;
    __weak DGComments *weak=self;
    UIViewController *page=DGMakeCommentWebPage(_workID,self.photoWork,^(NSDictionary *result){
        DGComments *panel=weak;if(!panel||!panel.parentViewController)return;
        DGDiagnostic(@"comments.motion.official_page",[NSString stringWithFormat:@"rows=%lu",(unsigned long)DGCommentRowCount(result)]);
        [panel applyCommentPage:result error:nil cursor:Text(panel->_page.cursor())];
    });
    DGNavigationController *navigation=[[DGNavigationController alloc]initWithRootViewController:page];
    DGConfigurePageTransition(navigation);
    [self.parentViewController presentViewController:navigation animated:YES completion:nil];
}
- (void)applyCommentPage:(NSDictionary *)result error:(NSString *)error cursor:(NSString *)oldCursor{
    __weak DGComments *weak=self;if([self deferPreviewUpdate:@"comments" action:^{[weak applyCommentPage:result error:error cursor:oldCursor];}])return;
    [_loadSpinner stopAnimating];
    DGLogCommentMotion(result,_parent.length>0);

        if(error) {
            _loading=NO;
            _failed=YES;
            if(_comments.empty())_empty.text=error;
            _commentVerificationRequired=[result[@"verificationRequired"] boolValue];
            const BOOL missing=[@[@"missing_rows",@"unreadable_rows"] containsObject:result[@"commentStage"]?:@""];
            _webRead.hidden=!_commentVerificationRequired&&!(missing&&!_parent.length&&_comments.empty());
            _sortHint.hidden=_sort.hidden||!_webRead.hidden;
            [_webRead setTitle:_commentVerificationRequired?@"去抖音验证":@"从官网读取评论" forState:UIControlStateNormal];
            [self.view setNeedsLayout];
            [self updateCommentFooter];
            [self advanceFocus];
            return;
        }
         self->_failed=NO;
         _commentVerificationRequired=NO;
         [self.view setNeedsLayout];
         self->_webRead.hidden=YES;
         self->_sortHint.hidden=self->_sort.hidden;
         NSIndexPath *anchor=self->_table.indexPathsForVisibleRows.firstObject;NSString *anchorID=anchor&&anchor.section<(NSInteger)self->_comments.size()?Text(self->_comments[anchor.section].id):@"";CGFloat anchorOffset=anchor?self->_table.contentOffset.y-CGRectGetMinY([self->_table rectForRowAtIndexPath:anchor]):0;
        const auto previousCount=DGAppendCommentPage(self->_comments,result,self->_sort.selectedSegmentIndex==1);
        const BOOL added=self->_comments.size()>previousCount;
        self->_duplicateCommentPages=added?0:self->_duplicateCommentPages+1;
        self->_page.accept(String(result[@"cursor"]),[result[@"more"] boolValue]);
        self->_empty.text=self->_comments.empty()?@"还没有评论":@"";
        long long total=Number(result[@"total"]); self->_titleLabel.text=total>0?[NSString stringWithFormat:@"评论 %@",Text(douglass::compact(total))]:(self->_parent.length?@"回复":@"评论");
        if(self->_comments.size()>previousCount){NSIndexSet *sections=[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(previousCount,self->_comments.size()-previousCount)];[UIView performWithoutAnimation:^{if(!previousCount)[self->_table reloadData];else[self->_table insertSections:sections withRowAnimation:UITableViewRowAnimationNone];[self->_table layoutIfNeeded];}];}
        NSInteger section=[self indexOfComment:anchorID];if(section!=NSNotFound&&anchor.row<[self->_table numberOfRowsInSection:section]){NSIndexPath *path=[NSIndexPath indexPathForRow:anchor.row inSection:section];CGFloat y=CGRectGetMinY([self->_table rectForRowAtIndexPath:path])+anchorOffset;if(fabs(y-self->_table.contentOffset.y)>.5)[self->_table setContentOffset:CGPointMake(0,y) animated:NO];if(self->_remembered)self->_savedOffset=self->_table.contentOffset;}
        self->_loading=NO;
        if(self->_composeParent.length)[self.view setNeedsLayout];
        [self updateCommentFooter];
        [self advanceFocus];
        [self scheduleMoreCommentsIfNeeded];
}
- (NSInteger)indexOfComment:(NSString *)identifier {
    const auto index=_comments.indexOf(String(identifier));
    return index?(NSInteger)*index:NSNotFound;
}
- (void)finishReplyDrop {
    ++_replyDropRevision;
    for(UITableViewCell *cell in _replyDropCells)DGClearReplyDrop(cell);
    [_replyDropCells removeAllObjects];
    [_replyTailOverlay removeFromSuperview];
    _replyTailOverlay=nil;
    _replyRevealUntil=0;
    _revealingReplies=nil;
    [_revealedCells removeAllObjects];
}
- (void)animateReplyCell:(UITableViewCell *)cell atPath:(NSIndexPath *)path {
    const CFTimeInterval remaining=_replyRevealUntil-CACurrentMediaTime();
    if(![_revealingReplies containsObject:path]||[_revealedCells containsObject:cell]||remaining<=0)return;
    if(!_revealedCells)_revealedCells=[NSHashTable weakObjectsHashTable];
    [_revealedCells addObject:cell];
    const CGFloat distance=MAX(0,CGRectGetMinY([_table rectForRowAtIndexPath:path])-_replyRevealTop);
    CABasicAnimation *move=[CABasicAnimation animationWithKeyPath:@"position.y"];
    move.additive=YES;
    move.fromValue=@(-MIN(64,10+distance*.28));
    move.toValue=@0;
    move.duration=remaining;
    CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue=@0;
    fade.toValue=@1;
    fade.duration=remaining;
    CAAnimationGroup *open=[CAAnimationGroup animation];
    open.animations=@[move,fade];
    open.duration=remaining;
    open.timingFunction=[CAMediaTimingFunction functionWithControlPoints:.20:.10:.25:1];
    [cell.layer addAnimation:open forKey:DGReplyDropKey];
    [_replyDropCells addObject:cell];
}
- (void)showReplyDrop:(NSArray<NSIndexPath *> *)inserted tailSnapshot:(UIView *)tail
              oldFrame:(CGRect)oldFrame following:(NSIndexPath *)following {
    if(!inserted.count||!_table.window||UIAccessibilityIsReduceMotionEnabled())return;
    NSIndexPath *first=inserted.firstObject;
    const CGFloat top=CGRectGetMinY([_table rectForRowAtIndexPath:first]);
    const NSTimeInterval duration=DGDuration(.48);
    const NSUInteger revision=++_replyDropRevision;
    _replyRevealUntil=CACurrentMediaTime()+duration;
    _revealingReplies=[NSSet setWithArray:inserted];
    _replyRevealTop=top;
    if(!_replyDropCells)_replyDropCells=[NSHashTable weakObjectsHashTable];
    CAMediaTimingFunction *timing=[CAMediaTimingFunction functionWithControlPoints:.20:.10:.25:1];
    __weak DGComments *weak=self;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(duration*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        DGComments *panel=weak;
        if(!panel||revision!=panel->_replyDropRevision)return;
        [panel finishReplyDrop];
        [panel flushMediaLayout];
    });
    const CGFloat tailY=following?CGRectGetMinY([_table rectForRowAtIndexPath:following]):top;
    if(tail&&tailY>_table.contentOffset.y+CGRectGetMinY(oldFrame)+.5){
        // Keep following comments visible even if the insertion moves their cells offscreen.
        oldFrame.origin.y+=_table.contentOffset.y;
        oldFrame.origin.x+=_table.contentOffset.x;
        tail.frame=oldFrame;
        tail.userInteractionEnabled=NO;
        tail.accessibilityElementsHidden=YES;
        [_table addSubview:tail];
        _replyTailOverlay=tail;
        CABasicAnimation *push=[CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
        push.fromValue=@0;
        push.toValue=@(tailY-oldFrame.origin.y);
        push.duration=duration;
        push.timingFunction=timing;
        push.fillMode=kCAFillModeForwards;
        push.removedOnCompletion=NO;
        [tail.layer addAnimation:push forKey:DGReplyDropKey];
    }
    for(NSIndexPath *path in _table.indexPathsForVisibleRows){
        UITableViewCell *cell=[_table cellForRowAtIndexPath:path];
        if(!cell)continue;
        const BOOL reply=[_revealingReplies containsObject:path];
        if(!reply){
            if(!_replyTailOverlay||path.section<=first.section)continue;
            CABasicAnimation *hold=[CABasicAnimation animationWithKeyPath:@"opacity"];
            hold.fromValue=hold.toValue=@0;
            hold.duration=duration;
            [cell.layer addAnimation:hold forKey:DGReplyDropKey];
            [_replyDropCells addObject:cell];
            continue;
        }
        [self animateReplyCell:cell atPath:path];
    }
    [CATransaction commit];
}
- (void)reloadThread:(NSString *)identifier { [self reloadThread:identifier anchorKey:nil firstNew:0]; }
- (void)reloadThread:(NSString *)identifier anchorKey:(NSString *)anchorKey firstNew:(std::size_t)firstNew {
    NSInteger section=[self indexOfComment:identifier]; if(section==NSNotFound||section>=[_table numberOfSections])return;
    if(_composeParent.length)[self.view setNeedsLayout];
    NSIndexPath *anchor=_table.indexPathsForVisibleRows.firstObject;NSString *anchorID=anchor&&anchor.section<(NSInteger)_comments.size()?Text(_comments[anchor.section].id):@"";CGFloat offset=anchor?_table.contentOffset.y-CGRectGetMinY([_table rectForRowAtIndexPath:anchor]):0;
    const NSInteger before=[_table numberOfRowsInSection:section];
    const NSInteger after=[self tableView:_table numberOfRowsInSection:section];
    const Comment &parent=_comments[section];
    auto found=_replyStates.find(parent.id);
    DGReplyState *state=found==_replyStates.end()?nullptr:&found->second;
    DGCommentCell *parentCell=(DGCommentCell *)[_table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:section]];
    [parentCell threadExpanded:state&&state->expanded loading:state&&state->loading&&!state->loaded replies:parent.replies nested:NO];
    if(state&&std::exchange(state->regrouped,false)&&state->expanded){
        [self finishReplyDrop];
        [UIView performWithoutAnimation:^{
            [self->_table reloadSections:[NSIndexSet indexSetWithIndex:section] withRowAnimation:UITableViewRowAnimationNone];
            [self->_table layoutIfNeeded];
        }];
        if(anchor&&!_table.dragging&&!_table.decelerating){
            NSInteger row=anchor.row;
            if(anchor.section==section&&anchorKey.length){
                if(auto position=state->rowOf(String(anchorKey)))row=*position;
                else if([anchorKey hasSuffix:@":footer"])row=state->rows.size()+1;
            }
            if(row<[_table numberOfRowsInSection:anchor.section]){
                NSIndexPath *path=[NSIndexPath indexPathForRow:row inSection:anchor.section];
                const CGFloat y=CGRectGetMinY([_table rectForRowAtIndexPath:path])+offset;
                [_table setContentOffset:CGPointMake(0,y) animated:NO];
                if(_remembered)_savedOffset=_table.contentOffset;
            }
        }
        if(firstNew>0){
            NSMutableArray<NSIndexPath *> *revealed=[NSMutableArray array];
            for(std::size_t i=0;i<state->rows.size();++i)
                if(state->rows[i].item>=firstNew)[revealed addObject:[NSIndexPath indexPathForRow:i+1 inSection:section]];
            [self showReplyDrop:revealed tailSnapshot:nil oldFrame:CGRectZero following:nil];
        }
        return;
    }
    const auto plan=douglass::planReplyRows(before,after);
    NSMutableArray<NSIndexPath *> *inserted=[NSMutableArray arrayWithCapacity:plan.inserted];
    if(plan.removed||plan.inserted){
        [self finishReplyDrop];
        const BOOL expanding=after>before&&state&&state->expanded&&_table.window&&!UIAccessibilityIsReduceMotionEnabled();
        UIView *tail=nil;
        CGRect oldFrame=CGRectZero;
        NSIndexPath *following=nil;
        if(expanding&&!_table.dragging&&!_table.decelerating&&section+1<[_table numberOfSections]){
            following=[NSIndexPath indexPathForRow:0 inSection:section+1];
            CGRect viewport=_table.bounds;
            const CGFloat top=MAX(CGRectGetMinY(viewport),CGRectGetMinY([_table rectForRowAtIndexPath:following]));
            if(top<CGRectGetMaxY(viewport)){
                CGRect area=CGRectMake(CGRectGetMinX(viewport),top,CGRectGetWidth(viewport),CGRectGetMaxY(viewport)-top);
                tail=[_table resizableSnapshotViewFromRect:area afterScreenUpdates:NO withCapInsets:UIEdgeInsetsZero];
                oldFrame=CGRectOffset(area,-viewport.origin.x,-viewport.origin.y);
            }
        }
        NSMutableArray<NSIndexPath *> *removed=[NSMutableArray arrayWithCapacity:plan.removed];
        for(std::size_t index=0;index<plan.removed;++index)
            [removed addObject:[NSIndexPath indexPathForRow:plan.firstChanged+index inSection:section]];
        for(std::size_t index=0;index<plan.inserted;++index)
            [inserted addObject:[NSIndexPath indexPathForRow:plan.firstChanged+index inSection:section]];
        [UIView performWithoutAnimation:^{
            [self->_table beginUpdates];
            if(removed.count)[self->_table deleteRowsAtIndexPaths:removed withRowAnimation:UITableViewRowAnimationNone];
            if(inserted.count)[self->_table insertRowsAtIndexPaths:inserted withRowAnimation:UITableViewRowAnimationNone];
            [self->_table endUpdates];
            [self->_table layoutIfNeeded];
        }];

        BOOL scrolling=_table.dragging||_table.decelerating;
        NSInteger current=[self indexOfComment:anchorID];
        if(!scrolling&&current!=NSNotFound&&anchor.row<[_table numberOfRowsInSection:current]){
            NSIndexPath *path=[NSIndexPath indexPathForRow:anchor.row inSection:current];
            CGFloat y=CGRectGetMinY([_table rectForRowAtIndexPath:path])+offset;
            if(fabs(y-_table.contentOffset.y)>.5)[_table setContentOffset:CGPointMake(0,y) animated:NO];
            if(_remembered)_savedOffset=_table.contentOffset;
        }
        if(expanding)[self showReplyDrop:inserted tailSnapshot:tail oldFrame:oldFrame following:following];
    }
    if(state&&after>1){
        DGReplyFooterCell *footer=(DGReplyFooterCell *)[_table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:after-1 inSection:section]];
        if([footer isKindOfClass:DGReplyFooterCell.class])[footer loading:state->loading more:state->page.hasMore() error:state->failed count:state->items.size()];
    }
}
- (void)toggleReplies:(NSString *)identifier {
    DGReplyState &state=_replyStates[String(identifier)]; state.expanded=!state.expanded;
    if(state.expanded&&!state.loaded&&!state.loading)[self loadReplies:identifier];else [self reloadThread:identifier];
}
- (void)collapseReplies:(NSString *)identifier {
    auto found=_replyStates.find(String(identifier)); if(found==_replyStates.end())return; found->second.expanded=false; [self reloadThread:identifier];
}
- (void)loadReplies:(NSString *)identifier {
    std::string key=String(identifier); DGReplyState &state=_replyStates[key]; if(state.loading||(!state.page.hasMore()&&!state.failed))return;
    state.loading=true; state.failed=false; state.expanded=true; NSString *cursor=Text(state.page.cursor()); [self reloadThread:identifier];
    __weak DGComments *weakSelf=self;
    [_bridge request:@"replies" parameters:@{@"id":_workID,@"parent":identifier,@"cursor":cursor} completion:^(NSDictionary *result,NSString *error) {
        [weakSelf applyReplyPage:result error:error parent:identifier cursor:cursor];
    }];
}
- (void)applyReplyPage:(NSDictionary *)result error:(NSString *)error parent:(NSString *)identifier cursor:(NSString *)cursor{
    __weak DGComments *weak=self;if([self deferPreviewUpdate:[@"reply:" stringByAppendingString:identifier] action:^{[weak applyReplyPage:result error:error parent:identifier cursor:cursor];}])return;std::string key=String(identifier);
 auto thread=_replyStates.find(key);if(thread==_replyStates.end())return;
 DGReplyState &state=thread->second; state.loading=false;
        DGLogCommentMotion(result,YES);
        if(error) {
            state.failed=true;
            [self reloadThread:identifier];
            if(![self showCommentVerification:result message:@"请在抖音完成验证，再回来重试加载回复。"])DGToast(self,error);
            [self advanceFocus];
            return;
        }
        state.loaded=true;
        const auto first=DGAppendCommentPage(state.items,result);
        NSIndexPath *anchor=_table.indexPathsForVisibleRows.firstObject;
        NSString *anchorKey=anchor?[self heightKey:anchor]:nil;
        state.arrange(key);
        state.page.accept(String(result[@"cursor"]),[result[@"more"] boolValue]);
        [self reloadThread:identifier anchorKey:anchorKey firstNew:first];
        [self advanceFocus];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {return(NSInteger)_comments.size();}
- (NSString *)heightKey:(NSIndexPath *)path{
 if(path.section<0||(std::size_t)path.section>=_comments.size())return nil;const Comment &parent=_comments[path.section];if(path.row==0)return Text(parent.id);
 auto state=_replyStates.find(parent.id);if(state==_replyStates.end()||path.row<1)return nil;if((std::size_t)path.row<=state->second.rows.size())return Text(state->second.atRow(path.row).id);return [Text(parent.id)stringByAppendingString:@":footer"];
}
- (CGFloat)tableView:(UITableView *)tableView estimatedHeightForRowAtIndexPath:(NSIndexPath *)path{NSString *key=[self heightKey:path];NSNumber *height=key?_rowHeights[key]:nil;return height?height.doubleValue:112;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if(section<0||(std::size_t)section>=_comments.size())return 0; auto found=_replyStates.find(_comments[section].id);
    if(found==_replyStates.end()||!found->second.expanded)return 1;
    const auto &thread=found->second;
    if(thread.loading&&!thread.loaded&&thread.rows.empty())return 1;
    return (NSInteger)thread.rows.size()+2;
}
- (void)showMentionProfile:(NSString *)sec name:(NSString *)name source:(UIView *)source {
    if(!self.profileAction)return;
    for(UITableViewCell *row in _table.visibleCells){
        if(![row isKindOfClass:DGCommentCell.class])continue;
        DGCommentCell *comment=(DGCommentCell *)row;
        if([comment.profileSec isEqualToString:sec]){
            source=comment.profileAvatar;
            break;
        }
    }
    self.profileAction(sec,name,source.window?source:_table);
}
- (void)openMention:(NSDictionary *)mention source:(UIView *)source {
    NSString *sec=mention[@"sec"],*uid=mention[@"uid"],*name=mention[@"name"];
    if(sec.length){[self showMentionProfile:sec name:name source:source];return;}
    if(!name.length)return;
    __weak DGComments *weak=self;
    NSString *query=uid.length?uid:name;
    [_bridge request:@"searchUsers" parameters:@{@"kw":query,@"cursor":@"0",@"_backgroundSearch":@YES}
        completion:^(NSDictionary *response,NSString *error){
        DGComments *panel=weak;
        if(!panel||!panel.viewIfLoaded.window)return;
        NSMutableDictionary<NSString *,NSDictionary *> *matches=[NSMutableDictionary dictionary];
        for(NSDictionary *candidate in Array(response[@"items"])){
            NSString *identifier=Text(String(candidate[@"sec"]));
            NSString *nickname=Text(String(candidate[@"nickname"]));
            NSString *handle=Text(String(candidate[@"handle"]));
            if(!identifier.length)continue;
            if(uid.length&&[uid isEqualToString:Text(String(candidate[@"uid"]))]){
                [panel showMentionProfile:identifier name:nickname source:source];
                return;
            }
            if(!uid.length&&([nickname isEqualToString:name]||[handle isEqualToString:name]))matches[identifier]=candidate;
        }
        if(matches.count==1&&panel.profileAction){
            NSString *identifier=matches.allKeys.firstObject;
            [panel showMentionProfile:identifier name:Text(String(matches[identifier][@"nickname"])) source:source];
        }else DGToast(panel,matches.count>1?@"有多个同名账号，无法确认主页":error?:@"未找到这位用户的主页");
    }];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    const Comment &parent=_comments[indexPath.section]; NSString *parentID=Text(parent.id);
    auto found=_replyStates.find(parent.id); DGReplyState *state=found==_replyStates.end()?nullptr:&found->second;
    __weak DGComments *weakSelf=self;
    if(indexPath.row>0&&state&&(std::size_t)indexPath.row>state->rows.size()) {
        DGReplyFooterCell *cell=[tableView dequeueReusableCellWithIdentifier:@"reply-footer" forIndexPath:indexPath];
        [cell loading:state->loading more:state->page.hasMore() error:state->failed count:state->items.size()];
        cell.loadAction=^{[weakSelf loadReplies:parentID];}; cell.collapseAction=^{[weakSelf collapseReplies:parentID];}; return cell;
    }
    const Comment &comment=indexPath.row==0?parent:state->atRow(indexPath.row);
    DGCommentCell *cell=[tableView dequeueReusableCellWithIdentifier:@"comment" forIndexPath:indexPath];
    cell.mediaLayoutAction=nil;
    const DGReplyRow *replyRow=indexPath.row>0?&state->rows[indexPath.row-1]:nullptr;
    const BOOL workAuthor=douglass::matchesAuthor(comment.authorID,comment.authorUID,_workAuthorID,_workAuthorUID);
    [cell display:comment nested:indexPath.row>0 expanded:state&&state->expanded loading:state&&state->loading&&!state->loaded workAuthor:workAuthor];
    [cell setThreadConnectionAbove:replyRow&&replyRow->connectedAbove below:replyRow&&replyRow->connectedBelow
        depth:replyRow?replyRow->depth:0];
    const auto target=replyRow&&replyRow->depth&&comment.replyToID!=parent.id&&comment.replyToID!=comment.id
        ?state->items.indexOf(comment.replyToID):std::nullopt;
    [cell setReplyTarget:target?Text(state->items[*target].author):nil];
    cell.replyTargetAction=nil;
    if(target){
        NSString *targetID=Text(comment.replyToID),*sourceID=Text(comment.id);
        cell.replyTargetAction=^{
            DGComments *panel=weakSelf;
            if(!panel)return;
            const NSInteger section=[panel indexOfComment:parentID];
            auto thread=panel->_replyStates.find(String(parentID));
            if(section==NSNotFound||thread==panel->_replyStates.end())return;
            const auto row=thread->second.rowOf(String(targetID));
            if(row)[panel jumpFromReply:sourceID inThread:parentID toReply:targetID atPath:[NSIndexPath indexPathForRow:*row inSection:section]];
        };
    }
    [cell configureTimeLinks:self.videoDuration action:self.seekAction];
    [cell displayMentions:DGCommentMentionLinks(comment)];
    __weak UIView *mentionSource=cell.contentView;
    cell.mentionAction=^(NSDictionary *mention){[weakSelf openMention:mention source:mentionSource];};
    [cell sizeContentForWidth:tableView.bounds.size.width];
    __weak DGCommentCell *weakCell=cell;
    cell.mediaLayoutAction=^{[weakSelf mediaLayoutChangedForCell:weakCell];};
    cell.contentView.backgroundColor=UIColor.clearColor;
    NSString *sec=Text(comment.authorID),*name=Text(comment.author);
    cell.profileAction=^(UIView *source){
        DGComments *self=weakSelf;if(!self)return;
        if(!sec.length){DGToast(self,@"平台未提供该用户的主页标识");return;}
        if(self.profileAction)self.profileAction(sec,name,source);
    };
    cell.replyAction=^{[weakSelf toggleReplies:parentID];};
    NSString *commentID=Text(comment.id);
    NSString *replyParent=_parent.length?_parent:parentID;
    NSString *replyTarget=[replyParent isEqualToString:commentID]?nil:commentID;
    cell.composeReply=^{[weakSelf composeReplyTo:name parent:replyParent target:replyTarget];};
    NSArray<NSNumber *> *reaction=_localLikes[commentID];
    const long long likes=reaction?reaction.firstObject.longLongValue:comment.likes;
    const BOOL liked=reaction?reaction.lastObject.boolValue:comment.liked;
    [cell showLikes:likes liked:liked enabled:![_pendingLikes containsObject:commentID]];
    cell.likeAction=^{
        DGComments *panel=weakSelf;
        if(!panel)return;
        NSArray<NSNumber *> *updated=panel->_localLikes[commentID];
        [panel toggleLikeFor:commentID count:updated?updated.firstObject.longLongValue:likes liked:updated?updated.lastObject.boolValue:liked];
    };
    [self updateDeleteForCell:cell at:indexPath];
    cell.openImageAction=^(NSString *url,UIImageView *source){[weakSelf openPreview:url source:source];};
    cell.saveImageAction=^(DGCommentImage *image){
        DGComments *self=weakSelf;
        if(!self)return;
        if(image.stillMotionURL.length)DGConfirmCommentStillSave(self,image.image);
        else DGConfirmMediaSave(self,image.sourceURL,nil,image.isGIF);
    };
    cell.copyAction=^(NSString *text){DGComments *self=weakSelf;if(self)DGConfirmTextCopy(self,text,@"复制这条评论？",@"评论已复制");};
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    UITableViewCell *row=[tableView cellForRowAtIndexPath:indexPath];
    if([row isKindOfClass:DGCommentCell.class])[(DGCommentCell *)row tapComposeReply];
}
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    [self animateReplyCell:cell atPath:indexPath];
    DGCommentImagesVisible(cell,YES);
    NSString *key=[self heightKey:indexPath];if(key&&cell.bounds.size.height>1)_rowHeights[key]=@(cell.bounds.size.height);
    if([key isEqualToString:_composeTarget?:_composeParent])[self.view setNeedsLayout];
    if((std::size_t)(indexPath.section+3)>=_comments.size())[self scheduleMoreCommentsIfNeeded];
}
- (void)tableView:(UITableView *)tableView didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path{NSIndexPath *current=[tableView indexPathForCell:cell];if(current&&[tableView.indexPathsForVisibleRows containsObject:current])return;if([_replyDropCells containsObject:cell]){DGClearReplyDrop(cell);[_replyDropCells removeObject:cell];}DGCommentImagesVisible(cell,NO);}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
@end
