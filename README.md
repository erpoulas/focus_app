# Blocker

A small macOS menu bar app that blocks distracting websites and apps while you focus.

Built for personal use on one Mac: no App Store, accounts or analytics. Everything stays on your computer.

## What it does

- **Focus sessions** — click *Start Focusing* and chosen sites and apps are blocked until the timer ends.
- **Website blocking in Safari and Chrome** — a blocked page is replaced with a blank one within about a second. Rules like `reddit.com` (with subdomains), `youtube.com/shorts` (part of a site) and `*.tumblr.com` (subdomains only) are supported, plus an *always allowed* list (for example `instagram.com/direct`).
- **App blocking** — chosen apps are closed when a session starts and again if reopened.
- **Schedules** — block automatically on chosen days and times, including overnight (say 23:00–07:00).
- **Daily time limits** — for example, 5 minutes of a site per hour and 20 minutes per day.
- **One YouTube Short at a time in Safari**: you can open a Short, but swiping to the next one blanks the page, even outside sessions. Blocks and time limits still apply.
- **Hard to cheat** — a session survives quitting, force-quitting and restarts; Quit is hidden during a block; ending early means typing a random 60-character code (pasting is turned off).

Everything is set up in a simple **Settings** window.

## Requirements

- macOS 14 or later
- Xcode (to build it)

## Install

1. Download or clone this repository.
2. Double-click **Install Blocker.command**.

This builds Blocker, signs it with a certificate created on your Mac, copies it to Applications and starts it. A ✋ appears in the menu bar, and Blocker opens by itself when you log in.

The first time you block a site, macOS asks whether Blocker may control Safari or Chrome. Click **Allow**.

## Use

Click ✋ in the menu bar:

- **Start Focusing** begins a session.
- **Settings…** sets blocked sites and apps, session length, schedule and time limits.
- During a block, **Emergency Exit…** ends it early, once you type the code shown.

## Uninstall

Double-click **Uninstall Blocker.command**. It won't run during a block; end the block first with Emergency Exit.

## Good to know

- Only Safari and Chrome are covered, not other browsers.
- A blocked app that's force quit loses unsaved work.
- This is a speed bump, not a lock. As the Mac's admin you can always get around it (changing the clock, turning it off in Login Items and so on). The point is to make giving in take deliberate effort.

## Quieter YouTube (optional)

`~/Documents/quiet-youtube/quiet.css` hides the home feed, related videos, Shorts and end-screen suggestions (comments stay visible). Choose it in Safari > Settings > Advanced > Style sheet.

`./quiet-youtube/install.sh` adds a weekly check that sends a notification if a YouTube redesign breaks it; `./quiet-youtube/uninstall.sh` removes the check.

## For developers

- `BlockerCore/` holds the logic (rule matching, schedules, sessions, time limits) with unit tests: `./scripts/test.sh`
- `Blocker/` is the SwiftUI menu bar app.
- `./scripts/build.sh` builds; `./scripts/install.sh` builds and installs.
- Settings live in `~/.config/blocker/config.json`.
