import Foundation

/// Small wrapper around `NSRegularExpression` (works identically on Apple platforms and Linux).
struct Rx {
    struct Match {
        let range: Range<String.Index>
        let groups: [String?]
        let groupRanges: [Range<String.Index>?]

        func group(_ index: Int) -> String? {
            index < groups.count ? groups[index] : nil
        }
    }

    let regex: NSRegularExpression

    init(_ pattern: String, caseInsensitive: Bool = true) {
        do {
            regex = try NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
        } catch {
            preconditionFailure("Invalid regex \(pattern): \(error)")
        }
    }

    func matches(in text: String) -> [Match] {
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: nsRange).compactMap { result in
            guard let range = Range(result.range, in: text) else { return nil }
            var groups: [String?] = []
            var ranges: [Range<String.Index>?] = []
            for i in 0..<result.numberOfRanges {
                let r = result.range(at: i)
                if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                    groups.append(String(text[swiftRange]))
                    ranges.append(swiftRange)
                } else {
                    groups.append(nil)
                    ranges.append(nil)
                }
            }
            return Match(range: range, groups: groups, groupRanges: ranges)
        }
    }

    func firstMatch(in text: String) -> Match? {
        matches(in: text).first
    }

    func contains(_ text: String) -> Bool {
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: nsRange) != nil
    }

    /// Replaces every match with the result of `transform`.
    func replace(in text: String, _ transform: (Match) -> String) -> String {
        let all = matches(in: text)
        guard !all.isEmpty else { return text }
        var result = ""
        var cursor = text.startIndex
        for match in all {
            result += text[cursor..<match.range.lowerBound]
            result += transform(match)
            cursor = match.range.upperBound
        }
        result += text[cursor...]
        return result
    }
}
