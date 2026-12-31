import Foundation

/// Decides when each word of the captions fades in. Words already on screen stay visible when the text around them is corrected.
struct WordReveal {
    static let fadeDuration: TimeInterval = 0.3
    private static let longestGap: TimeInterval = 0.09
    /// New words are spread over at most this time, so captions never fall behind the speaker.
    private static let longestQueue: TimeInterval = 0.6

    private(set) var words: [NSRange] = []
    private var startTimes: [TimeInterval] = []
    private var lines: [Substring] = []

    mutating func update(text: String, now: TimeInterval) {
        let newLines = text.split(separator: "\n")
        if text.isEmpty {
            startTimes = []
        } else if let first = newLines.first, let dropped = lines.firstIndex(of: first), dropped > 0 {
            let count = Self.wordRanges(in: lines[..<dropped].joined(separator: "\n")).count
            startTimes.removeFirst(min(count, startTimes.count))
        }
        lines = newLines
        words = Self.wordRanges(in: text)

        let added = words.count - startTimes.count
        guard added > 0 else { return }
        let gap = min(Self.longestGap, Self.longestQueue / Double(added))
        var start = max(now, (startTimes.last ?? 0) + gap)
        start = min(start, now + Self.longestQueue)
        for _ in 0..<added {
            startTimes.append(start)
            start += gap
        }
    }

    func opacity(ofWord index: Int, now: TimeInterval) -> Double {
        let progress = min(max((now - startTimes[index]) / Self.fadeDuration, 0), 1)
        return 1 - (1 - progress) * (1 - progress)
    }

    /// Each range runs to the start of the next word, so punctuation appears together with its word.
    private static func wordRanges(in text: String) -> [NSRange] {
        let string = text as NSString
        var starts: [Int] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            starts.append(range.location)
        }
        guard !starts.isEmpty else { return [] }
        starts[0] = 0
        return zip(starts, starts.dropFirst() + [string.length]).map { NSRange(location: $0, length: $1 - $0) }
    }
}
