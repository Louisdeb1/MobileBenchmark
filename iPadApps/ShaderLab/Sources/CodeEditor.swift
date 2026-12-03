import SwiftUI
import UIKit

/// SwiftUI wrapper around `CodeTextView`.
struct CodeEditor: UIViewRepresentable {
    @Binding var text: String
    var errorLines: Set<Int>
    var fontSize: CGFloat
    @Binding var jumpToLine: Int?

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> CodeTextView {
        let view = CodeTextView.make()
        view.delegate = context.coordinator
        view.fontSize = fontSize
        view.text = text
        context.coordinator.refresh(view)
        return view
    }

    func updateUIView(_ view: CodeTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        var needsRefresh = false
        if view.text != text {
            view.text = text
            needsRefresh = true
        }
        if view.fontSize != fontSize {
            view.fontSize = fontSize
            needsRefresh = true
        }
        if coordinator.lastErrorLines != errorLines {
            needsRefresh = true
        }
        if needsRefresh {
            coordinator.refresh(view)
        }
        if let line = jumpToLine {
            view.select(line: line)
            DispatchQueue.main.async { jumpToLine = nil }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeEditor
        var lastErrorLines: Set<Int> = []

        init(parent: CodeEditor) {
            self.parent = parent
        }

        func refresh(_ view: CodeTextView) {
            guard view.markedTextRange == nil else { return }
            let selection = view.selectedRange
            lastErrorLines = parent.errorLines
            SyntaxHighlighter.apply(to: view.textStorage, fontSize: view.fontSize, errorLines: parent.errorLines)
            view.typingAttributes = [
                .font: UIFont.monospacedSystemFont(ofSize: view.fontSize, weight: .regular),
                .foregroundColor: EditorTheme.plain,
            ]
            if NSMaxRange(selection) <= view.textStorage.length {
                view.selectedRange = selection
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            guard let view = textView as? CodeTextView else { return }
            parent.text = view.text
            refresh(view)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard let view = textView as? CodeTextView else { return true }
            if text == "\t" {
                view.insertText("    ")
                return false
            }
            if text == "\n" {
                view.insertIndentedNewline(at: range)
                return false
            }
            return true
        }
    }
}
