import UIKit

@objc(DGPhotoPicker)
public final class DGPhotoPicker: TZImagePickerController {
    public override func viewDidLoad() {
        super.viewDidLoad()
        DGSwiftInstallRightEdgeBack(self, view, { [weak self] in
            guard let self else { return false }
            return presentingViewController != nil && presentedViewController == nil && !isBeingDismissed
        }, { [weak self] in
            self?.returnFromRightEdge()
        })
    }

    private func returnFromRightEdge() {
        let page = topViewController
        if viewControllers.count <= 1 || page is TZPhotoPickerController {
            cancelButtonClick()
            return
        }
        popViewController(animated: true)
        if let preview = page as? TZPhotoPreviewController {
            DGSwiftFinishPhotoPreviewBack(preview)
        }
    }
}
