# AGENTS.md

HDrezka: a SwiftUI client of the HDRezka site for iPhone, iPad and Mac, rebuilt from the 1.6.0 IPA and improved since.
Sources in `app/HDrezka/`, tests in `app/HDrezkaTests/`, the XcodeGen spec in `app/project.yml`. Product intent is in
`PRODUCT.md`, the design system in `DESIGN.md`, the backlog and history in `re/IMPROVEMENTS.md` (Russian).

## Build and test
- `cd app && ./regen.sh` regenerates the git-ignored `HDrezka.xcodeproj`; run it after adding or removing a file.
- `app/build.sh <tag> [test]` builds or tests the iOS app; `PLATFORM=mac app/build.sh <tag> [test]` the Mac target.
  `ONLY=Class` or `ONLY=Class/testName` narrows a run. Without `SIM_ID`, iOS tests run on a throwaway simulator named
  `hdrezka-tests`. Never point tests at a simulator that holds a real signed-in session.
- From a worktree, export `BUILD_ROOT` to the main checkout's `.build`, which holds the package checkouts in `spm/`:
  `export BUILD_ROOT="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/.build"`.
- The script prints only the tail of its log. Read every failure with
  `grep -E "error:|failed" "$BUILD_ROOT/<tag>.log"`. A Mac run uses its own tag, e.g. `pNNN-mac`.
- Mac tests read fixtures from the source tree. Under `~/Documents` that raises a macOS privacy prompt that hangs the
  run, so run them from a copy of `app/` outside `~/Documents`.
- The test scheme runs in Russian (`ru`, region `RU`).
- XCTest has no default timeout: give every wait in a test a bounded timeout.

## Rules
- Alamofire 5.8.0 and SwiftSoup 2.6.1 are pinned on purpose: newer versions change how site pages parse. Builds
  never resolve packages; `app/Package.resolved` is the lockfile. No new dependencies without the owner.
- No analytics, crash reporting or telemetry. No credits or links of the original app's authors.
- Bundle IDs stay: `me.keet.HDRezka` (data compatibility), `me.keet.HDRezka.dev` for the Mac Debug build.
- Minimum systems: iOS 17.0, macOS 14.0.
- Don't change `MARKETING_VERSION` (1.6.0) or `CURRENT_PROJECT_VERSION` (570): the default User-Agent carries
  them, and the site's answers depend on it.
- UI: native components per Apple's HIG, with Liquid Glass button styles on iOS 26+ through `primaryButtonStyle()`
  and `secondaryButtonStyle()`. Over them sits the owner's Fluent layer (2026-12-12, DESIGN.md «Elevation & Depth»):
  Mica grounds, acrylic sheets, lit card edges over layered shadows, springs, the card zoom, the cascade and the
  reveal, with values in `DesignTokens.Motion`, `.Elevation` and `.Surface`, drawn by `Views/Common/Fluent.swift`.
  Draw no other chrome by hand. New user-visible strings go into all three `Localizable.strings` (`en`, `ru`, `uk`);
  Russian is the primary language.
- Comments: a `///` doc comment says why. A behaviour change against the original 1.6.0 app starts with
  `improvement:`.
- Views, networking and parsing are shared by iOS and macOS. Gate platform-only code with `#if os(...)`, as
  `app/HDrezka/Platform/` does.
- Fixtures in `app/HDrezkaTests/Fixtures/` are captured signed out. Never commit an account's cookies, history or
  watched titles.
- Don't touch `re/decompiled/`, `ipa-extracted/` or `HDRezka.ipa`.

## Git
- Never push and never run `gh`. `origin` is a public repository that receives only masked snapshots, which the
  owner publishes; this local history must not reach it. Don't merge into `dev` or `main` yourself.
- Commit messages are one imperative English sentence with no prefix (`Show «Повторить» under a listing page that failed`).
- No usernames, home paths or other machine-specific data in committed files.
