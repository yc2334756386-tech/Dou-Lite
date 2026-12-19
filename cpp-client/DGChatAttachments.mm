#import "DGChatAttachments.h"
#import "DGCommon.h"
#import "TZImagePickerController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface DGChatAttachments () <UIImagePickerControllerDelegate,UINavigationControllerDelegate,UIDocumentPickerDelegate,UIAdaptivePresentationControllerDelegate>
@end

@implementation DGChatAttachments {
    __weak UIViewController *_host;
    __weak UIViewController *_picker;
    void (^_completion)(NSArray<NSURL *> *);
    BOOL _multiple;
    NSUInteger _revision;
}

- (void)complete:(NSArray<NSURL *> *)files {
    void (^completion)(NSArray<NSURL *> *)=_completion;
    _completion=nil;
    _picker=nil;
    if(completion)completion(files.count?files:nil);
}
- (void)cancel {
    ++_revision;
    [_picker dismissViewControllerAnimated:NO completion:nil];
    [self complete:nil];
}
- (void)chooseFrom:(UIViewController *)host multiple:(BOOL)multiple
        completion:(void (^)(NSArray<NSURL *> *))completion {
    if(_completion||!host.viewIfLoaded.window||host.presentedViewController){completion(nil);return;}
    ++_revision;
    _host=host;
    _multiple=multiple;
    _completion=[completion copy];
    [host.view endEditing:YES];
    UIAlertController *menu=[UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak DGChatAttachments *weak=self;
    [menu addAction:[UIAlertAction actionWithTitle:@"照片图库" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[weak showLibrary];}]];
    if([UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]){
        NSArray *media=[UIImagePickerController availableMediaTypesForSourceType:UIImagePickerControllerSourceTypeCamera];
        if([media containsObject:UTTypeImage.identifier])
            [menu addAction:[UIAlertAction actionWithTitle:@"拍照" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[weak requestCameraForVideo:NO];}]];
        if([media containsObject:UTTypeMovie.identifier])
            [menu addAction:[UIAlertAction actionWithTitle:@"录像" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[weak requestCameraForVideo:YES];}]];
    }
    [menu addAction:[UIAlertAction actionWithTitle:@"选取文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[weak showFiles];}]];
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){[weak complete:nil];}]];
    menu.popoverPresentationController.sourceView=host.view;
    menu.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(host.view.bounds),CGRectGetMaxY(host.view.bounds)-55,1,1);
    [self presentPicker:menu];
}
- (void)presentPicker:(UIViewController *)picker {
    UIViewController *host=_host;
    if(!_completion||!host.viewIfLoaded.window){[self complete:nil];return;}
    UIViewController *previous=_picker;
    const NSUInteger revision=_revision;
    if(previous&&host.presentedViewController==previous){
        __weak DGChatAttachments *weak=self;
        [previous dismissViewControllerAnimated:YES completion:^{
            DGChatAttachments *attachments=weak;
            if(!attachments||revision!=attachments->_revision)return;
            attachments->_picker=nil;
            [attachments presentPicker:picker];
        }];
        return;
    }
    if(host.presentedViewController){[self complete:nil];return;}
    _picker=picker;
    [host presentViewController:picker animated:YES completion:nil];
    picker.presentationController.delegate=self;
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
    if(controller.presentedViewController==_picker)[self cancel];
}
- (void)showLibrary {
    TZImagePickerController *picker=[[TZImagePickerController alloc]initWithMaxImagesCount:_multiple?9:1 delegate:nil];
    picker.allowPickingVideo=YES;
    picker.allowPickingGif=YES;
    picker.allowPickingMultipleVideo=YES;
    picker.allowTakePicture=NO;
    picker.allowTakeVideo=NO;
    picker.allowPickingOriginalPhoto=NO;
    picker.sortAscendingByModificationDate=YES;
    picker.onlyReturnAsset=YES;
    picker.showSelectBtn=YES;
    picker.showSelectedIndex=YES;
    picker.modalPresentationStyle=UIModalPresentationFullScreen;
    __weak DGChatAttachments *weak=self;
    picker.didFinishPickingPhotosHandle=^(NSArray<UIImage *> *photos,NSArray *assets,BOOL original){
        [weak exportAssets:assets];
    };
    picker.imagePickerControllerDidCancelHandle=^{[weak complete:nil];};
    [self presentPicker:picker];
}
- (NSURL *)temporaryFolder {
    NSURL *folder=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[@"chat-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
    if(![NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil])return nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20LL*60*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
    });
    return folder;
}
- (void)exportAssets:(NSArray<PHAsset *> *)assets {
    NSURL *folder=assets.count?[self temporaryFolder]:nil;
    if(!folder){[self complete:nil];return;}
    const NSUInteger revision=_revision;
    __weak DGChatAttachments *weak=self;
    NSMutableArray *files=[NSMutableArray array];
    dispatch_group_t pending=dispatch_group_create();
    for(NSInteger index=0;index<MIN(assets.count,_multiple?9U:1U);++index){
        PHAsset *asset=assets[index];
        PHAssetResourceType kind=asset.mediaType==PHAssetMediaTypeVideo?PHAssetResourceTypeVideo:PHAssetResourceTypePhoto;
        PHAssetResource *source=nil;
        for(PHAssetResource *resource in [PHAssetResource assetResourcesForAsset:asset])
            if(resource.type==kind){source=resource;break;}
        if(!source)continue;
        NSString *name=source.originalFilename.lastPathComponent;
        NSURL *file=[folder URLByAppendingPathComponent:[NSString stringWithFormat:@"%ld-%@",(long)index,name]];
        PHAssetResourceRequestOptions *options=[PHAssetResourceRequestOptions new];
        options.networkAccessAllowed=YES;
        dispatch_group_enter(pending);
        [[PHAssetResourceManager defaultManager] writeDataForAssetResource:source toFile:file options:options completionHandler:^(NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if(!error)[files addObject:file];
                dispatch_group_leave(pending);
            });
        }];
    }
    dispatch_group_notify(pending,dispatch_get_main_queue(),^{
        DGChatAttachments *self=weak;
        if(!self||revision!=self->_revision)return;
        NSArray *ordered=[files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a,NSURL *b){return [a.lastPathComponent compare:b.lastPathComponent options:NSNumericSearch];}];
        if(!ordered.count)DGToast(self->_host,@"无法读取选中的照片或视频");
        [self complete:ordered];
    });
}
- (void)showFiles {
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.delegate=self;
    picker.allowsMultipleSelection=_multiple;
    [self presentPicker:picker];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {[self complete:urls];}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {[self complete:nil];}
- (void)checkPermission:(AVMediaType)type then:(void (^)(BOOL))reply {
    AVAuthorizationStatus status=[AVCaptureDevice authorizationStatusForMediaType:type];
    if(status!=AVAuthorizationStatusNotDetermined){reply(status==AVAuthorizationStatusAuthorized);return;}
    [AVCaptureDevice requestAccessForMediaType:type completionHandler:^(BOOL allowed){
        dispatch_async(dispatch_get_main_queue(),^{reply(allowed);});
    }];
}
- (void)requestCameraForVideo:(BOOL)video {
    const NSUInteger revision=_revision;
    [self checkPermission:AVMediaTypeVideo then:^(BOOL allowed){
        if(revision!=self->_revision||!self->_completion)return;
        if(!allowed){DGToast(self->_host,@"请在系统设置中允许访问相机");[self complete:nil];return;}
        if(!video){[self showCameraForVideo:NO];return;}
        [self checkPermission:AVMediaTypeAudio then:^(BOOL microphone){
            if(revision!=self->_revision||!self->_completion)return;
            if(!microphone){DGToast(self->_host,@"请在系统设置中允许访问麦克风后录像");[self complete:nil];return;}
            [self showCameraForVideo:YES];
        }];
    }];
}
- (void)showCameraForVideo:(BOOL)video {
    if(![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]){
        DGToast(_host,@"当前设备无法使用相机");
        [self complete:nil];return;
    }
    UIImagePickerController *picker=[UIImagePickerController new];
    picker.sourceType=UIImagePickerControllerSourceTypeCamera;
    picker.mediaTypes=@[video?UTTypeMovie.identifier:UTTypeImage.identifier];
    picker.cameraCaptureMode=video?UIImagePickerControllerCameraCaptureModeVideo:UIImagePickerControllerCameraCaptureModePhoto;
    picker.modalPresentationStyle=UIModalPresentationFullScreen;
    picker.delegate=self;
    [self presentPicker:picker];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:^{[self complete:nil];}];
}
- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    NSURL *movie=info[UIImagePickerControllerMediaURL];
    UIImage *image=info[UIImagePickerControllerOriginalImage];
    NSURL *folder=[self temporaryFolder];
    const NSUInteger revision=_revision;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSURL *file=nil;
        if(folder&&movie){
            file=[folder URLByAppendingPathComponent:movie.lastPathComponent];
            if(![NSFileManager.defaultManager copyItemAtURL:movie toURL:file error:nil])file=nil;
        }else if(folder&&image){
            file=[folder URLByAppendingPathComponent:@"photo.jpg"];
            if(![UIImageJPEGRepresentation(image,.9) writeToURL:file atomically:YES])file=nil;
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if(revision!=self->_revision)return;
            [picker dismissViewControllerAnimated:YES completion:^{
                if(revision==self->_revision)[self complete:file?@[file]:nil];
            }];
        });
    });
}
@end
