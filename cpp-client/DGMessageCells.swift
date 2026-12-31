import UIKit

@objc(DGConversationCell)
public final class DGConversationCell: UITableViewCell {
    private let avatar = DGSwiftMakePreviewImage(0, nil)
    private let name = UILabel()
    private let preview = UILabel()
    private let time = UILabel()
    private let badge = UIView()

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
        avatar.layer.cornerRadius = 25
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        name.font = .systemFont(ofSize: 16, weight: .semibold)
        name.textColor = .label
        preview.font = .systemFont(ofSize: 13)
        preview.textColor = .secondaryLabel
        time.font = .systemFont(ofSize: 11)
        time.textColor = .tertiaryLabel
        time.textAlignment = .right
        badge.backgroundColor = .systemRed
        badge.layer.cornerRadius = 4.5
        for item in [avatar, name, preview, time, badge] as [UIView] { contentView.addSubview(item) }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        avatar.frame = CGRect(x: 18, y: 16, width: 50, height: 50)
        name.frame = CGRect(x: 82, y: 15, width: max(0, width - 170), height: 24)
        preview.frame = CGRect(x: 82, y: 45, width: max(0, width - 130), height: 22)
        time.frame = CGRect(x: width - 92, y: 16, width: 74, height: 20)
        badge.frame = CGRect(x: 17, y: 14, width: 9, height: 9)
    }

    @objc public func record(_ record: [AnyHashable: Any]) {
        DGSwiftSetPreviewImage(avatar, DGSwiftValueText(record["avatar"]))
        name.text = DGSwiftValueText(record["name"])
        preview.text = DGSwiftValueText(record["preview"])
        time.text = DGSwiftValueText(record["time"])
        let unread = DGSwiftInboxConversationUnread(record)
        badge.isHidden = !unread || !DGSwiftInboxBadgesEnabled()
        accessibilityValue = unread ? "有未读私信" : nil
        setNeedsLayout()
    }
}

@objc(DGChatBubble)
public final class DGChatBubble: UITableViewCell {
    private let bubble = UIView()
    private let message = UILabel()
    private let attachment = DGSwiftMakePreviewImage(0, nil)
    private var left: NSLayoutConstraint!
    private var right: NSLayoutConstraint!
    private var imageHeight: NSLayoutConstraint!
    private var showingInlineImage = false

    public override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setUp()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        selectionStyle = .none
        backgroundColor = .clear
        bubble.layer.cornerRadius = 18
        message.font = .systemFont(ofSize: 16)
        message.numberOfLines = 0
        attachment.contentMode = .scaleAspectFit
        attachment.clipsToBounds = true
        attachment.layer.cornerRadius = 12
        let stack = UIStackView(arrangedSubviews: [message, attachment])
        stack.axis = .vertical
        stack.spacing = 8
        bubble.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubble)
        bubble.addSubview(stack)
        left = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16)
        right = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
        imageHeight = attachment.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.78),
            stack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -13),
            stack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -10),
            imageHeight
        ])
    }

    @objc public func record(_ record: [AnyHashable: Any]) {
        let mine = (record["mine"] as? NSNumber)?.boolValue ?? false
        left.isActive = !mine
        right.isActive = mine
        if mine {
            DGSwiftUnstyleSurface(bubble)
            bubble.backgroundColor = UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.08, green: 0.36, blue: 0.38, alpha: 1)
                    : UIColor(red: 0.81, green: 0.95, blue: 0.93, alpha: 1)
            }
        } else {
            DGSwiftStyleSurface(bubble, true)
        }
        let text = DGSwiftValueText(record["text"])
        message.textColor = .label
        message.text = text
        message.isHidden = text.isEmpty
        let url = DGSwiftValueText(record["image"])
        attachment.isHidden = url.isEmpty
        imageHeight.constant = url.isEmpty ? 0 : 170
        if url.hasPrefix("data:image/") {
            DGSwiftSetPreviewImage(attachment, "")
            showingInlineImage = true
            attachment.image = url.split(separator: ",").last
                .flatMap { Data(base64Encoded: String($0)) }
                .flatMap { UIImage(data: $0) }
        } else {
            if showingInlineImage { attachment.image = nil }
            showingInlineImage = false
            DGSwiftSetPreviewImage(attachment, url)
        }
    }
}
