# Blocker

Personal macOS menu bar blocker, plus a style sheet that makes YouTube quieter in Safari. See README.md.

- Pure logic goes in `BlockerCore/` with tests (`./scripts/test.sh`); the app is in `Blocker/` (`./scripts/build.sh`).
- `./scripts/install.sh` replaces and restarts the running app. Don't run it during a block.

## YouTube

- `~/Documents/quiet-youtube/quiet.css`: the style sheet Safari loads. Not in this repo.
- `quiet-youtube/`: the weekly self-check. `install.sh` sets it up; `check.sh` runs it now.
- Installed copy and log: `~/Library/Application Support/QuietYouTube/` (`check.log`). The weekly job reads a copy of the CSS there because macOS doesn't let launchd jobs open `~/Documents`. `check.sh` refreshes that copy.
- One Short at a time (swiping blanks the tab): `BlockerCore/Sources/BlockerCore/ShortsGuard.swift`, called from `BrowserWatcher.swift`. Don't redirect `/shorts/ID` to `/watch?v=ID`: YouTube sends signed-in people straight back, which signed-out tests don't show, and `/embed/ID` opened directly gives Error 153.

### Fix YouTube

When asked to "fix YouTube":

1. **Run the check:** `./quiet-youtube/check.sh`. Note which features say `BROKEN` and on which page. `skipped` means a network or consent problem, not a broken selector: try again later instead of editing.
2. **Inspect the live page.** Load the page named in the failure with the pinned Playwright WebKit and look at the real elements. Don't write selectors from memory:
   `PLAYWRIGHT_BROWSERS_PATH=~/Library/Application\ Support/QuietYouTube/browsers ~/Library/Application\ Support/QuietYouTube/venv/bin/python your-script.py`
   Don't take screenshots while a video plays (they hang), and don't await `video.play()`.
3. **Update only the broken selector** in `~/Documents/quiet-youtube/quiet.css`. Leave the other rules and all `[names]` alone; the check finds rules by those names.
   - Prefer custom element names and link patterns like `a[href^="/shorts"]`. Avoid generated class names and visible text. The player is the exception: it only has `ytp-` classes.
   - Every selector must name something only YouTube has, because Safari applies the file to all sites.
   - Never hide the player, search, subscriptions, playlists, channel pages or comments (the user wants comments shown).
4. **Rerun the check** until nothing is `BROKEN`. Then ask the user to restart Safari and look.

If the CSS is fine and the check itself is out of date (for example a must-show selector was renamed), fix `quiet-youtube/check.py` instead and say so. The home feed, the Subscriptions Shorts shelf and other signed-in pages can't be checked signed out: ask the user what they see.
