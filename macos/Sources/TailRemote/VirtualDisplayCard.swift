import AppKit

/// Shows the virtual display in the main window and offers to remove it.
@MainActor
final class VirtualDisplayCard {
    let view = HubTheme.makeCard(cornerRadius: 14, hasShadow: true)
    let removeButton = ModernButton(variant: .secondary, compact: true)
    private let nameLabel = HubTheme.makeLabel("", size: 15, weight: .semibold)
    private let sizeLabel = HubTheme.makeLabel("", size: 12.5, color: Latte.subtext0)

    init() {
        let iconBadge = IconBadge(
            size: 40, cornerRadius: 11, symbol: "display", symbolSize: 18, symbolWeight: .medium, tone: .accent)
        for label in [nameLabel, sizeLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let titleStack = HubTheme.makeStack(
            [nameLabel, sizeLabel], orientation: .vertical, alignment: .leading, spacing: 2)
        let spacer = HubTheme.makeSpacer(minWidth: 8, priority: .init(1))
        let row = HubTheme.makeStack(
            [iconBadge.view, titleStack, spacer, removeButton], orientation: .horizontal, alignment: .centerY,
            spacing: 12)
        view.addSubview(row)
        row.pinEdges(to: view, inset: 16)
    }

    func update(display: HubViewModel.VirtualDisplay?, lang: AppLanguage) {
        view.isHidden = display == nil
        guard let display else { return }
        nameLabel.stringValue = display.name
        sizeLabel.stringValue = lang.t(
            "virtual.size", ["width": "\(display.width)", "height": "\(display.height)"])
        removeButton.configure(title: lang.t("virtual.remove"))
    }

    var text: [String] { [nameLabel.stringValue, sizeLabel.stringValue] }
}
