"""Checks that quiet.css still works on live, signed-out YouTube. Never edits the CSS.

Exit codes: 0 = fine (or skipped), 1 = something is broken.
Selectors come from the CSS itself, via the [names] in its comments.
"""
import argparse
import asyncio
import re
import socket
import subprocess
import sys
import time
from pathlib import Path

from playwright.async_api import Error as PlaywrightError
from playwright.async_api import async_playwright

NOT_CHECKED = [
    "Home feed videos: signed out, YouTube shows none. Only their container is checked.",
    "Shorts shelf in Subscriptions: needs an account.",
    "Shorts shelf on channels: channel pages aren't loaded.",
    "Your own subscriptions, playlists and history pages: need an account.",
    "Layouts YouTube only gives to signed-in people or test groups.",
    "Safari itself: this uses Playwright's WebKit, and can't see whether Safari has the style sheet on.",
]

# This search shows Shorts as shelves, the other as ordinary rows. Which one YouTube uses can
# change, so only finding *neither* anywhere counts as broken.
SHELF_SEARCH = "https://www.youtube.com/results?search_query=funny+cats"
ROW_SEARCH = "https://www.youtube.com/results?search_query=cooking"
WATCH = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"  # has comments and end cards
HOME = "https://www.youtube.com/"
SEARCH_SHORTS = ["Shorts shelf in search", "Shorts in search results"]

VISIBLE = """e => { const r = e.getBoundingClientRect();
  return r.width > 1 && r.height > 1 && e.checkVisibility({opacityProperty: true, visibilityProperty: true}); }"""
COUNT_VISIBLE = f"s => [...document.querySelectorAll(s)].filter({VISIBLE}).length"
COUNT = "s => document.querySelectorAll(s).length"

# What a distraction looks like, written differently from the CSS so that a renamed element is
# still noticed. The pages are loaded in English, so matching "Shorts" here is safe.
SHORTS_LINKS = 'ytd-page-manager a[href^="/shorts"]'
SHORTS_NAV = '#guide a[title="Shorts"], ytd-mini-guide-renderer a[aria-label="Shorts"], ytd-app a[href="/shorts/"]'
COMMENT_LINKS = 'a[href*="&lc="]'
RELATED_LINKS = f"""() => [...document.querySelectorAll('ytd-watch-flexy a[href^="/watch"]')]
  .filter(a => !a.closest('#movie_player, ytd-playlist-panel-renderer, ytd-watch-metadata, ytd-comments'))
  .filter(a => !a.href.includes('dQw4w9WgXcQ')).filter({VISIBLE}).length"""
END_LINKS = f"""() => [...document.querySelectorAll('#movie_player a[href*="/watch"]')]
  .filter(a => !a.href.includes('v=dQw4w9WgXcQ')).filter({VISIBLE}).length"""


class Skip(Exception):
    pass


def read_rules(css):
    """{feature name: selector}"""
    found = re.findall(r"/\*\s*\[([^\]]+)\](?:(?!\*/).)*\*/\s*([^{}]+?)\s*\{", css, re.S)
    return dict(found)


class Page:
    """One loaded page and the problems found on it."""

    def __init__(self, page, rules, name=""):
        self.page, self.rules, self.name = page, rules, name
        self.broken, self.matched, self.skipped = {}, set(), []
        self.network_trouble = False
        self.waited_in_vain = False
        page.on("requestfailed", self._request_failed)

    def _request_failed(self, request):
        if "/youtubei/" in request.url and "cancel" not in (request.failure or "").lower():
            self.network_trouble = True

    async def open(self, url, css):
        try:
            response = await self.page.goto(url, wait_until="domcontentloaded", timeout=30000)
            if "consent." in self.page.url:
                await self.page.locator("form button, form input[type=submit]").first.click(timeout=5000)
                await self.page.wait_for_url(re.compile(r"^https://www\.youtube\.com/"), timeout=15000)
                response = None
        except PlaywrightError as error:
            raise Skip(str(error).splitlines()[0])
        if response and response.status >= 400:
            raise Skip(f"YouTube answered {response.status}")
        if not self.page.url.startswith("https://www.youtube.com/"):
            raise Skip(f"sent to {self.page.url.split('?')[0]}")
        await self.page.add_style_tag(content=css)

    async def until(self, script, arg=None, seconds=12):
        """Waits for a truthy result, scrolling so lazy parts load. Returns the last result.
        After one full wait finds nothing, the page has settled, so later waits are short."""
        if self.waited_in_vain:
            seconds = min(seconds, 2)
        deadline = time.monotonic() + seconds
        while True:
            result = await self.page.evaluate(script, arg)
            if result:
                return result
            if time.monotonic() > deadline:
                self.waited_in_vain = self.waited_in_vain or seconds >= 12
                return result
            await self.page.evaluate("scrollBy(0, 700)")
            await self.page.wait_for_timeout(500)

    def fail(self, feature, reason):
        self.broken.setdefault(feature, f"{reason} ({self.name} page)")

    async def rule(self, feature, required=True, seconds=12):
        selector = self.rules.get(feature)
        if not selector:
            return self.fail(feature, "its rule is missing from quiet.css")
        if await self.until(COUNT, selector, seconds):
            self.matched.add(feature)
            if await self.page.evaluate(COUNT_VISIBLE, selector):
                self.fail(feature, "found, but still visible")
        elif required:
            self.fail(feature, "its selector finds nothing")

    async def must_show(self, feature, selector):
        # Generous: these are empty until YouTube's scripts start, which is slow on a busy Mac.
        if not await self.until(COUNT_VISIBLE, selector, seconds=25):
            self.fail(feature, "hidden or missing, and it should show")

    async def must_not_show(self, feature, selector):
        if await self.page.evaluate(COUNT_VISIBLE, selector):
            self.fail(feature, "visible")


async def check_search(p, sidebar):
    await p.must_show("Search box", 'input[name="search_query"]')
    await p.must_show("Search results", 'ytd-search a[href^="/watch"]')
    await p.must_show("Subscriptions link", 'a[href="/feed/subscriptions"]')
    await p.rule(sidebar)
    for _ in range(4):
        await p.page.evaluate("scrollBy(0, 1500)")
        await p.page.wait_for_timeout(800)
    for feature in SEARCH_SHORTS:
        await p.rule(feature, required=False, seconds=1)
    await p.must_not_show("Shorts in search", SHORTS_LINKS)
    await p.must_not_show(sidebar, SHORTS_NAV)


async def check_home(p):
    # The search box is checked on the other pages; here it sometimes loads late or not at all.
    await p.rule("Home feed")


async def check_watch(p):
    await p.must_show("Player", "#movie_player video")
    await p.must_show("Search box", 'input[name="search_query"]')
    for feature in ["Related videos", "Comments", "Comments panel"]:
        await p.rule(feature)
    for _ in range(4):
        await p.page.evaluate("scrollBy(0, 700)")
        await p.page.wait_for_timeout(500)
    if await p.page.evaluate(RELATED_LINKS):
        p.fail("Related videos", "visible")
    await p.must_not_show("Comments", COMMENT_LINKS)
    await check_end_screen(p)


async def check_end_screen(p):
    video = "document.querySelector('#movie_player video')"
    await p.page.evaluate(f"() => {{ const v = {video}; v.muted = true; v.play().catch(() => {{}}); }}")
    ready = f"() => {video}.readyState >= 2 && {video}.duration > 60 && !document.querySelector('#movie_player.ad-showing')"
    if not await p.until(ready, seconds=20):
        p.skipped.append("end screen (the video didn't play)")
        return

    async def seek(from_end):
        await p.page.evaluate(f"s => {{ const v = {video}; v.currentTime = v.duration - s; }}", from_end)

    await seek(9)
    await p.rule("End cards", seconds=6)
    if await p.page.evaluate(END_LINKS):
        p.fail("End cards", "visible")
    await seek(0.5)
    if not await p.until("() => !!document.querySelector('#movie_player.ended-mode')", seconds=10):
        p.skipped.append("end screen (the video didn't reach its end)")
        return
    await p.rule("Up next countdown", seconds=5)
    # Cancelling autoplay shows the suggestions people with autoplay off get.
    await p.page.evaluate("() => document.querySelector('.ytp-autonav-endscreen-upnext-cancel-button')?.click()")
    await p.rule("End-screen wall", seconds=5)
    await p.rule("End-screen grid", seconds=5)
    if await p.page.evaluate(END_LINKS):
        p.fail("End screen", "suggestions visible")


PAGES = {
    "search (shelves)": (SHELF_SEARCH, 1440, lambda p: check_search(p, "Shorts in sidebar")),
    "search (rows)": (ROW_SEARCH, 1000, lambda p: check_search(p, "Shorts in mini sidebar")),
    "watch": (WATCH, 1440, check_watch),
    "home": (HOME, 1440, check_home),
}


async def run_page(browser, name, css, offline):
    url, width, check = PAGES[name]
    context = await browser.new_context(
        viewport={"width": width, "height": 1000}, locale="en-US", offline=offline)
    # Records "reject all" so European consent pages don't appear; open() handles them if they do.
    await context.add_cookies([{"name": "SOCS", "value": "CAI", "domain": ".youtube.com", "path": "/"}])
    p = Page(await context.new_page(), read_rules(css), name)
    p.page.set_default_timeout(15000)
    try:
        await p.open(url, css)
        await asyncio.wait_for(check(p), 75)
        if p.broken and p.network_trouble:
            raise Skip("the connection dropped part-way")
    except Skip as error:
        p.broken, p.skipped = {}, [str(error)]
    except (PlaywrightError, asyncio.TimeoutError) as error:
        # Keep whatever was already found broken: running out of time must not hide it.
        p.skipped.append("stopped early: " + (str(error).splitlines() or ["took too long"])[0])
    await context.close()
    return p


async def run(css, offline):
    async with async_playwright() as playwright:
        browser = await playwright.webkit.launch()

        async def one(name):
            first = await run_page(browser, name, css, offline)
            if not first.broken:
                return first
            # YouTube varies from load to load, so only what fails twice counts as broken.
            second = await run_page(browser, name, css, offline)
            second.broken = {f: why for f, why in second.broken.items() if f in first.broken}
            return second

        results = dict(zip(PAGES, await asyncio.gather(*map(one, PAGES))))
        await browser.close()
    return results


def notify(message):
    script = 'on run argv\ndisplay notification (item 1 of argv) with title "Quiet YouTube needs a fix"\nend run'
    subprocess.run(["osascript", "-e", script, message], check=False)


def wait_for_network(minutes=5):
    """A weekly run often starts as the Mac wakes, before Wi-Fi is back."""
    for _ in range(minutes * 6):
        try:
            socket.create_connection(("www.youtube.com", 443), timeout=5).close()
            return
        except OSError:
            time.sleep(10)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--css", type=Path, required=True)
    parser.add_argument("--weekly", action="store_true", help="wait for the network, and notify on failure")
    parser.add_argument("--offline", action="store_true", help="pretend there's no network (for testing)")
    args = parser.parse_args()
    if args.weekly:
        wait_for_network()

    print(time.strftime("%Y-%m-%d %H:%M"))
    results = asyncio.run(run(args.css.read_text(), args.offline))
    broken = {}
    for name, p in results.items():
        for reason in p.skipped:
            print(f"  skipped  {name}: {reason}")
        broken.update(p.broken)
    searches = [p for name, p in results.items() if name.startswith("search")]
    if not any(p.skipped for p in searches) and not any(p.matched & set(SEARCH_SHORTS) for p in searches):
        broken.setdefault("Shorts in search", "neither selector finds anything")

    for feature in sorted(set().union(*(p.matched for p in results.values())) - set(broken)):
        print(f"  ok       {feature}")
    for feature, reason in broken.items():
        print(f"  BROKEN   {feature}: {reason}")
    if not args.weekly:
        print("Can't be checked signed out:")
        for item in NOT_CHECKED:
            print(f"  - {item}")
    if broken and args.weekly:
        notify("Broken: " + ", ".join(broken))
    return 1 if broken else 0


if __name__ == "__main__":
    sys.exit(main())
