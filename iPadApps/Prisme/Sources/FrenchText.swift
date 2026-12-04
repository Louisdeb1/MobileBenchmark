import Foundation

extension String {
    /// French typography: a narrow no-break space before ? ! : ; and inside « », so punctuation never wraps alone.
    var frenchSpacing: String {
        var out = self
        for mark in ["?", "!", ":", ";", "»"] {
            out = out.replacingOccurrences(of: " " + mark, with: "\u{202F}" + mark)
        }
        return out.replacingOccurrences(of: "« ", with: "«\u{202F}")
    }
}
