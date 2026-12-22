<div align="center">
  <h1>AppDeck</h1>

  <p><b>A fast, native macOS app launcher built with SwiftUI &amp; AppKit.</b><br>
  Organize apps with category tabs, iOS-style folders, smart merging, cross-tab search, an internal staging Trash, and trackpad gestures.</p>

  <p><b>English</b> | <a href="README_CN.md">简体中文</a></p>
  <p><a href="#-screenshots">Screenshots</a> · <a href="#-highlights">Highlights</a> · <a href="#-shortcuts--gestures">Shortcuts &amp; Gestures</a> · <a href="#-quick-start">Quick Start</a> · <a href="#-configuration">Configuration</a> · <a href="#-project-structure">Project Structure</a></p>
</div>

---

## 📸 Screenshots

<p align="center">
  <img src="docs/screenshots/main-grid.png" alt="AppDeck Main Grid" width="88%">
</p>
<p align="center"><sub>Main grid view with category pill tabs, pinned apps, and smart-merged folders</sub></p>

<p align="center">
  <img src="docs/screenshots/internal-trash.png" alt="AppDeck Internal Trash" width="49%">
  <img src="docs/screenshots/search-chips.png" alt="AppDeck Search Suggestions" width="49%">
</p>
<p align="center"><sub>In-window AppDeck Trash overlay (left) &amp; cross-tab search with suggestion chips (right)</sub></p>

## ✨ Highlights

- **Pure Swift, zero third-party dependencies.** Built with SwiftUI, AppKit, UniformTypeIdentifiers, CryptoKit, and CoreServices. Compiles into a standalone `.app` bundle with `./build.sh`.
- **Category tabs &amp; pinned/recent views.** Switch smoothly between **Pinned**, **All**, custom categories, **Uncategorized**, and **Hidden**. Newly installed apps are tracked automatically and sorted first in **All** for 7 days.
- **Cross-tab search with inline autocomplete &amp; chips.** Typing searches across all non-hidden tabs simultaneously, shows inline ghost autocomplete and suggestion pills, turns the top match into a filter chip on the first `Return`, and launches the top matched app on the second `Return`.
- **iOS-style drag, jiggle &amp; folder management.** Long-press an app to enter jiggle mode, drag with a pointer-following floating icon (zero ghosting), hover over another app or folder to preview a folder pocket, and click blank space or press `Esc` to exit organizing.
- **Internal AppDeck Trash with single-prompt batch delete.** Click the top-left `×` badge in jiggle mode to fly apps into AppDeck's internal staging Trash with zero popups or password prompts. Emptying Trash runs one administrator-privileged `/bin/rm -rf --` command to permanently delete the entire batch with a single password prompt (protected system directories and `AppDeck.app` itself are skipped).
- **System-following localization (`en` / `zh-Hans`).** Automatically follows macOS system language with English (`en`) as the default fallback, including dynamic translation for the 6 built-in default category names saved in `config.json`.
- **Smart auto-merging.** Supports visual icon matching (content-bounds cropped `CGContext` comparison) and name-family merging (including CamelCase boundary detection), toggled via the `⌘` Shift layer in the **More** menu.
- **Trackpad &amp; TrackballPad gestures.** Supports two-finger/three-finger horizontal swipe to switch tabs, three-finger tap to pin/unpin the item under the cursor, and built-in distributed notification bridging for [TrackballPad](https://github.com/r7780120-art/TrackballPad).
- **Hold `⌘Q` to quit.** Prevents accidental quitting by requiring a brief 0.85 s hold on `Command + Q` to exit.

## ⌨️ Shortcuts &amp; Gestures

| Action | Input | Behavior |
|---|---|---|
| **Form search chip / launch app** | `Return` | 1st press turns the typed query (or top autocomplete match) into a filter chip; 2nd press launches the top matched app |
| **Switch category tabs** | Two-finger / three-finger swipe left or right | Moves to the next or previous tab (`Pinned`, `All`, categories, `Uncategorized`) |
| **Pin / unpin item** | Three-finger tap | Pins or unpins the app or folder under the pointer (also works via TrackballPad bridge) |
| **Show Name Smart Merge** | Hold `⌘` in the More menu | Slides to the alternate toggle layer |
| **Organize / jiggle mode** | Long-press an app icon | Drag to merge/categorize or click `×` to fly an app into AppDeck Trash; click blank space or press `Esc` to exit |
| **Close Trash overlay** | Click outside or press `Esc` | Dismisses the in-window AppDeck Trash panel |
| **Quit AppDeck** | Hold `⌘Q` (0.85 s) | Terminates AppDeck cleanly |

## 🚀 Quick Start

### Download a prebuilt app

Download the latest `AppDeck-vX.Y.Z-macOS-arm64.zip` from the **Releases** page on this repository, unzip it, and move `AppDeck.app` to `/Applications`. The prebuilt app requires **macOS 13.0 or later** on **Apple Silicon (`arm64`)** and is ad-hoc signed (not notarized).

If macOS Gatekeeper warns that the app cannot be opened, run:

```bash
xattr -cr /Applications/AppDeck.app
```

or allow it in **System Settings › Privacy & Security**.

### Build from source

Requires **macOS 13.0 or later** (Apple Silicon) and Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/r7780120-art/AppDeck.git
cd AppDeck

# Build and ad-hoc sign into build/AppDeck.app
./build.sh

# Build, install to /Applications/AppDeck.app, and launch
./build.sh --install
```

The build script compiles all Swift sources under `src/`, copies `src/Info.plist` and all `src/*.lproj` localization bundles, and applies an ad-hoc code signature verified with `codesign --verify --deep --strict`.

## ⚙️ Configuration

User configuration is stored at:

```text
~/Library/Application Support/AppDeck/config.json
```

| Key | Default | Description |
|---|---|---|
| `categories` | `[]` | Custom category tabs (`id`, `name`, `symbolName`, `appIDs`) |
| `folders` | `[]` | Manual and auto-merged folders (`coverAppID`, `defaultAppID`, `isAutoMerged`, `autoMergeKind`, `isPinned`) |
| `pinnedAppIDs` | `[]` | Apps pinned to the Pinned tab |
| `hiddenAppIDs` | `[]` | Apps moved to the Hidden view |
| `stagedDeleteAppIDs` | `[]` | Apps staged inside AppDeck's internal Trash awaiting batch deletion |
| `isFullScreen` | `false` | Full-screen presentation toggle |
| `gridDensity` | `"standard"` | Grid layout density: `"compact"`, `"standard"`, or `"large"` |
| `autoMergeSameIcon` | `true` | Automatically group apps with visually identical icons |
| `autoMergeByName` | `false` | Automatically group apps sharing a name prefix / CamelCase family |
| `customAppPaths` | `[]` | Extra app paths added manually (e.g. via drag-and-drop) |
| `recentAppIDs` | `[]` | Recently opened app IDs |
| `knownAppIDs` / `newlyInstalledAt` | `[]` / `{}` | Tracks newly installed apps so they appear first in **All** |

## 📁 Project Structure

```text
AppDeck/
├── src/
│   ├── AppDeckApp.swift            # Window lifecycle, hold ⌘Q, swipe & global event handling
│   ├── AppScanner.swift            # Application bundle discovery (including wrapped iOS/iPadOS apps)
│   ├── AppStore.swift              # State, filtering, folders, internal Trash & persistence
│   ├── ContentView.swift           # SwiftUI UI, search bar, tab pills, drag/jiggle & overlays
│   ├── IconCache.swift             # Async icon caching & CGContext content-cropped similarity matching
│   ├── Info.plist                  # Bundle metadata & declared localizations (com.local.AppDeck)
│   ├── Localization.swift          # L() helper for system-following localization
│   ├── Models.swift                # Codable data models & config schema
│   ├── ThreeFingerTapManager.swift # Multitouch three-finger tap handling
│   ├── TrackballPadBridge.swift    # Distributed notification bridge for TrackballPad gestures
│   ├── en.lproj/                   # English strings (default fallback)
│   └── zh-Hans.lproj/              # Simplified Chinese strings
├── docs/screenshots/               # README preview screenshots
├── build.sh                        # Compile, bundle localizations, ad-hoc sign & optional --install
├── CHANGELOG.md                    # Bilingual release changelog
├── README.md                       # English documentation (default)
└── README_CN.md                    # Simplified Chinese documentation
```

## 🔧 Notes

- **TrackballPad integration:** `TrackballPadBridge.swift` listens for the `com.trackballpad.gesture` distributed notification, mapping 3-finger taps to pin/unpin and 2/3-finger left/right swipes to tab switching while keeping native trackpad handling intact.
- **Privacy:** All data stays local in `~/Library/Application Support/AppDeck/config.json`. No analytics, telemetry, or external network requests are performed.
