import UIKit

@objc(DGFullCaption)
public final class DGFullCaption: UIViewController {
    private let captionText: String

    private init(text: String) {
        captionText = text
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) { return nil }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "作品文案"
        view.backgroundColor = .secondarySystemBackground
        let textView = UITextView(frame: view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.font = .systemFont(ofSize: 17)
        textView.textColor = .label
        textView.text = captionText
        textView.textContainerInset = UIEdgeInsets(top: 24, left: 18, bottom: 40, right: 18)
        view.addSubview(textView)
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: self, action: #selector(close)
        )
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc(presentFrom:text:)
    public static func present(from host: UIViewController?, text: String?) {
        guard let host, host.presentedViewController == nil else { return }
        let navigation = DGSwiftMakeNavigationController(DGFullCaption(text: text ?? ""))
        navigation.sheetPresentationController?.detents = [.medium(), .large()]
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        host.present(navigation, animated: true)
    }
}
