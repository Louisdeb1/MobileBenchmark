import UIKit

/// Colours of the code editor (dark theme).
enum EditorTheme {
    static let background = UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)
    static let plain = UIColor(red: 0.86, green: 0.87, blue: 0.91, alpha: 1)
    static let keyword = UIColor(red: 0.98, green: 0.45, blue: 0.66, alpha: 1)
    static let type = UIColor(red: 0.45, green: 0.82, blue: 0.98, alpha: 1)
    static let number = UIColor(red: 0.98, green: 0.72, blue: 0.42, alpha: 1)
    static let function = UIColor(red: 0.60, green: 0.90, blue: 0.55, alpha: 1)
    static let uniform = UIColor(red: 0.98, green: 0.88, blue: 0.45, alpha: 1)
    static let comment = UIColor(red: 0.47, green: 0.52, blue: 0.58, alpha: 1)
    static let preprocessor = UIColor(red: 0.78, green: 0.60, blue: 0.98, alpha: 1)
    static let errorLine = UIColor(red: 0.95, green: 0.25, blue: 0.30, alpha: 0.22)
}

/// Very small Metal Shading Language highlighter.
enum SyntaxHighlighter {
    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are constants: a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let rules: [(NSRegularExpression, UIColor)] = [
        (regex(#"(?<![\w.])\d+\.?\d*(?:[eE][-+]?\d+)?[fh]?"#), EditorTheme.number),
        (regex(#"\b(?:return|if|else|for|while|do|break|continue|const|constant|device|thread|inline|static|struct|using|namespace|true|false|switch|case|default)\b"#), EditorTheme.keyword),
        (regex(#"\b(?:float|float2|float3|float4|half|half2|half3|half4|int|int2|int3|int4|uint|uint2|uint3|uint4|bool|float2x2|float3x3|float4x4|void|Uniforms)\b"#), EditorTheme.type),
        (regex(#"\b(?:sin|cos|tan|asin|acos|atan|atan2|pow|exp|exp2|log|log2|sqrt|rsqrt|abs|sign|floor|ceil|round|fract|fmod|min|max|clamp|mix|step|smoothstep|length|distance|dot|cross|normalize|reflect|refract|saturate|hash21|noise|fbm|palette|rot)\b"#), EditorTheme.function),
        (regex(#"\bu\.\w+"#), EditorTheme.uniform),
        (regex(#"\b(?:PI|TAU)\b"#), EditorTheme.uniform),
        (regex(#"^\s*#.*$"#, [.anchorsMatchLines]), EditorTheme.preprocessor),
        (regex(#"//.*$"#, [.anchorsMatchLines]), EditorTheme.comment),
        (regex(#"/\*[\s\S]*?\*/"#), EditorTheme.comment),
    ]

    static func apply(to storage: NSTextStorage, fontSize: CGFloat, errorLines: Set<Int>) {
        let text = storage.string
        let full = NSRange(location: 0, length: (text as NSString).length)
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)

        storage.beginEditing()
        storage.setAttributes([.font: font, .foregroundColor: EditorTheme.plain], range: full)
        for (regex, color) in rules {
            for match in regex.matches(in: text, range: full) {
                storage.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
        if !errorLines.isEmpty {
            var lineNumber = 0
            (text as NSString).enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, _, enclosing, _ in
                lineNumber += 1
                if errorLines.contains(lineNumber) {
                    storage.addAttribute(.backgroundColor, value: EditorTheme.errorLine, range: enclosing)
                }
            }
        }
        storage.endEditing()
    }
}

/// The text view used by the editor: tab key, auto-indent and a row of handy keys.
final class CodeTextView: UITextView {
    var fontSize: CGFloat = 16

    static func make() -> CodeTextView {
        let view = CodeTextView(frame: .zero, textContainer: nil)
        view.backgroundColor = EditorTheme.background
        view.textColor = EditorTheme.plain
        view.tintColor = EditorTheme.uniform
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.keyboardAppearance = .dark
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 60, right: 12)
        view.inputAccessoryView = view.makeAccessoryBar()
        return view
    }

    func insertIndentedNewline(at range: NSRange) {
        let ns = text as NSString
        let lineRange = ns.lineRange(for: NSRange(location: range.location, length: 0))
        let before = ns.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
        let indent = String(before.prefix { $0 == " " || $0 == "\t" })
        var insertion = "\n" + indent
        if before.trimmingCharacters(in: .whitespaces).hasSuffix("{") {
            insertion += "    "
        }
        insertText(insertion)
    }

    func select(line target: Int) {
        let ns = text as NSString
        var current = 1
        var location = 0
        while current < target, location < ns.length {
            let range = ns.lineRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(range)
            current += 1
        }
        let lineRange = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
        var contentEnd = NSMaxRange(lineRange)
        if contentEnd > lineRange.location, ns.character(at: contentEnd - 1) == 10 { contentEnd -= 1 }
        selectedRange = NSRange(location: lineRange.location, length: contentEnd - lineRange.location)
        scrollRangeToVisible(selectedRange)
        _ = becomeFirstResponder()
    }

    // MARK: Accessory bar

    private struct Key {
        let title: String
        let insert: String
    }

    private static let keys: [Key] = [
        Key(title: "⇥", insert: "    "),
        Key(title: "{", insert: "{"), Key(title: "}", insert: "}"),
        Key(title: "(", insert: "("), Key(title: ")", insert: ")"),
        Key(title: "[", insert: "["), Key(title: "]", insert: "]"),
        Key(title: ";", insert: ";"), Key(title: "=", insert: " = "),
        Key(title: "+", insert: " + "), Key(title: "-", insert: " - "),
        Key(title: "*", insert: " * "), Key(title: "/", insert: " / "),
        Key(title: ".", insert: "."), Key(title: ",", insert: ", "),
        Key(title: "<", insert: " < "), Key(title: ">", insert: " > "),
        Key(title: "float", insert: "float "), Key(title: "float2", insert: "float2("),
        Key(title: "float3", insert: "float3("), Key(title: "float4", insert: "float4("),
        Key(title: "u.time", insert: "u.time"), Key(title: "u.touch", insert: "u.touch"),
        Key(title: "uv", insert: "uv"), Key(title: "p", insert: "p"),
    ]

    private func makeAccessoryBar() -> UIView {
        let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 320, height: 54), inputViewStyle: .keyboard)
        bar.autoresizingMask = [.flexibleWidth]

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        let dismiss = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            _ = self?.resignFirstResponder()
        })
        dismiss.setImage(UIImage(systemName: "keyboard.chevron.compact.down"), for: .normal)
        dismiss.translatesAutoresizingMaskIntoConstraints = false

        bar.addSubview(scroll)
        bar.addSubview(dismiss)
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            dismiss.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            dismiss.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            dismiss.widthAnchor.constraint(equalToConstant: 44),
            scroll.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: dismiss.leadingAnchor, constant: -8),
            scroll.topAnchor.constraint(equalTo: bar.topAnchor, constant: 6),
            scroll.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])

        for key in Self.keys {
            var config = UIButton.Configuration.gray()
            config.title = key.title
            config.cornerStyle = .medium
            config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.monospacedSystemFont(ofSize: 16, weight: .medium)
                return outgoing
            }
            let insert = key.insert
            let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                self?.insertText(insert)
            })
            stack.addArrangedSubview(button)
        }
        return bar
    }
}
