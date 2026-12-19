# Nya Browser

A HarmonyOS browser, re-built on top of [awaLiny2333/LinysBrowser_NEXT](https://github.com/awaLiny2333/LinysBrowser_NEXT) (Liny's Nya 2.0).

![Icon](home/src/main/resources/base/media/startIcon.png)

[中文](README.md) | [English](README_EN.md)

## About This Repository

This repository is a personal fork of Liny's Nya, carrying a large set of local enhancements on top of upstream 2.0:

- **Rebrand**: the app is now **Nya / 喵览** (bundle name `meow.liny.browser.nya`).
- **UI overhaul**: native Huawei-browser style — a single-row title bar, card-style tabs, scroll-driven top-bar auto-hide, and a new-tab page with a large search box plus round icon tiles.
- **Video sniffer**: DOM/XHR/fetch hooks sniff page videos and play them inline via the `MeowVideoPlayer` overlay; fixes DPlayer's AbortError on ArkWeb (a play() retry watchdog) and adds a playback probe for easier diagnosis.
- **Redirect guard**: `redirectGuard` intercepts loop redirects (same URL within 3s), long redirect chains (more than 6 navigations in 12s), and external schemes (mailto/tel/intent...), asking "网页尝试跳转！" before a page silently hijacks the tab.
- **Slimmed UI**: the More panel keeps only Bookmarks / History / Downloads / Find in Page / Settings; tab switching has its own sheet; the address bar can be focused or always-visible.
- **Incognito fixes**: incognito flag set at tab construction (effective from the first onPageBegin), no sniffed videos recorded in incognito tabs, third-party cookies disabled while any incognito tab exists, and webstate files purged on close.
- **Foldable support**: a single top row in both folded and unfolded states; the address bar stays elastic so buttons are never pushed off-screen when narrow.

## Tech Stack

- **ArkTS + ArkUI** with state management V2 (`@ObservedV2` / `@Trace` / `AppStorageV2`)
- Single-page architecture: everything is dialogs (`Woof*`) and tabs (`meowTabsBunch`) — no router pages
- Internal `CatsTypicalFramework`: lifecycle orchestration, state wiring, utilities
- TaskPool / fastbuffer for bookmark and history I/O, keeping the main thread free
- Multi-window support (2in1 / free-form windows)

Development conventions and architecture details live in [AGENTS.md](AGENTS.md).

## Build

Requirements: DevEco Studio + HarmonyOS SDK (target API 26).

```bash
# Environment variables
DEVECO_SDK_HOME=<SDK path>
JAVA_HOME=<DevEco Studio>/jbr   # with jbr/bin on PATH

# Build a debug HAP
# Output: home/build/default/outputs/default/home-default-signed.hap
hvigorw clean assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

> ⚠️ Two product flavors: `default` (HarmonyOS) and `ohos` (OpenHarmony), one module `home`.
> Changing the bundle name or building for the first time requires re-generating the auto-signing profile in DevEco.

## Relationship to Upstream

- Upstream: [awaLiny2333/LinysBrowser_NEXT](https://github.com/awaLiny2333/LinysBrowser_NEXT) (the original README, 2.0 migration notes and performance benchmarks live there)
- Performance comparison: [BENCHMARKS](previews/BENCHMARKS.md) (measured by upstream's author)
- All local changes after upstream's latest commit (2026-12-11) live on `master` in this repository.

## Credits

- **Liny** (awaLiny2333) and the upstream project — the foundation of everything here.
- Upstream benchmark data was produced by Liny on a MateBook Fold.