# Continuous integration

Workflows live in `.github/workflows/`. Every action is pinned to a commit SHA, every
workflow runs with `contents: read`, and a fork pull request gets the same read-only token.
TestFlight's tag job, Release's tag/description jobs, Tag release's job and Web player's release job
use `contents: write` without signing secrets.
CI and iOS build skip a pull request or push that changes only `docs/` or Markdown files, so docs
merge without waiting on runners. iOS build skips one that changes only `WebPlayer/` too, so the web
player starts no TestFlight upload. Pull-request checks use no secrets. The TestFlight workflow,
which runs for pushes to `main` and when started by hand, uses repository secrets for Apple
signing and upload, as described in `docs/testflight.md`. What's New uses only the App Store
Connect key, with `contents: read`, and refuses to run from a branch other than `main`.

## Implemented

| Workflow | Job | What it runs |
|---|---|---|
| `ci.yml` | Package tests and headless SameBoy | `swift test` on the whole EmulatorKit package, which covers layers L1 to L3 of `docs/acceptance-matrix.md`, then `Scripts/test-sameboy-bridge-linux.sh`. A new test target runs without any change to the workflow |
| `ci.yml` | Toolchain detection matches gbtoolsid | `Scripts/test-toolchain-detection-differential.sh`: builds gbtoolsid at the ported revision, checks `GBToolsIDData.swift` regenerates unchanged, and requires the Swift port to match it on gbtoolsid's test ROMs and on generated ROMs |
| `ci.yml` | Repository hygiene | `Scripts/verify-repo-hygiene.sh` (no tracked game images, saves or generated Xcode projects; the ROMs in `TestROMs/roms/` are allowed only when `TestROMs/manifest.json` lists them with a matching SHA-256; every required-reason API the code uses is declared in the privacy manifest), `shellcheck` at error severity, the No-Intro generator's tests, a warning when the bundled No-Intro data is more than 90 days old, verification that third-party notices name every pinned dependency, tests for shared-file UI path selection, and tests for the App Store What's New script, which also check every text in `docs/app-store/whats-new/` |
| `web-player.yml` | Build and play the web player | Only for changes to `WebPlayer/`, and by hand. Builds both ZIPs with a pinned Emscripten, plays the player in headless Chromium and WebKit (`WebPlayer/tests/player.test.js`) and uploads them as `web-player`. Run on `main` with **Publish the website** checked, it also puts `WebPlayer/site/` on GitHub Pages, once the repository's Pages source is **GitHub Actions**. Run on `main` with a version in **release**, it publishes `web-player-v<version>` with both ZIPs and their SHA-256 sums, not marked as the latest release, once the tests pass. The version must match `WebPlayer/VERSION`, have a section in `WebPlayer/CHANGELOG.md`, and not be tagged already. Only that job has `contents: write` |
| `accuracy.yml` | Accuracy test ROMs | Only for changes to SameBoy, the bridge, the boot ROM script or the harness, since the pinned suites can't change a result otherwise; also by hand. Builds RGBDS for the boot ROMs, then `Scripts/test-accuracy-roms.sh`: fetches Blargg's tests and builds the Mooneye Test Suite at the commits game-boy-test-roms v7.0 uses, downloads the vibe-gb-tests v1.0.0 release checked against its SHA-256, runs each through `SameBoyBridge` on the models the app uses (DMG-B and CGB-E) with SameBoy's boot ROMs, and fails when a result differs from `Scripts/tests/accuracy-expected.txt`. After an intended change, such as a SameBoy update, `--update` rewrites that file to commit with it |
| `ios-build.yml` | Xcode build, tests and Release archive | On one `xcode-27` runner, with Xcode 27.2 selected through `DEVELOPER_DIR`: `make bootstrap`, `make build`, `Scripts/verify-privacy-manifest.sh` (lints the privacy manifest and checks the built app carries it unchanged) and `make test`; `make test-package-ios`, the `EmulatorKit-Package` scheme's tests against Apple's Foundation; and, on pull requests and runs started by hand, a Release archive for a device with signing off, with the privacy check on the archived app, so a Release-only failure shows before a TestFlight upload. The package tests and the archive run even when the app's build or tests failed. The app tests' results and attachments, among them the display filters' reference images, are uploaded as `app-test-results`. On failure, a last step repeats only the Xcode error lines in the job summary |
| `ios-build.yml` | Shared ROM and patch UI flows | Affected pull requests, runs started by hand and nightly at 07:23 UTC. Runs on `macos-26` with its default Xcode and the iPhone 17 Pro, since on the `xcode-27` image the iOS 27.2 simulator starves the runner during these tests until it loses contact with GitHub. `make test-share-ui`: installs a test-only sender, selects Press Any from the system share sheet, and checks GB import/cancellation, GBC Quick Play, IPS/BPS application, queued delivery and open Game Details refresh, and that without Plus a Customize edit opens the Plus screen and saves nothing while presets stay free. Started by hand with `share_ui_controls`, it also runs the regression controls, which remove the refresh listener and game-menu pause hook separately and require the new-Build and menu-Resume assertions to fail. Logs, screenshots and xcresults are uploaded as `shared-file-ui-results` |
| `screenshots.yml` | Simulator screenshots (manual only) | Runs on `macos-26` with its default Xcode, where these screenshot simulators exist. Selects iPhone 17 Pro (default, verified 1206 × 2622 PNGs for App Store Connect's 6.1-inch and 6.3-inch slot), iPhone 17 Pro Max (verified 1320 × 2868, 6.9-inch) or iPhone 14 Plus (verified 1284 × 2778, 6.5-inch). Creates the simulator if needed, seeds the library from `TestROMs/`, captures the app, menu, every display filter on a GB and a GBC game (or the given game), and Pixel Grid and Monochrome LCD on a Game Boy test ROM forced to the Game Boy and to the Pocket with `-ScreenshotModel`, and uploads PNGs and logs as light/dark artifacts. See `docs/testflight.md` for downloading and uploading selected PNGs |
| `testflight.yml` | Archive and upload to TestFlight | Automatic for each push to `main` once iOS build and CI pass on it, skipping docs- and workflow-only pushes; manual from any repository branch. Sets What to Test from the commits since the previous upload and tags `main` uploads `testflight/<build>`. `make bootstrap`, then `Scripts/upload-testflight.sh`: validates the distribution certificate and App Store profile, signs a Release archive in a temporary keychain, verifies its privacy manifest, exports an IPA and uploads it with an App Store Connect team API key. Needs the six secrets in `docs/testflight.md`; uploads share one queue across branches |
| `release.yml` | Publish a release (manual dispatch or published release) | Manual dispatch on main tags its newest TestFlight upload and publishes a beta or stable GitHub release. A release published by hand gets an empty description filled from the changes since the previous release. Tagging and description jobs have write access without signing secrets. A pre-release on `main` adds its TestFlight build, the nearest `testflight/<build>` tag, to the group in the `TESTFLIGHT_PUBLIC_GROUP` variable and submits it for Beta App Review with the description as What to Test, using `Scripts/testflight-release.py`. A stable release names the build to submit to the App Store by hand |
| `tag-release.yml` | Tag the build and publish the release (manual only, from `main`) | Creates an annotated stable tag and a published GitHub release at a given commit, for an App Store build older than `main`'s newest upload. Before writing, checks that the commit is on `main` with a `testflight/<build>` tag, that the tag is new and matches `MARKETING_VERSION` at that commit. Uses only the workflow token with `contents: write`; see `docs/testflight.md` |
| `whats-new.yml` | Set the App Store What's New (manual only, from `main`) | Reads `docs/app-store/whats-new/<version>.txt` on `main` and, with `Scripts/app-store-whats-new.py`, previews it against the iOS App Store version of that version string, or with **apply** writes it to the version's en-US localization. Checks the text before any request, and refuses a version that isn't in Prepare for Submission or a rejected state, a missing en-US localization, and any ambiguous match, before it writes. `contents: read`; the three App Store Connect secrets reach only the step that runs the script. See `docs/testflight.md` |

The Linux Swift jobs run in the `swift:6.1.2-noble` image, whose tag is not pinned by digest.
The image has no SQLite headers, so each Swift job installs `libsqlite3-dev` first; GRDB needs
`sqlite3.h` on Linux.
Every job that builds the package checks out submodules, because SameBoy and mGBA are two.

## Backup and restore coverage

Backup and restore run on every code PR and main push as part of the existing package and app
suites; no separate workflow is needed. `LibraryBackupTests` covers complete archive round trips,
Game packages, optional and missing ROMs, conflicts, malformed archives, concurrent saves and
safety backups. `LibraryBackupPersistenceTests` uses real GRDB databases to check exact record
restoration, rollback and cleanup after failure, and repair by importing a missing ROM.
`CheatBackupTests` includes cheat order, switches and library replacement.

The iOS app suite's `LibraryBackupFlowTests` covers export options, reviewed merge, explicit save
choices, safety backup before replacement confirmation, cancellation, changed-library review,
restore blocking during gameplay and shared-file routing. These are app/view-model tests,
not a UI-driven delete/reinstall/restore. That full workflow is in the completed device checklist.

## Simulator coverage and device checks

`ios-build.yml` builds the app and runs the app and package tests on the iPhone 18 Pro
simulator. The hosted `PressAnyTests` launch the app and check its display name and bundled
licenses, toolchain labels, controller disconnect and touch-to-reveal behavior, frame pacing,
gameplay pause/lifecycle transitions (including frozen frame counts and explicit menu Resume), import review edits through database reopen, and Press Any Plus. The Plus store tests run buying, restoring, refunds and a failed product load against a stand-in for the App Store. StoreKit's own test session can't save its configuration on the CI simulator, and its restore call then waits for a sign-in that never comes, so the StoreKit provider is checked on a device. Controller
and gameplay tests use simulated input or fake runtimes; they do not prove real hardware behavior.
The manual screenshot workflow also launches seeded gameplay and taps menus through UI tests.

The shared-file UI suite uses the existing original fixtures in `TestROMs/`, with a separate
Debug library for each test. Run `make bootstrap && make test-share-ui` on macOS; `DEVICE` can
select another simulator, and `SHARE_UI_CONTROLS=1` adds the regression controls. Each control
rebuilds the app, so they run only when asked: after changing the refresh listener, the game-menu
pause hook or the assertions that guard them. A push to `main` skips the suite. Pull requests run
it when they change app entry points,
import, library, gameplay, Quick Play, backup or settings code, any EmulatorKit package code,
fixtures, the sender or UI tests, or the suite's build and workflow inputs. Other PRs skip this
macOS job. Nightly runs cover the whole suite on main without another package run, archive or
TestFlight upload; manual runs cover the whole suite too. The sender is a separate test app and
is excluded from the Release app's scheme. These simulator flows still leave Files/browser variants and physical-iPhone
handoff in the device checklist.

Audio buffering has package tests, but the sound, latency, audio routes and interruptions still
need a physical iPhone. The unsigned archive job checks Release compilation and resources; it
does not install or run the app on a device.

Physical-iPhone verification is manual and is not part of any workflow. A green run of either
workflow is not the MVP device gate.

## Not built yet

`docs/product.md` (Automation) lists further workflows.
None exists, because each needs a generator, a data source or a rights decision that does not
exist yet, and a workflow that only prints success would be misleading:

- `no-intro-update.yml` is not going to be built: DAT-o-MATIC bans clients it takes for bots, so
  the No-Intro data is refreshed by hand (`docs/product.md`, Identity and naming).
- `shader-catalog-update.yml`, `openvgdb-update.yml`: need their generators and approved upstream
  sources. OpenVGDB stays disabled until its data license is established.
- `toolchain-fingerprints-update.yml`: `ci.yml` already checks the port against its pinned
  gbtoolsid revision. A workflow that moves the pin to a new release and opens a pull request is
  not built.
- `included-games-verify.yml`: needs the manifest schema and approved ROMs.
- `fixtures.yml`: needs the synthetic ROM and patch generators.
- `license-audit.yml`, `privacy-audit.yml`: need a dependency policy and the SBOM tooling.

Update workflows, when added, open pull requests and never merge or publish.
