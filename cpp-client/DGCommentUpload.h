#pragma once
#import "DGCommon.h"

@interface DGCommentPhoto : NSObject
@property(nonatomic,strong) NSData *data;
@property(nonatomic,strong) UIImage *preview;
@property(nonatomic,copy) NSString *format;
@property(nonatomic) CGSize size;
@property(nonatomic,copy) NSDictionary *uploaded;
@end

DGCommentPhoto *DGReadCommentPhoto(NSData *data);
void DGUploadCommentPhotos(NSArray<DGCommentPhoto *> *photos, DGBridge *bridge, DGResult completion);
