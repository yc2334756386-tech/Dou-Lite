import UIKit

@objc(DGReplyFooterCell)
public final class DGReplyFooterCell: UITableViewCell {
    @objc public var loadAction: (() -> Void)?
    @objc public var collapseAction: (() -> Void)?
    private let load = UIButton(type: .system)
    private let collapse = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    public override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setUp()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        backgroundColor = .clear
        selectionStyle = .none
        load.contentHorizontalAlignment = .left
        load.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        load.tintColor = DGSwiftReplyLinkColor()
        load.addTarget(self, action: #selector(loadMore), for: .touchUpInside)
        spinner.hidesWhenStopped = true
        spinner.isUserInteractionEnabled = false
        spinner.frame = CGRect(x: 0, y: 2, width: 26, height: 26)
        load.addSubview(spinner)
        collapse.setTitle("收起 ︿", for: .normal)
        collapse.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        collapse.tintColor = .secondaryLabel
        collapse.addTarget(self, action: #selector(collapseReplies), for: .touchUpInside)
        for button in [load, collapse] {
            button.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(button)
        }
        NSLayoutConstraint.activate([
            load.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 105),
            load.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            load.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11),
            load.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
            load.trailingAnchor.constraint(lessThanOrEqualTo: collapse.leadingAnchor, constant: -8),
            collapse.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            collapse.centerYAnchor.constraint(equalTo: load.centerYAnchor),
            collapse.widthAnchor.constraint(equalToConstant: 56)
        ])
    }

    @objc(loading:more:error:count:)
    public func display(loading: Bool, more: Bool, error: Bool, count: UInt) {
        let title: String
        if loading {
            spinner.startAnimating()
            title = ""
        } else {
            spinner.stopAnimating()
            if error { title = "加载失败，轻点重试" }
            else if more { title = "继续展开回复 ﹀" }
            else { title = count > 0 ? "已显示全部回复" : "暂无可显示的回复" }
        }
        load.setTitle(title, for: .normal)
        load.isEnabled = !loading && (more || error)
    }

    public override func prepareForReuse() {
        super.prepareForReuse()
        DGSwiftClearReplyDrop(self)
        loadAction = nil
        collapseAction = nil
    }

    @objc private func loadMore() { loadAction?() }
    @objc private func collapseReplies() { collapseAction?() }
}

@objc(DGCommentEmojiCell)
public final class DGCommentEmojiCell: UICollectionViewCell {
    private let fallback = UILabel()
    private lazy var icon = DGSwiftMakeImage(96, nil) { [weak self] _ in
        self?.fallback.isHidden = true
    }

    @objc public var emojiImage: UIImage? { icon.image }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        fallback.font = .systemFont(ofSize: 9, weight: .medium)
        fallback.textColor = .secondaryLabel
        fallback.textAlignment = .center
        fallback.adjustsFontSizeToFitWidth = true
        icon.contentMode = .scaleAspectFit
        icon.isUserInteractionEnabled = false
        contentView.addSubview(fallback)
        contentView.addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        fallback.frame = contentView.bounds.insetBy(dx: 2, dy: 0)
        icon.bounds = CGRect(x: 0, y: 0, width: 27, height: 27)
        icon.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
    }

    public override func prepareForReuse() {
        super.prepareForReuse()
        DGSwiftSetPreviewImage(icon, "")
    }

    @objc public func displayEmoji(_ item: [String: Any]) {
        fallback.text = DGSwiftValueText(item["name"])
        accessibilityLabel = fallback.text
        DGSwiftSetPreviewImage(icon, DGSwiftValueText(item["url"]))
        fallback.isHidden = icon.image != nil
    }
}

@objc(DGCommentEmojiAttachment)
public final class DGCommentEmojiAttachment: NSTextAttachment {
    @objc public var code: String?
}
