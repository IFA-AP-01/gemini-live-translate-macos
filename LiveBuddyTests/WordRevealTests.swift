import Foundation
import Testing
@testable import LiveBuddy

@MainActor
struct WordRevealTests {
    @Test func newWordsAppearOneAfterAnother() {
        var reveal = WordReveal()
        reveal.update(text: "one two, three", now: 10)
        #expect(reveal.words.count == 3)
        #expect(reveal.opacity(ofWord: 0, now: 10.1) > reveal.opacity(ofWord: 1, now: 10.1))
        #expect(reveal.opacity(ofWord: 2, now: 10.1) == 0)
        #expect(reveal.opacity(ofWord: 2, now: 11) == 1)
    }

    @Test func correctedWordsStayVisible() {
        var reveal = WordReveal()
        reveal.update(text: "one too three", now: 10)
        reveal.update(text: "one two three four", now: 12)
        #expect(reveal.opacity(ofWord: 1, now: 12) == 1)
        #expect(reveal.opacity(ofWord: 2, now: 12) == 1)
        #expect(reveal.opacity(ofWord: 3, now: 12) == 0)
    }

    @Test func wordsThatVanishForAMomentDoNotFadeAgain() {
        var reveal = WordReveal()
        reveal.update(text: "one two three", now: 10)
        reveal.update(text: "one", now: 12)
        reveal.update(text: "one two three", now: 12)
        #expect(reveal.opacity(ofWord: 2, now: 12) == 1)
    }

    @Test func droppedOldLinesKeepNewWordsFading() {
        var reveal = WordReveal()
        reveal.update(text: "old line here.\nsecond line.", now: 10)
        reveal.update(text: "second line.\nnew words", now: 12)
        #expect(reveal.opacity(ofWord: 1, now: 12) == 1)
        #expect(reveal.opacity(ofWord: 2, now: 12) == 0)
    }

    @Test func aLongBurstStillFinishesQuickly() {
        var reveal = WordReveal()
        reveal.update(text: Array(repeating: "word", count: 60).joined(separator: " "), now: 10)
        #expect(reveal.opacity(ofWord: 59, now: 11) == 1)
    }

    @Test func textWithoutSpacesIsSplitToo() {
        var reveal = WordReveal()
        reveal.update(text: "今天我们讨论新版本。", now: 10)
        #expect(reveal.words.count > 1)
        #expect(reveal.words.last.map(NSMaxRange) == 10)
    }
}
