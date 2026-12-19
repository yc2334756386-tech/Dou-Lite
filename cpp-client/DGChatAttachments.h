#pragma once
#import <UIKit/UIKit.h>

@interface DGChatAttachments : NSObject
- (void)chooseFrom:(UIViewController *)host multiple:(BOOL)multiple
        completion:(void (^)(NSArray<NSURL *> *))completion;
- (void)cancel;
@end
