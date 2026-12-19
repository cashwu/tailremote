import AppKit

/// The arrow next to 「連線」 that connects to a chosen display of another Mac.
@MainActor
final class ConnectMenu: NSObject {
    let button = ModernButton(variant: .icon, compact: true, minWidth: 26, trailingSymbol: "chevron.down")
    let menu = NSMenu()
    var onSelect: ((ViewerDisplay) -> Void)?

    private let original = NSMenuItem(title: "", action: #selector(connectOriginal), keyEquivalent: "")
    private let virtual = NSMenuItem(title: "", action: #selector(connectVirtual), keyEquivalent: "")

    override init() {
        super.init()
        for item in [original, virtual] {
            item.target = self
            menu.addItem(item)
        }
        button.onClick = { [weak self] in
            guard let self else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 8), in: button)
        }
    }

    func update(lang: AppLanguage) {
        button.customAccessibilityLabel = lang.t("devices.connectOptions")
        button.toolTip = lang.t("devices.connectOptions")
        original.title = lang.t("devices.connectOriginal")
        virtual.title = lang.t("devices.connectVirtual")
    }

    @objc private func connectOriginal() { onSelect?(.original) }
    @objc private func connectVirtual() { onSelect?(.virtual) }
}
