#import "DGPhotoPicker.h"
#import "DGCommon.h"
#import "TZPhotoPickerController.h"
#import "TZPhotoPreviewController.h"

@implementation DGPhotoPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak DGPhotoPicker *weak=self;
    DGInstallRightEdgeBack(self,self.view,^BOOL{
        DGPhotoPicker *picker=weak;
        return picker.presentingViewController&&!picker.presentedViewController&&!picker.isBeingDismissed;
    },^{
        [weak returnFromRightEdge];
    });
}

- (void)returnFromRightEdge {
    UIViewController *page=self.topViewController;
    if(self.viewControllers.count<=1||[page isKindOfClass:TZPhotoPickerController.class]){
        [self cancelButtonClick];
        return;
    }
    [self popViewControllerAnimated:YES];
    if([page isKindOfClass:TZPhotoPreviewController.class]){
        TZPhotoPreviewController *preview=(TZPhotoPreviewController *)page;
        if(preview.backButtonClickBlock)preview.backButtonClickBlock(preview.isSelectOriginalPhoto);
    }
}

@end
