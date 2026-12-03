<div align="center">

# pTV for Apple platforms

Native client for [kino.pub](https://kino.pub) on macOS, iPhone, and iPad, built with SwiftUI, AppKit, UIKit, AVKit, and AVFoundation. The interface uses an Apple TV-inspired browsing experience adapted to each platform.

[![CI](https://github.com/je09/kinopub-mac-client/actions/workflows/ci.yml/badge.svg)](https://github.com/je09/kinopub-mac-client/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/je09/kinopub-mac-client?sort=semver)](https://github.com/je09/kinopub-mac-client/releases/latest)
[![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20iOS-blue)](#requirements)

🌐 **[Website](https://je09.github.io/kinopub-mac-client/)** · 📥 **[Download](https://github.com/je09/kinopub-mac-client/releases/latest)** · 📖 **[Wiki / FAQ](https://github.com/je09/kinopub-mac-client/wiki)**

</div>

> **Community project.** This is an unofficial client and is not affiliated with kino.pub. It uses
> the device-code flow and bundles no user credentials.

## Features

- Reworked Apple TV-inspired interface with full-width heroes, media shelves, and trailer previews
- Native macOS sidebar, toolbar, menus, keyboard shortcuts, Settings window, and system notifications
- Native iPhone and iPad tab navigation, touch-first detail screens, safe-area-aware player controls, and mobile settings
- Native AVKit player with fullscreen, Picture in Picture, AirPlay, stream quality and media-track controls, gesture seeking, system playback controls, and HDR support
- Catalog, collections, bookmarks, history, and Continue Watching
- Search by title, cast, and crew
- Offline MP4 downloads with native download notifications
- Sport channels with multi-source EPG
- 16 interface languages

## Screenshots

### macOS

<p align="center">
  <img src="docs/screenshots/macos/home.jpg" alt="macOS home" width="32%">
  <img src="docs/screenshots/macos/detail.jpg" alt="macOS media details" width="32%">
  <img src="docs/screenshots/macos/player.jpg" alt="macOS player" width="32%">
</p>

### iPhone and iPad

<p align="center">
  <img src="docs/screenshots/ios/home.jpg" alt="iOS home" width="23%">
  <img src="docs/screenshots/ios/detail.jpg" alt="iOS media details" width="23%">
  <img src="docs/screenshots/ios/player-fit.jpg" alt="iOS player fitted" width="23%">
  <img src="docs/screenshots/ios/player-fill.jpg" alt="iOS player filled" width="23%">
</p>

## Install

### macOS

Download the latest `.dmg` from [Releases](https://github.com/je09/kinopub-mac-client/releases/latest),
open it, and drag **pTV** to Applications. Release builds are ad-hoc signed rather than notarized;
the DMG includes a helper command for removing Gatekeeper quarantine when needed.

### iPhone and iPad

iOS builds require local signing. Open the project in Xcode, select your development team and device,
then build the `PTV` scheme. The repository does not distribute a pre-signed IPA or provisioning
profile.

An active kino.pub subscription is required on every platform. Sign in with the device code shown by
the app.

## Requirements

- macOS **14 Sonoma** or newer on Apple Silicon or Intel Mac
- iOS or iPadOS **17** or newer
- Xcode **16.4+** to build; CI verifies Xcode 16.4 and the pinned Xcode 26.6 release lane

## Building

```bash
git clone https://github.com/je09/kinopub-mac-client.git
cd kinopub-mac-client
open PTV.xcodeproj
```

Build from Xcode, or run:

```bash
# macOS
xcodebuild -project PTV.xcodeproj \
  -scheme PTV -destination 'platform=macOS' \
  -skipPackagePluginValidation build

# iOS Simulator
xcodebuild -project PTV.xcodeproj \
  -scheme PTV -destination 'generic/platform=iOS Simulator' \
  -skipPackagePluginValidation build

./scripts/build-macos.sh  # .app + zip in dist/
./scripts/build-dmg.sh    # drag-to-install DMG in dist/
```

The repository intentionally has an empty `DEVELOPMENT_TEAM`. Choose your own team locally if you
want normal signing; never commit the team identifier.

CI compiles the macOS app with a macOS 14 deployment target on the minimum-Xcode lane and runs the
full suite on the latest lane. The iOS target and all local packages share an iOS 17 deployment floor.
Dependabot checks every local package directory explicitly; the app has no remote package
dependencies beyond the test-only ViewInspector product.

## Project structure

| Package | Purpose |
|---|---|
| `PTV` | Native macOS and iOS application, views, app state, and services |
| `PTVDomain` | Provider-neutral media and playback contracts |
| `PTVUI` | Reusable SwiftUI components and image pipeline |
| `PTVKit` | Shared downloads and network utilities |
| `PTVLogging` | OSLog helpers |
| `KinoPubBackend` / `KinoPubData` | kino.pub API client and domain adapters |
| `Anime365Backend` / `Anime365Data` | Optional Anime365 API client and adapters |

## Releases

Release Please manages versions, tags, GitHub Releases, and `CHANGELOG.md` from Conventional Commits.
After a release PR is merged, the reusable Release workflow builds and uploads the ad-hoc signed zip
and DMG. Maintainers can also run that workflow manually for an existing tag to retry packaging.

## Contributing

Issues and PRs are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). Conventional Commits drive
Release Please automation.

## License

The upstream project ships no license, so this fork does not relicense it. All rights remain with
the original authors. See [SECURITY.md](SECURITY.md) for vulnerability reporting.
