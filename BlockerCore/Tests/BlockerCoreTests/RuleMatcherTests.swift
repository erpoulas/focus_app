import Testing
@testable import BlockerCore

private func blocked(_ url: String, sites: [String], allow: [String] = []) -> Bool {
    RuleMatcher.isBlocked(url, sites: sites, allow: allow)
}

@Suite("Domain rules")
struct DomainRuleTests {
    @Test func matchesApex() {
        #expect(blocked("https://reddit.com/", sites: ["reddit.com"]))
    }

    @Test func matchesSubdomains() {
        #expect(blocked("https://www.reddit.com/r/swift", sites: ["reddit.com"]))
        #expect(blocked("https://old.reddit.com/", sites: ["reddit.com"]))
        #expect(blocked("https://a.b.reddit.com/", sites: ["reddit.com"]))
    }

    @Test func doesNotMatchLookalikes() {
        #expect(!blocked("https://notreddit.com/", sites: ["reddit.com"]))
        #expect(!blocked("https://reddit.com.evil.net/", sites: ["reddit.com"]))
        #expect(!blocked("https://reddit.co/", sites: ["reddit.com"]))
    }

    @Test func ignoresCasePortTrailingDotAndHttp() {
        #expect(blocked("HTTPS://WWW.Reddit.COM/", sites: ["reddit.com"]))
        #expect(blocked("http://reddit.com:8080/x", sites: ["reddit.com"]))
        #expect(blocked("https://reddit.com./", sites: ["reddit.com"]))
        #expect(blocked("https://reddit.com/", sites: ["Reddit.com"]))
    }

    @Test func ruleMayIncludeSchemeOrWww() {
        #expect(blocked("https://reddit.com/", sites: ["https://www.reddit.com"]))
        #expect(blocked("https://old.reddit.com/", sites: ["www.reddit.com/"]))
    }

    @Test func onlyLooksAtTheHostNotQueryOrUserinfo() {
        #expect(!blocked("https://google.com/search?q=reddit.com", sites: ["reddit.com"]))
        #expect(!blocked("https://reddit.com@evil.net/", sites: ["reddit.com"]))
        #expect(blocked("https://user@reddit.com/", sites: ["reddit.com"]))
    }

    @Test func ignoresNonWebURLs() {
        #expect(!blocked("about:blank", sites: ["reddit.com"]))
        #expect(!blocked("chrome://settings", sites: ["settings"]))
        #expect(!blocked("file:///Users/me/reddit.com/index.html", sites: ["reddit.com"]))
        #expect(!blocked("", sites: ["reddit.com"]))
        #expect(!blocked("not a url", sites: ["reddit.com"]))
    }
}

@Suite("Path prefixes")
struct PathRuleTests {
    let sites = ["reddit.com/r/videos"]

    @Test func matchesExactPathAndBelow() {
        #expect(blocked("https://reddit.com/r/videos", sites: sites))
        #expect(blocked("https://reddit.com/r/videos/", sites: sites))
        #expect(blocked("https://www.reddit.com/r/videos/comments/abc", sites: sites))
        #expect(blocked("https://reddit.com/r/videos?sort=top", sites: sites))
    }

    @Test func matchesWholeSegmentsOnly() {
        #expect(!blocked("https://reddit.com/r/videosgames", sites: sites))
    }

    @Test func doesNotMatchOtherPaths() {
        #expect(!blocked("https://reddit.com/", sites: sites))
        #expect(!blocked("https://reddit.com/r/swift", sites: sites))
        #expect(!blocked("https://reddit.com/r", sites: sites))
    }

    @Test func pathIsCaseInsensitive() {
        #expect(blocked("https://reddit.com/R/Videos", sites: sites))
    }

    @Test func trailingSlashInRuleIsIgnored() {
        #expect(blocked("https://reddit.com/r/videos/x", sites: ["reddit.com/r/videos/"]))
    }

    @Test func percentEncodedPathsAreDecoded() {
        #expect(blocked("https://reddit.com/r/%76ideos", sites: sites))
    }
}

@Suite("Wildcards")
struct WildcardRuleTests {
    @Test func matchesSubdomains() {
        #expect(blocked("https://staff.tumblr.com/", sites: ["*.tumblr.com"]))
        #expect(blocked("https://a.b.tumblr.com/", sites: ["*.tumblr.com"]))
    }

    @Test func doesNotMatchApex() {
        #expect(!blocked("https://tumblr.com/", sites: ["*.tumblr.com"]))
    }

    @Test func wwwCountsAsApexNotSubdomain() {
        #expect(!blocked("https://www.tumblr.com/", sites: ["*.tumblr.com"]))
    }

    @Test func doesNotMatchLookalikes() {
        #expect(!blocked("https://nottumblr.com/", sites: ["*.tumblr.com"]))
    }

    @Test func combinesWithPath() {
        #expect(blocked("https://x.tumblr.com/tagged/cats", sites: ["*.tumblr.com/tagged"]))
        #expect(!blocked("https://x.tumblr.com/post/1", sites: ["*.tumblr.com/tagged"]))
    }
}

@Suite("Allow list")
struct AllowRuleTests {
    @Test func allowBeatsSites() {
        let sites = ["reddit.com"], allow = ["reddit.com/r/swift"]
        #expect(!blocked("https://reddit.com/r/swift/top", sites: sites, allow: allow))
        #expect(blocked("https://reddit.com/r/videos", sites: sites, allow: allow))
    }

    @Test func allowBeatsSitesEvenWhenLessSpecific() {
        #expect(!blocked("https://reddit.com/r/videos", sites: ["reddit.com/r/videos"], allow: ["reddit.com"]))
    }

    @Test func allowSubdomain() {
        let sites = ["*.tumblr.com"], allow = ["staff.tumblr.com"]
        #expect(!blocked("https://staff.tumblr.com/", sites: sites, allow: allow))
        #expect(blocked("https://other.tumblr.com/", sites: sites, allow: allow))
    }

    @Test func instagramButNotDMs() {
        let sites = ["instagram.com"], allow = ["instagram.com/direct"]
        #expect(!blocked("https://www.instagram.com/direct/inbox/", sites: sites, allow: allow))
        #expect(!blocked("https://www.instagram.com/direct/t/1234567890/", sites: sites, allow: allow))
        #expect(blocked("https://www.instagram.com/", sites: sites, allow: allow))
        #expect(blocked("https://www.instagram.com/reels/", sites: sites, allow: allow))
        #expect(blocked("https://www.instagram.com/p/abc123/", sites: sites, allow: allow))
        #expect(blocked("https://www.instagram.com/explore/", sites: sites, allow: allow))
        #expect(blocked("https://www.instagram.com/directory/", sites: sites, allow: allow))
    }

    @Test func allowAloneBlocksNothing() {
        #expect(!blocked("https://reddit.com/", sites: [], allow: ["reddit.com"]))
    }
}

@Suite("Rule parsing")
struct RuleParsingTests {
    @Test(arguments: ["", "   ", "*", "*.", "*.com/x*", "red*it.com", "**.x.com", "a b.com", "https://"])
    func rejectsInvalid(_ text: String) {
        #expect(SiteRule(text) == nil)
    }

    @Test func invalidRulesAreSkippedNotFatal() {
        #expect(blocked("https://reddit.com/", sites: ["*", "", "reddit.com"]))
    }

    @Test func trimsWhitespace() {
        #expect(blocked("https://reddit.com/", sites: ["  reddit.com  "]))
    }
}

@Suite("Path wildcards")
struct PathWildcardTests {
    let posts = ["reddit.com/r/*/comments"]

    @Test func starMatchesOneSegment() {
        #expect(blocked("https://www.reddit.com/r/swift/comments/abc123/how_do_i/", sites: posts))
        #expect(blocked("https://old.reddit.com/r/AskReddit/comments/xyz/", sites: posts))
        #expect(blocked("https://reddit.com/r/swift/comments", sites: posts))
    }

    @Test func starNeedsASegment() {
        #expect(!blocked("https://reddit.com/r/comments", sites: posts))
        #expect(!blocked("https://reddit.com/r/", sites: posts))
    }

    @Test func otherPagesDontMatch() {
        #expect(!blocked("https://reddit.com/r/swift", sites: posts))
        #expect(!blocked("https://reddit.com/r/swift/top", sites: posts))
        #expect(!blocked("https://reddit.com/r/swift/commentsabc", sites: posts))
        #expect(!blocked("https://reddit.com/user/someone/comments", sites: posts))
    }

    @Test func starCanBeLast() {
        #expect(blocked("https://example.com/a/b", sites: ["example.com/a/*"]))
        #expect(!blocked("https://example.com/a", sites: ["example.com/a/*"]))
    }

    @Test(arguments: ["reddit.com/r/ask*", "reddit.com/r/*x/comments", "reddit.com/**"])
    func partialStarsAreInvalid(_ rule: String) {
        #expect(SiteRule(rule) == nil)
    }

    @Test func tidyKeepsStar() {
        #expect(SiteRule.tidy("https://www.reddit.com/r/*/comments/") == "reddit.com/r/*/comments")
    }
}

@Suite("Reddit: posts yes, feeds no")
struct RedditSetupTests {
    let sites = ["reddit.com"]
    let allow = ["reddit.com/r/*/comments", "reddit.com/comments"]

    @Test(arguments: [
        "https://www.reddit.com/r/swift/comments/1abc/how_do_i_use_async/",
        "https://old.reddit.com/r/AskReddit/comments/xyz/what_is/",
        "https://www.reddit.com/comments/1abc",
    ])
    func postsFromSearchOpen(_ url: String) {
        #expect(!blocked(url, sites: sites, allow: allow))
    }

    @Test(arguments: [
        "https://www.reddit.com/",
        "https://www.reddit.com/r/popular/",
        "https://www.reddit.com/r/all",
        "https://www.reddit.com/r/AskReddit/",
        "https://www.reddit.com/r/AskReddit/top/?t=day",
        "https://www.reddit.com/search/?q=swift",
        "https://www.reddit.com/user/someone/",
        "https://old.reddit.com/",
    ])
    func feedsAreBlocked(_ url: String) {
        #expect(blocked(url, sites: sites, allow: allow))
    }
}
