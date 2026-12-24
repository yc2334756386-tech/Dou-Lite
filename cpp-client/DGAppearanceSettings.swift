import UIKit

@objc(DGAppearanceSettings)
public final class DGAppearanceSettings: UIViewController, UIScrollViewDelegate {
    private struct Level {
        let key: String
        let title: String
        let defaultValue: Float
        let glass: Bool

        init(_ name: String, _ title: String, _ defaultValue: Float, glass: Bool = false) {
            self.key = "douglass.appearance." + name
            self.title = title
            self.defaultValue = defaultValue
            self.glass = glass
        }
    }

    private let levels = [
        Level("light", "浅色亮度", 1), Level("dark", "深色亮度", 0),
        Level("glass", "玻璃色调", 0.38, glass: true), Level("selection", "选中背景亮度", 0.50)
    ]
    private let tabsKeys = ["works", "likes", "collections"]
    private let modeKey = "douglass.appearance"
    private var profile: [AnyHashable: Any]
    private let bridge: DGBridge?
    private let scroll = UIScrollView()
    private let preview = UIView()
    private let previewScroll = UIScrollView()
    private let avatar = DGSwiftMakePreviewImage(0, UIImage(systemName: "person.crop.circle.fill"))
    private let name = UILabel()
    private let bio = UILabel()
    private var tiles: [UIImageView] = []
    private var previewWorks: [String: [[AnyHashable: Any]]] = [:]
    private var letters: [UILabel] = []
    private let letterFeedback = UISelectionFeedbackGenerator()
    private let easterImage = UIImageView()
    private let thanks = UILabel()
    private let donationOptions = UISegmentedControl(items: ["微信赞赏", "支付宝收款"])
    private let donationButton = UIButton(type: .custom)
    private let donationImage = UIImageView()
    private let tabsGlass = DGSwiftMakeGlass(19)
    private let tabs = UISegmentedControl(items: ["作品", "喜欢", "收藏"])
    private let modes = UISegmentedControl(items: ["深色", "浅色", "自动"])
    private var captions: [UILabel] = []
    private var sliders: [UISlider] = []
    private let reset = UIButton(type: .system)
    private var gridEnd: CGFloat = 0
    private var revealedLetters = 0

    private init(profile: [AnyHashable: Any], bridge: DGBridge?) {
        self.profile = profile
        self.bridge = bridge
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) { return nil }

    @objc(makeWithProfile:bridge:)
    public static func make(profile: [AnyHashable: Any]?, bridge: DGBridge?) -> UIViewController {
        DGAppearanceSettings(profile: profile ?? [:], bridge: bridge)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "外观调节"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: self, action: #selector(close)
        )
        DGSwiftStyleSurface(view, false)
        view.addSubview(scroll)
        configurePreview()
        configureControls()
        updateBrightnessControls()
        applyPreviewProfile()
        if !loggedIn {
            bridge?.request("profile", parameters: [:]) { [weak self] profile, error in
                guard error == nil, let self, let profile,
                      (profile["loggedIn"] as? NSNumber)?.boolValue == true else { return }
                self.profile = profile
                self.applyPreviewProfile()
            }
        }
    }

    private var loggedIn: Bool {
        (profile["loggedIn"] as? NSNumber)?.boolValue == true
    }

    private func text(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        return (value as? String) ?? String(describing: value)
    }

    private func configurePreview() {
        preview.layer.cornerRadius = 26
        preview.layer.cornerCurve = .continuous
        preview.clipsToBounds = true
        DGSwiftStyleSurface(preview, true)
        scroll.addSubview(preview)

        previewScroll.alwaysBounceVertical = true
        previewScroll.contentInsetAdjustmentBehavior = .never
        previewScroll.delegate = self
        preview.addSubview(previewScroll)
        scroll.panGestureRecognizer.require(toFail: previewScroll.panGestureRecognizer)

        avatar.contentMode = .scaleAspectFill
        avatar.clipsToBounds = true
        avatar.layer.cornerRadius = 25
        avatar.tintColor = .secondaryLabel
        DGSwiftSetPreviewImage(avatar, "")
        previewScroll.addSubview(avatar)

        name.font = .systemFont(ofSize: 21, weight: .bold)
        name.textColor = .label
        let nickname = text(profile["nickname"])
        name.text = nickname.isEmpty ? "个人主页" : nickname
        previewScroll.addSubview(name)

        bio.font = .systemFont(ofSize: 12)
        bio.textColor = .secondaryLabel
        let signature = text(profile["signature"])
        bio.text = signature.isEmpty ? "作品、喜欢和收藏" : signature
        previewScroll.addSubview(bio)

        for _ in 0..<9 {
            let image = DGSwiftMakePreviewImage(360, nil)
            image.contentMode = .scaleAspectFill
            image.clipsToBounds = true
            image.layer.cornerRadius = 8
            image.backgroundColor = .tertiarySystemFill
            previewScroll.addSubview(image)
            tiles.append(image)
        }

        for character in ["D", "o", "u", "!"] {
            let letter = UILabel()
            letter.font = .systemFont(ofSize: 35, weight: .heavy)
            letter.textColor = .label
            letter.text = character
            letter.textAlignment = .center
            letter.alpha = 0
            previewScroll.addSubview(letter)
            letters.append(letter)
        }

        easterImage.image = bundledImage("DouLitePreview")
        easterImage.contentMode = .scaleAspectFit
        easterImage.clipsToBounds = true
        easterImage.layer.cornerRadius = 16
        easterImage.alpha = 0
        previewScroll.addSubview(easterImage)

        thanks.font = .preferredFont(forTextStyle: .subheadline)
        thanks.adjustsFontForContentSizeCategory = true
        thanks.textColor = .label
        thanks.textAlignment = .center
        thanks.numberOfLines = 0
        thanks.text = "感谢使用 Dou Lite，本项目永久开源，感谢支持！"
        previewScroll.addSubview(thanks)

        donationOptions.selectedSegmentIndex = 0
        donationOptions.accessibilityIdentifier = "appearance.donation.method"
        donationOptions.addTarget(self, action: #selector(donationMethodChanged), for: .valueChanged)
        previewScroll.addSubview(donationOptions)

        donationButton.accessibilityIdentifier = "appearance.donation.code"
        donationButton.accessibilityHint = "放大收款码"
        donationButton.addTarget(self, action: #selector(showDonationImage), for: .touchUpInside)
        previewScroll.addSubview(donationButton)
        donationImage.contentMode = .scaleAspectFit
        donationImage.isUserInteractionEnabled = false
        donationImage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        donationButton.addSubview(donationImage)

        preview.addSubview(tabsGlass)
        tabs.selectedSegmentIndex = 0
        tabs.addTarget(self, action: #selector(previewTabChanged), for: .valueChanged)
        tabsGlass.contentView.addSubview(tabs)
    }

    private func configureControls() {
        modes.selectedSegmentIndex = min(2, max(0, UserDefaults.standard.integer(forKey: modeKey)))
        modes.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        scroll.addSubview(modes)

        for level in levels {
            let caption = UILabel()
            caption.font = .systemFont(ofSize: 15, weight: .semibold)
            caption.textColor = .label
            caption.text = level.title
            scroll.addSubview(caption)
            captions.append(caption)

            let slider = UISlider()
            slider.isContinuous = true
            slider.minimumValue = 0
            slider.maximumValue = 1
            slider.value = Float(DGSwiftAppearanceLevel(level.key, CGFloat(level.defaultValue)))
            slider.accessibilityIdentifier = level.key
            slider.accessibilityLabel = level.title
            slider.minimumValueImage = UIImage(systemName: level.glass ? "square.on.square" : "sun.min")
            slider.maximumValueImage = UIImage(systemName: level.glass ? "square.fill.on.square.fill" : "sun.max")
            DGSwiftStyleSurface(slider, true)
            slider.layer.cornerRadius = 18
            slider.addTarget(self, action: #selector(levelChanged(_:)), for: .valueChanged)
            scroll.addSubview(slider)
            sliders.append(slider)
        }

        reset.setTitle("重置默认", for: .normal)
        reset.addTarget(self, action: #selector(resetDefaults), for: .touchUpInside)
        DGSwiftStyleSurface(reset, true)
        reset.layer.cornerRadius = 18
        scroll.addSubview(reset)
    }

    private func applyPreviewProfile() {
        if loggedIn {
            DGSwiftSetPreviewImage(avatar, text(profile["avatar"]))
            name.text = text(profile["nickname"])
            bio.text = text(profile["signature"])
        }
        loadPreviewWorks()
    }

    private var previewKey: String { tabsKeys[max(0, tabs.selectedSegmentIndex)] }

    private func showPreviewWorks(_ records: [[AnyHashable: Any]]) {
        for (index, image) in tiles.enumerated() {
            let cover = index < records.count ? text(records[index]["cover"]) : ""
            DGSwiftSetPreviewImage(image, cover)
        }
    }

    @objc private func previewTabChanged() {
        previewScroll.setContentOffset(.zero, animated: false)
        loadPreviewWorks()
    }

    private func loadPreviewWorks() {
        let key = previewKey
        showPreviewWorks(previewWorks[key] ?? [])
        guard previewWorks[key] == nil, loggedIn, let bridge else { return }
        previewWorks[key] = []
        bridge.request(key, parameters: ["sec": text(profile["sec"]), "count": 9, "_backgroundSearch": true]) {
            [weak self] result, error in
            guard let self else { return }
            guard error == nil else {
                self.previewWorks.removeValue(forKey: key)
                return
            }
            let records = Array(((result?["items"] as? [[AnyHashable: Any]]) ?? []).prefix(9))
            self.previewWorks[key] = records
            if key == self.previewKey { self.showPreviewWorks(records) }
        }
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === previewScroll, gridEnd > 0 else { return }
        let reveal = max(0, scrollView.bounds.maxY - gridEnd - 54)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        var shown = 0
        for (index, letter) in letters.enumerated() {
            let progress = min(1, max(0, (reveal - CGFloat(index) * 19) / 19))
            letter.alpha = progress
            letter.transform = reduceMotion ? .identity : CGAffineTransform(translationX: 0, y: 12 * (1 - progress))
            if progress >= 0.65 { shown += 1 }
        }
        if shown > revealedLetters && (scrollView.isDragging || scrollView.isDecelerating) {
            for _ in revealedLetters..<shown { letterFeedback.selectionChanged() }
            letterFeedback.prepare()
        }
        revealedLetters = shown
        easterImage.alpha = min(1, max(0, (reveal - 76) / 95))
        if donationImage.image == nil && scrollView.bounds.intersects(donationButton.frame) {
            donationMethodChanged()
        }
    }

    private func bundledImage(_ name: String) -> UIImage? {
        Bundle.main.path(forResource: name, ofType: "png").flatMap { UIImage(contentsOfFile: $0) }
    }

    private var donationTitle: String {
        donationOptions.titleForSegment(at: donationOptions.selectedSegmentIndex) ?? ""
    }

    @objc private func donationMethodChanged() {
        donationImage.image = bundledImage(donationOptions.selectedSegmentIndex == 0 ? "DonationWeChat" : "DonationAlipay")
        donationButton.accessibilityLabel = donationTitle + "二维码"
    }

    @objc private func showDonationImage() {
        guard let image = donationImage.image else { return }
        let page = UIViewController()
        page.title = donationTitle
        page.view.backgroundColor = .systemBackground
        page.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: self, action: #selector(closeDonationImage)
        )
        let art = UIImageView(image: image)
        art.contentMode = .scaleAspectFit
        art.isAccessibilityElement = true
        art.accessibilityLabel = donationTitle + "二维码"
        art.translatesAutoresizingMaskIntoConstraints = false
        page.view.addSubview(art)
        let safe = page.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            art.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            art.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            art.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            art.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8)
        ])
        let navigation = UINavigationController(rootViewController: page)
        navigation.modalPresentationStyle = .fullScreen
        present(navigation, animated: true)
    }

    @objc private func closeDonationImage() {
        presentedViewController?.dismiss(animated: true)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = view.bounds
        let width = min(470, view.bounds.width - 36)
        let left = (view.bounds.width - width) * 0.5
        let insets = scroll.adjustedContentInset
        let availableHeight = scroll.bounds.height - insets.top - insets.bottom
        let previewHeight = min(min(510, max(335, width * 1.28)), max(250, availableHeight - 84))
        preview.frame = CGRect(x: left, y: 28, width: width, height: previewHeight)
        previewScroll.frame = preview.bounds
        avatar.frame = CGRect(x: 16, y: 16, width: 50, height: 50)
        name.frame = CGRect(x: 78, y: 17, width: width - 96, height: 26)
        bio.frame = CGRect(x: 78, y: 44, width: width - 96, height: 18)

        let tileWidth = (width - 44) / 3
        for (index, tile) in tiles.enumerated() {
            tile.frame = CGRect(x: 16 + CGFloat(index % 3) * (tileWidth + 6),
                                y: 87 + CGFloat(index / 3) * 141, width: tileWidth, height: 135)
        }
        gridEnd = 87 + CGFloat((tiles.count + 2) / 3) * 141
        for (index, letter) in letters.enumerated() {
            letter.frame = CGRect(x: width * 0.5 - 72 + CGFloat(index) * 36,
                                  y: gridEnd + 9, width: 36, height: 48)
        }

        let imageSize = min(width - 32, 230)
        easterImage.frame = CGRect(x: (width - imageSize) * 0.5, y: gridEnd + 73,
                                   width: imageSize, height: imageSize)
        let textWidth = width - 32
        let textHeight = ceil(thanks.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude)).height)
        thanks.frame = CGRect(x: 16, y: easterImage.frame.maxY + 12, width: textWidth, height: textHeight)
        let optionWidth = min(textWidth, 300)
        donationOptions.frame = CGRect(x: (width - optionWidth) * 0.5, y: thanks.frame.maxY + 12,
                                       width: optionWidth, height: 34)
        let codeSize = min(min(textWidth, 336), previewHeight - 76 - 34 - 12 - 10)
        donationButton.frame = CGRect(x: (width - codeSize) * 0.5, y: donationOptions.frame.maxY + 12,
                                      width: codeSize, height: codeSize)
        donationImage.frame = donationButton.bounds
        previewScroll.contentSize = CGSize(width: width, height: donationButton.frame.maxY + 76)
        tabsGlass.frame = CGRect(x: 16, y: previewHeight - 63, width: width - 32, height: 42)
        tabs.frame = tabsGlass.bounds.insetBy(dx: 5, dy: 5)
        scrollViewDidScroll(previewScroll)

        modes.frame = CGRect(x: left, y: preview.frame.maxY + 20, width: width, height: 34)
        var y = modes.frame.maxY + 21
        for (index, slider) in sliders.enumerated() where !slider.isHidden {
            captions[index].frame = CGRect(x: left + 2, y: y, width: width - 4, height: 21)
            slider.frame = CGRect(x: left, y: y + 26, width: width, height: 39)
            y += 79
        }
        reset.frame = CGRect(x: left, y: y + 3, width: width, height: 44)
        scroll.contentSize = CGSize(width: view.bounds.width, height: reset.frame.maxY + 24)
    }

    private func updateBrightnessControls() {
        let mode = modes.selectedSegmentIndex
        let dark = mode == 0 || (mode == 2 && traitCollection.userInterfaceStyle == .dark)
        sliders[0].isHidden = dark
        captions[0].isHidden = dark
        sliders[1].isHidden = !dark
        captions[1].isHidden = !dark
        view.setNeedsLayout()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if !sliders.isEmpty && traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            updateBrightnessControls()
        }
    }

    @objc private func modeChanged() {
        UserDefaults.standard.set(modes.selectedSegmentIndex, forKey: modeKey)
        updateBrightnessControls()
        DGSwiftApplyAppearance()
    }

    @objc private func levelChanged(_ slider: UISlider) {
        guard !slider.isHidden, let key = slider.accessibilityIdentifier else { return }
        UserDefaults.standard.set(Double(slider.value), forKey: key)
        DGSwiftApplyAppearance()
    }

    @objc private func resetDefaults() {
        for (level, slider) in zip(levels, sliders) {
            UserDefaults.standard.removeObject(forKey: level.key)
            slider.setValue(level.defaultValue, animated: true)
        }
        DGSwiftApplyAppearance()
    }

    @objc private func close() {
        dismiss(animated: true)
    }
}
