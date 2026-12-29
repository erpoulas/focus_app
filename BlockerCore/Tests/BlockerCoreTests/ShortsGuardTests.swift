import Testing
@testable import BlockerCore

private let a = "https://www.youtube.com/shorts/aaaaaaaaaaa"
private let b = "https://www.youtube.com/shorts/bbbbbbbbbbb"

@Suite("One Short at a time")
struct ShortsGuardTests {
    /// Feeds URLs from one tab and returns the verdict for each.
    private func swipes(_ urls: [String]) -> [Bool] {
        var g = ShortsGuard()
        return urls.map { g.isSwipe(url: $0, window: 1, tab: 1) }
    }

    @Test func watchingOneShortIsFine() {
        #expect(swipes([a, a, a]) == [false, false, false])
    }

    @Test func movingToAnotherShortIsASwipe() {
        #expect(swipes([a, b]) == [false, true])
    }

    @Test func anotherPageInBetweenStartsAfresh() {
        #expect(swipes([a, "https://www.youtube.com/@x/shorts", b]) == [false, false, false])
        #expect(swipes([a, "about:blank", b]) == [false, false, false])
    }

    @Test func afterBlankingTheNextShortIsAllowed() {
        #expect(swipes([a, b, "about:blank", b]) == [false, true, false, false])
    }

    @Test func changedQueryIsTheSameShort() {
        #expect(swipes([a, a + "?feature=share", a + "/"]) == [false, false, false])
    }

    @Test func idsAreCaseSensitive() {
        #expect(swipes(["https://youtube.com/shorts/abc", "https://youtube.com/shorts/ABC"]) == [false, true])
    }

    @Test func shortsPageResolvingToItsFirstShortIsFine() {
        #expect(swipes(["https://www.youtube.com/shorts/", a]) == [false, false])
    }

    @Test func tabsAndWindowsAreSeparate() {
        var g = ShortsGuard()
        let verdicts = [
            g.isSwipe(url: a, window: 1, tab: 1),
            g.isSwipe(url: b, window: 1, tab: 2),
            g.isSwipe(url: a, window: 2, tab: 2),
            g.isSwipe(url: b, window: 1, tab: 2),
            g.isSwipe(url: b, window: 2, tab: 2),
        ]
        #expect(verdicts == [false, false, false, false, true])
    }

    @Test func closedWindowsAreForgotten() {
        var g = ShortsGuard()
        _ = g.isSwipe(url: a, window: 1, tab: 1)
        g.keep(windows: [2])
        let swiped = g.isSwipe(url: b, window: 1, tab: 1)
        #expect(!swiped)
    }

    @Test(arguments: [
        "https://www.youtube.com/watch?v=abc", "https://www.youtube.com/@x/shorts",
        "https://www.youtube.com/shorts", "https://www.youtube.com/shorts/a/b",
        "https://notyoutube.com/shorts/abc", "https://youtube.com.evil.net/shorts/abc", "about:blank", "",
    ])
    func notAShort(url: String) {
        #expect(ShortsGuard.shortID(in: url) == nil)
    }

    @Test func mobileAddressCounts() {
        #expect(ShortsGuard.shortID(in: "https://m.youtube.com/shorts/aB3_-x") == "aB3_-x")
    }
}
