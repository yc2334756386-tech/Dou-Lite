#pragma once
#import "DGCommon.h"

@interface DGCommentPhoto : NSObject
@property(nonatomic,strong) NSData *data;
@property(nonatomic,strong) UIImage *preview;
@property(nonatomic) CGSize size;
@property(nonatomic,copy) NSDictionary *uploaded;
@end

DGCommentPhoto *DGReadCommentPhoto(NSURL *file);
void DGUploadCommentPhotos(NSArray<DGCommentPhoto *> *photos, DGBridge *bridge, DGResult completion);
