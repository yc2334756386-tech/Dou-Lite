#pragma once
#import "DGCommon.h"
extern NSString *const DGCleanShortcutKey;
extern NSString *const DGCommentMaterialKey;
extern NSString *const DGPlaybackControlsGlassKey;
extern NSString *const DGCommentRGBKey;
extern NSString *const DGDanmakuRGBKey;
typedef NS_ENUM(NSInteger,DGCommentMaterial) {
 DGCommentMaterialPlain,DGCommentMaterialBlur
};
void DGRenderDanmaku(UILabel *label,NSString *plain,NSArray *emoticons);
UIColor *DGColorFromRGB(NSArray *values);
NSArray<NSNumber *> *DGCommentRGB(void);
