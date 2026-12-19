import AppKit

// MARK: - Appearance & Theme Helpers

// Catppuccin Latte (https://github.com/catppuccin/catppuccin). The main window always uses
// the light appearance, so these replace the system label and accent colors there.
enum Latte {
    private static func hex(_ rgb: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
    static let text = hex(0x4C4F69)
    static let subtext0 = hex(0x6C6F85)
    static let base = hex(0xEFF1F5)
    static let surface = NSColor.white
    static let mauve = hex(0x8839EF)
    static let green = hex(0x40A02B)
    static let peach = hex(0xFE640B)
    static let blue = hex(0x1E66F5)
    static let red = hex(0xD20F39)
}

enum HubTheme {
    static let windowWidth: CGFloat = 500
    static let initialHeight: CGFloat = 420
    static let minHeight: CGFloat = 400
    static let maxAutoHeight: CGFloat = 620
    static let maxManualHeight: CGFloat = 680
    static let titlebarHeight: CGFloat = 44

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    static func makeLabel(
        _ text: String = "",
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        monospaced: Bool = false,
        color: NSColor = Latte.text,
        singleLine: Bool = true
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font =
            monospaced
            ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.isEditable = false
        label.isSelectable = false
        label.isBezeled = false
        label.drawsBackground = false
        label.translatesAutoresizingMaskIntoConstraints = false
        if singleLine {
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.cell?.usesSingleLineMode = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        } else {
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            label.cell?.wraps = true
        }
        return label
    }

    static func symbolImage(
        _ name: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular
    ) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    @MainActor
    static func makeSymbolView(
        _ name: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        tint: NSColor
    ) -> NSImageView {
        let iv = NSImageView()
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.image = symbolImage(name, size: size, weight: weight)
        iv.contentTintColor = tint
        return iv
    }

    private final class FullWidthStackView: NSStackView {
        private let trackedViews = NSHashTable<NSView>.weakObjects()

        private func pinFullWidth(_ view: NSView) {
            guard view.superview === self else { return }
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }

        override func addArrangedSubview(_ view: NSView) {
            trackedViews.add(view)
            super.addArrangedSubview(view)
            pinFullWidth(view)
        }

        override func insertArrangedSubview(_ view: NSView, at index: Int) {
            trackedViews.add(view)
            super.insertArrangedSubview(view, at: index)
            pinFullWidth(view)
        }

        override func removeArrangedSubview(_ view: NSView) {
            trackedViews.remove(view)
            super.removeArrangedSubview(view)
        }

        override func didAddSubview(_ subview: NSView) {
            super.didAddSubview(subview)
            if trackedViews.contains(subview) {
                pinFullWidth(subview)
            }
        }
    }

    static func makeStack(
        _ views: [NSView] = [],
        orientation: NSUserInterfaceLayoutOrientation,
        alignment: NSLayoutConstraint.Attribute,
        spacing: CGFloat = 0
    ) -> NSStackView {
        if orientation == .vertical && alignment == .width {
            let stack = FullWidthStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = spacing
            stack.translatesAutoresizingMaskIntoConstraints = false
            for view in views {
                stack.addArrangedSubview(view)
            }
            return stack
        }
        let stack = NSStackView(views: views)
        stack.orientation = orientation
        stack.alignment = alignment
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    static func makeSpacer(
        minWidth: CGFloat = 0,
        priority: NSLayoutConstraint.Priority = .defaultLow
    ) -> NSView {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(priority, for: .horizontal)
        spacer.setContentCompressionResistancePriority(priority, for: .horizontal)
        if minWidth > 0 {
            spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth).isActive = true
        }
        return spacer
    }

    @MainActor
    static func makeDivider(alpha: CGFloat = 0.45, leadingInset: CGFloat = 0) -> NSView {
        let line = ThemedView(style: .fill(Latte.text, lightAlpha: alpha * 0.16, darkAlpha: alpha * 0.18))
        line.pinSize(height: 1)
        guard leadingInset > 0 else { return line }
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        line.pinEdges(to: container, leading: leadingInset)
        return container
    }

    @MainActor
    static func makeCard(
        warningBanner: Bool = false,
        cornerRadius: CGFloat = 14,
        hasShadow: Bool = true
    ) -> ThemedView {
        let card = ThemedView(style: warningBanner ? .warningBanner : .card(hasShadow: hasShadow))
        if let layer = card.layer {
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            layer.borderWidth = 1
            layer.masksToBounds = false
            if hasShadow && !warningBanner {
                layer.shadowRadius = 6
                layer.shadowOffset = CGSize(width: 0, height: -2)
                layer.shadowOpacity = 1
            }
        }
        return card
    }

    @MainActor
    static func makeDot(size: CGFloat, color: NSColor) -> ThemedView {
        let dot = ThemedView(style: .fill(color))
        dot.layer?.cornerRadius = size / 2
        dot.pinSize(width: size, height: size)
        return dot
    }
}

extension NSView {
    func pinEdges(
        to other: NSView,
        top: CGFloat = 0,
        leading: CGFloat = 0,
        bottom: CGFloat = 0,
        trailing: CGFloat = 0
    ) {
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: leading),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -trailing),
            topAnchor.constraint(equalTo: other.topAnchor, constant: top),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -bottom),
        ])
    }

    func pinEdges(to other: NSView, horizontal: CGFloat, vertical: CGFloat) {
        pinEdges(to: other, top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
    }

    func pinEdges(to other: NSView, inset: CGFloat) {
        pinEdges(to: other, top: inset, leading: inset, bottom: inset, trailing: inset)
    }

    func pinSize(width: CGFloat? = nil, height: CGFloat? = nil) {
        if let width {
            widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        if let height {
            heightAnchor.constraint(equalToConstant: height).isActive = true
        }
    }

    func pinCenter(in other: NSView) {
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo: other.centerXAnchor),
            centerYAnchor.constraint(equalTo: other.centerYAnchor),
        ])
    }
}

// MARK: - Vector Indicator Helpers

private func signalBarCount(isRelayed: Bool, latencyMs: Int?) -> Int {
    if let ms = latencyMs {
        return ms < 60 ? 3 : (ms < 150 ? 2 : 1)
    }
    return isRelayed ? 2 : 3
}

@MainActor
private func makeSignalBarsView(isRelayed: Bool, latencyMs: Int?) -> CustomDrawView {
    CustomDrawView(
        width: 10.5,
        height: 10,
        content: .signalBars(active: signalBarCount(isRelayed: isRelayed, latencyMs: latencyMs), isRelayed: isRelayed)
    )
}

// MARK: - Pure-Swift Composite Hub Components

@MainActor
struct ShareTabButton {
    let control = HubActionControl()
    private let dot = HubTheme.makeDot(size: 6, color: Latte.green)
    private let label: NSTextField

    init(title: String, onSelect: @escaping () -> Void) {
        self.label = HubTheme.makeLabel(title, size: 11.5, weight: .medium, color: Latte.subtext0)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        control.wantsLayer = true
        control.translatesAutoresizingMaskIntoConstraints = false
        control.customAccessibilityRole = .radioButton
        control.customAccessibilityLabel = title
        control.customAccessibilityValue = 0
        control.focusRingCornerRadius = 6
        control.layer?.cornerRadius = 6
        control.layer?.cornerCurve = .continuous
        control.onClick = onSelect

        let stack = HubTheme.makeStack([dot, label], orientation: .horizontal, alignment: .centerY, spacing: 5)
        control.addSubview(stack)
        stack.pinEdges(to: control, horizontal: 9, vertical: 4)

        control.onAppearance = { ctrl, dark, _ in
            guard let layer = ctrl.layer else { return }
            if (ctrl.customAccessibilityValue as? Int) == 1 {
                layer.backgroundColor = (dark ? NSColor.white.withAlphaComponent(0.14) : Latte.surface).cgColor
                layer.borderWidth = dark ? 0.75 : 0
                layer.borderColor = (dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.clear).cgColor
                layer.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.25 : 0.08).cgColor
                layer.shadowRadius = 1.5
                layer.shadowOffset = CGSize(width: 0, height: -0.5)
                layer.shadowOpacity = 1
            } else {
                layer.backgroundColor = NSColor.clear.cgColor
                layer.borderWidth = 0
                layer.shadowOpacity = 0
            }
        }
    }

    func update(selected: Bool, active: Bool) {
        control.customAccessibilityValue = selected ? 1 : 0
        label.font = NSFont.systemFont(ofSize: 11.5, weight: selected ? .semibold : .medium)
        label.textColor = selected ? Latte.text : Latte.subtext0
        dot.style = .fill(active ? Latte.green : Latte.subtext0.withAlphaComponent(0.35))
        control.refreshAppearance()
    }
}

@MainActor
private struct PermissionRow {
    let view = NSView()
    private let iconName: String
    private let badge: IconBadge
    private let titleLabel = HubTheme.makeLabel("", size: 13, weight: .semibold)
    private let subtitleLabel = HubTheme.makeLabel("", size: 11.5, color: Latte.subtext0)
    private let grantedStack: NSStackView
    private let grantedText = HubTheme.makeLabel("", size: 12, weight: .medium, color: Latte.green)
    private let grantButton = ModernButton(
        variant: .secondary, compact: true, title: AppLanguage.shared.t("perm.grant"))

    init(icon: String, onGrant: @escaping () -> Void) {
        self.iconName = icon
        self.badge = IconBadge(
            size: 28,
            cornerRadius: 8,
            symbol: icon,
            symbolSize: 12.5,
            symbolWeight: .semibold,
            tone: .muted
        )

        let grantedIcon = HubTheme.makeSymbolView("checkmark.circle.fill", size: 12, tint: Latte.green)
        grantedText.setContentHuggingPriority(.required, for: .horizontal)
        grantedText.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.grantedStack = HubTheme.makeStack(
            [grantedIcon, grantedText], orientation: .horizontal, alignment: .centerY, spacing: 4)
        grantedStack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)

        view.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        grantButton.onClick = onGrant

        let textStack = HubTheme.makeStack(
            [titleLabel, subtitleLabel], orientation: .vertical, alignment: .leading, spacing: 1.5)
        let spacer = HubTheme.makeSpacer(minWidth: 8, priority: .init(1))
        let row = HubTheme.makeStack(
            [badge.view, textStack, spacer, grantedStack, grantButton], orientation: .horizontal, alignment: .centerY,
            spacing: 11)
        view.addSubview(row)
        row.pinEdges(to: view, horizontal: 11, vertical: 9)
    }

    func update(title: String, subtitle: String, granted: Bool, grantedLabel: String, grantLabel: String) {
        badge.configure(symbol: granted ? "checkmark" : iconName, tone: granted ? .success : .muted)
        titleLabel.stringValue = title
        titleLabel.textColor = granted ? Latte.subtext0 : Latte.text
        subtitleLabel.stringValue = subtitle
        grantedText.stringValue = grantedLabel
        grantButton.configure(title: grantLabel)
        grantedStack.isHidden = !granted
        grantButton.isHidden = granted
    }
}

@MainActor
struct PermissionsBanner {
    // Fixed zh-Hant text; the English UI is only kept as a fallback for missing keys.
    static let hint = "只在這台 Mac 要被遠端控制時需要，只連線其他 Mac 可略過。"

    let view = HubTheme.makeCard(cornerRadius: 14, hasShadow: true)
    let header = HubActionControl()
    let rowsCard = HubTheme.makeCard(cornerRadius: 11, hasShadow: false)
    private let headerTitle = HubTheme.makeLabel("", size: 13.5, weight: .semibold)
    private let hintLabel = HubTheme.makeLabel(
        hint, size: 11.5, color: Latte.subtext0, singleLine: false)
    private let chevron = HubTheme.makeSymbolView(
        "chevron.right", size: 11, weight: .semibold, tint: Latte.subtext0)
    private let screenRow: PermissionRow
    private let accessRow: PermissionRow

    init(onToggle: @escaping () -> Void, onRequestPermission: @escaping (String) -> Void) {
        let headerBadge = IconBadge(
            size: 22,
            cornerRadius: 6.5,
            symbol: "hand.raised.fill",
            symbolSize: 11,
            symbolWeight: .semibold,
            tone: .muted
        )
        self.screenRow = PermissionRow(icon: "record.circle") { onRequestPermission("screen") }
        self.accessRow = PermissionRow(icon: "cursorarrow.click.2") { onRequestPermission("control") }

        let titleRow = HubTheme.makeStack(
            [headerBadge.view, headerTitle, HubTheme.makeSpacer(minWidth: 8, priority: .init(1)), chevron],
            orientation: .horizontal, alignment: .centerY, spacing: 8)
        let headerStack = HubTheme.makeStack(
            [titleRow, hintLabel], orientation: .vertical, alignment: .width, spacing: 4)
        hintLabel.preferredMaxLayoutWidth = 380
        header.translatesAutoresizingMaskIntoConstraints = false
        header.focusRingType = .none
        header.pointingHandCursor = true
        header.onClick = onToggle
        header.addSubview(headerStack)
        headerStack.pinEdges(to: header)

        let rowsStack = HubTheme.makeStack(
            [screenRow.view, HubTheme.makeDivider(alpha: 0.45, leadingInset: 48), accessRow.view],
            orientation: .vertical, alignment: .width)
        rowsCard.addSubview(rowsStack)
        rowsStack.pinEdges(to: rowsCard)

        let mainStack = HubTheme.makeStack([header, rowsCard], orientation: .vertical, alignment: .width, spacing: 11)
        view.addSubview(mainStack)
        mainStack.pinEdges(to: view, inset: 14)
    }

    func update(state: HubState, lang: AppLanguage) {
        let title = lang.t("perm.title")
        headerTitle.stringValue = title
        header.customAccessibilityLabel = "\(title)，\(Self.hint)"
        header.setAccessibilityExpanded(state.permissionsExpanded)
        chevron.image = HubTheme.symbolImage(
            state.permissionsExpanded ? "chevron.down" : "chevron.right", size: 11, weight: .semibold)
        rowsCard.isHidden = !state.permissionsExpanded
        screenRow.update(
            title: lang.t("perm.screenName"),
            subtitle: lang.t("perm.screenDesc"),
            granted: state.screenRecording,
            grantedLabel: lang.t("perm.granted"),
            grantLabel: lang.t("perm.grant")
        )
        accessRow.update(
            title: lang.t("perm.accessibilityName"),
            subtitle: lang.t("perm.accessibilityDesc"),
            granted: state.accessibility,
            grantedLabel: lang.t("perm.granted"),
            grantLabel: lang.t("perm.grant")
        )
    }
}

@MainActor
final class PeerRow {
    let view = NSView()
    private var currentPeer: DesktopPeer
    private let onConnect: (DesktopPeer, ViewerDisplay?) -> Void
    private let onWake: (DesktopPeer) -> Void
    private let onCopyURL: (DesktopPeer) -> Void

    private let badge: IconBadge
    private let nameLabel: NSTextField

    private let statusDot: ThemedView
    private let nameButton = HubActionControl()
    private let statusLabel = HubTheme.makeLabel("", size: 12, color: Latte.subtext0)
    private let statusSubtitleStack: NSStackView
    private var lastStableWidthLang: String?

    private let relayBars: CustomDrawView
    private let relayLabel = HubTheme.makeLabel("DERP", size: 12, color: Latte.peach)
    private let relaySubtitleButton = HubActionControl()

    private let directBars: CustomDrawView
    private let directLabel = HubTheme.makeLabel("", size: 12, color: Latte.subtext0)
    private let directSubtitleStack: NSStackView

    private static let actionPillMinWidth: CGFloat = 88

    let connectButton: ModernButton
    let connectMenu = ConnectMenu()
    let connectStack: NSStackView
    private let wakeButton: ModernButton

    init(
        peer: DesktopPeer,
        incoming: Bool,
        isConnecting: Bool,
        isWaking: Bool = false,
        wakeFeedback: HubViewModel.WakeFeedback? = nil,
        copiedURL: Bool = false,
        onConnect: @escaping (DesktopPeer, ViewerDisplay?) -> Void,
        onWake: @escaping (DesktopPeer) -> Void,
        onCopyURL: @escaping (DesktopPeer) -> Void,
        onOpenTroubleshooting: @escaping () -> Void
    ) {
        self.currentPeer = peer
        self.onConnect = onConnect
        self.onWake = onWake
        self.onCopyURL = onCopyURL

        self.badge = IconBadge(
            size: 34,
            cornerRadius: 9,
            symbol: "laptopcomputer",
            symbolSize: 15,
            symbolWeight: .medium,
            tone: peer.available ? .accent : .muted
        )
        self.nameLabel = HubTheme.makeLabel(peer.name, size: 14, weight: .semibold)
        self.statusDot = HubTheme.makeDot(size: 6, color: Latte.blue)
        self.statusSubtitleStack = HubTheme.makeStack(
            [statusDot, statusLabel], orientation: .horizontal, alignment: .centerY, spacing: 5)

        self.relayBars = makeSignalBarsView(isRelayed: true, latencyMs: peer.latencyMs)
        let qIcon = HubTheme.makeSymbolView(
            "questionmark.circle", size: 11, weight: .medium, tint: Latte.peach.withAlphaComponent(0.85))
        qIcon.setContentHuggingPriority(.required, for: .horizontal)
        qIcon.setContentCompressionResistancePriority(.required, for: .horizontal)
        relaySubtitleButton.translatesAutoresizingMaskIntoConstraints = false
        relaySubtitleButton.focusRingCornerRadius = 4
        relaySubtitleButton.pointingHandCursor = true
        relaySubtitleButton.onClick = onOpenTroubleshooting
        let relayStack = HubTheme.makeStack(
            [relayBars, relayLabel, qIcon], orientation: .horizontal, alignment: .centerY, spacing: 5)
        relaySubtitleButton.addSubview(relayStack)
        relayStack.pinEdges(to: relaySubtitleButton)

        self.directBars = makeSignalBarsView(isRelayed: false, latencyMs: peer.latencyMs)
        self.directSubtitleStack = HubTheme.makeStack(
            [directBars, directLabel], orientation: .horizontal, alignment: .centerY, spacing: 5)

        self.connectButton = ModernButton(
            variant: .primary,
            compact: true,
            minWidth: Self.actionPillMinWidth,
            title: AppLanguage.shared.t("devices.connect")
        )
        self.connectStack = HubTheme.makeStack(
            [connectButton, connectMenu.button], orientation: .horizontal, alignment: .centerY, spacing: 4)
        self.wakeButton = ModernButton(
            variant: .secondary,
            compact: true,
            minWidth: Self.actionPillMinWidth,
            title: AppLanguage.shared.t("devices.wake")
        )

        view.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameButton.translatesAutoresizingMaskIntoConstraints = false
        nameButton.focusRingCornerRadius = 4
        nameButton.addSubview(nameLabel)
        nameLabel.pinEdges(to: nameButton)
        nameButton.onClick = { [weak self] in
            guard let self else { return }
            self.onCopyURL(self.currentPeer)
        }
        connectButton.onClick = { [weak self] in
            guard let self else { return }
            self.onConnect(self.currentPeer, nil)
        }
        connectMenu.onSelect = { [weak self] display in
            guard let self else { return }
            self.onConnect(self.currentPeer, display)
        }
        wakeButton.onClick = { [weak self] in
            guard let self else { return }
            self.onWake(self.currentPeer)
        }

        let textStack = HubTheme.makeStack(
            [
                nameButton,
                statusSubtitleStack,
                relaySubtitleButton,
                directSubtitleStack,
            ], orientation: .vertical, alignment: .leading, spacing: 2)

        let spacer = HubTheme.makeSpacer(priority: .init(1))
        let row = HubTheme.makeStack(
            [badge.view, textStack, spacer, connectStack, wakeButton], orientation: .horizontal, alignment: .centerY,
            spacing: 12)
        view.addSubview(row)
        row.pinEdges(to: view, horizontal: 16, vertical: 10)

        update(
            peer: peer, incoming: incoming, isConnecting: isConnecting, isWaking: isWaking, wakeFeedback: wakeFeedback,
            copiedURL: copiedURL, lang: AppLanguage.shared)
    }

    func update(
        peer: DesktopPeer,
        incoming: Bool,
        isConnecting: Bool,
        isWaking: Bool = false,
        wakeFeedback: HubViewModel.WakeFeedback? = nil,
        copiedURL: Bool = false,
        lang: AppLanguage
    ) {
        currentPeer = peer

        let isViewing = peer.available && peer.viewing && !incoming
        let isRelayed = peer.networkPath?.hasPrefix("relay:") == true
        let relayRegion =
            isRelayed
            ? String(peer.networkPath!.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        let relayTag = relayRegion.isEmpty ? "DERP" : "DERP (\(relayRegion))"
        let baseSubtitle: String
        if incoming {
            baseSubtitle = lang.t("devices.controlling")
        } else if !peer.available {
            if let lastSeen = peer.lastSeen {
                baseSubtitle = "\(lang.t("devices.offline")) · \(lang.relativeTime(from: lastSeen))"
            } else {
                baseSubtitle = lang.t("devices.offline")
            }
        } else if isViewing {
            if let ms = peer.latencyMs {
                baseSubtitle = "\(lang.t("devices.connected")) · \(ms) ms"
            } else {
                baseSubtitle = lang.t("devices.connected")
            }
        } else if let ms = peer.latencyMs {
            baseSubtitle = "\(ms) ms"
        } else {
            baseSubtitle = isRelayed ? "" : lang.t("devices.online")
        }
        let relayText = baseSubtitle.isEmpty ? relayTag : "\(baseSubtitle) · \(relayTag)"

        badge.configure(
            symbol: peer.deviceType == "desktop" ? "desktopcomputer" : "laptopcomputer",
            tone: peer.available ? .accent : .muted
        )
        nameLabel.stringValue = peer.name
        nameButton.isEnabled = peer.url != nil
        nameButton.pointingHandCursor = peer.url != nil
        nameButton.toolTip = peer.url?.absoluteString
        nameButton.customAccessibilityLabel = peer.name

        enum SubtitleMode { case status, relay, direct }
        let mode: SubtitleMode
        var statusToolTip: String? = nil
        if copiedURL {
            statusDot.style = .fill(Latte.green)
            statusLabel.textColor = Latte.green
            statusLabel.stringValue = lang.t("share.copied")
            mode = .status
        } else if !peer.available, let wakeFeedback {
            let color: NSColor = wakeFeedback.isError ? Latte.peach : Latte.green
            statusDot.style = .fill(color)
            statusLabel.textColor = color
            statusLabel.stringValue = wakeFeedback.message
            statusToolTip = wakeFeedback.detail ?? wakeFeedback.message
            mode = .status
        } else if incoming || !peer.available {
            statusDot.style = .fill(incoming ? Latte.blue : Latte.subtext0.withAlphaComponent(0.45))
            statusLabel.textColor = Latte.subtext0
            statusLabel.stringValue = baseSubtitle
            mode = .status
        } else if isRelayed {
            relayBars.content = .signalBars(
                active: signalBarCount(isRelayed: true, latencyMs: peer.latencyMs), isRelayed: true)
            relayLabel.stringValue = relayText
            relaySubtitleButton.customAccessibilityLabel = relayText
            mode = .relay
        } else {
            directBars.content = .signalBars(
                active: signalBarCount(isRelayed: false, latencyMs: peer.latencyMs), isRelayed: false)
            directLabel.textColor = isViewing ? Latte.green : Latte.subtext0
            directLabel.stringValue = baseSubtitle
            mode = .direct
        }
        statusLabel.toolTip = statusToolTip
        statusSubtitleStack.isHidden = mode != .status
        relaySubtitleButton.isHidden = mode != .relay
        directSubtitleStack.isHidden = mode != .direct

        if lastStableWidthLang != lang.resolvedCode {
            lastStableWidthLang = lang.resolvedCode
            let allActionTitles = [
                lang.t("devices.connect"),
                lang.t("devices.show"),
                lang.t("devices.wake"),
            ]
            let unifiedWidth = connectButton.setStableWidth(
                forTitles: allActionTitles,
                minWidth: Self.actionPillMinWidth
            )
            wakeButton.setStableWidth(forTitles: allActionTitles, minWidth: unifiedWidth)
        }

        let showWake = !peer.available && peer.canWake
        connectStack.isHidden = !peer.available
        connectMenu.button.isHidden = !peer.offersDisplayChoice
        connectMenu.button.isEnabled = !isConnecting
        connectMenu.update(lang: lang)
        wakeButton.isHidden = !showWake
        if peer.available {
            connectButton.variant = isViewing ? .secondary : .primary
            connectButton.configure(
                title: lang.t(isViewing ? "devices.show" : "devices.connect")
            )
            connectButton.isLoading = isConnecting
            connectButton.isEnabled = !isConnecting
        } else if showWake {
            wakeButton.configure(title: lang.t("devices.wake"))
            wakeButton.isLoading = isWaking
            wakeButton.isEnabled = !isWaking
        }
    }
}
