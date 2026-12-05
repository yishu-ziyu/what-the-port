import AppKit
import SwiftUI

/// Lightweight non-activating top banner for screenshot OCR progress and results.
@MainActor
final class OCRStatusHUD {
    static let shared = OCRStatusHUD()

    enum State {
        case loading
        case copied(preview: String)
        case failed(message: String)
    }

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    func show(_ state: State) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil

        let hosting = NSHostingView(rootView: OCRStatusHUDView(state: state))
        let fitting = hosting.fittingSize
        let size = NSSize(width: min(max(fitting.width, 180), 420), height: max(fitting.height, 36))
        hosting.frame = NSRect(origin: .zero, size: size)

        let panel = ensurePanel()
        panel.contentView = hosting
        panel.setContentSize(size)
        position(panel, size: size)
        panel.orderFrontRegardless()

        let delay: TimeInterval?
        switch state {
        case .loading:
            delay = nil
        case .copied:
            delay = 2.0
        case .failed:
            delay = 3.5
        }
        if let delay {
            let work = DispatchWorkItem { [weak self] in self?.hide() }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func hide() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 38),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.level = .statusBar
        created.ignoresMouseEvents = true
        created.hidesOnDeactivate = false
        created.isReleasedWhenClosed = false
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel = created
        return created
    }

    private func position(_ panel: NSPanel, size: NSSize) {
        let cursor = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(cursor, $0.frame, false) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let origin = NSPoint(
            x: round(visible.midX - size.width / 2),
            y: round(visible.maxY - size.height - 14)
        )
        panel.setFrameOrigin(origin)
    }
}

private struct OCRStatusHUDView: View {
    let state: OCRStatusHUD.State

    var body: some View {
        HStack(spacing: 8) {
            switch state {
            case .loading:
                ProgressView()
                    .controlSize(.small)
                Text(L10n.text("Recognizing text…"))
                    .font(Theme.bodyMedium)
                    .foregroundStyle(Theme.text1)
                    .lineLimit(1)
            case .copied(let preview):
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.green)
                Text(L10n.text("Text copied"))
                    .font(Theme.bodyMedium)
                    .foregroundStyle(Theme.text1)
                    .fixedSize()
                if !preview.isEmpty {
                    Text(preview)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.red)
                Text(message)
                    .font(Theme.body)
                    .foregroundStyle(Theme.text1)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.popoverBackground.opacity(0.96), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: 1))
        .fixedSize(horizontal: false, vertical: true)
    }
}
