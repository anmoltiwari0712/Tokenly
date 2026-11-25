# Development handoff

- **Current milestone** Milestone 1 is complete. Await an explicit assignment for Milestone 2.
- **Last completed milestone** Milestone 1 — Project Foundation.
- **Implemented** A native macOS app target and shared scheme, a resizable SwiftUI window, 11 sidebar destinations with placeholder views, a system-aware palette, and normalized usage types.
- **Recently modified** `Tokenly.xcodeproj`, `Tokenly/App`, `Tokenly/Design/TokenlyPalette.swift`, `Tokenly/Domain/Usage.swift`, `Tokenly/Info.plist`, `scripts/build-local.sh`, and the project documentation.
- **Build and test status** The Command Line Tools build passed under Swift 6.1.2 and the macOS 15.5 SDK, targeting macOS 14.0. The bundle signature, project plist, and shared scheme XML passed validation. On macOS 26.3, the app launched as a standalone window. Mouse and arrow-key sidebar navigation, resizing, and dark and light appearance were checked. Light appearance used an isolated copy of the same app binary with Aqua forced in its bundle metadata. This milestone uses GUI smoke checks.
- **Known bugs** None found in the smoke checks.
- **Outstanding verification** Full Xcode is absent on the development Mac, so `xcodebuild` and an Xcode Run were unavailable. Native runtime testing used macOS 26.3. The Command Line Tools build confirmed the macOS 14.0 deployment target.
- **Most recent relevant commit** `Build Tokenly macOS foundation`. Run `git log -1 --format='%h %s' -- PROGRESS.md` from this checkout to get the commit hash for this handoff.

## Start Milestone 2 when assigned

1. Read the Milestone 2 entry in [TASKS.md](TASKS.md) and the Overview requirements in [PRODUCT.md](PRODUCT.md).
2. In `Tokenly/App/MainWindowView.swift`, replace the `.overview` placeholder with a dedicated Overview view and preserve placeholder navigation for the other destinations. Reuse `Tokenly/Design/TokenlyPalette.swift`.
3. Build compact reusable metrics, an interactive Swift Charts view, and date-range filters. Use deterministic local fixtures with a visible demo label. Keep demo data isolated from the normalized provider records in `Tokenly/Domain/Usage.swift`.
4. Add new Swift sources to the app target and to `scripts/build-local.sh` if they live outside its source folders. Build using [README.md](README.md). Verify range changes update the metrics and chart, then check light and dark appearance and window resizing.
5. Update the roadmap and handoff, commit only Milestone 2, and stop.
