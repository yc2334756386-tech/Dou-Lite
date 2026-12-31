import UIKit

@objc(DGDiagnosticViewer)
public final class DGDiagnosticViewer: UIViewController {
    private let contents = UITextView()
    private let summary = UILabel()
    private var timer: Timer?
    private var lastText: String?
    private var reading = false

    @objc(showFrom:)
    public static func show(from host: UIViewController?) {
        guard let host, host.presentedViewController == nil else { return }
        let navigation = DGSwiftMakeNavigationController(DGDiagnosticViewer())
        DGSwiftConfigurePageTransition(navigation)
        host.present(navigation, animated: true)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "诊断日志"
        DGSwiftStyleSurface(view, false)
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
        let refresh = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(refreshNow))
        let save = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(exportLog))
        refresh.accessibilityLabel = "刷新日志"
        save.accessibilityLabel = "导出完整日志"
        navigationItem.rightBarButtonItems = [save, refresh]

        summary.font = .systemFont(ofSize: 12, weight: .medium)
        summary.textColor = .secondaryLabel
        summary.numberOfLines = 2
        DGSwiftStyleSurface(contents, true)
        contents.textColor = .label
        contents.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        contents.isEditable = false
        contents.isSelectable = true
        contents.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 16, right: 12)
        contents.alwaysBounceVertical = true
        view.addSubview(summary)
        view.addSubview(contents)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        summary.frame = CGRect(x: safe.minX + 16, y: safe.minY + 6, width: max(0, safe.width - 32), height: 40)
        contents.frame = CGRect(x: safe.minX + 8, y: safe.minY + 50, width: max(0, safe.width - 16),
                                height: max(0, safe.height - 52))
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refreshNow()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIfFollowing() }
        }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        timer?.invalidate()
        timer = nil
    }

    private func refreshIfFollowing() {
        guard DGSwiftDiagnosticsEnabled(), !contents.isDragging, !contents.isDecelerating,
              contents.selectedRange.length == 0, UIApplication.shared.applicationState == .active else { return }
        if contents.contentOffset.y + contents.bounds.height >= contents.contentSize.height - 36 { refreshNow() }
    }

    @objc private func refreshNow() {
        summary.text = DGSwiftDiagnosticsEnabled()
            ? "记录中 · 显示最近日志 · 导出可查看完整记录"
            : "记录已关闭 · 仍可查看和导出已保存日志"
        guard !reading else { return }
        reading = true
        DGSwiftReadRecentDiagnosticLog { [weak self] tail in
            guard let self else { return }
            reading = false
            if lastText != tail {
                lastText = tail
                contents.text = tail.isEmpty ? "暂无日志。可在更多设置启用日志。" : tail
            }
            let length = tail.utf16.count
            if length > 0, !contents.isDragging, contents.selectedRange.length == 0 {
                contents.scrollRangeToVisible(NSRange(location: length - 1, length: 1))
            }
        }
    }

    @objc private func exportLog() { DGSwiftExportDiagnosticLog(self) }

    @objc private func close() {
        dismiss(animated: true) {
            NotificationCenter.default.post(name: NSNotification.Name("DGResumePlayback"), object: nil)
        }
    }
}
