import Flutter
import UIKit

/// The platform view's root. Reports window changes (to attach the tab bar
/// controller to the Flutter view controller) and layout passes (to report
/// the height the controller's bar needs).
private final class ProminentTabBarContainerView: UIView {
    var onWindowChanged: (() -> Void)?
    var onLayout: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChanged?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// The native tab bar with a detached prominent action at its trailing end
/// (iOS 27+): Apple Music's round button beside the tab capsule.
///
/// iOS 27 only offers that treatment on `UITabBarController`
/// (`prominentTabIdentifier`), not on a plain `UITabBar`, so this view hosts
/// a whole controller. Its tabs are `UITab`s whose view controllers are
/// empty and transparent: Flutter still draws every page, the controller only
/// draws its bar. The action is one more `UITab`, made prominent, whose
/// selection is always refused (`shouldSelectTab`): tapping it sends
/// `prominentActionPressed` to Dart instead.
///
/// The Dart side ([IOS26NativeTabBar]) sends the same messages as to the
/// plain bar (`iOS26TabBarPlatformView`), plus `setProminentAction`; this
/// view sends `valueChanged`, `prominentActionPressed` and
/// `intrinsicHeightChanged`.
@available(iOS 27.0, *)
final class iOS27ProminentTabBarPlatformView: NSObject, FlutterPlatformView, UITabBarControllerDelegate {
    static let actionIdentifier = "adaptive_platform_ui.prominent_action"

    private let channel: FlutterMethodChannel
    private let container: ProminentTabBarContainerView
    private let controller: UITabBarController

    private var labels: [String] = []
    private var symbols: [String] = []
    private var selectedSymbols: [String] = []
    private var assetIcons: [String] = []
    private var selectedAssetIcons: [String] = []
    private var fileIcons: [String] = []
    private var selectedFileIcons: [String] = []
    private var networkIcons: [String] = []
    private var selectedNetworkIcons: [String] = []
    private var badgeCounts: [Int?] = []
    private var badgeTexts: [String?] = []
    private var badgeColors: [Int?] = []
    private var badgeTextColors: [Int?] = []
    private var unselectedTint: UIColor?
    private var selectedIndex: Int = 0
    private var action: [String: Any] = [:]

    /// The normal tabs, in Dart's order (the action tab is not among them).
    private var tabs: [UITab] = []
    private var actionTab: UITab?
    private var applyingSelection = false
    private var lastReportedHeight: CGFloat = 0
    private let imageCache = NSCache<NSString, UIImage>()

    init(frame: CGRect, viewId: Int64, args: [String: Any], messenger: FlutterBinaryMessenger) {
        self.channel = FlutterMethodChannel(
            name: "adaptive_platform_ui/ios26_tab_bar_\(viewId)",
            binaryMessenger: messenger
        )
        self.container = ProminentTabBarContainerView(frame: frame)
        self.controller = UITabBarController()
        super.init()

        readItems(args)
        action = (args["prominentAction"] as? [String: Any]) ?? [:]
        selectedIndex = (args["selectedIndex"] as? NSNumber)?.intValue ?? 0
        let isDark = (args["isDark"] as? NSNumber)?.boolValue ?? false
        let isRtl = (args["isRtl"] as? NSNumber)?.boolValue ?? false

        container.backgroundColor = .clear
        container.clipsToBounds = false

        controller.delegate = self
        controller.mode = .tabBar
        // Flutter scales and fades the whole view on scroll
        // (_MinimizableTabBar); the controller has no scroll view to watch.
        controller.tabBarMinimizeBehavior = .never
        controller.view.backgroundColor = .clear
        controller.view.frame = container.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let bar = controller.tabBar
        bar.isTranslucent = true
        bar.backgroundImage = UIImage()
        bar.shadowImage = UIImage()
        bar.backgroundColor = .clear
        if let n = args["tint"] as? NSNumber { bar.tintColor = Self.colorFromARGB(n.intValue) }
        if let n = args["unselectedItemTint"] as? NSNumber {
            let c = Self.colorFromARGB(n.intValue)
            unselectedTint = c
            bar.unselectedItemTintColor = c
        }
        if let n = args["backgroundColor"] as? NSNumber { bar.barTintColor = Self.colorFromARGB(n.intValue) }

        applyBrightness(isDark)
        applyDirectionality(isRtl)

        rebuildTabs()
        container.addSubview(controller.view)

        container.onWindowChanged = { [weak self] in self?.attachToParentIfNeeded() }
        container.onLayout = { [weak self] in self?.afterLayout() }

        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(nil); return }
            self.handleMethodCall(call, result: result)
        }
    }

    func view() -> UIView { container }

    // MARK: - Containment and size

    /// Makes the controller a child of the Flutter view controller while the
    /// view is in a window, so it gets appearance and trait callbacks the
    /// way UIKit expects.
    private func attachToParentIfNeeded() {
        if container.window == nil {
            if controller.parent != nil {
                controller.willMove(toParent: nil)
                controller.removeFromParent()
            }
            return
        }
        guard controller.parent == nil, let parent = Self.owningViewController(of: container) else { return }
        parent.addChild(controller)
        controller.didMove(toParent: parent)
        container.setNeedsLayout()
    }

    private static func owningViewController(of view: UIView) -> UIViewController? {
        var responder: UIResponder? = view.next
        while let r = responder {
            if let vc = r as? UIViewController { return vc }
            responder = r.next
        }
        return nil
    }

    /// The height from the bar's top to the container's bottom: what the
    /// platform view must be for the whole bar (and its detached button) to
    /// sit inside it.
    private func neededHeight() -> CGFloat {
        controller.view.layoutIfNeeded()
        let bar = controller.tabBar
        if container.window != nil, container.bounds.height > 0, bar.frame.height > 0 {
            return max(0, container.bounds.height - bar.frame.minY)
        }
        return bar.sizeThatFits(CGSize(width: max(container.bounds.width, 1), height: CGFloat.greatestFiniteMagnitude)).height
    }

    private func afterLayout() {
        guard container.window != nil else { return }
        applyBadgeStyles()
        let h = neededHeight()
        guard h > 0, abs(h - lastReportedHeight) > 0.5 else { return }
        lastReportedHeight = h
        channel.invokeMethod("intrinsicHeightChanged", arguments: ["height": Double(h)])
    }

    // MARK: - Tabs

    private func readItems(_ args: [String: Any]) {
        labels = (args["labels"] as? [String]) ?? []
        symbols = (args["sfSymbols"] as? [String]) ?? []
        selectedSymbols = (args["selectedSfSymbols"] as? [String]) ?? []
        assetIcons = (args["assetIcons"] as? [String]) ?? []
        selectedAssetIcons = (args["selectedAssetIcons"] as? [String]) ?? []
        fileIcons = (args["fileIcons"] as? [String]) ?? []
        selectedFileIcons = (args["selectedFileIcons"] as? [String]) ?? []
        networkIcons = (args["networkIcons"] as? [String]) ?? []
        selectedNetworkIcons = (args["selectedNetworkIcons"] as? [String]) ?? []
        readBadges(args)
    }

    private func readBadges(_ args: [String: Any]) {
        badgeCounts = (args["badgeCounts"] as? [Any?])?.map { ($0 as? NSNumber)?.intValue } ?? []
        badgeTexts = (args["badgeTexts"] as? [Any?])?.map { $0 as? String } ?? []
        badgeColors = (args["badgeColors"] as? [Any?])?.map { ($0 as? NSNumber)?.intValue } ?? []
        badgeTextColors = (args["badgeTextColors"] as? [Any?])?.map { ($0 as? NSNumber)?.intValue } ?? []
    }

    private var itemCount: Int {
        max(max(labels.count, symbols.count), max(max(assetIcons.count, fileIcons.count), networkIcons.count))
    }

    private static func makeContentController(_ tab: UITab) -> UIViewController {
        // Flutter draws the page; the controller's content stays empty.
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        return vc
    }

    private func rebuildTabs() {
        var newTabs: [UITab] = []
        for i in 0..<itemCount {
            let tab = UITab(
                title: i < labels.count ? labels[i] : "",
                image: nil,
                identifier: "adaptive_platform_ui.tab.\(i)",
                viewControllerProvider: Self.makeContentController
            )
            configure(tab, index: i)
            newTabs.append(tab)
        }
        let actionTab = UITab(
            title: (action["label"] as? String) ?? "",
            image: nil,
            identifier: Self.actionIdentifier,
            viewControllerProvider: Self.makeContentController
        )
        configureAction(actionTab)
        tabs = newTabs
        self.actionTab = actionTab

        applyingSelection = true
        controller.setTabs(newTabs + [actionTab], animated: false)
        controller.prominentTabIdentifier = Self.actionIdentifier
        if selectedIndex >= 0, selectedIndex < newTabs.count {
            controller.selectedTab = newTabs[selectedIndex]
        }
        applyingSelection = false
        applyBadgeStyles()
        container.setNeedsLayout()
    }

    /// Updates the tabs in place when their number is unchanged (no
    /// rebuild, so no flicker); rebuilds them otherwise.
    private func refreshTabs() {
        guard tabs.count == itemCount else {
            rebuildTabs()
            return
        }
        for (i, tab) in tabs.enumerated() {
            tab.title = i < labels.count ? labels[i] : ""
            configure(tab, index: i)
        }
        applySelection()
        applyBadgeStyles()
    }

    private func applySelection() {
        guard selectedIndex >= 0, selectedIndex < tabs.count else { return }
        let target = tabs[selectedIndex]
        guard controller.selectedTab !== target else { return }
        applyingSelection = true
        controller.selectedTab = target
        applyingSelection = false
    }

    private func configure(_ tab: UITab, index i: Int) {
        tab.badgeValue = Self.badgeValue(count: Self.at(badgeCounts, i), text: Self.at(badgeTexts, i))
        if configureRuntimeImages(for: tab, index: i) { return }

        var image: UIImage?
        var selectedImage: UIImage?
        if i < assetIcons.count, !assetIcons[i].isEmpty {
            let raw = Self.flutterAssetImage(assetIcons[i]).map { Self.resize($0) }
            var selRaw = raw
            if i < selectedAssetIcons.count, !selectedAssetIcons[i].isEmpty,
               let sel = Self.flutterAssetImage(selectedAssetIcons[i]) {
                selRaw = Self.resize(sel)
            }
            image = unselectedVariant(raw)
            selectedImage = selRaw?.withRenderingMode(.alwaysTemplate)
        } else if i < symbols.count, !symbols[i].isEmpty {
            let selSymbol = (i < selectedSymbols.count && !selectedSymbols[i].isEmpty) ? selectedSymbols[i] : symbols[i]
            image = unselectedVariant(UIImage(systemName: symbols[i]) ?? UIImage(named: symbols[i]))
            selectedImage = (UIImage(systemName: selSymbol) ?? UIImage(named: selSymbol))?.withRenderingMode(.alwaysTemplate)
        }
        tab.image = image
        tab.selectedImage = selectedImage
    }

    /// Same rule as the plain bar: an explicit unselected tint is baked in,
    /// otherwise the image stays a template for the system to colour.
    private func unselectedVariant(_ image: UIImage?) -> UIImage? {
        if let tint = unselectedTint {
            return image?.withTintColor(tint, renderingMode: .alwaysOriginal)
        }
        return image?.withRenderingMode(.alwaysTemplate)
    }

    // MARK: - Badges

    private static func at<T>(_ arr: [T?], _ i: Int) -> T? { i < arr.count ? arr[i] : nil }

    private static func badgeValue(count: Int?, text: String?) -> String? {
        if let text = text, !text.isEmpty { return text }
        if let count = count, count > 0 { return count > 99 ? "99+" : String(count) }
        return nil
    }

    /// UITab has a badge value but no badge colours. The bar's items are
    /// generated from the tabs, so their colours (the clear badge and
    /// coloured glyph of the dot) are set on those items after each layout.
    private func applyBadgeStyles() {
        guard let items = controller.tabBar.items else { return }
        for (i, item) in items.enumerated() where i < tabs.count {
            let colorARGB = Self.at(badgeColors, i)
            let textARGB = Self.at(badgeTextColors, i)
            let color = colorARGB.map { Self.colorFromARGB($0) }
            if item.badgeColor != color { item.badgeColor = color }
            if let argb = textARGB {
                let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: Self.colorFromARGB(argb)]
                item.setBadgeTextAttributes(attrs, for: .normal)
                item.setBadgeTextAttributes(attrs, for: .selected)
            } else {
                item.setBadgeTextAttributes(nil, for: .normal)
                item.setBadgeTextAttributes(nil, for: .selected)
            }
        }
    }

    // MARK: - Prominent action

    private func configureAction(_ tab: UITab) {
        tab.title = (action["label"] as? String) ?? ""
        let icon = (action["icon"] as? String) ?? ""
        let disc = (action["style"] as? String) == "disc"
        let color = (action["color"] as? NSNumber).map { Self.colorFromARGB($0.intValue) }
        let image = disc ? Self.discImage(icon: icon, fill: color ?? .black) : Self.glyphImage(icon: icon)
        tab.image = image
        tab.selectedImage = image
        tab.preferredPlacement = .pinned
        if !disc, let color = color {
            // No public per-tab tint exists in the iOS 27.2 SDK; the
            // prominent glass follows the bar's tint.
            controller.tabBar.tintColor = color
        }
    }

    /// A glyph for the tinted glass: the icon's light parts as a template.
    private static func glyphImage(icon: String) -> UIImage? {
        if let mark = markMask(icon: icon) {
            return fit(mark, width: 26, height: 26).withRenderingMode(.alwaysTemplate)
        }
        return UIImage(systemName: icon)?.withRenderingMode(.alwaysTemplate)
    }

    /// A disc filled with [fill] and the icon's light parts in white on it,
    /// drawn as is (`.alwaysOriginal`).
    private static func discImage(icon: String, fill: UIColor) -> UIImage? {
        let diameter: CGFloat = 32
        let size = CGSize(width: diameter, height: diameter)
        let mark = markMask(icon: icon)
            ?? UIImage(systemName: icon)?.withTintColor(.white, renderingMode: .alwaysOriginal)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            fill.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            guard let mark = mark else { return }
            let glyph = fit(mark, width: diameter * 0.72, height: diameter * 0.72)
            glyph.draw(at: CGPoint(
                x: (diameter - glyph.size.width) / 2,
                y: (diameter - glyph.size.height) / 2
            ))
        }
        return image.withRenderingMode(.alwaysOriginal)
    }

    /// A Flutter asset turned into a white mark on a clear background: the
    /// luminance becomes the alpha (a light logo on a dark square loses its
    /// square), cropped to what is left. Nil for an SF Symbol name.
    private static func markMask(icon: String) -> UIImage? {
        guard icon.contains("/"), let source = flutterAssetImage(icon)?.cgImage else { return nil }
        let w = source.width
        let h = source.height
        guard w > 0, h > 0 else { return nil }
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        // The context owns its pixels, so they outlive this scope's pointers.
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: space, bitmapInfo: info),
              let data = ctx.data else { return nil }
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytesPerRow = ctx.bytesPerRow
        let pixels = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * h)

        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                let o = y * bytesPerRow + x * 4
                // Premultiplied: luminance already carries the source alpha.
                let lum = (Int(pixels[o]) * 54 + Int(pixels[o + 1]) * 183 + Int(pixels[o + 2]) * 19) >> 8
                let a = UInt8(min(255, lum))
                pixels[o] = a
                pixels[o + 1] = a
                pixels[o + 2] = a
                pixels[o + 3] = a
                if a > 24 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        // Bitmap rows run top-down in memory, as CGImage cropping expects.
        guard maxX >= minX, maxY >= minY,
              let out = ctx.makeImage(),
              let cropped = out.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return nil }
        return UIImage(cgImage: cropped)
    }

    /// [image] scaled to fit inside width × height points, aspect kept.
    private static func fit(_ image: UIImage, width: CGFloat, height: CGFloat) -> UIImage {
        let ratio = min(width / image.size.width, height / image.size.height)
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func flutterAssetImage(_ asset: String) -> UIImage? {
        let key = FlutterDartProject.lookupKey(forAsset: asset)
        if let path = Bundle.main.path(forResource: key, ofType: nil), let image = UIImage(contentsOfFile: path) {
            return image
        }
        return UIImage(named: key)
    }

    // MARK: - Selection

    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        if tab.identifier == Self.actionIdentifier {
            channel.invokeMethod("prominentActionPressed", arguments: nil)
            return false
        }
        // A tap on the current tab: the plain bar reports it too (Dart uses
        // it to scroll the page to the top).
        if tab === tabBarController.selectedTab, let idx = tabs.firstIndex(where: { $0 === tab }) {
            channel.invokeMethod("valueChanged", arguments: ["index": idx])
            return false
        }
        return true
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
        if selectedTab.identifier == Self.actionIdentifier {
            // Only if the system selected it without asking: put the tab
            // back and run the action.
            applyingSelection = true
            if let previousTab = previousTab { tabBarController.selectedTab = previousTab } else { applySelection() }
            applyingSelection = false
            channel.invokeMethod("prominentActionPressed", arguments: nil)
            return
        }
        guard !applyingSelection, let idx = tabs.firstIndex(where: { $0 === selectedTab }) else { return }
        selectedIndex = idx
        channel.invokeMethod("valueChanged", arguments: ["index": idx])
    }

    // MARK: - Traits

    private func applyBrightness(_ isDark: Bool) {
        let style: UIUserInterfaceStyle = isDark ? .dark : .light
        container.overrideUserInterfaceStyle = style
        controller.overrideUserInterfaceStyle = style
    }

    private func applyDirectionality(_ isRtl: Bool) {
        let attribute: UISemanticContentAttribute = isRtl ? .forceRightToLeft : .forceLeftToRight
        let direction: UITraitEnvironmentLayoutDirection = isRtl ? .rightToLeft : .leftToRight
        container.semanticContentAttribute = attribute
        controller.view.semanticContentAttribute = attribute
        controller.tabBar.semanticContentAttribute = attribute
        controller.traitOverrides.layoutDirection = direction
        controller.tabBar.traitOverrides.layoutDirection = direction
    }

    // MARK: - Channel

    private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "getIntrinsicSize":
            result(["width": Double(container.bounds.width), "height": Double(neededHeight())])

        case "setItems":
            guard let args = args else {
                result(FlutterError(code: "bad_args", message: "Missing items", details: nil))
                return
            }
            readItems(args)
            selectedIndex = (args["selectedIndex"] as? NSNumber)?.intValue ?? selectedIndex
            refreshTabs()
            result(nil)

        case "setSelectedIndex":
            guard let idx = (args?["index"] as? NSNumber)?.intValue else {
                result(FlutterError(code: "bad_args", message: "Invalid index", details: nil))
                return
            }
            selectedIndex = idx
            applySelection()
            result(nil)

        case "setStyle":
            if let n = args?["tint"] as? NSNumber {
                controller.tabBar.tintColor = Self.colorFromARGB(n.intValue)
            }
            if let n = args?["unselectedItemTint"] as? NSNumber {
                let c = Self.colorFromARGB(n.intValue)
                unselectedTint = c
                controller.tabBar.unselectedItemTintColor = c
                refreshTabs()
            }
            if let n = args?["backgroundColor"] as? NSNumber {
                controller.tabBar.barTintColor = Self.colorFromARGB(n.intValue)
            }
            // The glass look follows the bar's tint; keep the action's.
            if let tab = actionTab { configureAction(tab) }
            result(nil)

        case "setBrightness":
            applyBrightness((args?["isDark"] as? NSNumber)?.boolValue ?? false)
            result(nil)

        case "setDirectionality":
            applyDirectionality((args?["isRtl"] as? NSNumber)?.boolValue ?? false)
            result(nil)

        case "setMinimizeBehavior":
            // Flutter minimises the whole view; nothing to do natively.
            result(nil)

        case "setHidden":
            container.isHidden = (args?["hidden"] as? NSNumber)?.boolValue ?? false
            result(nil)

        case "setBadgeCounts":
            guard let args = args else {
                result(FlutterError(code: "bad_args", message: "Missing badge counts", details: nil))
                return
            }
            readBadges(args)
            for (i, tab) in tabs.enumerated() {
                tab.badgeValue = Self.badgeValue(count: Self.at(badgeCounts, i), text: Self.at(badgeTexts, i))
            }
            applyBadgeStyles()
            result(nil)

        case "setProminentAction":
            action = args ?? [:]
            if let tab = actionTab { configureAction(tab) }
            controller.setProminentTabIdentifier(Self.actionIdentifier, animated: false)
            result(nil)

        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // MARK: - Images

    private static func colorFromARGB(_ argb: Int) -> UIColor {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    private static func resize(_ image: UIImage, to target: CGSize = CGSize(width: 26, height: 26)) -> UIImage {
        if image.size.width <= target.width && image.size.height <= target.height { return image }
        return fit(image, width: target.width, height: target.height)
    }

    private static func path(_ paths: [String], _ fallback: [String], _ i: Int, selected: Bool) -> String {
        if i < paths.count, !paths[i].isEmpty { return paths[i] }
        if selected, i < fallback.count { return fallback[i] }
        return ""
    }

    /// Avatars (file or network images), drawn round in their own colours,
    /// as the plain bar does.
    private func configureRuntimeImages(for tab: UITab, index i: Int) -> Bool {
        let file = Self.path(fileIcons, fileIcons, i, selected: false)
        let selFile = Self.path(selectedFileIcons, fileIcons, i, selected: true)
        let url = Self.path(networkIcons, networkIcons, i, selected: false)
        let selUrl = Self.path(selectedNetworkIcons, networkIcons, i, selected: true)
        guard !(file.isEmpty && selFile.isEmpty && url.isEmpty && selUrl.isEmpty) else { return false }

        let image = loadRuntimeImage(file: file, url: url)
        let selImage = loadRuntimeImage(file: selFile, url: selUrl)
        let placeholder = UIImage(systemName: "person.crop.circle")
        tab.image = (image ?? placeholder)?.withRenderingMode(.alwaysOriginal)
        tab.selectedImage = (selImage ?? image ?? placeholder)?.withRenderingMode(.alwaysOriginal)

        if image == nil, !url.isEmpty {
            fetch(url) { [weak tab] avatar in
                guard let tab = tab, let avatar = avatar else { return }
                tab.image = avatar.withRenderingMode(.alwaysOriginal)
                if selImage == nil, selFile.isEmpty, selUrl == url {
                    tab.selectedImage = avatar.withRenderingMode(.alwaysOriginal)
                }
            }
        }
        if selImage == nil, !selUrl.isEmpty, selUrl != url {
            fetch(selUrl) { [weak tab] avatar in
                guard let tab = tab, let avatar = avatar else { return }
                tab.selectedImage = avatar.withRenderingMode(.alwaysOriginal)
            }
        }
        return true
    }

    private func loadRuntimeImage(file: String, url: String) -> UIImage? {
        if !file.isEmpty, let image = UIImage(contentsOfFile: file) { return Self.avatar(image) }
        if !url.isEmpty, let cached = imageCache.object(forKey: url as NSString) { return Self.avatar(cached) }
        return nil
    }

    private func fetch(_ urlString: String, completion: @escaping (UIImage?) -> Void) {
        guard let url = URL(string: urlString) else { completion(nil); return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self, let data = data, let image = UIImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.imageCache.setObject(image, forKey: urlString as NSString)
            let avatar = Self.avatar(image)
            DispatchQueue.main.async { completion(avatar) }
        }.resume()
    }

    private static func avatar(_ image: UIImage, size: CGSize = CGSize(width: 26, height: 26)) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let scaled = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(
                origin: CGPoint(x: (size.width - scaled.width) / 2, y: (size.height - scaled.height) / 2),
                size: scaled
            ))
        }
    }
}
