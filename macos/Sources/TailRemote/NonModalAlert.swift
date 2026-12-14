import AppKit

/// Presents an `NSAlert` asynchronously without `runModal()`.
@MainActor
final class NonModalAlert: NSObject {
    private static var active: [NonModalAlert] = []
    private let alert: NSAlert
    private let tag: String?
    private let onButton: ((NSApplication.ModalResponse, NSButton) -> Bool)?
    private let onResponse: (NSApplication.ModalResponse) -> Void
    private var escapeMonitor: Any?
    private var completed = false

    private init(
        alert: NSAlert,
        tag: String?,
        onButton: ((NSApplication.ModalResponse, NSButton) -> Bool)?,
        onResponse: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        self.alert = alert
        self.tag = tag
        self.onButton = onButton
        self.onResponse = onResponse
        super.init()
    }

    @inline(never)
    static func presentError(
        tag: String,
        title: String,
        summary: String,
        context: String,
        rawError: String,
        status: String
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = summary
        let okButton = alert.addButton(withTitle: AppLanguage.t("update.ok"))
        okButton.keyEquivalent = "\r"
        alert.addButton(withTitle: AppLanguage.t("ai.copy"))
        present(
            alert, tag: tag,
            onButton: { response, button in
                guard response == .alertSecondButtonReturn else { return false }
                AITroubleshoot.copyPrompt(context: context, error: rawError, status: status)
                alert.informativeText = AppLanguage.t("ai.copied")
                button.title = AppLanguage.t("share.copied")
                button.isEnabled = false
                return true
            })
    }

    static func present(
        _ alert: NSAlert,
        tag: String? = nil,
        cancelOnEscape: Bool = false,
        onButton: ((NSApplication.ModalResponse, NSButton) -> Bool)? = nil,
        onResponse: @escaping (NSApplication.ModalResponse) -> Void = { _ in }
    ) {
        if let tag, let existing = active.first(where: { $0.tag == tag }) {
            NSApp.activate(ignoringOtherApps: true)
            existing.alert.window.makeKeyAndOrderFront(nil)
            return
        }
        let controller = NonModalAlert(alert: alert, tag: tag, onButton: onButton, onResponse: onResponse)
        active.append(controller)
        alert.layout()
        let responses: [NSApplication.ModalResponse] = [
            .alertFirstButtonReturn,
            .alertSecondButtonReturn,
            .alertThirdButtonReturn,
        ]
        for (index, button) in alert.buttons.enumerated() {
            button.target = controller
            button.action = #selector(buttonClicked(_:))
            button.tag = index < responses.count ? responses[index].rawValue : (1000 + index)
        }
        let window = alert.window
        NotificationCenter.default.addObserver(
            controller,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: window
        )
        if cancelOnEscape {
            controller.escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak controller] event in
                guard let controller, controller.alert.window.isKeyWindow, event.keyCode == 53 else { return event }
                controller.finish(.cancel)
                return nil
            }
        }
        window.level = .floating
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func buttonClicked(_ sender: NSButton) {
        let response = NSApplication.ModalResponse(rawValue: sender.tag)
        if onButton?(response, sender) == true {
            alert.window.layoutIfNeeded()
            return
        }
        finish(response)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        finish(.cancel)
    }

    private func finish(_ response: NSApplication.ModalResponse) {
        guard !completed else { return }
        completed = true
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        NotificationCenter.default.removeObserver(self)
        alert.window.close()
        Self.active.removeAll { $0 === self }
        onResponse(response)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
