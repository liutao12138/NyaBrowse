# Nya Browser

A HarmonyOS browser — single-page architecture, native feel, on-page video sniffing, running on phone / tablet / 2in1.

![Icon](home/src/main/resources/base/media/startIcon.png)

[中文](README.md) | [English](README_EN.md)

## Features

- **Native-feel UI**: a single-row title bar, card-style tabs, and a scroll-driven top-bar auto-hide; the new-tab page is a large search box plus round icon tiles.
- **Video sniffer**: DOM / XHR / fetch hooks sniff page videos and play them inline via the `MeowVideoPlayer` overlay — no jumping to third-party pages.
- **Redirect guard**: `redirectGuard` intercepts loop redirects (same URL within 3s), long redirect chains (more than 6 navigations in 12s) and external schemes (mailto / tel / intent...), asking "网页尝试跳转！" before a page silently hijacks the tab.
- **Incognito mode**: effective from the first `onPageBegin`; no sniffed videos recorded in incognito tabs, third-party cookies disabled while any incognito tab exists, and webstate files purged on close.
- **Bookmarks / history / downloads**: persisted locally through TaskPool + fastbuffer, keeping the main thread free.
- **Foldable & multi-window**: one consistent top row in both folded and unfolded states; supports 2in1 and free-form windows with multiple instances.
- **Customizable**: the address bar can be focused or always visible; a button-slot system lets you rearrange the title bar, the More panel and more.

## Tech Stack

- **ArkTS + ArkUI** with state management V2 (`@ObservedV2` / `@Trace` / `AppStorageV2`)
- Single-page architecture: everything is dialogs (`Woof*`) and tabs (`meowTabsBunch`) — no router pages
- Internal `CatsTypicalFramework`: lifecycle orchestration, state wiring, utilities
- Feature hosts: `hosts/app` (tabs / downloads / scratchboard), `hosts/system` (dialogs / performance / windows), `hosts/userdata` (bookmarks / history / shortcuts / settings)

Directory responsibilities, state-wiring rules and development conventions live in [AGENTS.md](AGENTS.md).

## Build

Requirements: DevEco Studio + HarmonyOS SDK (targetSdk 26.0.1 / compatibleSdk 26.0.0).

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

## Install & Run

```bash
# Device / emulator (hdc lives under the SDK toolchains)
hdc tconn <device IP>:<wireless debug port>
hdc -t <device> app install -r home-default-signed.hap
hdc -t <device> shell aa start -a EntryAbility -b meow.liny.browser.nya
```

## Version & License

- Bundle name `meow.liny.browser.nya`, current version **2.2.0** (`AppScope/app.json5`).
- Supported devices: phone, tablet, 2in1.

## Credits

Re-built on top of [awaLiny2333/LinysBrowser_NEXT](https://github.com/awaLiny2333/LinysBrowser_NEXT) (Liny's Nya 2.0) — the upstream architecture and code are the foundation of everything here. Upstream performance benchmarks live in [BENCHMARKS](previews/BENCHMARKS.md).