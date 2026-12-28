import AppKit
import BlockerCore
import SwiftUI

/// The window for ending a block early: type a fresh random 60-character code by hand.
@MainActor
final class EmergencyExitWindow {
    static let shared = EmergencyExitWindow()
    private var window: NSWindow?

    func show(model: AppModel) {
        close()
        let view = EmergencyExitView(code: .random(), model: model) { [weak self] in self?.close() }
        let controller = NSHostingController(rootView: view)
        // Size once from the content, before showing. (Live resizing to fit, via
        // sizingOptions, crashed AppKit with a constraint-update loop.)
        controller.sizingOptions = []
        let window = NSWindow(contentViewController: controller)
        window.setContentSize(controller.view.fittingSize)
        window.title = "Emergency Exit"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
        window = nil
    }
}

struct EmergencyExitView: View {
    let code: EmergencyCode
    let model: AppModel
    let dismiss: () -> Void
    @State private var typed = ""

    private var progress: EmergencyCode.Progress { code.progress(of: typed) }

    private var codeLines: String {
        let groups = code.grouped.split(separator: " ")
        return stride(from: 0, to: groups.count, by: 4)
            .map { groups[$0..<min($0 + 4, groups.count)].joined(separator: "  ") }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("End this block early?")
                .font(.title2.weight(.semibold))
            Text("Type the code below exactly. Spaces don't matter. Pasting is turned off.")
                .foregroundStyle(.secondary)

            // Three fixed lines of four 5-character groups, so nothing wraps or gets cut off.
            Text(codeLines)
                .font(.system(size: 20, weight: .medium, design: .monospaced))
                .lineSpacing(6)
                .textSelection(.disabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

            NoPasteField(text: $typed)
                .frame(height: 84)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(progress.firstMistake == nil ? Color.secondary.opacity(0.4) : .red))

            HStack {
                if let mistake = progress.firstMistake {
                    Text("Typo at character \(mistake)").foregroundStyle(.red)
                } else {
                    Text("\(progress.typed) of \(EmergencyCode.length)").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("End Block") {
                    model.endBlockEarly()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(!progress.isComplete)
            }
            .font(.callout)
        }
        .padding(20)
        .frame(width: 560)
        .onChange(of: model.isBlocking) { _, blocking in
            if !blocking { dismiss() } // block ended on its own
        }
    }
}

/// A text box you can only type into.
struct NoPasteField: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        // Called on the subclass, this builds a NoPasteTextView already sized for the scroll view.
        let scroll = NoPasteTextView.scrollableTextView()
        guard let textView = scroll.documentView as? NoPasteTextView else { return scroll }
        textView.delegate = context.coordinator
        textView.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
        textView.isRichText = false
        textView.allowsUndo = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.unregisterDraggedTypes()
        // Wrap typed text onto new lines instead of running off the right edge.
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        DispatchQueue.main.async { textView.window?.makeFirstResponder(textView) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        /// The final guard: whatever the route (paste, drag, Services, dictation…), text
        /// may only grow one character per edit.
        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            guard let replacement = replacementString else { return true }
            if replacement.count > 1 { NSSound.beep(); return false }
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}

final class NoPasteTextView: NSTextView {
    override func paste(_ sender: Any?) { NSSound.beep() }
    override func pasteAsPlainText(_ sender: Any?) { NSSound.beep() }
    override func pasteAsRichText(_ sender: Any?) { NSSound.beep() }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [] }
    override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }
    override func readSelection(from pboard: NSPasteboard) -> Bool { false }
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool { false }
    // No Services or "Insert from iPhone".
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? { nil }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "v" {
            NSSound.beep()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // Typing must go into the box rather than closing the window on Return.
    override func insertNewline(_ sender: Any?) {}
}
